# Basalt-Ada model server for the official Qwen4-35B-A3B NVFP4 pack.
# Model files and the learned expert profile live in /var/lib/basalt/models;
# the package itself is built from the pinned release archive.
{
  config,
  pkgs,
  lib,
  ...
}:
let
  basaltVersion = "0.11.0-ada.4";

  pythonEnv = pkgs.python313.withPackages (
    ps: with ps; [
      numpy
      jinja2
      markupsafe
      regex
      pyyaml
      tqdm
      pillow
      pypdf
      psutil
    ]
  );

  basaltAda = pkgs.stdenv.mkDerivation {
    pname = "basalt-ada";
    version = basaltVersion;

    src = pkgs.fetchurl {
      url = "https://github.com/KurrynDev13/Basalt-Ada/releases/download/v${basaltVersion}/basalt-v${basaltVersion}-linux-x64.tar.gz";
      hash = "sha256-Algkf6CiZnTReJfo/Ez/PtGboGLUs9YgRyh4/VVqPGw=";
    };

    sourceRoot = "basalt-v${basaltVersion}-linux-x64";

    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = [
      pkgs.stdenv.cc.cc.lib
      pkgs.glibc
      pkgs.zlib
    ];

    dontConfigure = true;
    dontBuild = true;
    dontStrip = true;

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/share/basalt-ada" "$out/bin"
      cp -r bin data docs serve tools pyproject.toml uv.lock \
        LICENSE THIRD_PARTY_LICENSES "$out/share/basalt-ada/"
      chmod -R u+w "$out/share/basalt-ada"

      # Nixpkgs Python packages can be newer than the exact uv.lock pins.
      # Require all dependencies to be present, but accept the nixpkgs versions.
      substituteInPlace "$out/share/basalt-ada/serve/doctor.py" \
        --replace-fail "managed=externally_managed()" "managed=True"

      mkdir -p "$out/share/basalt-ada/.venv/bin"
      cat > "$out/share/basalt-ada/.venv/bin/python" <<'EOF'
      #!@shell@
      export PYTHONPATH="@out@/share/basalt-ada''${PYTHONPATH:+:$PYTHONPATH}"
      export PYTHONDONTWRITEBYTECODE=1
      exec @python@/bin/python3 "$@"
      EOF
      substituteInPlace "$out/share/basalt-ada/.venv/bin/python" \
        --replace-fail "@shell@" "${pkgs.runtimeShell}" \
        --replace-fail "@out@" "$out" \
        --replace-fail "@python@" "${pythonEnv}"
      chmod +x "$out/share/basalt-ada/.venv/bin/python"
      printf 'home = %s/bin\nimplementation = CPython\nversion_info = 3.13\n' "${pythonEnv}" \
        > "$out/share/basalt-ada/.venv/pyvenv.cfg"

      # Basalt loads FFmpeg's shared libraries at runtime for video input.
      cat > "$out/bin/basalt" <<'EOF'
      #!@shell@
      export LD_LIBRARY_PATH="/run/opengl-driver/lib:@cublas@/lib:@ffmpeg@/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
      export PYTHONPATH="@out@/share/basalt-ada''${PYTHONPATH:+:$PYTHONPATH}"
      export PYTHONDONTWRITEBYTECODE=1
      exec "@out@/share/basalt-ada/bin/basalt" "$@"
      EOF
      substituteInPlace "$out/bin/basalt" \
        --replace-fail "@shell@" "${pkgs.runtimeShell}" \
        --replace-fail "@cublas@" "${pkgs.cudaPackages.libcublas.lib}" \
        --replace-fail "@ffmpeg@" "${pkgs.ffmpeg.lib}" \
        --replace-fail "@out@" "$out"
      chmod +x "$out/bin/basalt"

      runHook postInstall
    '';
  };

  basaltConfigFile = pkgs.writeText "basalt-config.json" (
    builtins.toJSON config.basalt.configs.${config.basalt.config}
  );
in
{
  options.basalt = {
    enable = lib.mkEnableOption "Basalt-Ada model server";

    package = lib.mkOption {
      type = lib.types.package;
      default = basaltAda;
      readOnly = true;
      description = "Basalt-Ada package (exposed for the llm-bench runtime helper).";
    };

    config = lib.mkOption {
      type = lib.types.str;
      description = "Name of the entry in `basalt.configs` to serve.";
    };

    configs = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      description = "Named Basalt-Ada JSON configurations, set in basalt-config.nix.";
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = !(config.basalt.enable && config.llamaCpp.enable);
          message = "Only one of `basalt.enable` and `llamaCpp.enable` can be enabled on atlas (both use port 8080 and the GPU).";
        }
        {
          assertion = !config.basalt.enable || builtins.hasAttr config.basalt.config config.basalt.configs;
          message = "`basalt.config` must name an entry in `basalt.configs`.";
        }
      ];
    }

    (lib.mkIf config.basalt.enable {
      users.groups.basalt = { };
      users.users.basalt = {
        isSystemUser = true;
        group = "basalt";
        home = "/var/lib/basalt";
      };

      environment.systemPackages = [ basaltAda ];

      systemd.tmpfiles.rules = [
        "d /var/lib/basalt 0750 basalt basalt -"
        "d /var/lib/basalt/models 0750 basalt basalt -"
        "Z /var/lib/basalt - basalt basalt -"
      ];

      systemd.services.basalt = {
        description = "Basalt-Ada model server";
        wantedBy = [ "multi-user.target" ];
        wants = [ "network.target" ];
        after = [ "network.target" ];

        serviceConfig = {
          ExecStart = "${basaltAda}/bin/basalt serve --config ${basaltConfigFile}";
          User = "basalt";
          Group = "basalt";
          StateDirectory = "basalt";
          StateDirectoryMode = "0750";
          WorkingDirectory = "/var/lib/basalt";
          Environment = [
            "HOME=/var/lib/basalt"
            "PYTHONDONTWRITEBYTECODE=1"
          ];
          Restart = "on-failure";
          RestartSec = 5;
          TimeoutStopSec = 30;
          LimitMEMLOCK = "infinity";
          # CUDA's driver JIT needs writable+executable mappings.
          MemoryDenyWriteExecute = false;
          PrivateDevices = false;
          ProtectSystem = "strict";
          ProtectHome = true;
          PrivateTmp = true;
          NoNewPrivileges = true;
          RestrictAddressFamilies = [
            "AF_INET"
            "AF_INET6"
            "AF_UNIX"
          ];
        };
      };
    })
  ];
}
