#!/usr/bin/env bash
# One-shot installer for the Comfast CF-922AC (MediaTek MT7612U) on pwnagotchi.
# Idempotent and reversible (see uninstall.sh). Does NOT disable the internal
# Wi-Fi — that's the lock-yourself-out step, left as a documented manual action.
#
# Usage:  sudo ./install.sh [COUNTRY]      (COUNTRY defaults to NL)
set -euo pipefail

COUNTRY="${1:-NL}"
CFG="/etc/pwnagotchi/config.toml"
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/scripts"

log()  { printf '\033[32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run with sudo"
[ -f "$CFG" ]        || die "config not found at $CFG — is this a pwnagotchi?"
[ -d "$SRC" ]        || die "scripts/ not found next to this installer"

# --- 1. detect the dongle -------------------------------------------------
if lsusb | grep -qi '0e8d:7612'; then
  log "MediaTek MT7612U detected (in-kernel mt76x2u, no driver build needed)"
elif lsusb | grep -qiE '0bda:(8812|881a|8813)'; then
  die "Realtek RTL8812AU detected — install the DKMS driver first (see README), then re-run."
else
  warn "No known CF-922AC dongle found in lsusb."
  warn "Plug it into the USB (host) port and re-run. Continuing anyway in 5s..."
  sleep 5
fi

# --- 2. monitor scripts (with the essential PATH fix) --------------------
install -m0755 "$SRC/dongle-monstart" /usr/local/bin/dongle-monstart
install -m0755 "$SRC/dongle-monstop"  /usr/local/bin/dongle-monstop
sed -i "s|^iw reg set .*|iw reg set ${COUNTRY} || true|" /usr/local/bin/dongle-monstart
log "installed /usr/local/bin/dongle-monstart + dongle-monstop (country=${COUNTRY})"

# --- 3. udev name lock (dongle -> wlan1) ---------------------------------
install -m0644 "$SRC/70-wifi-dongle.rules" /etc/udev/rules.d/70-wifi-dongle.rules
udevadm control --reload
log "udev rule installed (dongle pinned to wlan1)"

# --- 4. regulatory domain (persistent) -----------------------------------
raspi-config nonint do_wifi_country "$COUNTRY" 2>/dev/null && \
  log "reg domain set to ${COUNTRY}" || warn "could not persist country via raspi-config"

# --- 5. boot-time monitor service (fixes startup race) -------------------
install -m0644 "$SRC/dongle-mon.service" /etc/systemd/system/dongle-mon.service
systemctl daemon-reload
systemctl enable dongle-mon.service >/dev/null 2>&1 || true
log "dongle-mon.service enabled (creates wlan1mon before pwnagotchi)"

# --- 6. config.toml edits (backup + idempotent) --------------------------
cp -n "$CFG" "${CFG}.bak-comfast" && log "backed up config to ${CFG}.bak-comfast" || true

set_main_key() {  # key value
  local key="$1" val="$2"
  if grep -qE "^[[:space:]]*${key}[[:space:]]*=" "$CFG"; then
    sed -i "s|^[[:space:]]*${key}[[:space:]]*=.*|${key} = ${val}|" "$CFG"
  elif grep -qE '^\[main\]' "$CFG"; then
    sed -i "/^\[main\]/a ${key} = ${val}" "$CFG"
  else
    die "no [main] table and no '${key}' key in $CFG — edit it by hand (see README)"
  fi
}

set_main_key iface        '"wlan1mon"'
set_main_key mon_start_cmd '"/usr/local/bin/dongle-monstart"'
set_main_key mon_stop_cmd  '"/usr/local/bin/dongle-monstop"'
log "config.toml: iface + mon_start/stop pointed at the dongle"

# disable fix_services (Broadcom-only babysitter)
if grep -qE '^\[main\.plugins\.fix_services\]' "$CFG"; then
  sed -i '/^\[main.plugins.fix_services\]/,/^\[/ s/^[[:space:]]*enabled[[:space:]]*=.*/enabled = false/' "$CFG"
else
  printf '\n[main.plugins.fix_services]\nenabled = false\n' >> "$CFG"
fi
log "config.toml: fix_services disabled"

# --- done ----------------------------------------------------------------
cat <<EOF

$(log "Install complete.")

Next steps:
  1) sudo systemctl restart pwnagotchi
  2) verify it hops (2.4 + 5 GHz):
       for i in \$(seq 1 6); do iw dev wlan1mon info | grep -i channel; sleep 2; done

FINAL (optional) — go dongle-only by disabling the internal Wi-Fi. This makes
bt-tether your ONLY access path, so confirm SSH-over-bt-tether works first:
  - uncomment 'dtoverlay=disable-wifi' in /boot/firmware/config.txt
  - sudo reboot

Undo everything: sudo ./uninstall.sh
EOF
