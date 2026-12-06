// Camera control over `#TP`: zoom, lens, stills, recording, SD card, laser.

import 'dart:async';

import 'skydroid_client.dart';
import 'tp_commands.dart';
import 'tp_replies.dart';

class SkydroidCameraControl {
  SkydroidCameraControl(
    this._client, {
    this.zoomRepeatInterval = const Duration(milliseconds: 150),
  });

  final SkydroidClient _client;

  /// Step cadence while a zoom button is held.
  final Duration zoomRepeatInterval;

  Timer? _zoomTimer;

  /// Start zooming in (`direction > 0`) or out (`< 0`) until [stopZoom].
  void startZoom(int direction) {
    _zoomTimer?.cancel();
    if (direction == 0) return;
    void step() => _client.send(
      TpCommands.zoomStep(zoomIn: direction > 0),
      replaceQueued: true,
    );
    step();
    _zoomTimer = Timer.periodic(zoomRepeatInterval, (_) => step());
  }

  void stopZoom() {
    _zoomTimer?.cancel();
    _zoomTimer = null;
  }

  /// One zoom step.
  void zoomStep({required bool zoomIn}) =>
      _client.send(TpCommands.zoomStep(zoomIn: zoomIn));

  void selectLens(CameraLens lens) => _client.send(TpCommands.selectLens(lens));

  /// Current zoom factor (C14: 0-150, >= 70 is the telephoto lens).
  Future<int?> queryZoom() async {
    final reply = await _client.request(TpCommands.zoomQuery());
    return reply == null ? null : TpReplies.zoom(reply);
  }

  void takePhoto() => _client.send(TpCommands.takePhoto());

  void setRecording(bool start) =>
      _client.send(TpCommands.record(start: start));

  Future<bool?> queryRecording() async {
    final reply = await _client.request(TpCommands.recordQuery());
    return reply == null ? null : TpReplies.recording(reply);
  }

  Future<SdCardCapacity?> querySdCard() async {
    final reply = await _client.request(TpCommands.sdCardQuery());
    return reply == null ? null : TpReplies.sdCard(reply);
  }

  Future<RangeReading?> queryRange() async {
    final reply = await _client.request(TpCommands.rangeQuery());
    return reply == null ? null : TpReplies.range(reply);
  }

  void dispose() => stopZoom();
}
