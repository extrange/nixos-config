{ lib, config, ... }:
with lib;
{
  options.allowSsh = {
    enable = mkEnableOption "Allow inbound SSH access into this host";
    forRoot = mkEnableOption "Whether to also add keys to /etc/ssh/authorized_keys.d/root";

    authorizedDeviceKeys = mkOption {
      type = types.listOf types.str;
      description = "Keys to be added to /etc/ssh/authorized_keys.d/${config.userName}";
      default = mapAttrsToList (name: key: "${key} ${name}") config.sshKeys.userKeys;
    };
  };

  config =
    let
      cfg = config.allowSsh;
    in
    mkIf cfg.enable {
      services.openssh = {
        enable = true;
        settings = {
          # Prevent inactive SSH connections from dropping
          ClientAliveInterval = 15;
          PasswordAuthentication = false;
        };
      };
      users.users."${config.userName}".openssh.authorizedKeys.keys = cfg.authorizedDeviceKeys;
      users.users."root".openssh.authorizedKeys.keys = mkIf cfg.forRoot cfg.authorizedDeviceKeys;
    };
}
