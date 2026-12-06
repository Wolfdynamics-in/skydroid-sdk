// Skydroid "#TP" frame codec.
//
// Wire format (ASCII over UDP), taken from Skydroid RCSDK v1.9.2 and checked
// against a live C14 Pro (firmware 0.1.7):
//
//   #TP <addr:2> <len:1 hex> <r|w> <cmd:3> <data> <checksum:2 hex>
//
// - Requests start with `#TP`; replies start with `#TP` or `#tp`.
// - `addr` is destination + source module: `UG` = to the gimbal, `UD` = to the
//   camera. Replies swap it (`GU`, `DU`).
// - `checksum` is the sum of every preceding byte, mod 256, as uppercase hex.
// - The length digit is NOT trustworthy in replies: the C14 answers a laser
//   range read with `#TPDU2rSLR0012B8` (declares 2 data chars, carries 4).
//   [TpFrame.decode] therefore takes the data as everything between the
//   10-character header and the checksum, and validates the checksum instead.

import 'dart:convert';

/// Mod-256 byte sum of [s] as two uppercase hex digits.
String tpChecksum(String s) {
  var sum = 0;
  for (final unit in s.codeUnits) {
    sum += unit;
  }
  return _hex(sum & 0xFF, 2);
}

String _hex(int value, int digits) =>
    value.toRadixString(16).toUpperCase().padLeft(digits, '0');

/// One `#TP` protocol frame (request or reply).
class TpFrame {
  const TpFrame({
    required this.address,
    required this.isWrite,
    required this.command,
    this.data = '',
  }) : assert(address.length == 2),
       assert(command.length == 3),
       assert(data.length <= 15);

  /// Module routing, e.g. `UG` (to gimbal), `UD` (to camera), `DU` (reply).
  final String address;

  /// `w` (write/set) when true, `r` (read/get) when false.
  final bool isWrite;

  /// Three-letter command code, e.g. `GAP`, `DZM`.
  final String command;

  /// Command payload (ASCII, usually hex digits).
  final String data;

  /// Header length before the data: `#TP` + addr + len + r/w + cmd.
  static const int headerLength = 10;

  /// The frame as an ASCII string, checksum included.
  String encodeString() {
    final body =
        '#TP$address${_hex(data.length, 1)}'
        '${isWrite ? 'w' : 'r'}$command$data';
    return body + tpChecksum(body);
  }

  /// The frame as bytes, ready for a UDP datagram.
  List<int> encode() => ascii.encode(encodeString());

  /// Decodes a single frame. Returns null for anything that is not a
  /// well-formed `#TP`/`#tp` frame with a valid checksum.
  static TpFrame? decodeString(String s) {
    if (s.length < headerLength + 2) return null;
    final prefix = s.substring(0, 3);
    if (prefix != '#TP' && prefix != '#tp') return null;
    final body = s.substring(0, s.length - 2);
    if (tpChecksum(body) != s.substring(s.length - 2).toUpperCase()) {
      return null;
    }
    final rw = s[6];
    if (rw != 'r' && rw != 'w') return null;
    return TpFrame(
      address: s.substring(3, 5),
      isWrite: rw == 'w',
      command: s.substring(7, 10),
      data: body.substring(headerLength),
    );
  }

  /// Decodes every frame in a datagram. A datagram normally carries one frame,
  /// but frames are split on their `#TP`/`#tp` prefix to be safe.
  static List<TpFrame> decodeDatagram(List<int> bytes) {
    final text = ascii.decode(bytes, allowInvalid: true);
    final starts = <int>[];
    for (var i = 0; i + 3 <= text.length; i++) {
      final p = text.substring(i, i + 3);
      if (p == '#TP' || p == '#tp') starts.add(i);
    }
    final frames = <TpFrame>[];
    for (var k = 0; k < starts.length; k++) {
      final end = k + 1 < starts.length ? starts[k + 1] : text.length;
      final frame = decodeString(text.substring(starts[k], end).trim());
      if (frame != null) frames.add(frame);
    }
    return frames;
  }

  @override
  String toString() => encodeString();

  @override
  bool operator ==(Object other) =>
      other is TpFrame &&
      other.address == address &&
      other.isWrite == isWrite &&
      other.command == command &&
      other.data == data;

  @override
  int get hashCode => Object.hash(address, isWrite, command, data);
}
