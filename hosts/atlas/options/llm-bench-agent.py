#!/usr/bin/env python3
"""Privileged runtime model controller for atlas.

Owns a single model-server slot on port 8080 for the llm-bench app. The app
stores recipes and sends a validated engine payload; this agent writes the
engine config to persistent state, stops the default Nix-managed model units,
and starts a transient systemd unit for the requested recipe.

Deliberately stdlib-only so it can run via the system Python on NixOS.
"""
from __future__ import annotations

import hashlib
import hmac
import json
import os
import shutil
import subprocess
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

STATE_DIR = Path(os.environ.get("LLM_BENCH_AGENT_STATE_DIR", "/var/lib/llm-bench-agent"))
TOKEN_FILE = Path(os.environ.get("LLM_BENCH_AGENT_TOKEN_FILE", str(STATE_DIR / "token")))
BASALT_BIN = os.environ.get("LLM_BENCH_AGENT_BASALT_BIN", "basalt")
LLAMA_BIN = os.environ.get("LLM_BENCH_AGENT_LLAMA_BIN", "llama-server")
NVIDIA_SMI = os.environ.get("LLM_BENCH_AGENT_NVIDIA_SMI", "/run/current-system/sw/bin/nvidia-smi")
DEFAULT_UNIT = os.environ.get("LLM_BENCH_AGENT_DEFAULT_UNIT", "basalt.service")
HOST = os.environ.get("LLM_BENCH_AGENT_HOST", "0.0.0.0")
PORT = int(os.environ.get("LLM_BENCH_AGENT_PORT", "8090"))
WAIT_SECONDS = float(os.environ.get("LLM_BENCH_AGENT_WAIT_SECONDS", "1800"))
DEFAULT_UNITS = ("basalt.service", "llama-cpp.service")
MODEL_UNIT = "llm-bench-model.service"
CONFIG_DIR = STATE_DIR / "configs"
LLAMA_DIR = STATE_DIR / "llama"
ACTIVE_FILE = STATE_DIR / "active.json"
LOCK = threading.Lock()


def _token() -> str:
    try:
        return TOKEN_FILE.read_text().strip()
    except OSError:
        return ""


def _run(argv: list[str], *, timeout: float = 30.0) -> subprocess.CompletedProcess[str]:
    return subprocess.run(argv, capture_output=True, text=True, timeout=timeout, check=False)


def _json_dump(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, indent=2, sort_keys=True))
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)


def _active() -> dict[str, Any]:
    try:
        data = json.loads(ACTIVE_FILE.read_text())
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def _http_get(path: str, timeout: float = 3.0) -> tuple[int, Any]:
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:8080{path}", timeout=timeout) as resp:
            raw = resp.read()
            try:
                return resp.status, json.loads(raw)
            except Exception:
                return resp.status, raw.decode(errors="replace")[:500]
    except urllib.error.HTTPError as exc:
        return exc.code, None
    except Exception:
        return 0, None


def _model_health() -> tuple[bool, dict[str, Any]]:
    code, _ = _http_get("/health")
    if code != 200:
        return False, {}
    effective: dict[str, Any] = {}
    for path in ("/v1/models", "/models"):
        c, data = _http_get(path)
        if c == 200 and isinstance(data, dict):
            effective = data
            break
    return True, effective


def _effective_models(effective: dict[str, Any]) -> list[dict[str, Any]]:
    data = effective.get("data") if isinstance(effective, dict) else None
    if not isinstance(data, list):
        return []
    return [item for item in data if isinstance(item, dict)]


def _model_loaded(effective: dict[str, Any]) -> bool:
    models = _effective_models(effective)
    if not models:
        return False
    for model in models:
        status = model.get("status") if isinstance(model.get("status"), dict) else {}
        if status.get("failed"):
            return False
        if status.get("value") != "loaded":
            return False
    return True


def _model_failure(effective: dict[str, Any]) -> str:
    for model in _effective_models(effective):
        status = model.get("status") if isinstance(model.get("status"), dict) else {}
        if status.get("failed"):
            return (
                f"model failed to load (exit_code={status.get('exit_code')}, "
                f"status={status.get('value')})"
            )
    return ""


