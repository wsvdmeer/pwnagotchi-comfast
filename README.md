# pwnagotchi-comfast

Guide for adding a **Comfast CF‑922AC** USB Wi‑Fi dongle to a **pwnagotchi**
(tested on a Pi Zero 2 W) as the monitor/injection interface — which also unlocks
**5 GHz** (the Pi's internal chip is 2.4 GHz only).

> **Check your chipset first — the CF‑922AC ships with two different radios.**
> Run `lsusb` and look at the vendor ID:
> - **`0e8d:7612` MediaTek → MT7612U** — supported by the **in‑kernel `mt76x2u`
>   driver, no build needed.** (The easy one.)
> - **`0bda:…` Realtek → RTL8812AU** — needs the out‑of‑tree **`8812au` DKMS** driver.
>
> The rest of this guide has a section for each.

## Hardware
- **Adapter:** Comfast CF‑922AC — 1200 Mbps, dual‑band 2.4/5 GHz, USB 3.0.
- **Chipset:** either **MediaTek MT7612U** *or* **Realtek RTL8812AU** — both do
  monitor mode + packet injection. Confirm which you have with `lsusb`.

## Requirements
- Pi with a free USB **host** port (see the single‑port note below for the Zero).
- A **strong power supply** — these adapters are power‑hungry; brown‑outs are the #1 gotcha.
- Internet on the Pi **only if** you have the Realtek variant (to build the driver).

## The single‑USB‑port problem (Pi Zero 2 W)
The Zero has one OTG data port. If you use **USB‑gadget networking** (`usb0`) for SSH,
that port is in *peripheral* mode and **cannot host the dongle** — and switching it to
*host* mode ends the `usb0` SSH session. Plan a second way in **before** you switch:
- **bt‑tether (Bluetooth) + Termux** — `sshd` listens on all interfaces, so from the
  phone: `ssh pi@<hostname>.local` (mDNS) or the tether IP. Independent of USB.
- **Internal Wi‑Fi as a client** — join your home network so you can SSH over Wi‑Fi
  (only useful if the *dongle* is the monitor iface, freeing the internal chip).

### Host (OTG) mode
The dongle needs the port in **host** mode. Confirm with:
```bash
cat /sys/firmware/devicetree/base/soc/*usb*/dr_mode; echo
```
It should read `host` or `otg` (with a proper OTG cable, `otg` auto‑selects host via
the cable's ID pin). If it reads `peripheral`, set host mode in
`/boot/firmware/config.txt`:
```
dtoverlay=dwc2,dr_mode=host
```
> Keep it to a **single** `dtoverlay=dwc2…` line and never let two directives share a
> line — a mangled entry like `#dtoverlay=disable-wifidtoverlay=dwc2,dr_mode=host`
> silently breaks the overlay.

## MediaTek MT7612U (in‑kernel — no driver build)
Nothing to install. Verify the kernel picked it up:
```bash
lsusb                       # MediaTek Inc. MT7612U (0e8d:7612)
dmesg | grep -i mt76        # "registered new interface driver mt76x2u"
iw dev                      # a new wlanN (usually wlan1) on its own phy
```
On first plug the dongle may appear briefly as a USB **CD‑ROM / mass‑storage**
device with garbled strings — that's the Windows‑driver stub. `usb_modeswitch`
flips it to WLAN mode automatically; it then re‑enumerates as the MT7612U. If it
gets *stuck* as storage, install `usb-modeswitch`.

## Realtek RTL8812AU (DKMS build)
```bash
sudo apt update && sudo apt install -y dkms git build-essential raspberrypi-kernel-headers
git clone https://github.com/morrownr/8812au-20210820
cd 8812au-20210820
sudo ./install-driver.sh
```
Then `lsusb` (Realtek `0bda:…`) and `iw dev` (new `wlanN`). On a very new kernel use
the latest `morrownr` branch; a small patch may be needed.

## Point pwnagotchi at the dongle
Once the dongle shows up as `wlan1`, tell pwnagotchi to use it as the monitor
interface instead of the internal chip. In `/etc/pwnagotchi/config.toml`:
```toml
main.iface = "wlan1mon"
```
Then restart: `sudo systemctl restart pwnagotchi`. pwnagotchi/bettercap brings
`wlan1` up in monitor mode as `wlan1mon` and starts channel‑hopping — at which point
the dongle's LED usually lights/blinks.

**Optional — disable the internal Wi‑Fi** so only the dongle is used. Uncomment in
`/boot/firmware/config.txt`:
```
dtoverlay=disable-wifi
```
…and disable the `fix_services` plugin (it babysits the internal chip). Reboot.
> With the internal radio off you lose that access path — make sure bt‑tether/Termux
> (or a wired path) works **first**. Many people instead keep the internal chip for
> management and only use the dongle for pwning.

## Access over Termux (bt‑tether)
```bash
pkg update && pkg install openssh
ssh pi@<hostname>.local      # mDNS — survives IP changes
ssh pi@<tether-ip>           # fallback; the tether IP changes each session
```
Tip: prefer the `.local` name, and add an SSH key for passwordless login.

## Troubleshooting
- **Dongle LED off / pwnagotchi still on internal Wi‑Fi:** most often the config
  still points at the internal `wlan0mon`. Set `main.iface = "wlan1mon"` and restart.
  The MT76 LED usually only lights once the interface is up and hopping.
- **Not enumerating at all (`lsusb` doesn't list it):** wrong micro‑USB port (dongle's
  OTG cable must go in the **data** port, power in the **PWR** port), insufficient
  power, or `dr_mode` still `peripheral`. Check `dmesg | tail` right after plugging in.
- **Stuck as a CD‑ROM / USB storage device (MediaTek):** `sudo apt install -y usb-modeswitch`.
- **Realtek won't build on a new kernel:** use the latest `morrownr` branch.

## Credits
Notes by [wsvdmeer](https://github.com/wsvdmeer). Realtek driver by
[morrownr](https://github.com/morrownr/8812au-20210820); MediaTek `mt76` is in the
mainline Linux kernel.
