#!/usr/bin/env bash
# Simple, recommended setup for the Comfast CF-922AC on pwnagotchi.
#
# Strategy: disable the internal Wi-Fi so the dongle becomes wlan0, and let
# pwnagotchi's STOCK monitor tooling handle it (no custom scripts/udev/systemd).
#
# This script also cleans up the "advanced" (wlan1mon) machinery if it was
# installed before, so it doubles as a revert-to-simple. It does NOT flip
# disable-wifi itself (the lock-yourself-out step) unless you pass --disable-internal.
#
# Usage:  sudo ./install.sh [COUNTRY] [--disable-internal]
set -euo pipefail

COUNTRY="NL"
DISABLE_INTERNAL=0
for a in "$@"; do
  case "$a" in
    --disable-internal) DISABLE_INTERNAL=1 ;;
    *) COUNTRY="$a" ;;
  esac
done

CFG="/etc/pwnagotchi/config.toml"
BOOT="/boot/firmware/config.txt"
log()  { printf '\033[32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run with sudo"
[ -f "$CFG" ]        || die "config not found at $CFG — is this a pwnagotchi?"

# --- chipset check --------------------------------------------------------
if lsusb | grep -qi '0e8d:7612'; then
  log "MediaTek MT7612U detected (in-kernel mt76x2u — no driver build)"
elif lsusb | grep -qiE '0bda:(8812|881a|8813)'; then
  warn "Realtek RTL8812AU detected — build the DKMS driver first (see README), then re-run."
else
  warn "No known CF-922AC dongle in lsusb — plug it in. Continuing in 5s..."; sleep 5
fi

# --- remove any 'advanced' machinery from a previous run ------------------
if [ -e /etc/systemd/system/dongle-mon.service ]; then
  systemctl disable --now dongle-mon.service >/dev/null 2>&1 || true
  rm -f /etc/systemd/system/dongle-mon.service; systemctl daemon-reload
  log "removed dongle-mon.service"
fi
if [ -e /etc/udev/rules.d/70-wifi-dongle.rules ]; then
  rm -f /etc/udev/rules.d/70-wifi-dongle.rules; udevadm control --reload
  log "removed udev name-lock (dongle will enumerate as wlan0)"
fi
rm -f /usr/local/bin/dongle-monstart /usr/local/bin/dongle-monstop 2>/dev/null || true

# --- stock config (idempotent) -------------------------------------------
cp -n "$CFG" "${CFG}.bak-comfast" && log "backed up config to ${CFG}.bak-comfast" || true

set_main_key() {  # key value
  local key="$1" val="$2"
  if grep -qE "^[[:space:]]*${key}[[:space:]]*=" "$CFG"; then
    sed -i "s|^[[:space:]]*${key}[[:space:]]*=.*|${key} = ${val}|" "$CFG"
  elif grep -qE '^\[main\]' "$CFG"; then
    sed -i "/^\[main\]/a ${key} = ${val}" "$CFG"
  else
    warn "no [main] table and no '${key}' — leaving config alone for that key"
  fi
}
set_main_key iface        '"wlan0mon"'
set_main_key mon_start_cmd '"/usr/bin/monstart"'
set_main_key mon_stop_cmd  '"/usr/bin/monstop"'
log "config.toml: stock monitor settings (wlan0mon + /usr/bin/monstart)"

# disable fix_services (Broadcom-only babysitter)
if grep -qE '^\[main\.plugins\.fix_services\]' "$CFG"; then
  sed -i '/^\[main.plugins.fix_services\]/,/^\[/ s/^[[:space:]]*enabled[[:space:]]*=.*/enabled = false/' "$CFG"
else
  printf '\n[main.plugins.fix_services]\nenabled = false\n' >> "$CFG"
fi
log "config.toml: fix_services disabled"

# --- 5 GHz country --------------------------------------------------------
raspi-config nonint do_wifi_country "$COUNTRY" 2>/dev/null && \
  log "reg domain set to ${COUNTRY}" || warn "couldn't set country via raspi-config"

# --- optional: disable internal Wi-Fi ------------------------------------
already_off() { grep -qE '^[[:space:]]*dtoverlay=disable-wifi' "$BOOT"; }
if [ "$DISABLE_INTERNAL" -eq 1 ] && [ -f "$BOOT" ]; then
  cp -n "$BOOT" "${BOOT}.bak-comfast" || true
  if already_off; then log "internal Wi-Fi already disabled in $BOOT"
  else
    if grep -qE '^[[:space:]]*#dtoverlay=disable-wifi[[:space:]]*$' "$BOOT"; then
      sed -i '0,/^[[:space:]]*#dtoverlay=disable-wifi[[:space:]]*$/s//dtoverlay=disable-wifi/' "$BOOT"
    else
      printf '\ndtoverlay=disable-wifi\n' >> "$BOOT"
    fi
    log "internal Wi-Fi disabled in $BOOT"
  fi
fi

# --- done -----------------------------------------------------------------
echo
log "Done."
if already_off 2>/dev/null; then
  echo "Internal Wi-Fi is disabled -> the dongle will be wlan0. Reboot:  sudo reboot"
else
  echo "FINAL step (do it yourself once bt-tether SSH is confirmed):"
  echo "  uncomment 'dtoverlay=disable-wifi' in $BOOT   (or re-run with --disable-internal)"
  echo "  then: sudo reboot"
fi
echo "After reboot, verify:  for i in \$(seq 1 6); do iw dev wlan0mon info | grep -i channel; sleep 2; done"