def _gpu_info() -> dict[str, Any]:
    exe = shutil.which("nvidia-smi") or NVIDIA_SMI
    info: dict[str, Any] = {}
    try:
        res = _run(
            [
                exe,
                "--query-gpu=name,memory.used,memory.total,utilization.gpu,power.draw,temperature.gpu",
                "--format=csv,noheader,nounits",
            ],
            timeout=5,
        )
        if res.returncode == 0 and res.stdout.strip():
            parts = [p.strip() for p in res.stdout.strip().splitlines()[0].split(",")]
            if len(parts) >= 6:
                info = {
                    "name": parts[0],
                    "memory_used_mb": float(parts[1]),
                    "memory_total_mb": float(parts[2]),
                    "utilization_pct": float(parts[3]),
                    "power_w": float(parts[4]),
                    "temperature_c": float(parts[5]),
                }
    except Exception:
        pass
    return info


def _memory_info() -> dict[str, Any]:
    out: dict[str, Any] = {}
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            key, _, rest = line.partition(":")
            value = rest.strip().split()[0]
            if key == "MemTotal":
                out["mem_total_kb"] = int(value)
            elif key == "MemAvailable":
                out["mem_available_kb"] = int(value)
    except Exception:
        pass
    return out


def _unit_status(name: str) -> str:
    res = _run(["systemctl", "is-active", name], timeout=5)
    return res.stdout.strip() or "unknown"


def status() -> dict[str, Any]:
    active = _active()
    healthy, effective = _model_health()
    ready = healthy and _model_loaded(effective)
    return {
        "ok": True,
        "model_ready": ready,
        "current": active,
        "effective": effective,
        "units": {
            "llm-bench-model.service": _unit_status(MODEL_UNIT),
            **{unit: _unit_status(unit) for unit in DEFAULT_UNITS},
        },
        "gpu": _gpu_info(),
        "memory": _memory_info(),
        "default_unit": DEFAULT_UNIT,
        "last_apply_error": active.get("last_apply_error", ""),
        "now": time.time(),
    }


def _stop_units() -> None:
    units = (MODEL_UNIT, *DEFAULT_UNITS)
    # Stop each unit independently: a unit that is not installed (for example
    # llama-cpp.service on a Basalt-only host) must not abort stopping the
    # other units in the same systemctl transaction.
    results = {unit: _run(["systemctl", "stop", unit], timeout=60) for unit in units}
    _run(["systemctl", "reset-failed", *units], timeout=15)
    # Wait until the managed units are down and port 8080 is no longer
    # answering. If something outside these units still owns the port, fail
    # instead of silently mistaking its /health for our newly started model.
    deadline = time.time() + 20.0
    while time.time() < deadline:
        unit_states = {unit: _unit_status(unit) for unit in units}
        still_active = [
            unit
            for unit, state in unit_states.items()
            if state in {"active", "activating", "reloading", "deactivating"}
        ]
        code, _ = _http_get("/health", timeout=1.0)
        if not still_active and code == 0:
            return
        time.sleep(0.5)
    code, _ = _http_get("/health", timeout=1.0)
    unit_states = {unit: _unit_status(unit) for unit in units}
    stop_rcs = {unit: res.returncode for unit, res in results.items()}
    raise RuntimeError(
        "could not stop the model server before applying recipe "
        f"(stop rc={stop_rcs}, units={unit_states}, port8080_health={code})"
    )


