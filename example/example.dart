// Short tour of the API. THIS MOVES THE GIMBAL AND TAKES A PHOTO.
//
//   dart run example/example.dart [camera-ip]

import 'package:skydroid_sdk/skydroid_sdk.dart';

Future<void> pause(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Future<void> main(List<String> args) async {
  final camera = SkydroidCamera(
    host: args.isNotEmpty ? args.first : '192.168.144.108',
  );

  camera.statusChanges.listen((s) => print('link: ${s.state.name}'));

  if (!await camera.connect()) {
    print('Camera did not answer.');
    await camera.disconnect();
    return;
  }
  print('Connected to ${camera.model} (firmware ${camera.firmwareVersion})');

  // Tilt down 30 degrees, then come back to centre.
  camera.setGimbalAngle(pitch: -30);
  await pause(2000);
  camera.centerGimbal();
  await pause(2000);

  // Pan right at 10 deg/s for one second (re-sent automatically while held).
  camera.moveGimbal(yawSpeed: 10);
  await pause(1000);
  camera.stopGimbal();

  // Zoom in for half a second, photo, zoom back out.
  camera.startZoomIn();
  await pause(500);
  camera.stopZoom();
  print('zoom factor: ${await camera.getZoom()}');
  camera.takePhoto();
  camera.startZoomOut();
  await pause(500);
  camera.stopZoom();

  camera.centerGimbal();
  await pause(500);
  await camera.disconnect();
}
