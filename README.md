# Omarchy IPU6 Camera

[日本語](README.ja.md)

Makes the built-in camera of the **Dell XPS 14 9440** work well on Omarchy: 1080p60 through
Intel's own image processing, with background blur, eye contact and auto-framing in every app.

Linux can already show this camera through libcamera's software image processing, but the picture is
much worse than on Windows. This repository packages Intel's IPU6 image processor, driver and
tuning, and joins them to [omarchy-broadcast](https://github.com/rsd/omarchy-broadcast), which
offers the result to apps as one virtual camera named **Omarchy Broadcast**.

To switch the effects from the top bar, add
[omarchy-camera-effects](https://github.com/yu1sh/omarchy-camera-effects).

## Supported hardware

| | |
| --- | --- |
| Tested | Dell XPS 14 9440 (Meteor Lake IPU6 `8086:7d19`, sensor OV02C10 / `OVTI02C1`) |
| Tested with | Omarchy 4.6.3, `linux-omarchy` 7.3.11 |
| Other computers | Not supported. Those with the same processor and sensor may work with `./install.sh --force`, but the colours depend on the camera module, and the picture is always rotated by 180° because that is how the XPS sensor is mounted. |

## Install

```sh
git clone https://github.com/yu1sh/omarchy-ipu6-camera
cd omarchy-ipu6-camera
./install.sh
```

The script checks the hardware, builds the packages on your computer (several minutes; it compiles
Rust and C++ code), and asks for your password to install them. Close your browser first. Then
restart the computer and choose **Omarchy Broadcast** as the camera in your apps.

Chrome and Chromium find the camera through PipeWire. Add `WebRtcPipeWireCamera` to the
`--enable-features=` list in `~/.config/chrome-flags.conf` or `~/.config/chromium-flags.conf`, or
add this line if there is no such list, then restart the browser:

```
--enable-features=WebRtcPipeWireCamera
```

To update, run `git pull` and `./install.sh` again. To remove everything, run `./uninstall.sh`.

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

## What gets installed

| Package | Contents |
| --- | --- |
| `intel-ipu6-camera-ov02c10` | Intel's image processor driver (DKMS), camera HAL, GStreamer source and tuning for OV02C10, plus udev and module settings |
| `omarchy-broadcast-git` | The virtual camera daemon, with a patch that reads the IPU6 camera directly |
| `omarchy-broadcast-onnx-git` | Its background cut-out module |
| `omarchy-broadcast-face-effects` | Eye contact and auto-framing, written here on top of icontact. It does not need the IPU6 packages, only omarchy-broadcast with its video in system memory |
| `omarchy-onnx-model-mediapipe-landscape` | The model that finds the person in the picture |

In your home directory the script adds `omarchy-broadcast/config.toml` (only if you have none), a
WirePlumber rule and a systemd drop-in, all under `~/.config`.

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
- Linux 7.4 changed the internals the driver depends on. The driver is adapted and builds for 7.4,
  but no camera has been tested on it yet. It is not built for later kernels, where the camera stays off
  until this repository is updated.
- `intel-ipu6-camera-ov02c10` 1.0.0-5 and older also build on Linux 7.4, but do not match it and could
  make the computer unstable. Update to 1.0.0-6 or newer before you move to 7.4.
- Versions of the Intel sources and of omarchy-broadcast are pinned. Updates arrive only here.
- While these packages are installed, other programs cannot use the camera through libcamera.

## Troubleshooting

```sh
omarchy-broadcast status                             # the last error
journalctl --user -u omarchy-broadcastd -b           # the daemon's log
dkms status intel-ipu6-psys                          # must say "installed" for your kernel
cat /sys/class/video4linux/video60/name              # must say "Omarchy Broadcast"
```

If an app lists no camera, check that it can use PipeWire cameras, and restart it.

## Licences

The scripts, settings and recipes written here are MIT ([LICENSE](LICENSE)). The patches are under
the licence of the code they change: Apache-2.0 for the HAL, LGPL-2.1 for `icamerasrc`, and
MIT OR Apache-2.0 for omarchy-broadcast. `psys.mk` is GPL-2.0-only. The recipe
`packages/omarchy-broadcast-ipu6/PKGBUILD` is a modified copy of the upstream one
([notice](LICENSES/omarchy-broadcast-MIT)).

The face effects package links icontact (MIT OR Apache-2.0) and contains two Google MediaPipe models
(Apache-2.0); it installs their notices.

This repository contains no Intel, Dell or NVIDIA binaries. The recipes download Intel's libraries
from [Intel's repository](https://github.com/intel/ipu6-camera-bins), under Intel's own licence. Do
not redistribute the built package without reading that licence.

This is an independent project, not affiliated with Intel, Dell or Omarchy.
