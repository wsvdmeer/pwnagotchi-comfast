# pwnagotchi-comfast

Get a **Comfast CF‑922AC** USB Wi‑Fi dongle working on **pwnagotchi**
(tested on a Pi Zero 2 W) as the monitor/injection interface — and unlock **5 GHz**
(the Pi's internal chip is 2.4 GHz only).

> **Check your chipset first** — the CF‑922AC ships with two different radios. `lsusb`:
> - **`0e8d:7612` MediaTek → MT7612U** — in‑kernel `mt76x2u` driver, **nothing to build**.
> - **`0bda:…` Realtek → RTL8812AU** — needs the out‑of‑tree `8812au` **DKMS** driver.

---

## Simple setup (recommended)

The whole trick: **disable the Pi's internal Wi‑Fi so the dongle becomes `wlan0`.**
pwnagotchi's stock monitor tooling then treats it exactly like the internal chip — no
custom scripts, no udev rules, no interface renaming.

Why this works: pwnagotchi's `monstart` only does its Broadcom‑specific driver reload
*when `wlan0` is missing*; with the dongle **as** `wlan0`, it skips that and just runs
`iw phy … interface add wlan0mon type monitor`, which is driver‑agnostic and works fine
on the MediaTek chip. So the **stock config** (`iface = "wlan0mon"`,
`mon_start_cmd = /usr/bin/monstart`) is all you need.

### Steps
1. **Confirm the dongle:** `lsusb` shows MediaTek MT7612U (`0e8d:7612`), and `iw dev`
   lists a wlan interface. (No driver install — it's in the kernel.)
2. **Set your country** — unlocks 5 GHz transmit (the one thing the pwnagotchi docs
   omit; without it you're on `country 00` = 5 GHz receive‑only):
   ```bash
   sudo raspi-config nonint do_wifi_country NL     # your ISO code
   ```
3. **Disable `fix_services`** (it babysits the internal Broadcom chip only). In
   `/etc/pwnagotchi/config.toml`:
   ```toml
   [main.plugins.fix_services]
   enabled = false
   ```
4. **Disable the internal Wi‑Fi.** In `/boot/firmware/config.txt` uncomment:
   ```
   dtoverlay=disable-wifi
   ```
   > This disables Wi‑Fi only — **Bluetooth/bt‑tether keeps working**. Since it becomes
   > your only remote access path, confirm bt‑tether SSH works **first**. Recovery if
   > locked out: pull the SD card and re‑add the `#`.
5. **Reboot:** `sudo reboot`

Leave `iface`, `mon_start_cmd`, `mon_stop_cmd` at their **stock defaults**
(`wlan0mon`, `/usr/bin/monstart`, `/usr/bin/monstop`).

**Or one command** (does steps 2–3, resets to stock config, then tells you to do 4–5):
```bash
git clone https://github.com/wsvdmeer/pwnagotchi-comfast
cd pwnagotchi-comfast
sudo ./install.sh NL
```

### Verify
```bash
iw dev | grep -E 'phy#|Interface|type'    # only wlan0 / wlan0mon
systemctl is-active pwnagotchi            # active
for i in $(seq 1 6); do iw dev wlan0mon info | grep -i channel; sleep 2; done
```
Success = the channel **changes** and hits 5 GHz (36/48/100/149…).

---

## The single‑USB‑port problem (Pi Zero 2 W)
The Zero has one OTG data port. If you use USB‑gadget networking (`usb0`) for SSH, that
port can't also host the dongle. Use **Bluetooth (bt‑tether) + Termux** for management —
it's independent of USB and survives disabling the internal Wi‑Fi:
```bash
pkg install openssh          # in Termux
ssh pi@<hostname>.local      # mDNS
```
The dongle needs the port in **host** mode: `dtoverlay=dwc2,dr_mode=host` in
`config.txt` (a single `dtoverlay=dwc2…` line — never let two directives share a line).

---

## Realtek RTL8812AU
Build the driver first, then follow the same 5 steps:
```bash
sudo apt update && sudo apt install -y dkms git build-essential raspberrypi-kernel-headers
git clone https://github.com/morrownr/8812au-20210820
cd 8812au-20210820 && sudo ./install-driver.sh
```

---

## Advanced: run the dongle *alongside* the internal Wi‑Fi

Only needed if you want to **keep the internal chip** (e.g. as a second interface)
instead of disabling it. Then the dongle stays `wlan1`, and pwnagotchi's `wlan0`‑hardcoded
tooling won't build its monitor interface for you — so you supply your own. The building
blocks are in [`scripts/`](scripts/):

- `70-wifi-dongle.rules` → pin the dongle to a stable `wlan1` (`/etc/udev/rules.d/`).
- `dongle-monstart` / `dongle-monstop` → create/tear‑down `wlan1mon`
  (`/usr/local/bin/`). **They `export PATH` on purpose** — pwnagotchi runs `mon_start_cmd`
  through bettercap's shell, whose PATH omits `/sbin`, so bare `iw`/`ip` silently fail.
- `dongle-mon.service` → create `wlan1mon` **before** pwnagotchi
  (`/etc/systemd/system/`), or pwnagotchi reads an empty channel list and parks recon on
  channel 1 (stuck face, no hopping).

Then in `config.toml`: `iface = "wlan1mon"`, `mon_start_cmd`/`mon_stop_cmd` → those
scripts, and `iw reg set NL` for 5 GHz. This is the harder path — the simple setup above
is what most people want.

---

## Gotchas
- **LED stays dark in monitor mode** — `mt76` only lights it on link activity; a working
  dongle looks "off". Judge by channel hopping.
- **`monstart`/`fix_services` are `wlan0`/Broadcom‑oriented** — which is exactly why the
  simple path disables the internal chip so the dongle *is* `wlan0`.
- **5 GHz needs a country set** — `country 00` is receive‑only on 5 GHz.
- **No hotplug** — pwnagotchi binds `main.iface` once at startup; no auto‑switch between
  the dongle and the internal chip.

## Credits
Notes by [wsvdmeer](https://github.com/wsvdmeer). Realtek driver by
[morrownr](https://github.com/morrownr/8812au-20210820); MediaTek `mt76` is in the
mainline Linux kernel.
