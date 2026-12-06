## 0.1.0

- First release as `skydroid_sdk`, split out of the camera station app's `skydroid_camera` package.
- New `SkydroidCamera` class with every camera and gimbal command as one top-level API.
- Low-level protocol moved to `package:skydroid_sdk/protocol.dart`.
- Link polling now sends both the version and model queries, so cameras that answer only one of
  them (C10 Pro, C11) still show as connected.
