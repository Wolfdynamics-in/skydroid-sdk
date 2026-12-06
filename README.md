# skydroid_sdk

Dart package for controlling Skydroid gimbal cameras over their `#TP` UDP protocol: gimbal speed and
angle, centring, zoom, lens switching, photo, recording, SD card and laser range.

It is pure Dart with no dependencies. It works in any Dart or Flutter app on Windows, Linux, macOS,
Android or iOS, but not on the web, because browsers can't send UDP.

```dart
import 'package:skydroid_sdk/skydroid_sdk.dart';

final camera = SkydroidCamera(); // 192.168.144.108, UDP 5000
if (await camera.connect()) {
  print('${camera.model} firmware ${camera.firmwareVersion}');
  camera.setGimbalAngle(pitch: -45);
  camera.takePhoto();
}
await camera.disconnect();
```

## Supported cameras

Skydroid uses one control protocol across most of its gimbal cameras. Its Android SDK (RCSDK
v1.9.2) has a single generic class for them and lists, per command, which models support it.

- **Same protocol, same address (UDP `192.168.144.108:5000`):** C10 Pro, C11, C12, C13, C14,
  C01 / C01 Pro, the newer three-body network camera, and the single/dual-axis network cameras.
- **Not supported by this package:** C10 (same commands, but over TCP), C20 (its own ports, over
  TCP), and the serial-port versions of the three-body camera and dual-axis gimbal.

**Only the C14 Pro (camera firmware 0.1.7) has been tested**, through a SIYI MK15 and a Skydroid G12
hotspot. Support for the other models comes from Skydroid's SDK; see the table under
[Commands](#commands).

## Install

Add it as a git dependency, pinned to a commit:

```yaml
dependencies:
  skydroid_sdk:
    git:
      url: https://github.com/Wolfdynamics-in/skydroid-sdk.git
      ref: <commit sha>
```

The repository is private, so `dart pub get` needs read access to it through your git client, for
example the GitHub CLI credential helper (`gh auth setup-git`) or a personal access token. For local
work, use `path: ../skydroid-sdk` instead.

**Android:** a Flutter app needs `<uses-permission android:name="android.permission.INTERNET"/>`
in `android/app/src/main/AndroidManifest.xml`. Debug builds get it automatically and release
builds don't, so without it a release build can't reach the camera.

## Network setup

The camera sits at `192.168.144.108` on the air link's network. A computer reaches it by joining the
ground unit's Wi-Fi hotspot (SIYI MK15 or Skydroid G12, which gives addresses in
`192.168.43.0/24`). The ground unit then forwards traffic to the `192.168.144.0/24` network.

If `dart run example/probe.dart` gets no reply, the computer is probably sending that traffic
somewhere else. This happens when it also has another network, such as phone tethering or Ethernet.
Add a route through the hotspot:

```sh
# Linux
sudo ip route add 192.168.144.0/24 via 192.168.43.1
```

```bat
:: Windows (administrator prompt)
route add 192.168.144.0 mask 255.255.255.0 192.168.43.1
```

## Usage

### Connecting

```dart
final camera = SkydroidCamera(host: '192.168.144.108'); // the default
final ok = await camera.connect(timeout: const Duration(seconds: 5));

camera.statusChanges.listen((s) {
  // s.state: stopped / connecting / connected / lost
  // s.model, s.version, s.localPort, s.error
});

await camera.disconnect();
```

- `connect()` opens a UDP socket on local port 5000 and returns `true` once the camera replies, or
  `false` after the timeout. The link keeps polling every 2 s either way, so `statusChanges` shows
  when the camera comes up or goes quiet (`lost` after 5 s of silence).
- If local port 5000 is taken, it falls back to any free port. The camera replies to whichever port
  sent the command.
- Commands are fire-and-forget and are ignored while disconnected. The `get…` methods,
  `isRecording()` and `measureRange()` return `null` if the camera doesn't answer within 800 ms.
- One object is one session. To reconnect after `disconnect()`, create a new `SkydroidCamera`.

### Commands

