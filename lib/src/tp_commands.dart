// Command builders for the Skydroid C1x gimbal cameras (C10/C11/C12/C13/C14).
//
// Every encoding here is lifted from Skydroid RCSDK v1.9.2
// (SkydroidGimbalControlCore / TopCameraCore). Where the SDK and the community
// C12 toolkit disagree, the SDK wins; where hardware behaviour is still
// unverified on the C14 it is called out on the builder.

import 'tp_frame.dart';

/// Gimbal commands are addressed to the gimbal module.
const String _gimbal = 'UG';

/// Camera commands are addressed to the camera module.
const String _camera = 'UD';

/// SDK speed scale: the wire byte is `deg/s / 0.5`, clamped to ±127, so the
/// usable range is ±63.5 °/s.
const double gimbalSpeedStepDegS = 0.5;

/// Largest speed the protocol can express, in °/s.
const double gimbalMaxSpeedDegS = 127 * gimbalSpeedStepDegS;

/// Angle commands are clamped by the SDK to ±90.00°.
const double gimbalMaxAngleDeg = 90;

String _hex(int value, int digits) =>
    value.toRadixString(16).toUpperCase().padLeft(digits, '0');

/// Signed speed byte: `(degS / 0.5)` truncated, clamped to ±127, two's
/// complement hex.
String speedByte(double degS) {
  final raw = (degS / gimbalSpeedStepDegS).truncate().clamp(-127, 127);
  return _hex(raw & 0xFF, 2);
}

/// Signed angle word: `deg * 100` truncated, clamped to ±9000, two's
/// complement hex (0.01° resolution).
String angleWord(double deg) {
  final raw = (deg * 100).truncate().clamp(-9000, 9000);
  return _hex(raw & 0xFFFF, 4);
}

/// The SDK appends a fixed `10` after every angle word in GAP/GAY/GAR/GAM.
const String _angleSuffix = '10';

/// Gimbal one-key presets (`PTZ`). Only the codes verified on hardware are
/// exposed; the SDK defines 00–14.
enum GimbalPreset {
  stop('00'),
  center('05');

  const GimbalPreset(this.code);
  final String code;
}

/// Which visible-light lens the C14 uses. The zoom factor (0–150) tracks the
/// lens: below 70 is the wide lens, 70 and above the telephoto lens.
enum CameraLens {
  wide('0D'),
  tele('0C');

  const CameraLens(this.code);
  final String code;
}

/// Builders for every command the station uses.
abstract final class TpCommands {
  // ── Gimbal: speed control ─────────────────────────────────────

  /// Pitch at [degS] °/s, positive = up. The gimbal stops shortly after the
  /// last speed command, so callers re-send while the motion is held.
  static TpFrame pitchSpeed(double degS) => TpFrame(
    address: _gimbal,
    isWrite: true,
    command: 'GSP',
    data: speedByte(degS),
  );

  /// Yaw at [degS] °/s, positive = right.
  static TpFrame yawSpeed(double degS) => TpFrame(
    address: _gimbal,
    isWrite: true,
    command: 'GSY',
    data: speedByte(degS),
  );

  /// Yaw and pitch speed together (gimbal firmware 0.5+). Data is the yaw
  /// byte followed by the pitch byte.
  static TpFrame yawPitchSpeed(double yawDegS, double pitchDegS) => TpFrame(
    address: _gimbal,
    isWrite: true,
    command: 'GSM',
    data: speedByte(yawDegS) + speedByte(pitchDegS),
  );

  // ── Gimbal: angle control ─────────────────────────────────────

  /// Absolute pitch in degrees (±90), positive = up.
  static TpFrame gotoPitch(double deg) => TpFrame(
    address: _gimbal,
    isWrite: true,
    command: 'GAP',
    data: angleWord(deg) + _angleSuffix,
  );

  /// Absolute yaw in degrees (±90). Sent as the SDK sends it; the community
  /// C12 toolkit found a positive raw value turns LEFT, so check the sign on
  /// the C14 before relying on it.
  static TpFrame gotoYaw(double deg) => TpFrame(
    address: _gimbal,
    isWrite: true,
    command: 'GAY',
    data: angleWord(deg) + _angleSuffix,
  );

  /// Absolute yaw and pitch together: yaw word, `10`, pitch word, `10`.
  static TpFrame gotoYawPitch(double yawDeg, double pitchDeg) => TpFrame(
    address: _gimbal,
    isWrite: true,
    command: 'GAM',
    data: angleWord(yawDeg) + _angleSuffix + angleWord(pitchDeg) + _angleSuffix,
  );

  /// One-key preset, e.g. recentre.
  static TpFrame preset(GimbalPreset preset) => TpFrame(
    address: _gimbal,
    isWrite: true,
    command: 'PTZ',
    data: preset.code,
  );

  /// Ask the gimbal to push `GAC` attitude frames at [rateHz] (0 = off).
  /// The C14 Pro on firmware 0.1.7 has not answered this; kept so a firmware
  /// that does support it lights up the attitude readout automatically.
  static TpFrame attitudePush(int rateHz) => TpFrame(
    address: _gimbal,
    isWrite: true,
    command: 'GAA',
    data: _hex(rateHz.clamp(0, 100), 2),
  );

  // ── Camera ────────────────────────────────────────────────────

  static TpFrame versionQuery() => const TpFrame(
    address: _camera,
    isWrite: false,
    command: 'VER',
    data: '00',
  );

  static TpFrame modelQuery() => const TpFrame(
    address: _camera,
    isWrite: false,
    command: 'MOD',
    data: '00',
  );

  /// One zoom step in (`0A`) or out (`0B`).
  static TpFrame zoomStep({required bool zoomIn}) => TpFrame(
    address: _camera,
    isWrite: true,
    command: 'DZM',
    data: zoomIn ? '0A' : '0B',
  );

  /// Switch the visible-light lens (C14 only).
  static TpFrame selectLens(CameraLens lens) =>
      TpFrame(address: _camera, isWrite: true, command: 'DZM', data: lens.code);

  static TpFrame zoomQuery() => const TpFrame(
    address: _camera,
    isWrite: false,
    command: 'DZM',
    data: '00',
  );

  static TpFrame takePhoto() => const TpFrame(
    address: _camera,
    isWrite: true,
    command: 'CAP',
    data: '01',
  );

  static TpFrame record({required bool start}) => TpFrame(
    address: _camera,
    isWrite: true,
    command: 'REC',
    data: start ? '01' : '00',
  );

  static TpFrame recordQuery() => const TpFrame(
    address: _camera,
    isWrite: false,
    command: 'REC',
    data: '00',
  );

  static TpFrame sdCardQuery() => const TpFrame(
    address: _camera,
    isWrite: false,
    command: 'SDC',
    data: '01',
  );

  /// Laser range read (C13/C14).
  static TpFrame rangeQuery() => const TpFrame(
    address: _camera,
    isWrite: false,
    command: 'SLR',
    data: '00',
  );
}
