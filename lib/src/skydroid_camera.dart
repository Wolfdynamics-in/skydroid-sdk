// One-object API over the #TP transport, gimbal and camera controllers.

import 'dart:async';

import 'skydroid_camera_control.dart';
import 'skydroid_client.dart';
import 'skydroid_gimbal.dart';
import 'tp_commands.dart';
import 'tp_replies.dart';

/// A Skydroid gimbal camera on the network.
///
/// Create one, [connect], call commands, then [disconnect]. Commands are
/// fire-and-forget unless they return a [Future]; the `get…` and
/// `isRecording`/`measureRange` reads return null when the camera does not
/// answer in time. Commands sent before [connect] or after [disconnect] are
/// ignored.
///
/// One object is one session: after [disconnect], create a new
/// [SkydroidCamera] to connect again.
class SkydroidCamera {
  SkydroidCamera({
    this.host = '192.168.144.108',
    this.port = 5000,
    int localPort = 5000,
  }) : client = SkydroidClient(host: host, port: port, localPort: localPort) {
    _gimbal = SkydroidGimbal(client);
    _camera = SkydroidCameraControl(client);
  }

  /// Camera IP address. Skydroid cameras default to `192.168.144.108`.
  final String host;

  /// Camera control port (UDP). 5000 on every camera this package supports.
  final int port;

  /// The underlying transport, for sending raw frames built with
  /// `TpCommands` or `TpFrame` from `package:skydroid_sdk/protocol.dart`.
  final SkydroidClient client;

  late final SkydroidGimbal _gimbal;
  late final SkydroidCameraControl _camera;
  bool _disconnected = false;

  // ── Connection ────────────────────────────────────────────────

  /// Opens the UDP socket and waits for the camera to answer.
  ///
  /// Returns true once the camera replies (its [model] is usually known by
  /// then), false if it stays silent for [timeout]. Either way the link keeps
  /// polling the camera, so [statusChanges] reports it when it does come up.
  Future<bool> connect({Duration timeout = const Duration(seconds: 5)}) async {
    if (_disconnected) {
      throw StateError(
        'This SkydroidCamera was disconnected; create a new one.',
      );
    }
    await client.start();
    // start() leaves the link stopped when the host name cannot be resolved.
    if (client.currentStatus.state == SkydroidLinkState.stopped) return false;
    final up = await _waitForStatus(
      (s) => s.state == SkydroidLinkState.connected,
      timeout,
    );
    if (up) {
      await _waitForStatus(
        (s) => s.model != null,
        const Duration(milliseconds: 1500),
      );
    }
    return up;
  }

  Future<bool> _waitForStatus(
    bool Function(SkydroidLinkStatus) test,
    Duration timeout,
  ) async {
    if (test(client.currentStatus)) return true;
    try {
      await client.status.firstWhere(test).timeout(timeout);
      return true;
    } on TimeoutException {
      return false;
    } on StateError {
      return false; // status stream closed by disconnect()
    }
  }

  /// Stops the gimbal, closes the socket and releases timers. Idempotent.
  Future<void> disconnect() async {
    if (_disconnected) return;
    _disconnected = true;
    _gimbal.stop();
    _camera.dispose();
    await _gimbal.dispose();
    await client.dispose();
  }

  /// Current link state, model and firmware.
  SkydroidLinkStatus get status => client.currentStatus;

  /// Every change to [status].
  Stream<SkydroidLinkStatus> get statusChanges => client.status;

  /// True while the camera is answering.
  bool get isConnected => status.state == SkydroidLinkState.connected;

  /// Camera model as reported by the camera, e.g. `C14PRO`.
  String? get model => status.model;

  /// Camera firmware version, e.g. `0.1.7`.
  String? get firmwareVersion => status.version;

  // ── Gimbal ────────────────────────────────────────────────────

  /// Moves the gimbal at constant speed until [stopGimbal] or another call.
  ///
  /// Speeds are in °/s, up to ±63.5. Positive [pitchSpeed] tilts up,
  /// positive [yawSpeed] pans right. The camera stops on its own a few tens
  /// of ms after the last speed command, so this keeps re-sending every
  /// 50 ms while the speed is non-zero.
  void moveGimbal({double pitchSpeed = 0, double yawSpeed = 0}) =>
      _gimbal.setPitchYawRate(pitchSpeed, yawSpeed);

  /// Stops any [moveGimbal] motion.
  void stopGimbal() => _gimbal.stop();

  /// Turns the gimbal to an absolute angle, in degrees (±90).
  ///
  /// Positive [pitch] is up. Leave an axis null to keep it where it is.
  /// The sign of [yaw] is sent exactly as Skydroid's SDK sends it but has not
  /// been checked on hardware; see the README.
  void setGimbalAngle({double? pitch, double? yaw}) {
    _gimbal.stop();
    if (pitch != null) _gimbal.gotoPitch(pitch);
    if (yaw != null) _gimbal.gotoYaw(yaw);
  }

  /// Returns the gimbal to its centre (forward, level).
  void centerGimbal() => _gimbal.recenter();

  /// Asks the gimbal to report its attitude [rateHz] times a second on
  /// [gimbalAttitude]; 0 turns reporting off. The C14 Pro on firmware 0.1.7
  /// does not answer this.
  void requestGimbalAttitude({int rateHz = 10}) =>
      _gimbal.requestAttitude(rateHz);

  /// Attitude reports requested with [requestGimbalAttitude].
  Stream<GimbalAttitude> get gimbalAttitude => _gimbal.attitudeStream;

  // ── Zoom and lens ─────────────────────────────────────────────

  /// One zoom step in.
  void zoomIn() => _camera.zoomStep(zoomIn: true);

  /// One zoom step out.
  void zoomOut() => _camera.zoomStep(zoomIn: false);

  /// Keeps zooming in until [stopZoom], e.g. while a button is held.
  void startZoomIn() => _camera.startZoom(1);

  /// Keeps zooming out until [stopZoom].
  void startZoomOut() => _camera.startZoom(-1);

  /// Stops [startZoomIn] or [startZoomOut].
  void stopZoom() => _camera.stopZoom();

  /// Switches between the wide and telephoto lens (C14 only).
  void setLens(CameraLens lens) => _camera.selectLens(lens);

  /// Current zoom factor. Ranges: C14 0–150 (70 and above is the telephoto
  /// lens), C11 0–90, C12/C13 0–67.
  Future<int?> getZoom() => _camera.queryZoom();

  // ── Photo and video ───────────────────────────────────────────

  /// Takes a photo (saved to the camera's SD card).
  void takePhoto() => _camera.takePhoto();

  /// Starts recording to the SD card.
  void startRecording() => _camera.setRecording(true);

  /// Stops recording.
  void stopRecording() => _camera.setRecording(false);

  /// Whether the camera is recording.
  Future<bool?> isRecording() => _camera.queryRecording();

  // ── Status reads ──────────────────────────────────────────────

  /// SD card free and total space. Both 0 means no card.
  Future<SdCardCapacity?> getSdCard() => _camera.querySdCard();

  /// One laser rangefinder reading (C13, C14).
  Future<RangeReading?> measureRange() => _camera.queryRange();
}
