import 'package:skydroid_sdk/protocol.dart';
import 'package:test/test.dart';

/// Strip the two checksum characters from an encoded frame.
String body(TpFrame f) {
  final s = f.encodeString();
  return s.substring(0, s.length - 2);
}

void main() {
  group('checksum', () {
    test('matches frames the C14 Pro accepted on the wire', () {
      expect(TpCommands.versionQuery().encodeString(), '#TPUD2rVER0051');
      expect(TpCommands.attitudePush(10).encodeString(), '#TPUG2wGAA0A46');
    });
  });

  group('commands match Skydroid RCSDK v1.9.2 literals', () {
    // Each expectation is a string constant (or constant + encoded value)
    // taken from the SDK's SkydroidGimbalControlCore / TopCameraCore.
    test('gimbal presets and attitude push', () {
      expect(body(TpCommands.preset(GimbalPreset.center)), '#TPUG2wPTZ05');
      expect(body(TpCommands.preset(GimbalPreset.stop)), '#TPUG2wPTZ00');
      expect(body(TpCommands.attitudePush(0)), '#TPUG2wGAA00');
    });

    test('camera commands', () {
      expect(body(TpCommands.zoomStep(zoomIn: true)), '#TPUD2wDZM0A');
      expect(body(TpCommands.zoomStep(zoomIn: false)), '#TPUD2wDZM0B');
      expect(body(TpCommands.selectLens(CameraLens.tele)), '#TPUD2wDZM0C');
      expect(body(TpCommands.selectLens(CameraLens.wide)), '#TPUD2wDZM0D');
      expect(body(TpCommands.zoomQuery()), '#TPUD2rDZM00');
      expect(body(TpCommands.takePhoto()), '#TPUD2wCAP01');
      expect(body(TpCommands.record(start: true)), '#TPUD2wREC01');
      expect(body(TpCommands.record(start: false)), '#TPUD2wREC00');
      expect(body(TpCommands.recordQuery()), '#TPUD2rREC00');
      expect(body(TpCommands.sdCardQuery()), '#TPUD2rSDC01');
      expect(body(TpCommands.rangeQuery()), '#TPUD2rSLR00');
      expect(body(TpCommands.modelQuery()), '#TPUD2rMOD00');
    });
  });

  group('gimbal encoding', () {
    test('angle: deg*100 as int16 hex plus fixed 10 suffix', () {
      expect(body(TpCommands.gotoPitch(-15)), '#TPUG6wGAPFA2410');
      expect(body(TpCommands.gotoPitch(0)), '#TPUG6wGAP000010');
      expect(body(TpCommands.gotoYaw(30)), '#TPUG6wGAY0BB810');
    });

    test('angle clamps to +-90 deg', () {
      expect(body(TpCommands.gotoPitch(95)), '#TPUG6wGAP232810');
      expect(body(TpCommands.gotoPitch(-120)), '#TPUG6wGAPDCD810');
    });

    test('combined angle: yaw word, 10, pitch word, 10', () {
      expect(body(TpCommands.gotoYawPitch(30, -45)), '#TPUGCwGAM0BB810EE6C10');
    });

    test('speed: deg/s / 0.5 as signed byte, clamped to +-127', () {
      expect(body(TpCommands.pitchSpeed(10)), '#TPUG2wGSP14');
      expect(body(TpCommands.pitchSpeed(-10)), '#TPUG2wGSPEC');
      expect(body(TpCommands.yawSpeed(0.75)), '#TPUG2wGSY01');
      expect(body(TpCommands.yawSpeed(100)), '#TPUG2wGSY7F');
      expect(body(TpCommands.yawSpeed(-100)), '#TPUG2wGSY81');
    });

    test('combined speed: yaw byte then pitch byte', () {
      expect(body(TpCommands.yawPitchSpeed(10, -5)), '#TPUG4wGSM14F6');
    });
  });

  group('decoding replies captured from a C14 Pro (fw 0.1.7)', () {
    TpFrame decode(String s) => TpFrame.decodeString(s)!;

    test('identity', () {
      expect(TpReplies.version(decode('#tpDU5rVER0.1.728')), '0.1.7');
      expect(TpReplies.model(decode('#tpDU6rMODC14PROC1')), 'C14PRO');
    });

    test('zoom, recording, SD card', () {
      expect(TpReplies.zoom(decode('#TPDU1rDZM004E')), 0);
      expect(TpReplies.recording(decode('#TPDU2rREC003E')), isFalse);
      final sd = TpReplies.sdCard(decode('#tpDUArSDC076D3076D85A'))!;
      expect(sd.remainingMb, 30419);
      expect(sd.totalMb, 30424);
      expect(sd.isInserted, isTrue);
    });

    test('laser range ignores the wrong length digit', () {
      // Declares 2 data characters, carries 4.
      final f = decode('#TPDU2rSLR0012B8');
      expect(f.data, '0012');
      expect(TpReplies.range(f)!.raw, 18);
    });

    test('reply routing fields', () {
      final f = decode('#TPDU2rREC003E');
      expect(f.address, 'DU');
      expect(f.isWrite, isFalse);
      expect(f.command, 'REC');
    });

    test('bad checksum or prefix is rejected', () {
      expect(TpFrame.decodeString('#TPDU2rREC003F'), isNull);
      expect(TpFrame.decodeString('XXDU2rREC003E'), isNull);
      expect(TpFrame.decodeString('#TP'), isNull);
    });

    test('a datagram holding two frames yields both', () {
      final frames = TpFrame.decodeDatagram(
        '#tpDU5rVER0.1.728#TPDU2rREC003E'.codeUnits,
      );
      expect(frames.map((f) => f.command), ['VER', 'REC']);
    });
  });

  test('GAC attitude words are signed deg*100', () {
    final frame = TpFrame.decodeString(
      const TpFrame(
        address: 'GU',
        isWrite: false,
        command: 'GAC',
        data: 'FF9C07D00000',
      ).encodeString(),
    )!;
    final a = TpReplies.attitude(frame)!;
    expect(a.yawDeg, -1.0);
    expect(a.pitchDeg, 20.0);
    expect(a.rollDeg, 0.0);
  });
}