| Method | What it does | Models (per Skydroid SDK) | Checked on C14 Pro |
|---|---|---|---|
| `moveGimbal(pitchSpeed:, yawSpeed:)` | Constant speed in °/s (±63.5), up and right positive. Re-sent every 50 ms until stopped. | C10 Pro, C11, C12, C13, C14 ¹ | ✅ |
| `stopGimbal()` | Stops `moveGimbal`. | same | ✅ |
| `setGimbalAngle(pitch:, yaw:)` | Absolute angle in degrees (±90). Leave an axis `null` to keep it. | C10 Pro, C11, C12, C13, C14 | ✅ pitch ² |
| `centerGimbal()` | Forward and level. | C10 Pro, C11, C12, C13, C14, C01 | ✅ |
| `requestGimbalAttitude(rateHz:)` + `gimbalAttitude` | Live yaw/pitch/roll reports. | C10 Pro, C11, C12, C13, C14 | ✘ no reply on fw 0.1.7 |
| `zoomIn()` / `zoomOut()` | One zoom step. | C11, C12, C13, C14 | ✅ |
| `startZoomIn()` / `startZoomOut()` / `stopZoom()` | Keep stepping, e.g. while a button is held. | C11, C12, C13, C14 | ✅ |
| `getZoom()` | Zoom factor: C14 0–150 (≥ 70 is telephoto), C11 0–90, C12/C13 0–67. | C11, C12, C13, C14 | ◐ |
| `setLens(CameraLens.wide / .tele)` | Switch the visible-light lens. | C14 | ✅ |
| `takePhoto()` | Photo to the SD card. | C10 Pro, C11, C12, C13, C14 | ✅ |
| `startRecording()` / `stopRecording()` | Video to the SD card. | C10 Pro, C11, C12, C13, C14 | ○ |
| `isRecording()` | Recording state. | C10 Pro, C11, C12, C13, C14 | ◐ |
| `getSdCard()` | Free and total MB; both 0 means no card. | C11, C12, C13, C14 | ◐ |
| `measureRange()` | One laser rangefinder reading. | C13, C14 | ◐ ³ |
| `model` / `firmwareVersion` | Filled in by the link's polling. | model: C10 Pro (fw 0.2.7+), C11–C14; firmware: C12–C14 | ✅ |

✅ sent to a C14 Pro and the effect or reply checked · ◐ the camera answered, but the meaning of the
value is partly assumed · ○ encoding from Skydroid's SDK, not yet tried on hardware · ✘ tried, no
response

¹ When both axes move at once, one combined command is sent, which needs gimbal firmware 0.5 or
later. On older firmware, move one axis at a time.
² Pitch moves and holds. The yaw sign is sent as Skydroid's SDK sends it, but a community C12
project found positive yaw turns *left*. Check your unit before relying on it.
³ `RangeReading.raw` is the camera's value. `.metres` assumes decimetres, which hasn't been checked
against a known distance (the rangefinder's minimum is 5 m).

A camera should ignore commands it doesn't support, and unanswered reads return `null`. This hasn't
been tried on a model other than the C14 Pro.

## Things to know

- **Speed commands expire.** The gimbal stops a few tens of ms after the last speed command, so
  `moveGimbal` keeps re-sending. If the app freezes, the gimbal stops by itself. `stopGimbal()` also
  sends an explicit zero.
- **Commands are paced** at least 40 ms apart, as the protocol requires. A held speed or zoom
  replaces its own queued frame instead of building a backlog.
- **Replies can arrive many times.** Over the MK15 link every reply came back up to 16 times. Reads
  use the first copy.
- **Video is separate.** This package does not handle video. The C14 streams RTSP at
  `rtsp://192.168.144.108:554/stream=1` (H.265, 1280×720, 25 fps). The C14 manual gives the thermal
  stream as `rtsp://192.168.144.108:555/stream=2`, which hasn't been tested. Play these with any
  RTSP player, for example `media_kit` in Flutter.

## Low-level protocol

`package:skydroid_sdk/protocol.dart` exposes the layers underneath:

- `TpFrame`: encode and decode `#TP` frames.
- `TpCommands`: builders for every command above.
- `TpReplies`: typed reply readers.
- `SkydroidClient`: the UDP transport, with pacing, heartbeat and request/reply matching.
- `SkydroidGimbal` and `SkydroidCameraControl`: the controllers.

`SkydroidCamera.client` gives you the transport of a high-level object:

```dart
import 'package:skydroid_sdk/protocol.dart';

camera.client.send(TpCommands.gotoYawPitch(30, -20));
final reply = await camera.client.request(TpCommands.zoomQuery());
```

Frame format: `#TP` + address (`UG` gimbal, `UD` camera) + data length (1 hex digit) + `r`/`w` +
3-letter command + data + checksum (byte sum mod 256, 2 hex digits). For example, `#TPUD2wCAP013E`
takes a photo.

## Development

```sh
dart pub get
dart analyze
dart test                                  # runs against a fake camera on localhost
dart run example/probe.dart [camera-ip]    # read-only check against a real camera
dart run example/example.dart [camera-ip]  # moves the gimbal and takes a photo
```

## Sources

- Skydroid RCSDK v1.9.2 (Android), `gitee.com/skydroid/rcsdk-demo`. The README's generic
  gimbal-camera section (通用云台相机控制) gives the model list and per-command support. Frame
  encodings come from the SDK's `SkydroidGimbalControlCore` and `TopCameraCore` classes.
- Replies captured from a C14 Pro (camera firmware 0.1.7), September–October 2026.
- `github.com/CinarSamet/skydroid-c12-toolkit` (community, MIT): the speed-refresh behaviour and the
  attitude reply format, observed on a C12.