def _render_llama_preset(preset: dict[str, Any], cache_disk_dir: Path) -> str:
    if "preset" in preset and isinstance(preset["preset"], dict):
        preset = dict(preset["preset"])
    else:
        preset = dict(preset)
    # llama-server runs as llm-bench-model, which cannot traverse the default
    # service's private /var/cache/llama-cpp tree. Keep prompt disk caching
    # enabled but point it at the helper-owned writable directory.
    if "cache-disk" in preset:
        preset["cache-disk"] = str(cache_disk_dir)
    lines = [
        "version = 1",
        "",
        "[*]",
        "dedup-cache-models = true",
        "",
        "[local]",
        "load-on-startup = true",
    ]
    for key, value in preset.items():
        if key in {"alias", "dedup-cache-models", "load-on-startup"}:
            continue
        if isinstance(value, bool):
            rendered = "true" if value else "false"
        elif isinstance(value, (str, int, float)):
            rendered = str(value)
        else:
            raise ValueError(f"unsupported preset value for {key}")
        if "\n" in rendered or "\r" in rendered:
            raise ValueError("newlines are not allowed in preset values")
        lines.append(f"{key} = {rendered}")
    return "\n".join(lines) + "\n"


def _start_basalt(config_path: Path) -> None:
    cmd = [
        "systemd-run",
        "--unit=llm-bench-model",
        "--collect",
        "--property=TimeoutStopSec=30",
        "--property=MemoryDenyWriteExecute=no",
        "--property=LimitMEMLOCK=infinity",
        "--property=Restart=no",
        "--uid=basalt",
        "--gid=basalt",
        "--working-directory=/var/lib/basalt",
        "--setenv=HOME=/var/lib/basalt",
        "--setenv=PYTHONDONTWRITEBYTECODE=1",
        "--setenv=PATH=/run/current-system/sw/bin",
        BASALT_BIN,
        "serve",
        "--config",
        str(config_path),
    ]
    res = _run(cmd, timeout=30)
    if res.returncode != 0:
        raise RuntimeError(f"systemd-run basalt failed: {res.stderr.strip()[:1000]}")


def _start_llama(preset_path: Path) -> None:
    cmd = [
        "systemd-run",
        "--unit=llm-bench-model",
        "--collect",
        "--property=TimeoutStopSec=30",
        "--property=MemoryDenyWriteExecute=no",
        "--property=Restart=no",
        "--uid=llm-bench-model",
        "--gid=llm-bench-model",
        f"--working-directory={LLAMA_DIR}",
        "--setenv=HOME=" + str(LLAMA_DIR),
        "--setenv=LLAMA_CACHE=" + str(LLAMA_DIR),
        "--setenv=PATH=/run/current-system/sw/bin",
        LLAMA_BIN,
        "--host",
        "0.0.0.0",
        "--port",
        "8080",
        "--metrics",
        "--models-max",
        "1",
        "--models-preset",
        str(preset_path),
        "--log-colors",
        "on",
        "--log-verbosity",
        "4",
    ]
    res = _run(cmd, timeout=30)
    if res.returncode != 0:
        raise RuntimeError(f"systemd-run llama-server failed: {res.stderr.strip()[:1000]}")


def _wait_ready(state: str, timeout_s: float | None = None) -> bool:
    deadline = time.time() + (WAIT_SECONDS if timeout_s is None else timeout_s)
    while time.time() < deadline:
        if _unit_status(MODEL_UNIT) in {"failed", "inactive", "dead"}:
            # Give systemd-run a moment to register the unit at very start.
            time.sleep(0.5)
            if _unit_status(MODEL_UNIT) in {"failed", "inactive", "dead"}:
                return False
        healthy, effective = _model_health()
        if healthy:
            if _model_failure(effective):
                return False
            if _model_loaded(effective):
                return True
        time.sleep(1.0)
    return False


