/// Control a Skydroid gimbal camera over the `#TP` UDP protocol.
///
/// Everything an app needs is on [SkydroidCamera]:
///
/// ```dart
/// final camera = SkydroidCamera(); // 192.168.144.108:5000
/// if (await camera.connect()) {
///   camera.takePhoto();
///   camera.setGimbalAngle(pitch: -45);
/// }
/// await camera.disconnect();
/// ```
///
/// The wire-level pieces (frame codec, command builders, transport) are in
/// `package:skydroid_sdk/protocol.dart` for anyone who needs them.
library;

export 'src/skydroid_camera.dart' show SkydroidCamera;
export 'src/skydroid_client.dart' show SkydroidLinkState, SkydroidLinkStatus;
export 'src/tp_commands.dart' show CameraLens;
export 'src/tp_replies.dart' show GimbalAttitude, RangeReading, SdCardCapacity;
