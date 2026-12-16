# Packages and options for graphical systems
{
  config,
  pkgs,
  lib,
  home-manager,
  llm-agents,
  ...
}:
with lib;
let
  user = config.userName;
in
{
  config = mkIf config.graphical {
    home-manager.users."${user}" = {
      home.packages = with pkgs; [
        android-tools
        audacity
        dbeaver-bin
        discord
        firefox
        gimp
        gnome-extension-manager
        hunspell # libreoffice spellcheck
        hunspellDicts.en-us
        kid3 # audio file tagger
        libnotify
        libreoffice
        llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.opencode2-desktop
        moonlight-qt
        mpv # required for smplayer
        nautilus-python # enable 'Open in Ghostty' in Nautilus
        obs-studio
        obsidian
        pdfarranger
        remmina
        smplayer
        subsonic
        telegram-desktop
        thunderbird
        ungoogled-chromium
        virt-manager
        vscode
        zoom-us

        # Gnome Extensions
        gnomeExtensions.blur-my-shell
        gnomeExtensions.clipboard-indicator
        gnomeExtensions.dash-to-dock
        gnomeExtensions.gsconnect
        gnomeExtensions.tailscale
        gnomeExtensions.vitals

        # Fonts
        nerd-fonts.jetbrains-mono
        nerd-fonts.fira-code
        open-sans
        source-sans
        jetbrains-mono # has ligatures
        (pkgs.callPackage ./allura.nix { })
      ];

      fonts.fontconfig.enable = true;

      # .config files
      home.file = {

        ".config/background" = {
          source = ./.config/background;
          force = true;
        };

        # SSHFS bookmarks
        ".config/gtk-3.0/bookmarks" = {

          text = ''
            file:///home/${user}/Downloads Downloads
            file:///home/${user}/Pictures Pictures
            file:///home/${user}/Videos Videos
            file:///mnt/workspace workspace
            file:///mnt/storage storage
          '';
          force = true;
        };
      };

      programs = {
        ghostty = {
          enable = true;
          installBatSyntax = true;
          installVimSyntax = true;
          settings = {
            background-opacity = 0.9;
            theme = "Atom One Dark";
          };
        };

        lutris = {
          enable = true;
          # Wine/Proton builds are linked into ~/.local/share/lutris/runners
          # instead of being downloaded at runtime.
          winePackages = [ pkgs.wineWow64Packages.waylandFull ];
          protonPackages = [ pkgs.proton-ge-bin ];
          defaultWinePackage = pkgs.proton-ge-bin;
          extraPackages = with pkgs; [
            umu-launcher
            mangohud
            gamescope
            gamemode
            winetricks
          ];
        };

        zapzap = {
          enable = true;
          settings = {
            system = {
              theme = "dark";
              scale = 100;
              tray_icon = true;
              sidebar = true;
              notificationCounter = true;
            };
            notification = {
              app = true;
              sound = true;
              show_msg = false;
              respect_dnd = true;
            };
            onboarding.initial_setup_completed = true;
            downloads.behavior = "dialog";
            privacy.webrtc_shield = true;
            website.open_page = false;
          };
        };
      };

      # Fix issue with ZapZap configuration overwriting
      xdg.configFile."ZapZap/ZapZap.conf".force = true;

      dconf.settings = with home-manager.lib.hm.gvariant; {
        # Auto TZ
        "org/gnome/desktop/datetime" = {
          automatic-timezone = true;
        };
        "org/gnome/system/location" = {
          enabled = true;
        };

        "org/gnome/mutter" = {
          # Snap windows to top/horizontal edges
          edge-tiling = true;
        };

        "org/gnome/desktop/input-sources" = {
          # Remap capslock to backspace
          xkb-options = [
            "terminate:ctrl_alt_bksp"
            "caps:backspace"
          ];
          # Set Dvorak keyboard layout
          sources = [
            (mkTuple [
              "xkb"
              "us+dvorak"
            ])
            (mkTuple [
              "xkb"
              "us"
            ])
          ];
        };

        "org/gnome/settings-daemon/plugins/color" = {
          night-light-enabled = true;
          night-light-schedule-from = 19.0;
          night-light-schedule-to = 6.0;
          night-light-temperature = mkUint32 1400; # Minimum is 1000
        };

        "org/gnome/desktop/interface" = {
          color-scheme = "prefer-dark";
        };

        # Set Alt-Tab to switch between windows, instead of applications
        "org/gnome/desktop/wm/keybindings" = {
          switch-applications = "@as []";
          switch-windows = [ "<alt>Tab" ];
        };

        # Open terminal with Ctrl + Alt + T
        "org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0" = {
          binding = "<Control><Alt>t";
          command = "ghostty";
          name = "Launch terminal";
        };
        "org/gnome/settings-daemon/plugins/media-keys" = {
          custom-keybindings = [
            "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/"
          ];
        };

        # Show thumbnails on SSH drives
        "org/gnome/nautilus/preferences" = {
          show-image-thumbnails = "always";
        };

        "org/gnome/shell" = {
          # Show Log Out in the system menu even with a single user/session
          always-show-log-out = true;

          # Setup dash shortcuts
          favorite-apps = [
            "firefox.desktop"
            "com.mitchellh.ghostty.desktop"
            "md.obsidian.Obsidian.desktop"
            "org.gnome.Nautilus.desktop"
            "code.desktop"
            "opencode2-desktop.desktop"
            "org.telegram.desktop.desktop"
            "com.rtosta.zapzap.desktop"
          ];

          # Enable extensions
          enabled-extensions = [
            "blur-my-shell@aunetx"
            "clipboard-indicator@tudmotu.com"
            "dash-to-dock@micxgx.gmail.com"
            "gsconnect@andyholmes.github.io"
            "tailscale-gnome@diskmth.fr"
            "Vitals@CoreCoding.com"
          ];

        };

        # Background
        "org/gnome/desktop/background" = {
          picture-uri = "file:///home/user/.config/background";
          picture-uri-dark = "file:///home/user/.config/background";
          picture-options = "zoom";
        };

        # Dash-to-dock
        "org/gnome/shell/extensions/dash-to-dock" = {
          transparency-mode = "DYNAMIC";
          dock-fixed = false;
          show-trash = false;
        };

        # Disable search completely
        "org/freedesktop/tracker/miner/files" = {
          index-recursive-directories = [ ];
          index-single-directories = [ ];
        };
        "org/gnome/desktop/search-providers" = {
          disable-external = true;
        };
      };
    };
  };
}
