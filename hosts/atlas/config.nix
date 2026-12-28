{
  config,
  lib,
  ...
}:
let
  user = config.userName;
in
{
  allowSsh = {
    enable = true;
    forRoot = true;
  };
  zswap = true;

  # Preset from presets.nix to serve under the `local` alias.
  llamaCpp.model = "qwen4-35b";

  # This host only serves llama.cpp; disable rootless Docker from common/system.nix.
  virtualisation.docker.rootless.enable = lib.mkForce false;

  # NVIDIA RTX 4070 Ti SUPER (Ada / sm_89)
  nixpkgs.config.cudaCapabilities = [ "8.9" ];
  services.xserver.videoDrivers = [ "nvidia" ];
  hardware.nvidia = {
    modesetting.enable = true;
    open = true;
    nvidiaSettings = false;
  };

  # llama.cpp API and Prometheus metrics are only exposed over Tailscale.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 8080 ];

  home-manager.users."${user}" = { };
}
