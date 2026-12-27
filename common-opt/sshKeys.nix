{ lib, config, ... }:
with lib;
{
  options.sshKeys = {
    userKeys = mkOption {
      type = types.attrsOf types.str;
      description = "Keys to be added to /etc/ssh/authorized_keys.d/${config.userName}";
      default = {
        # name -> "ssh-ed25519 <base64>"; the name becomes the key comment.
        "user@laptop" = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN3RCwHWzK/gKI8Lplk/qoaoJemh8h/op5Oe7/IXepWK";

        "user@desktop" = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGyJ0LttXH9j3Ql7J1ccJbhLWdYhYn24qR6a8ur72hVi";

        "user@server" = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEZXrm0AXgoOcJWckgr/ZgYVdHKrJHJg5G52bIx6zc4b";
      };
    };

    hostKeys = mkOption {
      type = types.attrsOf types.str;
      description = "Keys to be added to /etc/ssh/ssh_known_hosts";
      default = {
        # "hostname[,alias...]" -> "ssh-ed25519 <base64>"
        "server,ssh.nicholaslyz.com,192.168.184" =
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAm3fEcDvIM7cFCjB3vzBb4YctOGMpjf8X3IxRl5HhjV";

        "io,io.icybat.com" =
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGfBBMyq3DxGMNhr1IEPYZfdLM3TeCA+bQUeUc5X9nQM";

        "atlas,atlas.tail96daa.ts.net" =
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIeFYmx0xKt0wzT5JgoeZKx8deRMSBZ23Lee2WDlYziO";

        "github.com" = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
      };
    };
  };
}
