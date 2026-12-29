# Privileged runtime model controller for the llm-bench app.
#
# Nix continues to own drivers, engine binaries and the default model service.
# The llm-bench app owns recipes at runtime: this helper receives a validated
# Basalt config or llama.cpp preset, writes it under /var/lib/llm-bench-agent,
# and starts a single transient model unit on port 8080. It stops the default
# Nix-managed model units while a benchmark recipe is active and can restore
# the default afterwards.
{
  config,
  pkgs,
  lib,
  ...
}:
let
  cfg = config.llmBenchAgent;
  stateDir = "/var/lib/llm-bench-agent";
  agentScript = pkgs.writeText "llm-bench-agent.py" (builtins.readFile ./llm-bench-agent.py);

  defaultUnit =
    if config.basalt.enable then
      "basalt.service"
    else if config.llamaCpp.enable then
      "llama-cpp.service"
    else
      "";

  tokenInit = pkgs.writeShellScript "llm-bench-agent-init" ''
    set -euo pipefail
    ${pkgs.coreutils}/bin/mkdir -p ${stateDir} ${stateDir}/configs ${stateDir}/llama
    ${pkgs.coreutils}/bin/chmod 0755 ${stateDir} ${stateDir}/configs
    ${pkgs.coreutils}/bin/chown llm-bench-model:llm-bench-model ${stateDir}/llama
    ${pkgs.coreutils}/bin/chmod 0750 ${stateDir}/llama
    if [ ! -s ${cfg.tokenFile} ]; then
      umask 077
      ${pkgs.coreutils}/bin/od -An -tx1 -N32 /dev/urandom \
        | ${pkgs.coreutils}/bin/tr -d ' \n' > ${cfg.tokenFile}
    fi
    ${pkgs.coreutils}/bin/chmod 0600 ${cfg.tokenFile}
  '';
in
{
  options.llmBenchAgent = {
    enable = lib.mkEnableOption "the llm-bench runtime model controller";

    port = lib.mkOption {
      type = lib.types.port;
      default = 8090;
      description = "TCP port for the llm-bench agent HTTP API (tailnet only).";
    };

    tokenFile = lib.mkOption {
      type = lib.types.str;
      default = "${stateDir}/token";
      description = "Bearer token file shared with the llm-bench app.";
    };

    waitSeconds = lib.mkOption {
      type = lib.types.int;
      default = 1800;
      description = "Maximum seconds to wait for a model server to become ready (including first-time downloads).";
    };
  };

  config = lib.mkIf cfg.enable {
    users.groups.llm-bench-model = { };
    users.users.llm-bench-model = {
      isSystemUser = true;
      group = "llm-bench-model";
      home = "${stateDir}/llama";
    };

    # Basalt runs as its own `basalt` user (created by options/basalt.nix);
    # llama.cpp downloads/caches models in the helper-owned directory.
    systemd.tmpfiles.rules = [
      "d ${stateDir} 0755 root root -"
      "d ${stateDir}/configs 0755 root root -"
      "d ${stateDir}/llama 0750 llm-bench-model llm-bench-model -"
    ];

    systemd.services.llm-bench-agent = {
      description = "llm-bench runtime model controller";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      path = [
        pkgs.coreutils
        pkgs.systemd
        pkgs.procps
        pkgs.util-linux
        pkgs.bash
      ];
      environment = {
        PYTHONUNBUFFERED = "1";
        LLM_BENCH_AGENT_STATE_DIR = stateDir;
        LLM_BENCH_AGENT_TOKEN_FILE = cfg.tokenFile;
        LLM_BENCH_AGENT_BASALT_BIN = "${config.basalt.package}/bin/basalt";
        LLM_BENCH_AGENT_LLAMA_BIN = "${config.llamaCpp.package}/bin/llama-server";
        LLM_BENCH_AGENT_NVIDIA_SMI = "/run/current-system/sw/bin/nvidia-smi";
        LLM_BENCH_AGENT_DEFAULT_UNIT = defaultUnit;
        LLM_BENCH_AGENT_HOST = "0.0.0.0";
        LLM_BENCH_AGENT_PORT = toString cfg.port;
        LLM_BENCH_AGENT_WAIT_SECONDS = toString cfg.waitSeconds;
      };
      serviceConfig = {
        ExecStartPre = "${tokenInit}";
        ExecStart = "${pkgs.python3}/bin/python3 ${agentScript}";
        Restart = "on-failure";
        RestartSec = 3;
        TimeoutStopSec = 30;
        # The helper needs systemctl/systemd-run to manage the model slot and
        # must be able to read/write the state directory. It is tailnet-only
        # and bearer-token authenticated.
        NoNewPrivileges = false;
      };
    };

    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ cfg.port ];
  };
}
