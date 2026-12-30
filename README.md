# Omarchy IPU6 Camera

[日本語](README.ja.md)

Makes the built-in camera of the **Dell XPS 14 9440** work well on Omarchy: 1080p60 through
Intel's own image processing, with background blur, eye contact and auto-framing in every app.

> **Tested on one computer only: a Dell XPS 14 9440.** A few other Dell models have the same
> processor and sensor and may work, but nobody has tried this repository on them. See
> [Supported hardware](#supported-hardware) before you install.

Linux can already show this camera through libcamera's software image processing, but the picture is
much worse than on Windows. This repository packages Intel's IPU6 image processor, driver and
tuning, and joins them to [omarchy-broadcast](https://github.com/rsd/omarchy-broadcast), which
offers the result to apps as one virtual camera named **Omarchy Broadcast**.

## Supported hardware

### Tested

| | |
| --- | --- |
| Computer | **Dell XPS 14 9440**, the only one |
| Image processor | Meteor Lake IPU6, PCI ID `8086:7d19` |
| Sensor | OV02C10, ACPI ID `OVTI02C1`, on CSI port 4 |
| System | Omarchy 4.6.3, `linux-omarchy` 7.3.11 |

### May work, not tested

These models can have the same image processor and sensor. **None has been tried with this
repository.** The same model is sold with different cameras, so check yours first.

| Computer | What is known |
| --- | --- |
| Dell XPS 16 9640 | Reported with `8086:7d19` and `OVTI02C1`. The camera stops after suspend in [intel/ipu6-drivers#464](https://github.com/intel/ipu6-drivers/issues/464). |
| Dell XPS 13 9340 | Reported with `8086:7d19` and `OVTI02C1` in [intel/ipu6-drivers#428](https://github.com/intel/ipu6-drivers/issues/428), where the kernel did not connect the sensor. Depends on the configuration. |
| Dell 14 Premium DA14250 | Reported with `8086:7d19` and `OVTI02C1` in [Launchpad #2138991](https://bugs.launchpad.net/ubuntu/+source/linux/+bug/2138991). Its sensor sits behind another Intel chip (CVS) and appears only if the kernel has a driver for it. Depends on the configuration. |
| Dell Latitude 7450 | Only if yours has `OVTI02C1`. The reports we found for this model have `8086:7d19` with [another sensor, OV02E10](https://github.com/ciozzaman/dell-latitude-7450-intel-ipu6-camera), which does not work here. |

Even with the same two IDs, the camera may show nothing, or show wrong colours or a picture that is
upside down, because three things are fixed to those of the XPS 14 9440:

- **The CSI port** is 4 (`ov02c10-uf-4`).
- **The colour tuning** is for one camera module (`OV02C10_CIFME14_ADL`).
- **The picture is rotated by 180°**, because the XPS sensor is mounted upside down.

To try it on such a computer:

1. Run `./doctor.sh`. It changes nothing. Under "Hardware" it must show `8086:7d19` and `OVTI02C1`,
   and it shows the CSI port if the kernel has connected the sensor.
2. Run `./install.sh --force`. `--force` skips only the check of the model name. Without that image
   processor and that sensor the script always stops.
3. If the port, the colours or the rotation are wrong, adjust the files in `/etc/camera/ipu6epmtl/`
   and restart the daemon with `systemctl --user restart omarchy-broadcastd`:
   - `libcamhal_profile.xml`: the number at the end of `availableSensors` is the CSI port.
   - `sensors/ov02c10-uf.xml`: `V4L2_CID_VFLIP` and `V4L2_CID_HFLIP` rotate the picture, and
     `supportedTuningConfig` names the tuning. Only one tuning is installed. Others for this sensor
     are in [Intel's repository](https://github.com/intel/ipu6-camera-hal/tree/main/config/linux/ipu6epmtl).

pacman keeps your changes to these two files. If an update also changes them, the new version is
saved beside yours as `.pacnew`: compare the two and merge them. If you remove the package, your
version stays as `.pacsave`. Please report what you find, whether or not it works.

### Not supported

| Hardware | Why |
| --- | --- |
| Any IPU6 other than `8086:7d19`, such as Alder Lake and Raptor Lake | They need another build of Intel's libraries (`ipu6ep`). This one is for Meteor Lake (`ipu6epmtl`). |
| Other sensors, such as OV02E10, OV08X40 and HI556 | Only the settings and tuning of OV02C10 are included. |
| IPU7: Lunar Lake and Panther Lake, for example the Dell XPS 13 9350 | It has a different driver and different libraries. |
| Ordinary USB (UVC) cameras | They work without this repository. |

## Before you install

- **System:** Omarchy, or Arch Linux with PipeWire, WirePlumber and systemd. Only Omarchy is tested.
- **Kernel:** Linux 7.3 or 7.4. Only 7.3 has been tested with a camera. For 7.4 the driver is adapted
  and builds, no more. It is not built for other kernels, including the current `linux-lts` if that is older.
- **Update first:** run `omarchy update` (on Arch, `sudo pacman -Syu`) and restart, so that the kernel
  and its headers match.
- **Secure Boot:** turn it off. DKMS builds the driver on your computer, and it is not signed with a
  key your firmware trusts, so the kernel may refuse to load it. If you need Secure Boot, you have
  to sign DKMS modules with a key that you enrolled yourself. This is not tested. The script warns
  you but does not stop.
- **Time and space:** building took about 4 minutes on a Core Ultra 7 155H, plus downloads. Slower
  computers take longer. Keep about 5 GB free; most of it is freed after the build.
- **All users on the computer:** the WirePlumber rule (which disables the libcamera monitor) and the
  systemd drop-in (which starts `omarchy-broadcastd` with WirePlumber) are installed system-wide by
  `intel-ipu6-camera-ov02c10`. On a multi-user computer, another user can opt out with the steps in
  [Go back to the standard camera for a while](#go-back-to-the-standard-camera-for-a-while).

## Install

```sh
git clone https://github.com/yu1sh/omarchy-ipu6-camera
cd omarchy-ipu6-camera
./doctor.sh      # optional: checks your hardware and settings without changing them
./install.sh
```

The script checks the hardware, builds the packages on your computer, and asks for your password to
install them. Close browsers and other camera apps first. Sound may pause for a moment while the
packages are installed. Then restart the computer and choose **Omarchy Broadcast** as the camera in
your apps.

| Command | What it does |
| --- | --- |
| `./install.sh` | Installs, or updates to the version in this directory |
| `./install.sh --force` | Continues on an untested model that has the same image processor and sensor |
| `./install.sh --reinstall` | Installs the packages again even if their versions are unchanged |
| `./install.sh -- --nodeps` | Passes options to `makepkg` (for example with rustup). Note: `--nodeps` skips all `makepkg` dependency checks, so install the other build dependencies first |
| `./uninstall.sh` | Removes everything listed under [What gets installed](#what-gets-installed) |

**To update**, run `git pull` and `./install.sh` again. If a build fails, the packages you have stay
as they are. Running `./install.sh` also enables `omarchy-broadcastd.service` again if you had
disabled it. Versions of the Intel sources and of omarchy-broadcast are pinned, so updates arrive
only through this repository.

**After `./uninstall.sh`** these stay: `~/.config/omarchy-broadcast/`, the packages from the Arch and
Omarchy repositories (such as `dkms`, `onnxruntime-cpu` and v4l2loopback), files you created in
`/etc/modprobe.d/`, and changed camera settings as `.pacsave` files in `/etc/camera/ipu6epmtl/`.

### Browsers

Chrome, Chromium and Brave find the camera through PipeWire. Add `WebRtcPipeWireCamera` to the
`--enable-features=` list in `~/.config/chrome-flags.conf`, `~/.config/chromium-flags.conf` or
`~/.config/brave-flags.conf`, or add this line if there is no such list, then restart the browser:

```
--enable-features=WebRtcPipeWireCamera
```

## Use

The easiest way is from the top bar, with the
[omarchy-camera-effects](https://github.com/yu1sh/omarchy-camera-effects) plugin:

```sh
omarchy plugin add https://github.com/yu1sh/omarchy-camera-effects --enable --yes
```

![The plugin's panel, with the background, eye contact and auto-framing settings](https://raw.githubusercontent.com/yu1sh/omarchy-camera-effects/main/docs/panel.png)

The same settings are available in a terminal:

```sh
omarchy-broadcast effect blur --strength 0.7
omarchy-broadcast effect replace --image ~/Pictures/office.jpg
omarchy-broadcast effect none
omarchy-broadcast settings set effect.eye_contact.enabled on
omarchy-broadcast settings set effect.eye_contact.strength 80
omarchy-broadcast settings set effect.auto_frame.enabled on
omarchy-broadcast settings set effect.auto_frame.framing wide   # or medium, tight
omarchy-broadcast status
```

The sensor runs only while an app uses the camera. The effects run on the CPU, without an NVIDIA
card or account. Blur takes about two cores while the camera is on, and all three effects a little
more, so the battery drains faster. On the tested computer all three together ran at about 59 fps.

**Eye contact** corrects the usual case, looking at the screen a little below the camera. It leaves
your eyes alone when you look well away to the side. If they look unnatural, lower the strength. It
builds on [icontact](https://github.com/berkayozdemr/icontact), a young project that few people
have tried, so glasses and dim rooms may not work well. **Auto-framing** zooms in on your face, up
to 1.5 times, and follows it slowly. Both are off until you turn them on.

### Several apps at once

v4l2loopback lets one program at a time read the virtual camera directly. Apps that go through
PipeWire can share it. If a second app shows no picture, close the first, or make both use PipeWire.
This is a limit of v4l2loopback, not of the settings here.

## OBS and other virtual cameras

This camera and OBS's virtual camera both use the v4l2loopback kernel module, and only one set of
its options takes effect. If another file already sets them, `install.sh` stops and names it. To
use both:

1. Create `/etc/modprobe.d/intel-ipu6-camera.conf` with one line for both cameras:

   ```
   options v4l2loopback devices=2 video_nr=60,61 card_label="Omarchy Broadcast,OBS Virtual Camera" exclusive_caps=1,1 max_buffers=4
   ```

   Keep the name `Omarchy Broadcast` and the number 60. All names go inside one pair of quotes.
   Numbers from 0 to 47 are taken by the IPU6 driver.
2. Remove the `options v4l2loopback` line from the file that `install.sh` named.
3. Run `./install.sh` if you have not yet, then restart the computer.

This file replaces the package's file of the same name, and `install.sh` keeps it. Delete it to go
back to one camera. Running OBS beside this camera has not been tested here.

## Go back to the standard camera for a while

The package turns off libcamera's version of this camera, because two programs cannot use the sensor
at once. An empty file with the same name in your home directory turns off each of its two settings.
(If you have your own versions of these files, move them away first.)

```sh
conf=${XDG_CONFIG_HOME:-$HOME/.config}
mkdir -p "$conf/wireplumber/wireplumber.conf.d" "$conf/systemd/user/wireplumber.service.d"
: > "$conf/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf"
: > "$conf/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf"
systemctl --user disable --now omarchy-broadcastd
systemctl --user daemon-reload
systemctl --user restart wireplumber
```

The files must be empty: WirePlumber ignores a link to `/dev/null`. Restart your apps and choose the
built-in camera. This needs the `pipewire-libcamera` package. To return to Omarchy Broadcast (and
restore any custom files you moved away earlier):

```sh
conf=${XDG_CONFIG_HOME:-$HOME/.config}
rm "$conf/wireplumber/wireplumber.conf.d/50-ipu6-camera.conf"
rm "$conf/systemd/user/wireplumber.service.d/30-omarchy-broadcast.conf"
systemctl --user daemon-reload
systemctl --user enable --now omarchy-broadcastd
systemctl --user restart wireplumber
```

## Kernel updates

DKMS builds the driver again for each new kernel. If it cannot, pacman still finishes the update,
and a check from this repository prints `WARNING: the built-in camera will not work with kernel …`
with the reason. Everything except the camera keeps working.

| Reason | What to do |
| --- | --- |
| The kernel is newer than 7.4 | Start an older kernel, from a snapshot in the boot menu for example, or run `git pull` and `./install.sh` once this repository supports it |
| The kernel is older than 7.3 | Start a 7.3 or 7.4 kernel |
| The headers are missing | Install the headers package of that kernel, then `sudo dkms autoinstall -k <kernel>` |
| The build failed | `sudo dkms autoinstall -k <kernel>` shows where the log is. Please report it |

`intel-ipu6-camera-ov02c10` 1.0.0-5 and older also build on Linux 7.4, but do not match it and could
make the computer unstable. Update before you move to 7.4.

## Troubleshooting and reports

```sh
./doctor.sh
./doctor.sh --logs   # optional: also includes deduplicated recent warning lines
```

It checks the hardware, driver, packages, services and settings. It does not change system or user
settings (it creates temporary files for inspection and removes them on exit), needs no `sudo` and
does not open the camera. By default it prints warning counts rather than raw log lines. Some
answers to look for:

| `doctor.sh` shows | Meaning |
| --- | --- |
| `dkms` without `installed` for the running kernel | The driver is missing: see [Kernel updates](#kernel-updates) |
| `intel_ipu6_psys` not loaded, Secure Boot on | The kernel probably refused the driver: see [Before you install](#before-you-install) |
| `/dev/video60` missing, or not "Omarchy Broadcast" | Another file sets v4l2loopback options, or the computer was not restarted |
| `omarchy-broadcastd.service` not active | `systemctl --user enable --now omarchy-broadcastd` |
| Everything looks right, but an app lists no camera | Check that the app can use PipeWire cameras, and restart it |

The daemon's full log is in `journalctl --user -u omarchy-broadcastd -b`.

To report a problem, [open an issue](https://github.com/yu1sh/omarchy-ipu6-camera/issues) with:

- the output of `./doctor.sh` (and `./doctor.sh --logs` if warnings were reported). It makes a
  best-effort attempt to hide your user name, host name and paths, which may not catch everything,
  so read the output before you post it
- what you did, what you expected and what happened, and in which app
- whether it started after an update, a suspend or a change of settings
- on another model: whether there is a picture, and whether its colours and rotation are right

## What gets installed

| Package | Contents |
| --- | --- |
| `intel-ipu6-camera-ov02c10` | Intel's image processor driver (DKMS), camera HAL, GStreamer source and tuning for OV02C10, plus the udev, module, WirePlumber and systemd settings and the check after kernel updates |
| `omarchy-broadcast-git` | The virtual camera daemon, with a patch that reads the IPU6 camera directly |
| `omarchy-broadcast-onnx-git` | Its background cut-out module |
| `omarchy-broadcast-face-effects` | Eye contact and auto-framing, written here on top of icontact. It does not need the IPU6 packages, only omarchy-broadcast with its video in system memory |
| `omarchy-onnx-model-mediapipe-landscape` | The model that finds the person in the picture |

In your home directory the script adds only `~/.config/omarchy-broadcast/config.toml`, if you have
none. The WirePlumber rule and systemd drop-in are installed system-wide by
`intel-ipu6-camera-ov02c10` so that removing the package removes them cleanly for all users. Older
versions put copies of those two files in your home directory; `install.sh` removes unchanged regular
files and keeps edited files or symlinks with a warning.

## Problems this repository solves

These took most of the work, and may help on other computers:

- **Frame drops at 60 fps.** The sensor is controlled through a USB bridge (LJCA, `8086:0b63`) that
  goes to sleep after 10 ms. Waking it takes over 100 ms, which stalls every exposure change. A
  udev rule keeps it awake.
- **The camera stays broken after two programs open it.** The HAL kept a camera that failed to open
  marked as open, until the process ended. Fixed by `hal-failed-open.patch`.
- **A crash after reopening the camera.** `icamerasrc` kept pointers to strings that the HAL had
  already freed. Fixed by `icamerasrc-device-name-lifetime.patch`.
- **Two cameras fighting for one sensor.** WirePlumber also offers the sensor through libcamera. A
  rule hides that camera and the raw IPU6 nodes, so apps list only the working one.
- **An upside-down picture.** The sensor reports a rotation of 180°. libcamera corrects it, the HAL
  does not, so the sensor configuration now flips the picture.

## Known limits

- The computer may fail to suspend while the camera is running, and stays on. Close the app that uses
  the camera and wait a few seconds before you suspend or close the lid.
- After suspend the camera controller can stop until a restart
  ([intel/ipu6-drivers#464](https://github.com/intel/ipu6-drivers/issues/464)). This is reported on
  similar Dell computers. It did not happen in the one suspend tried on the XPS 14 9440.
- The rule that keeps the USB bridge awake applies all the time, not only while the camera is on. It
  may use a little more battery. How much has not been measured.
- Linux 7.4 is supported by the driver, but no camera has been tested on it yet.
- While these packages are installed, other programs cannot use the camera through libcamera, unless
  you [go back to it](#go-back-to-the-standard-camera-for-a-while).

## Licences

The scripts, settings and recipes written here are MIT ([LICENSE](LICENSE)). The patches are under
the licence of the code they change: GPL-2.0 for the driver, Apache-2.0 for the HAL, LGPL-2.1 for
`icamerasrc`, and MIT OR Apache-2.0 for omarchy-broadcast. `psys.mk` is GPL-2.0-only. The recipe
`packages/omarchy-broadcast-ipu6/PKGBUILD` is a modified copy of the upstream one
([notice](LICENSES/omarchy-broadcast-MIT)).

The face effects package links icontact (MIT OR Apache-2.0) and contains two Google MediaPipe models
(Apache-2.0). Each package installs the licences of what it contains in `/usr/share/licenses/`.

This repository contains no Intel, Dell or NVIDIA binaries. The recipes download Intel's libraries
from [Intel's repository](https://github.com/intel/ipu6-camera-bins), under Intel's own licence. Do
not redistribute the built package without reading that licence.

This is an independent project, not affiliated with Intel, Dell or Omarchy.
