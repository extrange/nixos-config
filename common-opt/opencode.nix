# OpenCode background server.
#
# This installs the OpenCode package and runs `opencode serve --service` under
# the user's systemd manager. The desktop app discovers and reuses this shared
# service instead of starting its own local server. The desktop app itself is
# installed for graphical hosts in common-opt/graphical/home.nix.
{
  lib,
  config,
  pkgs,
  llm-agents,
  ...
}:
with lib;
let
  cfg = config.openCodeServer;
  user = config.userName;

  # `serve --service` ignores OPENCODE_PASSWORD and reads the password from
  # ~/.config/opencode/service.json. Sync the sops value into that file before
  # each start, preserving unrelated service settings (remote, cors, ...).
  servicePasswordScript = pkgs.writeShellScript "opencode-service-password" ''
    set -eu
    config="$HOME/.config/opencode/service.json"
    tmp="$(${pkgs.coreutils}/bin/mktemp)"
    trap '${pkgs.coreutils}/bin/rm -f "$tmp"' EXIT

    if [ -f "$config" ]; then
      ${pkgs.jq}/bin/jq --arg password "$OPENCODE_PASSWORD" \
        '.password = $password' "$config" > "$tmp"
    else
      ${pkgs.jq}/bin/jq -n --arg password "$OPENCODE_PASSWORD" \
        '{ password: $password }' > "$tmp"
    fi

    ${pkgs.coreutils}/bin/install -D -m 600 "$tmp" "$config"
  '';
in
{
  options.openCodeServer = {
    enable = mkEnableOption "the OpenCode background server";

    port = mkOption {
      type = types.port;
      default = 4096;
      description = "TCP port for the OpenCode server.";
    };

    passwordSecret = mkOption {
      type = types.str;
      default = "opencode/password/${config.networking.hostName}";
      description = "sops secret containing the OpenCode server password.";
    };

    apiKeySecret = mkOption {
      type = types.str;
      default = "opencode/go_api_keys/${config.networking.hostName}";
      description = "sops secret containing the OpenCode Go API key.";
    };

    basalt = {
      baseURL = mkOption {
        type = types.str;
        default = "http://100.99.130.122:8080/v1";
        description = "OpenAI-compatible endpoint of the Basalt server.";
      };

      modelID = mkOption {
        type = types.str;
        default = "local";
        description = "Model ID sent to Basalt.";
      };

      effort = mkOption {
        type = types.listOf types.str;
        default = [
          "none"
          "low"
          "high"
          "xhigh"
        ];
        description = "Reasoning effort levels offered by the model.";
      };

      context = mkOption {
        type = types.int;
        default = 524288;
        description = "Context window of the model loaded in Basalt.";
      };

      output = mkOption {
        type = types.int;
        default = 262144;
        description = "Maximum output tokens for the model loaded in Basalt.";
      };
    };
  };

  config = mkIf cfg.enable {
    sops.secrets."${cfg.passwordSecret}".owner = user;
    sops.secrets."${cfg.apiKeySecret}".owner = user;
    sops.templates."opencode-web-env" = {
      path = "/run/secrets/rendered/opencode-web-env";
      owner = user;
      mode = "0400";
      content = ''
        OPENCODE_PASSWORD=${config.sops.placeholder."${cfg.passwordSecret}"}
      '';
    };

    # Only expose the server over Tailscale; the password is the second layer.
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ cfg.port ];

    # The desktop app downloads its CEF browser engine at runtime, outside Nix
    # packaging, so nix-ld must supply the shared libraries it links against.
    # The nix-ld module defines its default list at normal priority, so this
    # plain list definition is merged with it.
    programs.nix-ld.libraries = with pkgs; [
      alsa-lib
      at-spi2-atk
      at-spi2-core
      atk
      cairo
      cups
      dbus
      expat
      glib
      libgbm
      libX11
      libxcb
      libXcomposite
      libXdamage
      libXext
      libXfixes
      libXrandr
      libxkbcommon
      nspr
      nss
      pango
    ];

    home-manager.users."${user}" = {
      programs.opencode = {
        enable = true;
        package = llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.opencode2;

        web = {
          enable = true;
          extraArgs = [
            "--service"
            "--hostname"
            # The desktop app's local connection expects the server on localhost.
            # Remote clients use the host's Tailscale IP or MagicDNS name.
            # Keep this "0.0.0.0": the desktop app only injects its auth header
            # for http://127.0.0.1/* and http://localhost/* requests, and it
            # rewrites 0.0.0.0 to 127.0.0.1 but not [::], so binding to "::"
            # makes every renderer request get 401 (anomalyco/opencode#51075).
            "0.0.0.0"
            "--port"
            (toString cfg.port)
          ];
          environmentFile = config.sops.templates."opencode-web-env".path;
        };

        settings = {
          update = "disable"; # Managed via nix
          providers = {
            "opencode-go".settings.apiKey = "{file:${config.sops.secrets."${cfg.apiKeySecret}".path}}";
            basalt = {
              name = "Basalt";
              package = "@opencode/ai/providers/openai-compatible";
              # Basalt is served without an API key, so no apiKey is sent.
              # Sampling also stays server-side: OpenCode sends no temperature,
              # top_p or top_k unless told to, so Basalt's defaults apply.
              settings = {
                baseURL = cfg.basalt.baseURL;
              };
              models.current = {
                modelID = cfg.basalt.modelID;
                name = cfg.basalt.modelID;
                capabilities = {
                  tools = true;
                  input = [
                    "text"
                    "image"
                  ];
                  output = [ "text" ];
                  reasoning = {
                    supported = true;
                    effort = cfg.basalt.effort;
                  };
                };
                limit = {
                  context = cfg.basalt.context;
                  output = cfg.basalt.output;
                };
              };
            };
          };
        };
      };

      systemd.user.services.opencode-web.Service.ExecStartPre = "${servicePasswordScript}";
    };
  };
}
