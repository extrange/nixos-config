{
  config,
  lib,
  ...
}:
let
  user = config.userName;
in
{
  imports = [
    ./options/basalt.nix
    ./options/llama-cpp.nix
    ./options/llm-bench-agent.nix
  ];

  allowSsh = {
    enable = true;
    forRoot = true;
  };
  zswap = true;

  # One model server at a time (both use port 8080 and the GPU).
  basalt.enable = true;
  basalt.config = "qwen4-35b";
  llamaCpp.enable = false;

  # Preset from llama-presets.nix to serve under the `local` alias.
  llamaCpp.model = "qwen4-35b";

  # This host only serves the model server; disable rootless Docker from common/system.nix.
  virtualisation.docker.rootless.enable = lib.mkForce false;

  # NVIDIA RTX 4070 Ti SUPER (Ada / sm_89)
  nixpkgs.config.cudaCapabilities = [ "8.9" ];
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    nvidiaSettings = false;
  };

  # Runtime model swaps for the llm-bench app (tailnet only, bearer token).
  llmBenchAgent.enable = true;

  # llama.cpp API and Prometheus metrics are only exposed over Tailscale.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 8080 ];

  home-manager.users."${user}" = { };
}
