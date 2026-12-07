{ lib, config, ... }:
with lib;
{
  options.allowSsh = {
    enable = mkEnableOption "SSH access into this machine";
    forRoot = mkEnableOption "SSH `root` access";

    # These USER keys are added to /etc/ssh/authorized_keys.d/<user name>
    authorizedDeviceKeys = mkOption {
      type = types.listOf types.str;
      description = "Authorized SSH user keys";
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
