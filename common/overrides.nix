# Overrides/patches. Should be kept to a minimum.
# To override home-manager modules, use home-manager.users.user.<attr>
{
  ...
}:
{
  nixpkgs.overlays = [
    (final: prev: {
      # NixOS/nixpkgs#592053
      zapzap = prev.zapzap.overrideAttrs (old: {
        preFixup = (old.preFixup or "") + ''
          makeWrapperArgs+=(--prefix XDG_DATA_DIRS : "${final.gtk3}/share/gsettings-schemas/${final.gtk3.name}")
        '';
      });

      # NixOS/nixpkgs#606560
      # Once nixos-unstable switches devenv to nixComponents_2_35, remove
      # (fix: https://github.com/NixOS/nixpkgs/commit/8ce2e123397cb5ca9d260b61f2f181cfab2c07ac)
      # https://github.com/NixOS/nixpkgs/blob/nixos-unstable/pkgs/by-name/de/devenv/package.nix
      devenv = prev.devenv.override {
        nixVersions = prev.nixVersions // {
          nixComponents_git = prev.nixVersions.nixComponents_2_35;
        };
      };
    })

  ];

}
