#!/usr/bin/env bash
# Reverse install.sh: restore the internal-chip config and remove dongle bits.
# Does NOT touch /boot/firmware/config.txt (disable-wifi) — revert that by hand
# if you enabled it (put the '#' back on the dtoverlay=disable-wifi line).
set -euo pipefail

CFG="/etc/pwnagotchi/config.toml"
log()  { printf '\033[32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run with sudo"

# service
systemctl disable --now dongle-mon.service >/dev/null 2>&1 || true
rm -f /etc/systemd/system/dongle-mon.service
systemctl daemon-reload
log "removed dongle-mon.service"

# udev + scripts
rm -f /etc/udev/rules.d/70-wifi-dongle.rules && udevadm control --reload
rm -f /usr/local/bin/dongle-monstart /usr/local/bin/dongle-monstop
log "removed udev rule + monitor scripts"

# config.toml
if [ -f "${CFG}.bak-comfast" ]; then
  cp "${CFG}.bak-comfast" "$CFG"
  log "restored config.toml from ${CFG}.bak-comfast"
else
  warn "no backup found — reverting keys in place"
  sed -i 's|^[[:space:]]*iface[[:space:]]*=.*|iface = "wlan0mon"|' "$CFG"
  sed -i 's|^[[:space:]]*mon_start_cmd[[:space:]]*=.*|mon_start_cmd = "/usr/bin/monstart"|' "$CFG"
  sed -i 's|^[[:space:]]*mon_stop_cmd[[:space:]]*=.*|mon_stop_cmd = "/usr/bin/monstop"|' "$CFG"
  sed -i '/^\[main.plugins.fix_services\]/,/^\[/ s/^[[:space:]]*enabled[[:space:]]*=.*/enabled = true/' "$CFG"
fi

log "Uninstall complete. If you disabled the internal Wi-Fi, re-comment"
log "dtoverlay=disable-wifi in /boot/firmware/config.txt, then: sudo systemctl restart pwnagotchi (or reboot)"
