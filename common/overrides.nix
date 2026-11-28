# Overrides/patches. Should be kept to a minimum.
# To override home-manager modules, use home-manager.users.user.<attr>
{
  ...
}:
{
  nixpkgs.overlays = [
    (final: prev: {
      # https://github.com/NixOS/nixpkgs/issues/592053
      zapzap = prev.zapzap.overrideAttrs (old: {
        preFixup = (old.preFixup or "") + ''
          makeWrapperArgs+=(--prefix XDG_DATA_DIRS : "${final.gtk3}/share/gsettings-schemas/${final.gtk3.name}")
        '';
      });

      # nixpkgs' SANE module now requires every extra backend to declare
      # `passthru.saneBackendNames`; upstream brscan4 does not set it yet, so
      # `hardware.sane.brscan4.enable` throws at evaluation. Drop once the
      # package provides it (see "$out/etc/sane.d/dll.conf" -> "brother4").
      brscan4 = prev.brscan4.overrideAttrs (old: {
        passthru = (old.passthru or { }) // {
          saneBackendNames = [ "brother4" ];
        };
      });
    })
  ];

  nixpkgs.config.permittedInsecurePackages = [
    "electron-39.8.10"
  ];

}
