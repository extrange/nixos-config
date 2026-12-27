# llama.cpp router serving the NemoChonk default preset (plus the previous
# Muse Glimmer preset for switching), with Prometheus metrics scraped by io
# (see hosts/io/monitoring.nix). The API is tailnet-only.
{ pkgs, lib, ... }:
let
  # nixos-unstable currently has llama-cpp 1.1.1; use upstream b13709 (same
  # build as extrange/llm-config). v1.2.0 does not support the Muse Glimmer
  # projector or preset cache-disk options.
  llama-cpp-src = pkgs.fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    tag = "b13709";
    hash = "sha256-QLqsQ6qqoI5y6Je7J3nKYJd3KOaIB1wqOD4fDh3vJyE=";
  };
  llama-cpp = (pkgs.llama-cpp.override { cudaSupport = true; }).overrideAttrs {
    version = "b13709";
    src = llama-cpp-src;
    npmDepsHash = "sha256-DTRhawes52okfj8z8F5fhrU7KeAOUoxyAcb1xaaRyiw=";
    npmDeps = pkgs.fetchNpmDeps {
      name = "llama-cpp-b13709-npm-deps";
      src = llama-cpp-src;
      preBuild = ''
        pushd ui/apps/chat
      '';
      hash = "sha256-DTRhawes52okfj8z8F5fhrU7KeAOUoxyAcb1xaaRyiw=";
    };
  };
in
{
  services.llama-cpp = {
    enable = true;
    package = llama-cpp;
    settings = {
      host = "0.0.0.0";
      port = 8080;
      metrics = true;
      models-max = 1;
      models-preset = "${./presets.ini}";
      log-colors = "on";
      log-verbosity = 4;
    };
  };

  systemd.services.llama-cpp.serviceConfig = {
    # Keep downloaded model weights in persistent state and the prompt disk
    # cache in the cache directory. Both are owned by the DynamicUser.
    Environment = lib.mkForce [ "LLAMA_CACHE=/var/lib/llama-cpp" ];
    CacheDirectory = lib.mkForce [
      "llama-cpp"
      "llama-cpp/prompts"
    ];
    # CUDA's driver JIT needs writable+executable mappings.
    MemoryDenyWriteExecute = lib.mkForce false;
  };
}
