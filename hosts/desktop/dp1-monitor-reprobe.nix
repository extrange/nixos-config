{
  config,
  pkgs,
  ...
}:
let
  user = config.userName;

  # Early P2715Q DP firmware (2014 A01) does not re-sync after the monitor
  # power-cycles; a full modeset re-runs DP link training. DP-1 is pinned on
  # for Sunshine (`video=DP-1:e`), suppressing the normal hotplug edge, so
  # listen for the monitor's USB hub reappearing (it powers off with the
  # monitor) and force a modeset when it returns. User service because
  # Mutter's display API is session-only.
  watch = pkgs.writeShellApplication {
    name = "dp1-monitor-reprobe";
    runtimeInputs = with pkgs; [
      coreutils
      ddcutil
      gawk
      gnome-randr
      gnugrep
      systemd # provides udevadm
    ];
    text = ''
      log() { printf '%s %s\n' "$(date '+%F %T')" "$*"; }

      # i915 can be card0 or card1 depending on whether intel_vpu probed first,
      # so find the connector by driver instead of hard-coding a card number.
      find_connector() {
        local d driver
        for d in /sys/class/drm/card*-DP-1; do
          [ -e "$d/status" ] || continue
          driver=$(basename "$(readlink -f "$d/device/device/driver" 2>/dev/null)")
          [ "$driver" = "i915" ] || continue
          printf '%s\n' "$d"
          return 0
        done
        return 1
      }

      CONN=""
      CONNECTOR=""
      BUS=""

      refresh_paths() {
        local i2c
        CONN=$(find_connector) || return 1
        CONNECTOR=$(basename "$CONN")
        CONNECTOR="''${CONNECTOR#*-}" # card1-DP-1 -> DP-1

        i2c=$(basename "$(readlink -f "$CONN"/i2c-[0-9]* 2>/dev/null | head -n 1)")
        case "$i2c" in
          i2c-*) BUS="''${i2c#i2c-}" ;;
          *) return 1 ;;
        esac

        [ -n "$BUS" ]
      }

      ddc() {
        timeout 8 ddcutil --bus "$BUS" --noconfig --sleep-multiplier 0.2 \
          --disable-dynamic-sleep --syslog NEVER "$@" 2>/dev/null
      }

      # on | off | unreachable
      power_state() {
        local out val
        out=$(ddc getvcp D6 --brief 2>/dev/null || true)
        val=$(printf '%s\n' "$out" | awk '/^VCP D6/ {print $NF}')
        case "$val" in
          x01) echo on ;;
          "") echo unreachable ;;
          *) echo off ;;
        esac
      }

      query() {
        timeout 10 gnome-randr query 2>/dev/null || true
      }

      modify() {
        timeout 15 gnome-randr modify "$@" 2>/dev/null
      }

      wait_for_mutter() {
        until query | grep -q "^$CONNECTOR "; do
          sleep 2
        done
      }

      current_mode() {
        query | awk -v conn="$CONNECTOR" '
          $0 ~ "^" conn " " { inblock = 1; next }
          inblock && /^[^[:space:]]/ { inblock = 0 }
          inblock && /\*/ { print $1; exit }
        '
      }

      # A mode change forces a full modeset + DP link re-training, which makes
      # the P2715Q re-sync. Restore the original mode afterward.
      mode_cycle() {
        local after candidate current fallback ok
        current=$(current_mode)
        if [ -z "$current" ]; then
          log "could not read current mode for $CONNECTOR"
          return 1
        fi

        fallback=""
        for candidate in 1920x1080@60.000 2560x1440@59.951 1280x720@60.000; do
          if [ "$candidate" != "$current" ]; then
            fallback=$candidate
            break
          fi
        done
        if [ -z "$fallback" ]; then
          log "no alternate mode available for $CONNECTOR"
          return 1
        fi

        ok=0
        log "forcing modeset on $CONNECTOR: $current -> $fallback -> $current"
        if ! modify "$CONNECTOR" --mode "$fallback" >/dev/null 2>&1; then
          log "warning: mode change to $fallback failed"
          ok=1
        fi
        sleep 2
        if ! modify "$CONNECTOR" --mode "$current" >/dev/null 2>&1; then
          log "warning: mode change back to $current failed"
          ok=1
        fi
        sleep 3

        after=$(current_mode)
        if [ "$after" != "$current" ]; then
          log "warning: mode was not restored (current: ''${after:-unknown})"
          ok=1
        fi
        return "$ok"
      }

      # After a power-on event, confirm over DDC (bounded, only around the
      # event) that the monitor finished waking before forcing a modeset.
      wait_on() {
        local _
        for _ in $(seq 1 15); do
          [ "$(power_state)" = on ] && return 0
          sleep 2
        done
        return 1
      }

      last_recover=-999

      recover() {
        if ! refresh_paths; then
          log "connector disappeared, aborting this recovery"
          return 1
        fi
        wait_for_mutter

        # A single cycle is enough in practice. Only retry if a mode change
        # actually failed (e.g. Mutter was not ready yet).
        if ! mode_cycle; then
          log "first modeset cycle failed; retrying once"
          sleep 3
          if ! refresh_paths; then
            log "connector disappeared, aborting retry"
            return 1
          fi
          wait_for_mutter
          mode_cycle || true
        fi
        last_recover=$SECONDS
      }

      until refresh_paths; do
        sleep 5
      done
      wait_for_mutter

      # Manual test helper: run one modeset cycle and report the current mode.
      if [ "''${1:-}" = "--once" ]; then
        if ! mode_cycle; then
          log "modeset cycle failed"
          exit 1
        fi
        log "connector $CONNECTOR: current mode is $(current_mode)"
        exit 0
      fi

      # The P2715Q's USB hub (SMSC 0424:2134) drops off the bus when the
      # monitor powers down and enumerates again at startup, so its `add`
      # uevent is a power-on signal. Block on udev events instead of polling.
      is_hub_add() {
        local block="$1"
        printf '%s\n' "$block" | grep -qx 'ACTION=add' \
          && printf '%s\n' "$block" | grep -qx 'DEVTYPE=usb_device' \
          && printf '%s\n' "$block" | grep -qx 'PRODUCT=424/2134/6080'
      }

      log "listening for P2715Q power-on (USB hub 0424:2134) on $CONN"

      block=""
      stdbuf -oL -eL udevadm monitor --kernel --property \
        --subsystem-match=usb 2>/dev/null | while IFS= read -r line; do
        if [ -n "$line" ]; then
          printf -v block '%s\n%s' "$block" "$line"
          continue
        fi

        # Blank line ends one uevent block.
        if is_hub_add "$block"; then
          # Rate-limit: a power cycle can emit several hub events.
          if [ $((SECONDS - last_recover)) -lt 60 ]; then
            log "ignoring duplicate power-on event"
          else
            log "detected P2715Q power-on (USB hub added)"
            # Give the panel a moment to finish its power-on sequence.
            sleep 5
            if wait_on; then
              recover || true
            else
              log "monitor not answering DDC after power-on; skipping modeset"
              last_recover=$SECONDS
            fi
          fi
        fi
        block=""
      done
    '';
  };
in
{
  home-manager.users."${user}" = {
    # Also on PATH so it can be tested manually:
    #   dp1-monitor-reprobe --once
    home.packages = [ watch ];

    systemd.user.services.dp1-monitor-reprobe = {
      Unit.Description = "Re-initialise the Dell P2715Q DP link after monitor power-on";
      Service = {
        Type = "simple";
        ExecStart = "${watch}/bin/dp1-monitor-reprobe";
        Restart = "always";
        RestartSec = "10s";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
