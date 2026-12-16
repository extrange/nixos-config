# Packages and options for graphical systems
{
  config,
  pkgs,
  lib,
  ...
}:
with lib;
let
  user = config.userName;
in
{
  config = mkIf config.graphical {

    # Display
    services.xserver.enable = true;
    services.displayManager.gdm.enable = true;
    services.desktopManager.gnome.enable = true;

    # For Lutris
    hardware.graphics.enable32Bit = true;
    programs.gamemode.enable = true;

    # Display: enable automatic login for the user.
    services.displayManager.autoLogin.enable = true;
    services.displayManager.autoLogin.user = user;

    # To get around issues with the keyring locked after autologin, use a blank keyring password
    services.gnome.gnome-keyring.enable = true;

    # Loader for Python Nautilus extensions (e.g. Ghostty's "Open in Ghostty").
    # Must be a system package: Nautilus searches NAUTILUS_4_EXTENSION_DIR,
    # which points at the system path, not the Home Manager profile.
    environment.systemPackages = with pkgs; [
      nautilus-python
    ];

    environment.gnome.excludePackages = with pkgs; [
      epiphany # browser
      geary # mail reader
      gnome-shell-extensions # This seems to remove default extensions
      gnome-tour
      totem # video player
    ];

    services.flatpak.enable = true;

    # Sound
    services.pulseaudio.enable = false;
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };

    # Add SSHFS mounts for server
    fileSystems =
      let
        options = {
          options = [
            "noauto"
            "noatime"
            "user"
            "_netdev"
            "allow_other"
            "reconnect" # handle connection drops
            "ServerAliveInterval=15" # keep connections alive
            "x-systemd.automount" # Mount on demand (fixes not mounting on boot)

          ];
          fsType = "fuse.sshfs";
          noCheck = true; # Disable fsck
        };
      in
      {
        "/mnt/storage" = {
          device = "ssh.nicholaslyz.com:/mnt/storage";
        }
        // options;

        "/mnt/workspace" = {
          device = "ssh.nicholaslyz.com:/home/user";
        }
        // options;
      };

    system.userActivationScripts = {
      # pub key is required for seahorse to autoadd to ssh-agent
      # ssh-agent is used by vscode to forward ssh credentials to remote machines
      generateSshPubKeyFile = {
        text = ''
          ${pkgs.openssh}/bin/ssh-keygen -y -f ~/.ssh/id_ed25519 > ~/.ssh/id_ed25519.pub
        '';
      };
    };

    # Docs: https://github.com/rvaiya/keyd/blob/master/docs/keyd.scdoc
    services.keyd = {
      enable = true;
      keyboards = {
        default = {
          ids = [ "*" ];
          settings = {
            # This is a special layer name
            control = {
              # These changes also apply to control + shift
              # Meaning of z = "C-/": z (when Ctrl is pressed) is mapped to Control + /
              z = "C-/";
              x = "C-b";
              c = "C-i";
              v = "C-.";
              t = "C-k";
              w = "C-,";
            };
          };
        };
      };
    };

    # Let the desktop user control tailscaled without sudo. The
    # tailscale-gnome GNOME extension shells out to the CLI to change
    # preferences (exit node, accept-routes, ...); the operator pref lets it
    # do that without a polkit prompt each time.
    services.tailscale.extraSetFlags = [ "--operator=${user}" ];

    # Early OOM Killer - Fedora uses it
    # https://fedoraproject.org/wiki/Changes/EnableEarlyoom
    # Without this, desktop hangs occur in cases of high memory pressure
    services.earlyoom = {
      enable = true;
      enableNotifications = true;
    };

    # Enable sysrq
    boot.kernel.sysctl."kernel.sysrq" = 1;
  };
}