def apply_recipe(body: dict[str, Any]) -> dict[str, Any]:
    engine = str(body.get("engine", ""))
    payload = body.get("payload")
    recipe_id = body.get("recipe_id")
    if engine not in {"basalt", "llama_cpp"}:
        raise ValueError("engine must be basalt or llama_cpp")
    if not isinstance(payload, dict):
        raise ValueError("payload must be a JSON object")
    CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    LLAMA_DIR.mkdir(parents=True, exist_ok=True)
    prompt_cache = LLAMA_DIR / "prompts"
    prompt_cache.mkdir(parents=True, exist_ok=True)
    try:
        shutil.chown(prompt_cache, user="llm-bench-model", group="llm-bench-model")
    except (LookupError, OSError):
        pass
    canonical = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    digest = hashlib.sha256(engine.encode() + b"\0" + canonical).hexdigest()
    if engine == "basalt":
        path = CONFIG_DIR / f"basalt-{digest[:16]}.json"
        _json_dump(path, payload)
    else:
        path = CONFIG_DIR / f"llama-{digest[:16]}.ini"
        path.write_text(_render_llama_preset(payload, prompt_cache))
        os.chmod(path, 0o644)
    state = {
        "recipe_id": recipe_id,
        "engine": engine,
        "config_hash": digest,
        "config_path": str(path),
        "applied_at": time.time(),
    }
    _json_dump(ACTIVE_FILE, state)
    _stop_units()
    try:
        if engine == "basalt":
            _start_basalt(path)
        else:
            _start_llama(path)
        ready = _wait_ready(engine)
        if not ready:
            unit_state = _unit_status(MODEL_UNIT)
            code, effective = _model_health()
            failure = _model_failure(effective)
            detail = failure or f"health={code}"
            raise RuntimeError(
                f"model did not become ready (unit={unit_state}, {detail})"
            )
        final = status()
        final["ok"] = True
        return final
    except Exception as exc:
        fail_state = dict(state)
        fail_state["last_apply_error"] = str(exc)[:2000]
        _json_dump(ACTIVE_FILE, fail_state)
        _run(["systemctl", "stop", MODEL_UNIT], timeout=30)
        raise


def restore_default() -> dict[str, Any]:
    _stop_units()
    try:
        ACTIVE_FILE.unlink()
    except FileNotFoundError:
        pass
    if DEFAULT_UNIT:
        res = _run(["systemctl", "start", DEFAULT_UNIT], timeout=120)
        if res.returncode != 0:
            raise RuntimeError(f"failed to restore {DEFAULT_UNIT}: {res.stderr.strip()[:500]}")
    return status()


class Handler(BaseHTTPRequestHandler):
    server_version = "llm-bench-agent/1"

    def log_message(self, fmt: str, *args: Any) -> None:  # quieter logs
        return

    def _send(self, status_code: int, payload: Any) -> None:
        raw = json.dumps(payload).encode()
        self.send_response(status_code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def _body(self) -> dict[str, Any]:
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0:
            return {}
        if length > 1024 * 1024:
            raise ValueError("request too large")
        data = json.loads(self.rfile.read(length))
        if not isinstance(data, dict):
            raise ValueError("body must be an object")
        return data

    def _auth(self) -> bool:
        expected = _token()
        if not expected:
            return False
        header = self.headers.get("Authorization", "")
        return hmac.compare_digest(header.encode(), f"Bearer {expected}".encode())

    def do_GET(self) -> None:
        if self.path == "/health":
            self._send(200, {"status": "ok"})
            return
        if not self._auth():
            self._send(401, {"error": "unauthorized"})
            return
        if self.path == "/status":
            self._send(200, status())
            return
        self._send(404, {"error": "not found"})

    def do_POST(self) -> None:
        if not self._auth():
            self._send(401, {"error": "unauthorized"})
            return
        try:
            body = self._body()
        except Exception as exc:
            self._send(400, {"error": str(exc)})
            return
        if self.path not in {"/apply", "/restore", "/stop"}:
            self._send(404, {"error": "not found"})
            return
        if not LOCK.acquire(blocking=False):
            self._send(409, {"error": "another atlas operation is in progress"})
            return
        try:
            if self.path == "/apply":
                result = apply_recipe(body)
            elif self.path == "/restore":
                result = restore_default()
            else:
                _stop_units()
                try:
                    ACTIVE_FILE.unlink()
                except FileNotFoundError:
                    pass
                result = status()
            self._send(200, result)
        except Exception as exc:
            self._send(500, {"ok": False, "error": str(exc)[:2000]})
        finally:
            LOCK.release()


def main() -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    LLAMA_DIR.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    server.serve_forever()


if __name__ == "__main__":
    main()
