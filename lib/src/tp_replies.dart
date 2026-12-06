// Typed readers for camera replies. Formats come from live C14 Pro replies
// (firmware 0.1.7), e.g. `#tpDU6rMODC14PROC1`, `#TPDU2rREC003E`,
// `#tpDUArSDC076D3076D85A`, `#TPDU2rSLR0012B8`.

import 'tp_frame.dart';

/// SD card space as reported by `SDC`: two 5-hex-digit values.
class SdCardCapacity {
  const SdCardCapacity({required this.remainingMb, required this.totalMb});

  /// Free space, in MB. Assumed to be the first value (it is the smaller).
  final int remainingMb;

  /// Card size, in MB. Both 0 means no card is inserted.
  final int totalMb;

  bool get isInserted => totalMb > 0;

  @override
  String toString() => 'SdCardCapacity($remainingMb / $totalMb MB)';
}

/// A laser rangefinder reading as reported by `SLR`.
class RangeReading {
  const RangeReading(this.raw);

  /// The value exactly as sent by the camera.
  final int raw;

  /// Distance in metres, ASSUMING the camera reports decimetres (fits the
  /// C14's ±0.25 m accuracy). Unverified: confirm against a known distance
  /// over 5 m (the rangefinder's minimum) before trusting it.
  double get metres => raw / 10;

  @override
  String toString() => 'RangeReading(raw: $raw)';
}

/// Gimbal attitude from a `GAC` frame, in degrees.
class GimbalAttitude {
  const GimbalAttitude({
    required this.yawDeg,
    required this.pitchDeg,
    required this.rollDeg,
  });

  final double yawDeg;
  final double pitchDeg;
  final double rollDeg;

  @override
  String toString() =>
      'GimbalAttitude(yaw: $yawDeg, pitch: $pitchDeg, roll: $rollDeg)';
}

int? _hexInt(String s) => s.isEmpty ? null : int.tryParse(s, radix: 16);

int _signed16(int v) => v >= 0x8000 ? v - 0x10000 : v;

/// Readers that turn a reply [TpFrame] into a typed value. Each returns null
/// when the frame is not the expected reply or its data is malformed.
abstract final class TpReplies {
  static String? version(TpFrame f) => f.command == 'VER' ? f.data : null;

  static String? model(TpFrame f) => f.command == 'MOD' ? f.data : null;

  /// Zoom factor (C14: 0–150). Read as hex, like every other numeric field.
  static int? zoom(TpFrame f) => f.command == 'DZM' ? _hexInt(f.data) : null;

  static bool? recording(TpFrame f) {
    if (f.command != 'REC') return null;
    final v = _hexInt(f.data);
    return v == null ? null : v != 0;
  }

  static SdCardCapacity? sdCard(TpFrame f) {
    if (f.command != 'SDC' || f.data.length != 10) return null;
    final remaining = _hexInt(f.data.substring(0, 5));
    final total = _hexInt(f.data.substring(5));
    if (remaining == null || total == null) return null;
    return SdCardCapacity(remainingMb: remaining, totalMb: total);
  }

  static RangeReading? range(TpFrame f) {
    if (f.command != 'SLR') return null;
    final v = _hexInt(f.data);
    return v == null ? null : RangeReading(v);
  }

  /// `GAC` data: yaw, pitch, roll as signed 16-bit hex words (deg × 100).
  static GimbalAttitude? attitude(TpFrame f) {
    if (f.command != 'GAC' || f.data.length < 12) return null;
    final words = [
      for (var i = 0; i < 12; i += 4) _hexInt(f.data.substring(i, i + 4)),
    ];
    if (words.contains(null)) return null;
    return GimbalAttitude(
      yawDeg: _signed16(words[0]!) / 100,
      pitchDeg: _signed16(words[1]!) / 100,
      rollDeg: _signed16(words[2]!) / 100,
    );
  }
}
