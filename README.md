# Nexus 7 (2012) 3G "tilapia" with Nura / postmarketOS and Sxmo

How to install [Nura](https://nura.eco) (postmarketOS was renamed Nura in September 2026)
with a mainline kernel on the Nexus 7 (2012) 3G (ME370TG, codename **tilapia**), and how to fix
what does not work after the install. The main fixes are **charging from a wall charger** and the
**built-in GPS**. As far as we know, nobody had publicly documented a working GPS on mainline
Linux before.

Everything was done from **Windows 11 + WSL2 (Ubuntu)**. On a plain Linux PC the procedure is
the same, minus the `usbipd` and PowerShell steps.

## Contents

- [Status](#status) · [Hardware](#hardware)
- [1. Replacing the bootloader with U-Boot](#1-replacing-the-bootloader-with-u-boot)
- [2. Building the image (pmbootstrap)](#2-building-the-image-pmbootstrap)
- [3. Writing the image to eMMC](#3-writing-the-image-to-emmc)
- [4. First boot and SSH over USB](#4-first-boot-and-ssh-over-usb)
- [5. Post-install fixes](#5-post-install-fixes): [charging](#charging), power button, Sxmo profile, rotation, clock, eMMC, OTG
- [6. GPS (Broadcom BCM4751)](#6-gps-broadcom-bcm4751)
- [7. Optional: custom kernel with a USB Wi-Fi driver](#7-optional-custom-kernel-with-a-usb-wi-fi-driver-ath9k_htc)
- [8. Cleanup and security](#8-cleanup-and-security) · [Known issues and tips](#known-issues-and-tips)

## Status

| Feature | Status | Notes |
|---|---|---|
| Boot, Sxmo (dwm), touch | ✅ | |
| Wi-Fi (BCM4330, `brcmfmac`) | ✅ | |
| Bluetooth | ✅ | BLE scanning verified |
| USB networking to the PC | ✅ | tablet `172.16.42.1`, the PC gets `172.16.42.2` |
| Charging from a wall charger | ✅ after fix | see [Charging](#charging) |
| Power button | ✅ after fix | otherwise it shuts the tablet down |
| Auto-rotation | ✅ after fix | |
| Clock after a flat battery | ✅ after fix | the RTC resets when the battery dies |
| Full eMMC capacity | ✅ after fix | the automatic partition resize did not run |
| **GPS (BCM4751)** | ✅ after fix | proprietary `glgps` in a chroot, see [GPS](#6-gps-broadcom-bcm4751) |
| USB OTG (host) | ⚠️ manual | `n7-usb-role` switch; an AR9271 USB Wi-Fi stick works |
| 3G modem | ❌ | not detected |
| Suspend | ❓ | disabled, untested |
| Camera, audio | ❓ | untested |

## Hardware

| | |
|---|---|
| Model | `ASUS Google Nexus 7 (Project Bach / ME370TG) E1565` (`/proc/device-tree/model`) |
| SoC | NVIDIA Tegra 3 (T30), 1 GB RAM |
| DTB | `/boot/tegra30-asus-nexus7-tilapia-E1565.dtb` |
| Kernel | `linux-postmarketos-grate` 7.3.1 (device package `device-nvidia-tegra-armv7`) |
| eMMC | 32 GB (`HBG4e`), after tuning ~16 MB/s write, ~22 MB/s read |
| Charger | Summit **smb347** (`/i2c@7000d000/charger@6a`) |
| Battery | TI bq27541 fuel gauge, replacement part **C11-ME370T** |
| Wi-Fi / BT | Broadcom BCM4330 |
| GPS | Broadcom **BCM4751A2** on UART B |

> **Random reboots** on an old Nexus 7 are almost always caused by a worn battery, not by the OS.
> The tablet used here had 507 cycles and 77 % of its design capacity, and it rebooted under load
> until charging was fixed. Check your battery with:
> ```sh
> cat /sys/class/power_supply/bq27541-0/{capacity,cycle_count,charge_full,charge_full_design}
> ```

## 1. Replacing the bootloader with U-Boot

The mainline kernel boots through **mainline U-Boot**, which replaces the stock NVIDIA/ASUS
bootloader. On the Nexus 7 (2012) it is installed with the community tools from the
[libre-tegra](https://codeberg.org/libre-tegra) project. Follow their documentation:

| Tool | Repository | Version used |
|---|---|---|
| fusee-tools | <https://codeberg.org/libre-tegra/fusee-tools> | commit `04cc468` (2026-10-01) |
| re-crypt | <https://codeberg.org/libre-tegra/re-crypt> | commit `7f3b468` (2026-10-01) |
| U-Boot | <https://source.denx.de/u-boot/u-boot> | tag `v2026.10` |

What matters for the 3G model:

- The label says **ME370TG** = 3G model **tilapia**. The Wi-Fi model is **grouper** (ME370T).
  Pick the files for your model in every step.
- Store the backup of device keys and stock data that the tools create somewhere safe, off the PC,
  and never share it.
- On Windows the tablet is passed to WSL with [usbipd-win](https://github.com/dorssel/usbipd-win)
  (`usbipd bind` / `usbipd attach --wsl --busid <BUSID>`). Note that the USB device changes every time
  the tablet switches mode, so you have to attach it again.

Result: holding **Vol− + Power** at power-on shows the U-Boot menu (with *fastboot* and
*mount internal storage*, among others). A normal power-on without Vol− boots the system via `extlinux.conf`.

## 2. Building the image (pmbootstrap)

### pmbootstrap

The `pmbootstrap` package in Ubuntu (3.9.0) is **too old** for current pmaports
(`version 3.11.0 is required`). Use the git version (tested with 3.12.1):

```bash
mkdir -p ~/n7 && cd ~/n7
git clone https://gitlab.nura.eco/postmarketOS/pmbootstrap.git
cd pmbootstrap
git fetch --tags && git checkout "$(git tag --sort=-v:refname | head -1)"
./pmbootstrap.py --version
```

In WSL, keep the work directory on the Linux filesystem (`~/...`), not under `/mnt/c/...`.

### `pmbootstrap init`

```bash
~/n7/pmbootstrap/pmbootstrap.py init
```

| Question | Answer |
|---|---|
| Channel | `edge` (the Tegra port is in `testing`, not in the stable release) |
| Vendor / Device | `nvidia` / `tegra-armv7` → device `nvidia-tegra-armv7` |
| User interface | `sxmo-de-dwm` |
| Service manager | `openrc` (default) |
| usb-moded profile | default `developer` (USB networking always on) |
| Extra packages | to taste, e.g. `openssh-client,mosh,tmux` |
| Everything else | defaults (512 MB boot partition) |

One kernel and one image work for both grouper and tilapia. U-Boot picks the right DTB itself
(`fdtdir /` in `extlinux.conf`).

### `pmbootstrap install`

```bash
~/n7/pmbootstrap/pmbootstrap.py install
```

It asks for the tablet user's password. A numeric PIN is the easiest to type on the Sxmo lock
screen. The resulting image (~1.6 GB) is at
`~/.local/var/pmbootstrap/chroot_native/home/pmos/rootfs/nvidia-tegra-armv7.img`.

## 3. Writing the image to eMMC

1. On the tablet: **Vol− + Power** → U-Boot menu → **mount internal storage**. The screen shows
   `UMS: LUN0, dev mmc 0 ...` and a spinning slash. The tablet now shows up on the PC as a USB disk.
2. On Windows (PowerShell as Administrator), give the tablet back to Windows if it was attached to WSL via usbipd:
   ```powershell
   usbipd unbind --busid <BUSID>
   ```
   If Windows offers to format the disk, **close that dialog**.
3. Copy the image out of WSL and write it with [`scripts/install/flash_n7.ps1`](scripts/install/flash_n7.ps1).
   The script looks for exactly one `Linux UMS disk 0` disk of the expected size, refuses to continue
   if Windows has volumes mounted from it, and verifies the write by reading it back:
   ```powershell
   Copy-Item '\\wsl.localhost\Ubuntu\home\<user>\.local\var\pmbootstrap\chroot_native\home\pmos\rootfs\nvidia-tegra-armv7.img' C:\n7\nura-n7.img
   powershell -ExecutionPolicy Bypass -File scripts\install\flash_n7.ps1 -Image C:\n7\nura-n7.img
   ```
   The default `-ExpectedSize` is for the 32 GB model (31 272 730 624 B). For the 16 GB model, take the size from `Get-Disk`.
4. Leave UMS by holding Power (~10 s), then power the tablet on normally.

**What does not work:** attaching the UMS disk to WSL with `usbipd attach` (`can't set config #1, error -110`)
or with `wsl --mount \\.\PHYSICALDRIVEn --bare` (WSL does not support USB disks, error `0x8007000f`).
On plain Linux, `dd if=... of=/dev/sdX bs=4M conv=fsync` is all you need.

## 4. First boot and SSH over USB

Sxmo starts with the message `no deviceprofile found asus,tilapia` (fixed below). Windows gets a
new network adapter **UsbNcm Host Device** and the tablet is reachable at `172.16.42.1`:

```powershell
ssh user1@172.16.42.1
```

Upload a key for password-less login. **Watch out for Windows PowerShell 5.1:** piping into `ssh`
adds a BOM to the start of each line and CRLF to the end, and sshd then rejects the key. Either
use `ssh-copy-id` from WSL, or clean the key up on the tablet afterwards:

```sh
tr -d '\r\357\273\277' < ~/.ssh/authorized_keys > ~/.ssh/ak && mv ~/.ssh/ak ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
```

Wi-Fi: the Sxmo keyboard does not pop up for the password field on its own (swipe up from the
bottom edge to open it), or use `nmtui` or `nmcli --ask dev wifi connect "<SSID>"`. **A wrong
password** causes an endless reconnect loop, which on a weak battery leads to reboots. Delete the
connection with `nmcli con delete "<SSID>"`.

## 5. Post-install fixes

The fixes need `dtc` (which provides `fdtget`/`fdtput`): `sudo apk add dtc`.

### Charging

**Symptom:** on a 2 A wall charger the tablet discharges while running (−250 to −770 mA), even though it reports `Charging`.

**Cause:** the smb347 charger node in the DTB lacks the `summit,usb-current-limit-microamp` property.
The driver `drivers/power/supply/smb347-charger.c` programs the input current limit **only if the
property is non-zero**; otherwise the chip stays at ~0.5 A. The stock ASUS Android kernel sets
**1800 mA** for a wall charger.

**Fix:**

```sh
F=/boot/tegra30-asus-nexus7-tilapia-E1565.dtb
sudo cp -n $F $F.orig
sudo fdtput -t u $F /i2c@7000d000/charger@6a summit,usb-current-limit-microamp 1800000
sudo reboot
# check:
od -An -tu4 --endian=big /proc/device-tree/i2c@7000d000/charger@6a/summit,usb-current-limit-microamp
```

**Result:** charging at +170 to +760 mA. The chip lowers the current itself via AICL when the
connector voltage sags under load, and settles around 0.7–1.2 A. On a PC USB port the limit stays
at 0.5 A and the tablet barely charges while running. That is expected.

#### Making the fix survive kernel updates

Every kernel update overwrites the DTBs in `/boot`. The script [`scripts/fixes/n7-dtb-fix`](scripts/fixes/n7-dtb-fix)
adds the missing settings to all Nexus 7 DTBs. Besides charging, it also enables UART B for the [GPS](#6-gps-broadcom-bcm4751).
It runs after every `apk` transaction and, as a safety net, at boot:

```sh
sudo install -m 0755 scripts/fixes/n7-dtb-fix /usr/local/bin/n7-dtb-fix   # /usr/local/sbin does not exist on the tablet

sudo mkdir -p /etc/apk/commit_hooks.d
printf '#!/bin/sh\n[ "$1" = "post-commit" ] && /usr/local/bin/n7-dtb-fix\nexit 0\n' \
  | sudo tee /etc/apk/commit_hooks.d/n7-dtb-fix.sh >/dev/null
sudo chmod 0755 /etc/apk/commit_hooks.d/n7-dtb-fix.sh

printf '#!/bin/sh\n/usr/local/bin/n7-dtb-fix\n' | sudo tee /etc/local.d/n7-dtb-fix.start >/dev/null
sudo chmod 0755 /etc/local.d/n7-dtb-fix.start
```

To test it: restore the `.dtb.orig`, run any `apk` transaction (`sudo apk fix dtc`), and `logread`
shows `n7-dtb-fix: set summit,usb-current-limit-microamp=1800000 in ...`.

### Power button shuts the tablet down

**Cause:** `elogind` 255 ignores `/usr/lib/elogind/logind.conf`, where Nura sets
`HandlePowerKey=ignore`, so a short press powers the tablet off. With a cable attached, U-Boot
powers it straight back on, so it looks like a reboot.

```sh
sudo mkdir -p /etc/elogind/logind.conf.d
sudo tee /etc/elogind/logind.conf.d/50-sxmo-powerkey.conf >/dev/null <<'EOF'
# Let Sxmo handle the power button (screen off / lock) instead of elogind.
[Login]
HandlePowerKey=ignore
HandlePowerKeyLongPress=ignore
HandleSuspendKey=ignore
HandleHibernateKey=ignore
EOF
sudo reboot
```

To shut down: Sxmo menu (swipe down from the top edge) → Power, or `sudo poweroff`.

### Sxmo device profile

Sxmo has no profile for `asus,tilapia`, so among other things the screen never blanks. Sxmo looks
the profile up with `command -v`, so a file in `/usr/local/bin` is enough:

```sh
sudo tee '/usr/local/bin/sxmo_deviceprofile_asus,tilapia.sh' >/dev/null <<'EOF'
#!/bin/sh
# ASUS Google Nexus 7 (2012) 3G "tilapia" (ME370TG)
export SXMO_NO_MODEM=1
export SXMO_TOUCHSCREEN_ID="Elan Touchscreen"
EOF
sudo chmod 0755 '/usr/local/bin/sxmo_deviceprofile_asus,tilapia.sh'
rm -f ~/.cache/sxmo/sxmo.noidle
```

For the Wi-Fi model (grouper), use the same file named `sxmo_deviceprofile_asus,grouper.sh`.

### Auto-rotation

In Sxmo, rotation is a menu toggle that is off after every start. To turn it on at startup, add this to the end of `~/.config/sxmo/xinit`:

```sh
# Nexus 7: auto-rotation
(sleep 10; sxmo_jobs.sh start autorotate sxmo_autorotate.sh) &
```

### Clock after a flat battery

After the battery runs completely flat, the clock is back in the year 2000, HTTPS fails on
certificate checks, and `chronyd` (started before the network) never syncs. A NetworkManager hook fixes it:

```sh
sudo tee /etc/NetworkManager/dispatcher.d/50-chrony-sync >/dev/null <<'EOF'
#!/bin/sh
# Once the network is up, step the clock (the RTC resets when the battery dies).
case "$2" in
  up|connectivity-change)
    chronyc online >/dev/null 2>&1
    chronyc burst 4/4 >/dev/null 2>&1
    (sleep 10; chronyc makestep >/dev/null 2>&1; hwclock -w >/dev/null 2>&1) &
    ;;
esac
EOF
sudo chmod 0755 /etc/NetworkManager/dispatcher.d/50-chrony-sync
```

### eMMC: full capacity, TRIM, BFQ

**Growing the root partition.** The image's GPT matches the image size (1.6 GB), and the
initramfs auto-resize did not run (root was 1.1 GB with 114 MB free). First move the backup GPT
to the end of the disk:

```sh
sudo sfdisk --relocate gpt-bak-std /dev/mmcblk0   # "Re-reading the partition table failed" is fine
sudo sfdisk --verify /dev/mmcblk0
sudo reboot
```

Then grow partition 2 and the ext4 filesystem online. Check that partition 2 starts at the sector
you expect (`999424` for this image):

```sh
sudo sfdisk -d /dev/mmcblk0 | grep mmcblk0p2
echo ', +' | sudo sfdisk -N 2 --no-reread --force /dev/mmcblk0
new=$(sudo sfdisk -d /dev/mmcblk0 | awk -F'[=,]' '/mmcblk0p2/ {gsub(/ /,"",$4); print $4}')
sudo resizepart /dev/mmcblk0 2 "$new"
sudo resize2fs /dev/mmcblk0p2
df -h /
```

**TRIM, noatime, BFQ, swap:**

```sh
sudo fstrim -v / && sudo fstrim -v /boot             # once

sudo tee /etc/periodic/weekly/fstrim >/dev/null <<'EOF'
#!/bin/sh
fstrim -v / 2>&1 | logger -t fstrim
fstrim -v /boot 2>&1 | logger -t fstrim
EOF
sudo chmod 755 /etc/periodic/weekly/fstrim
sudo rc-update add crond default && sudo rc-service crond start

sudo rc-update del swapfile default                  # swap only in zram, not on the slow eMMC

# noatime: add ",noatime" to / and /boot in /etc/fstab, then:
sudo mount -o remount,noatime / && sudo mount -o remount,noatime /boot

echo 'ACTION=="add|change", KERNEL=="mmcblk[0-9]", ATTR{queue/scheduler}="bfq"' \
  | sudo tee /etc/udev/rules.d/60-n7-iosched.rules
echo bfq | sudo tee /sys/block/mmcblk0/queue/scheduler
```

BFQ keeps Sxmo responsive while the eMMC is busy writing.

### USB OTG

The port has `dr_mode = otg` in the DT, but automatic switching via the ID pin is not reliable.
[`scripts/fixes/n7-usb-role`](scripts/fixes/n7-usb-role) is a manual switch:

```sh
sudo install -m 0755 scripts/fixes/n7-usb-role /usr/local/bin/n7-usb-role
echo 'user1 ALL=(root) NOPASSWD: /usr/local/bin/n7-usb-role' | sudo tee /etc/sudoers.d/80-n7-usb-role
sudo chmod 440 /etc/sudoers.d/80-n7-usb-role
n7-usb-role status        # gadget = normal, host = OTG
```

To add it to the Sxmo menu (Scripts), create a script in `~/.local/share/sxmo/userscripts/` with
the header `# title="USB host (OTG) on"` that runs `sudo -n /usr/local/bin/n7-usb-role host`.
In `host` mode the tablet does not charge and USB networking does not work. **Switch OTG off
before connecting to a PC or charger**, otherwise both sides drive 5 V.

## 6. GPS (Broadcom BCM4751)

The built-in GPS works, including a real fix. The mainline kernel has no driver for the chip,
and the free implementation by the [Replicant](https://redmine.replicant.us/projects/replicant/wiki/BCM4751)
project stopped in 2012, before it ever decoded a position. So the **proprietary `glgps` from the
stock Android 4.4.4** runs in a small chroot. It uploads the firmware patch to the chip by itself
and writes standard NMEA to a pipe, which `gpsd` reads.

```
BCM4751A2 ──UART B (/dev/ttyTHS2, 115200, RTS/CTS)──> glgps (chroot, Android 4.4.4)
     ▲                                                    │ NMEA
     └──── GPIO 162 (PU2, nSTANDBY) <── glgps             ▼
                                   /opt/android-gps/data/gps/nmea_out (FIFO) ──> gpsd ──> apps
```

### Wiring

Taken from the original Android sources
([`init.tilapia.rc`](https://android.googlesource.com/device/asus/tilapia/+/refs/heads/main/init.tilapia.rc),
[`board-grouper-pinmux.c`](https://android.googlesource.com/kernel/tegra/+/refs/heads/android-tegra3-grouper-3.1-kitkat-mr2/arch/arm/mach-tegra/board-grouper-pinmux.c)):

| Signal | Where |
|---|---|
| Chip | Broadcom **BCM4751A2** (reported by the chip itself) |
| Data | **UART B** = `serial@70006040` → `/dev/ttyTHS2` on mainline (alias `serial2`) |
| Speed | 115200 8N1, RTS/CTS hardware flow control |
| Power / standby | **GPIO 162** = PU2, active high (`nSTANDBY`) |
| Reset | not used by Android. PU3 (GPIO 163) is a hog for the 3G modem on tilapia, **do not touch** |

The mainline DTB already has the UART B pinmux (`uart2_*` → function `uartb`). Only the UART itself is disabled.

### 6.1 Enabling UART B in the device tree

```sh
F=/boot/tegra30-asus-nexus7-tilapia-E1565.dtb
sudo cp -n $F $F.bak-before-gps
sudo fdtput -t s $F /serial@70006040 status okay
sudo reboot
```

If you already have [`n7-dtb-fix`](#making-the-fix-survive-kernel-updates), just run `sudo n7-dtb-fix && sudo reboot`.
After the reboot, `dmesg` should show `70006040.serial: ttyTHS2 ... is a TEGRA_UART`.

### 6.2 Checking that the chip is alive (optional)

[`scripts/gps/bcm4751-probe.py`](scripts/gps/bcm4751-probe.py) wakes the chip, sends the autobaud
sequence (a block of `0x80` bytes, repeated until the chip answers) and prints the reply in the MEIF protocol:

```text
MEIF 04 00 14 00 01 00 00 00 01 00 ... 1a 00                          <- STATE_REPORT
MEIF 08 00 48 00 ... 42 52 4f 41 44 43 4f 4d ... 34 37 35 31 41 32 ... <- "BROADCOM" "4751A2"
```

**Without autobaud the chip stays silent** at every baud rate. Don't let that mislead you.

### 6.3 Android `/system` from the factory image

Google's official factory image for the Nexus 7 (2012) Mobile, codename **nakasig**, Android 4.4.4 (KTU84P):

- `https://dl.google.com/dl/android/aosp/nakasig-ktu84p-factory-ef6aaa76.tgz`
- 386 465 258 B, SHA-1 `ef6aaa7607d16c2c9da0320a45b7797b4d038964`
- Google's terms for factory images apply. That is why neither the image nor `glgps` is shared here; download it yourself.

On the PC:

```sh
sha1sum nakasig-ktu84p-factory-ef6aaa76.tgz
tar -xzf nakasig-ktu84p-factory-ef6aaa76.tgz
unzip nakasig-ktu84p/image-nakasig-ktu84p.zip system.img
python3 scripts/gps/simg2img.py system.img system.raw     # sparse -> raw ext4 (650 MB)
scp system.raw user1@172.16.42.1:
```

On the tablet (`debugfs` is in the base system):

```sh
sudo mkdir -p /opt/android-gps/system
sudo debugfs -R "rdump / /opt/android-gps/system" ~/system.raw
sudo chown -R root:root /opt/android-gps/system
rm ~/system.raw
ls /opt/android-gps/system/bin/glgps /opt/android-gps/system/etc/gps/gpsconfig.xml
```

Through `libgui`, `glgps` also loads EGL and binder, but never uses them. All libraries are in the image.

### 6.4 Configuration

The stock `gpsconfig.xml` already has everything needed: GPIO 162, NMEA output to a pipe
(`acNmeaOutName`) and a `Periodic` job, so it needs no Android framework. Only the port has to change:

```sh
R=/opt/android-gps
sudo sed -e 's#/dev/ttyHS1#/dev/ttyTHS2#' $R/system/etc/gps/gpsconfig.xml \
  | sudo tee $R/system/etc/gps/gpsconfig-mainline.xml >/dev/null
sudo mkdir -p $R/dev $R/proc $R/sys $R/data/gps/log $R/tmp
```

### 6.5 Empty Android property area

Without it, `glgps` crashes right after start:

```text
open("/dev/__properties__", ...) = -1 ENOENT
--- SIGSEGV {si_code=SEGV_MAPERR, si_addr=0x90} ---
```

Android 4.4's libc can take a file descriptor from the `ANDROID_PROPERTY_WORKSPACE=fd,size`
variable instead of `/dev/__properties__`, so the tablet's `/dev` does not have to be touched:

```sh
sudo python3 scripts/gps/make-properties.py /opt/android-gps/properties
```

### 6.6 Service and `gpsd`

[`run-glgps.sh`](scripts/gps/run-glgps.sh) prepares the chroot and starts `glgps`.
[`android-glgps.initd`](scripts/gps/android-glgps.initd) is the OpenRC service:

```sh
sudo install -m 0755 scripts/gps/run-glgps.sh        /opt/android-gps/run-glgps.sh
sudo install -m 0755 scripts/gps/android-glgps.initd /etc/init.d/android-glgps

sudo cp /etc/conf.d/gpsd /etc/conf.d/gpsd.bak
sudo sed -i -e 's#^DEVICES=.*#DEVICES="/opt/android-gps/data/gps/nmea_out"#' \
            -e 's#^GPSD_OPTIONS=.*#GPSD_OPTIONS="-n"#' /etc/conf.d/gpsd
echo 'rc_need="android-glgps"' | sudo tee -a /etc/conf.d/gpsd

sudo rc-update add android-glgps default
sudo rc-update add gpsd default
sudo rc-service android-glgps start
sudo rc-service gpsd start
```

`gpsd` 3.27 reads the FIFO directly. It labels the source "ALLYSTAR", which does not affect anything.

### 6.7 Checking

```sh
rc-service android-glgps status
gpspipe -w -n 10        # TPV "mode":1 = running without a fix, 2/3 = 2D/3D fix
cgps                    # satellites and position
```

After start, the NMEA stream contains `$PGLOR,0,RID,4751,...`, which means `glgps` uploaded the patch to the chip.

**The first fix is a cold start.** The chip knows neither the time, the almanac nor its position,
so outdoors or at a window it takes 5–15 minutes, and inside a building it will probably never come.
Until satellites are visible, their signal strength in `$GPGSV` is empty. The almanac and last
position are stored in `/opt/android-gps/data/gps`, so later starts are faster.

### Dead ends

- **Free driver:** Replicant's code (`git.replicant.us` is down, an archive is on
  [Software Heritage](https://archive.softwareheritage.org/browse/origin/?origin_url=https://git.replicant.us/contrib/PaulK/bcm4751))
  can wake the chip, do autobaud and MEIF, and upload the patch. After the protocol switch it only dumps unknown bytes and never decoded a position.
- **GeoClue** does not read from `gpsd`. Apps that use GeoClue do not get a position yet.
- **LTO** (downloading satellite orbit predictions) most likely does not work; Broadcom's servers are gone.

## 7. Optional: custom kernel with a USB Wi-Fi driver (ATH9K_HTC)

Example for a TP-Link TL-WN722N v1 (Atheros AR9271, `0cf3:9271`) on OTG. The distribution kernel has
`# CONFIG_WLAN_VENDOR_ATH is not set`.

```bash
PMB="python3 $HOME/n7/pmbootstrap/pmbootstrap.py"
P=linux-postmarketos-grate
A=~/.local/var/pmbootstrap/cache_git/pmaports
CFG=$A/device/testing/$P/config-postmarketos-grate.armv7

sed -i 's/^# CONFIG_WLAN_VENDOR_ATH is not set$/CONFIG_WLAN_VENDOR_ATH=y\nCONFIG_ATH9K_HTC=m/' "$CFG"
$PMB checksum $P                       # without this, "kconfig migrate" fails on the checksum
yes "" | $PMB kconfig migrate $P
$PMB pkgrel_bump $P
$PMB checksum $P
$PMB build $P --force                  # ~30 min
ls ~/.local/var/pmbootstrap/packages/*/armv7/ | grep grate
```

Installing on the tablet (back up `/boot` first; `n7-dtb-fix` repairs the DTBs by itself after the install):

```bash
scp ~/.local/var/pmbootstrap/packages/edge/armv7/linux-postmarketos-grate-7.3.1-r1.apk user1@172.16.42.1:/tmp/
ssh user1@172.16.42.1 'sudo tar -C / -cf ~/boot-backup.tar boot && sudo apk add --allow-untrusted /tmp/linux-postmarketos-grate-7.3.1-r1.apk && sudo reboot'
```

The firmware is in the `linux-firmware-ath9k_htc` package. The card shows up as `wlan1`
(`ath9k_htc: FW Version: 1.4`). Its EEPROM reports the CN regulatory domain; fix it with `sudo iw reg set <your country code>`.

The change lives only in your local pmaports checkout. An official package with the same or a
higher version will drop the driver again, so commit the change to your own branch.

## 8. Cleanup and security

- If you set up password-less `sudo` for the work (`/etc/sudoers.d/...NOPASSWD: ALL`), remove it.
  The narrow rule for `n7-usb-role` can stay.
- Never share the device key backup from step 1.
- With a cable attached, U-Boot powers the tablet back on right after shutdown. To charge it while
  off, leave it on a wall charger rather than connected to a PC.

## Known issues and tips

- **Volume keys** only change the volume after wake-up (Sxmo is in the *lock* state). Another press
  of Power returns to *unlock*.
- **Suspend** is disabled (`~/.cache/sxmo/sxmo.nosuspend`) and untested.
- **Text console:** hold Vol− and press Power 3 times (`ttyescape`).
- **Company / guest Wi-Fi** often isolates clients; SSH from the PC then only works over USB networking.
- Logs from the previous boot: `sudo logread -b -1`.
