# pwnagotchi-comfast

Getting a **Comfast CF‑922AC** USB Wi‑Fi dongle working on a **pwnagotchi**
(tested on a Pi Zero 2 W) as the monitor/injection interface — which also unlocks
**5 GHz** (the Pi's internal chip is 2.4 GHz only).

> **It is NOT plug‑and‑play.** pwnagotchi's built‑in monitor‑mode tooling
> (`/usr/bin/monstart`, `fix_services`) is hardcoded for the internal Broadcom
> chip. To run an external adapter you have to build the monitor interface
> yourself and point pwnagotchi at it. This guide is the working recipe.

> **Check your chipset first — the CF‑922AC ships with two different radios.**
> Run `lsusb`:
> - **`0e8d:7612` MediaTek → MT7612U** — in‑kernel `mt76x2u` driver, no build.
>   Follow **[MediaTek MT7612U](#mediatek-mt7612u-tested-recipe)** below.
> - **`0bda:…` Realtek → RTL8812AU** — needs the out‑of‑tree `8812au` DKMS driver.
>   See **[Realtek RTL8812AU](#realtek-rtl8812au)**.

## Quick install (MediaTek MT7612U)
One command does everything below except disabling the internal Wi‑Fi (the
lock‑yourself‑out step, kept manual). Run it on the Pi with the dongle plugged in:
```bash
git clone https://github.com/wsvdmeer/pwnagotchi-comfast
cd pwnagotchi-comfast
sudo ./install.sh NL           # your ISO country code (default NL)
sudo systemctl restart pwnagotchi
# verify it hops (2.4 + 5 GHz):
for i in $(seq 1 6); do iw dev wlan1mon info | grep -i channel; sleep 2; done
```
It's idempotent and reversible (`sudo ./uninstall.sh`). Prefer to understand each
step, or on the Realtek variant? Follow the manual recipe below.

## Requirements
- Pi with a USB **host** port (see the single‑port note for the Zero).
- A **strong power supply** — these adapters are power‑hungry; brown‑outs are the #1 gotcha.
- Internet on the Pi **only** for the Realtek variant (to build the driver).

## The single‑USB‑port problem (Pi Zero 2 W)
The Zero has one OTG data port. If you use USB‑gadget networking (`usb0`) for SSH,
that port is in *peripheral* mode and **cannot host the dongle**, and switching it to
*host* mode ends the `usb0` session. This guide uses **Bluetooth (bt‑tether) + Termux**
for management, which is independent of USB and survives disabling the internal Wi‑Fi:
```bash
# on the phone (Termux)
pkg install openssh
ssh pi@<hostname>.local        # mDNS, survives IP changes
```

### Host (OTG) mode
The dongle needs the port in host mode. In `/boot/firmware/config.txt`:
```
dtoverlay=dwc2,dr_mode=host
```
Confirm with `cat /sys/firmware/devicetree/base/soc/*usb*/dr_mode` → `host`/`otg`.
Keep it to a **single** `dtoverlay=dwc2…` line, and never let two directives share a
line (a mangled `#dtoverlay=disable-wifidtoverlay=dwc2,dr_mode=peripheral` will bite you).

---

## MediaTek MT7612U (tested recipe)

Files referenced below live in [`scripts/`](scripts/).

### 1. Confirm the kernel sees it (no driver build needed)
```bash
lsusb                     # MediaTek Inc. MT7612U (0e8d:7612)
dmesg | grep -i mt76      # "registered new interface driver mt76x2u"
iw dev                    # a new wlanN appears
```
On first plug it may briefly appear as a USB **CD‑ROM/mass‑storage** device with
garbled strings — that's the Windows‑driver stub. `usb_modeswitch` flips it to WLAN
mode automatically. If it stays stuck as storage: `sudo apt install -y usb-modeswitch`.

### 2. Lock the dongle to a stable name (`wlan1`)
Interface names depend on enumeration order; pin it by USB ID so your config always
points at the right radio:
```bash
sudo cp scripts/70-wifi-dongle.rules /etc/udev/rules.d/70-wifi-dongle.rules
sudo udevadm control --reload
```

### 3. Set your regulatory domain (unlocks 5 GHz transmit)
World domain `00` marks 5 GHz as receive‑only. Set your real country:
```bash
sudo raspi-config nonint do_wifi_country NL      # use your ISO country code
iw reg get | grep -i country                      # -> country NL
```

### 4. Install the monitor start/stop scripts
These build/tear‑down `wlan1mon` on the dongle. **The `export PATH=…` line is
essential** — pwnagotchi runs these through bettercap's shell, whose PATH excludes
`/sbin`, so bare `iw`/`ip` silently fail without it.
```bash
sudo cp scripts/dongle-monstart /usr/local/bin/dongle-monstart
sudo cp scripts/dongle-monstop  /usr/local/bin/dongle-monstop
sudo chmod +x /usr/local/bin/dongle-monstart /usr/local/bin/dongle-monstop
```

### 5. Point pwnagotchi at the dongle
In `/etc/pwnagotchi/config.toml`, under `[main]`:
```toml
iface = "wlan1mon"
mon_start_cmd = "/usr/local/bin/dongle-monstart"
mon_stop_cmd  = "/usr/local/bin/dongle-monstop"
```
And disable the Broadcom babysitter (it only knows the internal chip):
```toml
[main.plugins.fix_services]
enabled = false
```

### 6. Create `wlan1mon` at boot, before pwnagotchi (fixes a startup race)
pwnagotchi reads the interface's channel list at init. If `wlan1mon` doesn't exist
yet, it gets an **empty list** and parks recon on channel 1 — **stuck face, no
hopping**. A oneshot service that builds the interface first fixes it:
```bash
sudo cp scripts/dongle-mon.service /etc/systemd/system/dongle-mon.service
sudo systemctl daemon-reload
sudo systemctl enable --now dongle-mon.service
```

### 7. Disable the internal Wi‑Fi (dongle‑only)
> Do this **last**, and confirm bt‑tether SSH works first — once the internal radio
> is off, Bluetooth is your only way in. Recovery if locked out: pull the SD card and
> re‑comment the line below.

In `/boot/firmware/config.txt` uncomment:
```
dtoverlay=disable-wifi
```
(`disable-wifi` turns off Wi‑Fi only — Bluetooth/bt‑tether keeps working.) Then
`sudo reboot`.

### 8. Verify
```bash
iw dev | grep -E 'phy#|Interface|type'    # only wlan1 / wlan1mon, NO wlan0
systemctl is-active pwnagotchi            # active
for i in $(seq 1 6); do iw dev wlan1mon info | grep -i channel; sleep 2; done
```
Success = the channel **changes** across samples and hits 5 GHz (36/48/100/149…).

---

## Realtek RTL8812AU
```bash
sudo apt update && sudo apt install -y dkms git build-essential raspberrypi-kernel-headers
git clone https://github.com/morrownr/8812au-20210820
cd 8812au-20210820 && sudo ./install-driver.sh
```
Then follow steps 2–8 above (adjust the udev `idVendor`/`idProduct` to your Realtek ID
from `lsusb`, e.g. `0bda:8812`).

---

## Gotchas we hit (so you don't have to)
- **LED stays dark in monitor mode.** The `mt76` driver only lights the LED on
  association/link activity; in monitor mode there's none, so a working dongle looks
  "off". Judge by channel hopping, not the light.
- **`monstart`/`fix_services` are Broadcom‑only.** `fix_services` even disables itself
  if `wlan0`'s driver isn't `brcmfmac`. Don't rely on them for the dongle.
- **PATH.** Bare `iw`/`ip` in `mon_start_cmd` fail under bettercap's shell — always
  `export PATH` in the scripts.
- **Startup race.** `wlan1mon` must exist before pwnagotchi reads channels, or recon
  sticks on channel 1 (frozen face). Hence the boot‑time service.
- **Reg domain.** `country 00` = 5 GHz receive‑only; set your real country for TX.
- **No hotplug.** pwnagotchi binds `main.iface` once at startup; there is no
  auto‑switch between the dongle and the internal chip.

## Credits
Notes by [wsvdmeer](https://github.com/wsvdmeer). Realtek driver by
[morrownr](https://github.com/morrownr/8812au-20210820); MediaTek `mt76` is in the
mainline Linux kernel.
