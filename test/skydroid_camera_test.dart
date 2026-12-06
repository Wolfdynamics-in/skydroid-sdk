import 'package:skydroid_sdk/skydroid_sdk.dart';
import 'package:test/test.dart';

import 'fake_camera.dart';

Future<void> settle([int ms = 300]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  late FakeCamera fake;
  late SkydroidCamera camera;

  setUp(() async {
    fake = FakeCamera();
    await fake.start();
    camera = SkydroidCamera(host: '127.0.0.1', port: fake.port, localPort: 0);
  });

  tearDown(() async {
    await camera.disconnect();
    fake.close();
  });

  group('connection', () {
    test('connect returns true and learns model and firmware', () async {
      expect(await camera.connect(), isTrue);
      expect(camera.isConnected, isTrue);
      expect(camera.model, 'C14PRO');
      expect(camera.firmwareVersion, '0.1.7');
    });

    test('connect returns false when the camera is silent', () async {
      fake.silent = true;
      expect(
        await camera.connect(timeout: const Duration(milliseconds: 300)),
        isFalse,
      );
      expect(camera.isConnected, isFalse);
    });

    test('a disconnected camera cannot reconnect', () async {
      await camera.connect();
      await camera.disconnect();
      expect(camera.status.state, SkydroidLinkState.stopped);
      expect(camera.connect, throwsStateError);
    });

    test('commands before connect are ignored', () async {
      camera.takePhoto();
      camera.moveGimbal(pitchSpeed: 10);
      camera.stopGimbal();
      await settle(150);
      expect(fake.received, isEmpty);
    });
  });

  group('camera commands', () {
    setUp(() => camera.connect());

    test('photo and recording', () async {
      camera.takePhoto();
      camera.startRecording();
      camera.stopRecording();
      await settle();
      expect(fake.framesFor('CAP'), ['#TPUD2wCAP013E']);
      expect(fake.framesFor('REC'), ['#TPUD2wREC0144', '#TPUD2wREC0043']);
    });

    test('zoom steps and lens', () async {
      camera.zoomIn();
      camera.zoomOut();
      camera.setLens(CameraLens.tele);
      camera.setLens(CameraLens.wide);
      await settle();
      expect(fake.framesFor('DZM').where((f) => f[6] == 'w'), [
        '#TPUD2wDZM0A65',
        '#TPUD2wDZM0B66',
        '#TPUD2wDZM0C67',
        '#TPUD2wDZM0D68',
      ]);
    });

    test('continuous zoom repeats until stopped', () async {
      camera.startZoomIn();
      await settle(400);
      camera.stopZoom();
      final sent = fake.framesFor('DZM').length;
      expect(sent, greaterThanOrEqualTo(2));
      await settle(300);
      expect(fake.framesFor('DZM').length, sent);
    });

    test('reads decode replies captured from a C14 Pro', () async {
      expect(await camera.getZoom(), 0);
      expect(await camera.isRecording(), isFalse);
      final sd = await camera.getSdCard();
      expect(sd?.remainingMb, 30419);
      expect(sd?.totalMb, 30424);
      expect((await camera.measureRange())?.raw, 18);
    });

    test('reads return null when the camera stops answering', () async {
      fake.silent = true;
      expect(await camera.isRecording(), isNull);
    });
  });

  group('gimbal commands', () {
    setUp(() => camera.connect());

    test('angle sends pitch and yaw as deg*100 words', () async {
      camera.setGimbalAngle(pitch: -45, yaw: 30);
      await settle();
      expect(fake.framesFor('GAP').single, startsWith('#TPUG6wGAPEE6C10'));
      expect(fake.framesFor('GAY').single, startsWith('#TPUG6wGAY0BB810'));
    });

    test('angle with one axis leaves the other alone', () async {
      camera.setGimbalAngle(pitch: -90);
      await settle();
      expect(fake.framesFor('GAP'), hasLength(1));
      expect(fake.framesFor('GAY'), isEmpty);
    });

    test('centre sends preset 05', () async {
      camera.centerGimbal();
      await settle();
      expect(fake.framesFor('PTZ'), ['#TPUG2wPTZ056F']);
    });

    test('speed is refreshed while held and zeroed on stop', () async {
      camera.moveGimbal(pitchSpeed: 10);
      await settle();
      camera.moveGimbal(pitchSpeed: 10, yawSpeed: -5);
      await settle(200);
      camera.stopGimbal();
      await settle(150);
      expect(
        fake.framesFor('GSP').where((f) => f.startsWith('#TPUG2wGSP14')),
        hasLength(greaterThanOrEqualTo(4)),
      );
      // Both axes moving: one combined frame, yaw byte (-10 = F6) first.
      expect(fake.framesFor('GSM'), isNotEmpty);
      expect(fake.framesFor('GSM').first, startsWith('#TPUG4wGSMF614'));
      expect(fake.framesFor('GSP').last, startsWith('#TPUG2wGSP00'));
      expect(fake.framesFor('GSY').last, startsWith('#TPUG2wGSY00'));
    });

    test('an angle command cancels a held speed', () async {
      camera.moveGimbal(yawSpeed: 20);
      await settle(150);
      camera.setGimbalAngle(pitch: 0);
      await settle(150);
      final afterAngle = fake.received.length;
      await settle(200);
      expect(fake.framesFor('GSY').last, startsWith('#TPUG2wGSY00'));
      // Only heartbeats may follow; no more speed frames.
      expect(
        fake.received.skip(afterAngle).where((f) => f.contains('wGS')),
        isEmpty,
      );
    });
  });
}
