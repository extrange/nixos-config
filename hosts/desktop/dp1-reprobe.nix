{
  pkgs,
  ...
}:
let
  # Re-probe DP-1 when the Dell P2715Q (MST hub) powers back on.
  # The connector is forced on (video=DP-1:e) for Sunshine, so the kernel
  # never sees a disconnect/connect edge when the monitor is power-cycled,
  # and the monitor's hub stays blank until link training is re-run.
  # Poll the monitor's DDC power mode (VCP D6) for the off->on transition,
  # then force a re-probe; if 4K modes don't return, DDC power-cycle the
  # sink (software equivalent of a manual power cycle) and re-probe again.
  dp1Watch = pkgs.writeShellApplication {
    name = "dp1-monitorwatch";
    runtimeInputs = with pkgs; [
      coreutils
      ddcutil
      gawk
      gnugrep
    ];
    text = ''
      STATUS=/sys/class/drm/card0-DP-1/status
      MODES=/sys/class/drm/card0-DP-1/modes

      # Toggle the connector to synthesize the hotplug edge the forced-on
      # connector suppresses, so mutter re-runs modeset + link training.
      # The sysfs status file only accepts on/off/detect: "off" synthesizes
      # the disconnect, and "on" (not "detect") synthesizes the reconnect
      # while keeping the connector forced-on — "detect" clears the force
      # (DRM_FORCE_UNSPECIFIED), so the next monitor power-off drops the
      # output entirely and Sunshine/GRD lose their only monitor.
      reprobe() {
        echo "re-probing DP-1 (forced off + on)"
        echo off > "$STATUS" || true
        sleep 2
        echo on > "$STATUS" || true
      }

      # Re-assert the forced-on connector (the firmware EDID still provides
      # modes with the sink asleep) so streaming keeps a monitor to capture
      # even while the panel is unreachable.
      ensure_forced_on() {
        if [ "$(cat "$STATUS" 2>/dev/null)" != connected ]; then
          echo "DP-1 not connected — forcing on"
          echo on > "$STATUS" || true
        fi
      }

      # prints: on | off | unreachable
      # NOTE: ignore ddcutil's exit code and parse stdout regardless —
      # with HOME unset (systemd system service) ddcutil exits 1 with
      # only an error header even though the VCP line may be present.
      power_state() {
        local out val
        out=$(timeout 10 ddcutil getvcp D6 --brief 2>/dev/null || true)
        val=$(printf '%s\n' "$out" | awk '/^VCP D6/ {print $NF}')
        if [ "$val" = "x01" ]; then
          echo on
        elif [ -n "$val" ]; then
          echo off
        else
          echo unreachable
        fi
      }

      modes_ok() {
        grep -qx "3840x2160" "$MODES" 2>/dev/null
      }

      AUXDEV=/dev/drm_dp_aux0

      # DPCD 0x200..0x204 (sink count, lane0/1 status, lane2/3 status,
      # align status) as hex, or "fail" if the AUX read yields nothing.
      # DDC/i2c stays alive while the DP main link is dead, so this —
      # not sysfs modes (forced EDID keeps them listed) — is the
      # reliable "link is actually trained" signal.
      aux_status() {
        local raw
        raw=$(timeout 5 dd if="$AUXDEV" bs=1 skip=512 count=5 2>/dev/null | od -An -tx1 | tr -d ' \n' || true)
        if [ -n "$raw" ]; then
          echo "$raw"
        else
          echo fail
        fi
      }

      aux_dead() {
        [ "''${#1}" -ne 10 ] || [ "$1" = "0000000000" ]
      }

      recover() {
        echo "recovering DP-1 link"
        reprobe
        sleep 5
        if [ "$(power_state)" = on ] && aux_dead "$(aux_status)"; then
          echo "link still dead — DDC power-cycling monitor"
          timeout 10 ddcutil setvcp D6 4 2>/dev/null || true
          sleep 3
          timeout 10 ddcutil setvcp D6 1 2>/dev/null || true
          sleep 3
          reprobe
        fi
        last_recover=$SECONDS
      }

      last_recover=-999

      # Boot-time race: the MST hub may not be awake at i915 probe time.
      sleep 15
      if [ "$(power_state)" = on ] && ! modes_ok; then
        echo "boot: monitor on but no 3840x2160 mode — recovering"
        recover
      fi

      prev=$(power_state)
      prev_aux=$(aux_status)
      while true; do
        sleep 10
        cur=$(power_state)
        aux=$(aux_status)
        if [ "$cur" != "$prev" ]; then
          echo "monitor power: $prev -> $cur"
        fi
        if [ "$aux" != "$prev_aux" ]; then
          echo "dpcd[0x200..0x204]: $prev_aux -> $aux"
        fi
        if [ "$cur" = on ] && { [ "$prev" != on ] || aux_dead "$aux"; }; then
          if [ $((SECONDS - last_recover)) -ge 60 ]; then
            echo "monitor on (prev=$prev aux=$aux) — recovering"
            recover
            cur=$(power_state)
            aux=$(aux_status)
          else
            echo "monitor on but recovery rate-limited (aux=$aux)"
          fi
        fi
        ensure_forced_on
        prev=$cur
        prev_aux=$aux
      done
    '';
  };
in
{
  boot.kernelParams = [
    "i915.enable_dc=0" # disable display C-states / DC9 — top suspect on MTL
    # "drm_kms_helper.poll=1"       # re-probe connectors every 10s even without an HPD edge
  ];

  # Keep the forced-on DP-1 output usable after monitor power cycles:
  # Sunshine needs it always-on, but the P2715Q's MST hub needs link
  # re-training after power-on, which the forced connector suppresses.
  systemd.services.dp1-reprobe = {
    description = "Re-probe DP-1 when the Dell P2715Q powers on";
    after = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "/sys/class/drm/card0-DP-1/status";
    serviceConfig = {
      Type = "simple";
      # ddcutil needs a writable HOME for its sleep-cache (systemd clears
      # HOME for system services, which makes ddcutil exit 1).
      StateDirectory = "dp1-reprobe";
      Environment = [ "HOME=/var/lib/dp1-reprobe" ];
      ExecStart = "${dp1Watch}/bin/dp1-monitorwatch";
      Restart = "on-failure";
      RestartSec = "5s";
    };
    wantedBy = [ "multi-user.target" ];
  };
}
