# pwnagotchi-comfast

Guide for adding a **Comfast CF‑922AC** (Realtek **RTL8812AU**) USB Wi‑Fi dongle to a
**pwnagotchi** (tested on a Pi Zero 2 W) as the monitor/injection interface — which
also unlocks **5 GHz** (the Pi's internal chip is 2.4 GHz only).

## Hardware / chipset
- **Adapter:** Comfast CF‑922AC — 1200 Mbps, dual‑band 2.4/5 GHz, USB 3.0.
- **Chipset:** Realtek **RTL8812AU** — monitor mode + packet injection capable.
- **Driver:** not in the mainline kernel — needs the `8812au` / `rtl88xxau` **DKMS**
  driver. Recommended: [`morrownr/8812au`](https://github.com/morrownr/8812au-20210820).

## Requirements
- Pi with a free USB **host** port (see the single‑port note below for the Zero).
- Kernel headers matching your kernel: `uname -r` then
  `sudo apt install -y raspberrypi-kernel-headers` (or the matching `linux-headers-*`).
- Internet on the Pi to build the driver.
- A **strong power supply** — the RTL8812AU is power‑hungry; brown‑outs are the #1 gotcha.

## The single‑USB‑port problem (Pi Zero 2 W)
The Zero has one OTG data port. If you use **USB‑gadget networking** (`usb0`) for SSH,
that port is in *peripheral* mode and **cannot host the dongle** — and switching it to
*host* mode ends the `usb0` SSH session. Plan a second way in **before** you switch:
- **bt‑tether (Bluetooth) + Termux** — `sshd` listens on all interfaces, so from the
  phone: `ssh pi@<hostname>.local` (mDNS) or the tether IP. Independent of USB.
- **Internal Wi‑Fi as a client** — join your home network so you can SSH over WiFi.
  (Only works if the *dongle* is the monitor iface, freeing the internal chip.)

## Install the driver
```bash
sudo apt update && sudo apt install -y dkms git build-essential
git clone https://github.com/morrownr/8812au-20210820
cd 8812au-20210820
sudo ./install-driver.sh
```
Then verify the dongle is seen:
```bash
lsusb          # look for a Realtek device (ID 0bda:...)
iw dev         # the dongle appears as a new wlanN
```

## Point pwnagotchi at the dongle
Two common approaches:

**A) Disable the internal Wi‑Fi (per the CF‑922AC guide)** — the dongle becomes the
only Wi‑Fi:
1. Edit the boot config: `sudo nano /boot/firmware/config.txt`
2. Find the section for your Pi near the bottom.
3. **Uncomment** `dtoverlay=disable-wifi` (remove the leading `#`).
4. **Disable the `fix_services` plugin** (it babysits the internal chip).
5. Reboot: `sudo reboot`

**B) Keep both** — leave the internal chip for management SSH and set the dongle as the
monitor interface: `main.iface = "wlan1mon"` in `config.toml`. (`fix_services`
auto‑disables for external adapters.)

> With approach **A** you lose the internal Wi‑Fi entirely, so make sure a
> bt‑tether/Termux (or wired) access path works **first**.

## Access over Termux (bt‑tether)
```bash
pkg update && pkg install openssh
ssh pi@<hostname>.local      # mDNS — survives IP changes
ssh pi@<tether-ip>           # fallback; the tether IP changes each session
```
Tip: prefer the `.local` name, and add an SSH key for passwordless login.

## Troubleshooting
- **Dongle light off / still on internal Wi‑Fi:** the dongle isn't being driven —
  usually **no driver loaded**, the **OTG port is still in peripheral/gadget mode**
  (can't host), or **insufficient power**. Check `lsusb` and `dmesg | tail` right
  after plugging it in.
- **Driver won't build on a very new kernel:** use the latest `morrownr` branch;
  a small patch may be needed.
- **5 GHz monitor / injection quirks:** channel‑hopping and injection on RTL8812AU
  can need tuning; the `morrownr` driver is the most reliable.

## Credits
Notes by [wsvdmeer](https://github.com/wsvdmeer). Driver by
[morrownr](https://github.com/morrownr/8812au-20210820).
