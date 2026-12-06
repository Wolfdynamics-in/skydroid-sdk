import 'dart:io';

import 'package:skydroid_sdk/protocol.dart';

/// A fake camera on localhost that answers reads with replies captured from a
/// real C14 Pro (firmware 0.1.7) and records everything it receives.
class FakeCamera {
  late RawDatagramSocket socket;
  final received = <String>[];
  final receivedAt = <Duration>[];
  final _clock = Stopwatch()..start();
  bool silent = false;

  static const replies = {
    'VER': '#tpDU5rVER0.1.728',
    'MOD': '#tpDU6rMODC14PROC1',
    'REC': '#TPDU2rREC003E',
    'DZM': '#TPDU1rDZM004E',
    'SDC': '#tpDUArSDC076D3076D85A',
    'SLR': '#TPDU2rSLR0012B8',
  };

  int get port => socket.port;

  Future<void> start() async {
    socket = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    socket.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = socket.receive();
      if (d == null) return;
      for (final f in TpFrame.decodeDatagram(d.data)) {
        received.add(f.encodeString());
        receivedAt.add(_clock.elapsed);
        final reply = f.isWrite ? null : replies[f.command];
        if (reply != null && !silent) {
          // Like the MK15 link: every reply arrives several times.
          for (var i = 0; i < 3; i++) {
            socket.send(reply.codeUnits, d.address, d.port);
          }
        }
      }
    });
  }

  /// Frames received for [command], e.g. `GSP`, in arrival order.
  List<String> framesFor(String command) =>
      received.where((s) => s.substring(7, 10) == command).toList();

  void close() => socket.close();
}
