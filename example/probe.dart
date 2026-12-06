// Read-only check: prints the camera's model, firmware, zoom, recording
// state, SD card space and one laser range reading. Nothing moves.
//
//   dart run example/probe.dart [camera-ip]

import 'package:skydroid_sdk/skydroid_sdk.dart';

Future<void> main(List<String> args) async {
  final camera = SkydroidCamera(
    host: args.isNotEmpty ? args.first : '192.168.144.108',
  );
  try {
    if (!await camera.connect()) {
      print(
        'No reply from ${camera.host}:${camera.port}. '
        'Check the network route to the camera (see README).',
      );
      return;
    }
    print(
      'camera:    ${camera.model} firmware ${camera.firmwareVersion} '
      '(local port ${camera.status.localPort})',
    );
    print('zoom:      ${await camera.getZoom()}');
    print('recording: ${await camera.isRecording()}');
    print('sd card:   ${await camera.getSdCard()}');
    final range = await camera.measureRange();
    print('range:     ${range?.raw} raw (${range?.metres} m if decimetres)');
  } finally {
    await camera.disconnect();
  }
}
