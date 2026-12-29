# llama.cpp router serving the selected preset from llama-presets.nix under the
# `local` alias, with Prometheus metrics scraped by io (see
# hosts/io/monitoring.nix). The API is tailnet-only.
{
  config,
  pkgs,
  lib,
  ...
}:
with lib;
let
  cfg = config.llamaCpp;

  # Expose the selected preset under the `local` alias and ignore any
  # hand-written alias in the presets.
  renderedPresets = mapAttrs (
    name: preset:
    removeAttrs preset [ "alias" ] // optionalAttrs (name == cfg.model) { alias = "local"; }
  ) cfg.presets;

  presetsFile = pkgs.writeText "llama-cpp-presets.ini" (
    "version = 1\n\n"
    + generators.toINI {
      mkKeyValue = generators.mkKeyValueDefault {
        mkValueString = value: if isBool value then boolToString value else toString value;
      } " = ";
    } renderedPresets
  );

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
  options.llamaCpp = {
    enable = mkEnableOption "llama.cpp model server";

    package = mkOption {
      type = types.package;
      default = llama-cpp;
      readOnly = true;
      description = "llama.cpp package (exposed for the llm-bench runtime helper).";
    };

    model = mkOption {
      type = types.enum (filter (name: name != "*") (attrNames cfg.presets));
      default = "qwen4-35b";
      description = "Preset from `llamaCpp.presets` to expose under the `local` alias.";
    };

    presets = mkOption {
      type = types.attrsOf (
        types.attrsOf (
          types.oneOf [
            types.str
            types.int
            types.bool
          ]
        )
      );
      description = "llama-server router presets, keyed by section name.";
    };
  };

  config = mkIf cfg.enable {
    services.llama-cpp = {
      enable = true;
      package = cfg.package;
      settings = {
        host = "0.0.0.0";
        port = 8080;
        metrics = true;
        models-max = 1;
        models-preset = "${presetsFile}";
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
  };
}
