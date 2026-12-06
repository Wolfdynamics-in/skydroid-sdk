// Gimbal control over `#TP`, shaped like Gopalan GCS's GimbalManager
// (setPitchYawRate / pitchStart / pitchStop / yawStart / yawStop / stop /
// recenter) so it can back the same cockpit widgets later.
//
// Speed commands must be refreshed: the community C12 toolkit found the
// firmware stops the motor a few tens of ms after the last speed command
// unless it is re-sent at ~20 Hz. QGC-style 4 Hz re-sends (fine for MAVLink)
// would stutter here, hence the 50 ms default.

import 'dart:async';

import 'skydroid_client.dart';
import 'tp_commands.dart';
import 'tp_replies.dart';

class SkydroidGimbal {
  SkydroidGimbal(
    this._client, {
    this.rateInterval = const Duration(milliseconds: 50),
  }) {
    _frameSub = _client.frames.listen((frame) {
      final attitude = TpReplies.attitude(frame);
      if (attitude != null && !_attitude.isClosed) _attitude.add(attitude);
    });
  }

  final SkydroidClient _client;

  /// Re-send cadence while a speed is held.
  final Duration rateInterval;

  double _pitchDegS = 0;
  double _yawDegS = 0;
  Timer? _rateTimer;
  late final StreamSubscription<Object?> _frameSub;
  final _attitude = StreamController<GimbalAttitude>.broadcast();

  /// Attitude pushed by the gimbal (`GAC`), if the firmware sends it. See
  /// [requestAttitude].
  Stream<GimbalAttitude> get attitudeStream => _attitude.stream;

  double get pitchRateDegS => _pitchDegS;
  double get yawRateDegS => _yawDegS;

  /// Move at the given speeds (°/s; pitch positive = up, yaw positive =
  /// right) until changed. Zero on both axes stops the gimbal.
  void setPitchYawRate(double pitchDegS, double yawDegS) {
    final wasPitching = _pitchDegS != 0;
    final wasYawing = _yawDegS != 0;
    _pitchDegS = pitchDegS.clamp(-gimbalMaxSpeedDegS, gimbalMaxSpeedDegS);
    _yawDegS = yawDegS.clamp(-gimbalMaxSpeedDegS, gimbalMaxSpeedDegS);

    if (_pitchDegS == 0 && _yawDegS == 0) {
      _rateTimer?.cancel();
      _rateTimer = null;
      // Explicit zero for whichever axis was moving, so the stop does not
      // depend on the firmware's refresh timeout.
      if (wasPitching) {
        _client.send(TpCommands.pitchSpeed(0), replaceQueued: true);
      }
      if (wasYawing) _client.send(TpCommands.yawSpeed(0), replaceQueued: true);
      return;
    }
    _sendRate();
    _rateTimer ??= Timer.periodic(rateInterval, (_) => _sendRate());
  }

  void _sendRate() {
    if (_pitchDegS != 0 && _yawDegS != 0) {
      _client.send(
        TpCommands.yawPitchSpeed(_yawDegS, _pitchDegS),
        replaceQueued: true,
      );
    } else if (_pitchDegS != 0) {
      _client.send(TpCommands.pitchSpeed(_pitchDegS), replaceQueued: true);
    } else {
      _client.send(TpCommands.yawSpeed(_yawDegS), replaceQueued: true);
    }
  }

  void pitchStart(double rateDegS) => setPitchYawRate(rateDegS, _yawDegS);
  void pitchStop() => setPitchYawRate(0, _yawDegS);
  void yawStart(double rateDegS) => setPitchYawRate(_pitchDegS, rateDegS);
  void yawStop() => setPitchYawRate(_pitchDegS, 0);

  /// Stop both axes.
  void stop() => setPitchYawRate(0, 0);

  /// One-key recentre (`PTZ05`).
  void recenter() {
    stop();
    _client.send(TpCommands.preset(GimbalPreset.center));
  }

  /// Absolute pitch, degrees (±90), positive = up.
  void gotoPitch(double deg) => _client.send(TpCommands.gotoPitch(deg));

  /// Absolute yaw, degrees (±90). Sign convention unverified on the C14.
  void gotoYaw(double deg) => _client.send(TpCommands.gotoYaw(deg));

  /// Ask for `GAC` attitude frames at [rateHz]; 0 turns them off.
  void requestAttitude(int rateHz) =>
      _client.send(TpCommands.attitudePush(rateHz));

  Future<void> dispose() async {
    _rateTimer?.cancel();
    await _frameSub.cancel();
    await _attitude.close();
  }
}
