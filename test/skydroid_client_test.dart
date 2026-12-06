import 'dart:async';

import 'package:skydroid_sdk/protocol.dart';
import 'package:test/test.dart';

import 'fake_camera.dart';

void main() {
  late FakeCamera camera;
  late SkydroidClient client;

  setUp(() async {
    camera = FakeCamera();
    await camera.start();
    client = SkydroidClient(
      host: '127.0.0.1',
      port: camera.port,
      localPort: 0,
      heartbeatInterval: const Duration(milliseconds: 200),
      linkTimeout: const Duration(milliseconds: 600),
    );
  });

  tearDown(() async {
    await client.dispose();
    camera.close();
  });

  test('connects, then learns model and version', () async {
    await client.start();
    final connected = await client.status
        .firstWhere((s) => s.model != null && s.version != null)
        .timeout(const Duration(seconds: 2));
    expect(connected.state, SkydroidLinkState.connected);
    expect(connected.model, 'C14PRO');
    expect(connected.version, '0.1.7');
  });

  test('request resolves once despite duplicate replies', () async {
    await client.start();
    final control = SkydroidCameraControl(client);
    expect(await control.queryRecording(), isFalse);
    expect(await control.queryRecording(), isFalse);
  });

  test('request times out to null when the camera is silent', () async {
    camera.silent = true;
    await client.start();
    final reply = await client.request(
      TpCommands.recordQuery(),
      timeout: const Duration(milliseconds: 150),
    );
    expect(reply, isNull);
  });

  test('link goes lost when replies stop', () async {
    await client.start();
    await client.status
        .firstWhere((s) => s.state == SkydroidLinkState.connected)
        .timeout(const Duration(seconds: 2));
    camera.silent = true;
    final lost = await client.status
        .firstWhere((s) => s.state == SkydroidLinkState.lost)
        .timeout(const Duration(seconds: 3));
    expect(lost.state, SkydroidLinkState.lost);
  });

  test('sends are paced at least 40 ms apart', () async {
    await client.start();
    for (var i = 0; i < 5; i++) {
      client.send(TpCommands.takePhoto());
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final photos = <Duration>[
      for (var i = 0; i < camera.received.length; i++)
        if (camera.received[i].contains('CAP')) camera.receivedAt[i],
    ];
    expect(photos, hasLength(5));
    for (var i = 1; i < photos.length; i++) {
      expect(
        photos[i] - photos[i - 1],
        greaterThanOrEqualTo(const Duration(milliseconds: 35)),
      );
    }
  });

  test('held gimbal speed is refreshed, and zeroed on release', () async {
    await client.start();
    final gimbal = SkydroidGimbal(client);
    gimbal.pitchStart(10);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    gimbal.pitchStop();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final gsp = camera.received.where((s) => s.contains('GSP')).toList();
    expect(
      gsp.where((s) => s.startsWith('#TPUG2wGSP14')).length,
      greaterThanOrEqualTo(4),
    );
    expect(gsp.last.startsWith('#TPUG2wGSP00'), isTrue);
    await gimbal.dispose();
  });
}
