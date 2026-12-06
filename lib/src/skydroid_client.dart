// UDP transport for the `#TP` protocol.
//
// Mirrors how Skydroid RCSDK talks to the camera
// (`PayloadManager.getUDPPayload(..., 5000, "192.168.144.108", 5000)`): one
// socket bound to local port 5000, commands to camera port 5000, replies back
// to the same socket. Commands are paced at least [minSendInterval] apart
// (the protocol asks for >= 40 ms). Version and model queries every
// [heartbeatInterval] keep [status] honest about whether the camera is
// reachable.
//
// Observed on the MK15 link: every reply arrives ~16 times. Request matching
// completes on the first copy and ignores the rest.

import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'tp_commands.dart';
import 'tp_frame.dart';
import 'tp_replies.dart';

/// Where the link to the camera stands.
enum SkydroidLinkState {
  /// [SkydroidClient.start] not called, or the client was disposed.
  stopped,

  /// Socket open, no reply from the camera yet.
  connecting,

  /// A reply arrived within the last [SkydroidClient.linkTimeout].
  connected,

  /// Was connected, but the camera has gone quiet.
  lost,
}

/// Snapshot of the link for the UI.
class SkydroidLinkStatus {
  const SkydroidLinkStatus({
    this.state = SkydroidLinkState.stopped,
    this.model,
    this.version,
    this.localPort,
    this.error,
  });

  final SkydroidLinkState state;

  /// Camera model from `MOD`, e.g. `C14PRO`.
  final String? model;

  /// Camera firmware from `VER`, e.g. `0.1.7`.
  final String? version;

  /// The local UDP port actually bound (5000 unless it was taken).
  final int? localPort;

  /// Last socket error, if any.
  final String? error;

  SkydroidLinkStatus copyWith({
    SkydroidLinkState? state,
    String? model,
    String? version,
    int? localPort,
    String? error,
    bool clearError = false,
  }) => SkydroidLinkStatus(
    state: state ?? this.state,
    model: model ?? this.model,
    version: version ?? this.version,
    localPort: localPort ?? this.localPort,
    error: clearError ? null : (error ?? this.error),
  );
}

class _Outgoing {
  _Outgoing(this.command, this.bytes);
  final String command;
  final List<int> bytes;
}

class SkydroidClient {
  SkydroidClient({
    this.host = '192.168.144.108',
    this.port = 5000,
    this.localPort = 5000,
    this.minSendInterval = const Duration(milliseconds: 40),
    this.heartbeatInterval = const Duration(seconds: 2),
    this.linkTimeout = const Duration(seconds: 5),
  });

  /// Camera IP address.
  final String host;

  /// Camera control port.
  final int port;

  /// Preferred local port. The SDK uses 5000; falls back to any free port.
  final int localPort;

  final Duration minSendInterval;
  final Duration heartbeatInterval;
  final Duration linkTimeout;

  RawDatagramSocket? _socket;
  InternetAddress? _address;
  final _frames = StreamController<TpFrame>.broadcast();
  final _statusController = StreamController<SkydroidLinkStatus>.broadcast();
  SkydroidLinkStatus _status = const SkydroidLinkStatus();
  final _queue = Queue<_Outgoing>();
  final _clock = Stopwatch()..start();
  Duration _lastSendAt = -const Duration(days: 1);
  Duration _lastSeenAt = -const Duration(days: 1);
  Timer? _drainTimer;
  Timer? _heartbeatTimer;
  Timer? _watchdogTimer;
  final _pending = <String, List<Completer<TpFrame>>>{};

  /// Every valid frame received from the camera.
  Stream<TpFrame> get frames => _frames.stream;

  Stream<SkydroidLinkStatus> get status => _statusController.stream;

  SkydroidLinkStatus get currentStatus => _status;

  void _setStatus(SkydroidLinkStatus s) {
    _status = s;
    if (!_statusController.isClosed) _statusController.add(s);
  }

  /// Opens the socket and starts the heartbeat. Idempotent.
  Future<void> start() async {
    if (_socket != null) return;
    try {
      _address =
          InternetAddress.tryParse(host) ??
          (await InternetAddress.lookup(host)).first;
    } on SocketException catch (e) {
      _setStatus(_status.copyWith(error: 'Cannot resolve $host: ${e.message}'));
      return;
    }
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        localPort,
        reuseAddress: true,
      );
    } on SocketException {
      // Port 5000 taken (another instance?) - any port still works for
      // requests, the camera replies to the sender's port.
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    }
    _socket = socket;
    socket.listen(
      _onSocketEvent,
      onError: (Object e) {
        _setStatus(_status.copyWith(error: e.toString()));
      },
    );
    _setStatus(
      _status.copyWith(
        state: SkydroidLinkState.connecting,
        localPort: socket.port,
      ),
    );
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) => _heartbeat());
    _watchdogTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _checkLink(),
    );
    _heartbeat();
  }

  void _onSocketEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final socket = _socket;
    if (socket == null) return;
    Datagram? d;
    while ((d = socket.receive()) != null) {
      if (d!.address != _address) continue;
      for (final frame in TpFrame.decodeDatagram(d.data)) {
        _onFrame(frame);
      }
    }
  }

  void _onFrame(TpFrame frame) {
    _lastSeenAt = _clock.elapsed;
    if (_status.state != SkydroidLinkState.connected) {
      _setStatus(
        _status.copyWith(state: SkydroidLinkState.connected, clearError: true),
      );
    }
    final waiters = _pending[frame.command];
    if (waiters != null && waiters.isNotEmpty) {
      waiters.removeAt(0).complete(frame);
    }
    final version = TpReplies.version(frame);
    if (version != null && version != _status.version) {
      _setStatus(_status.copyWith(version: version));
    }
    final model = TpReplies.model(frame);
    if (model != null && model != _status.model) {
      _setStatus(_status.copyWith(model: model));
    }
    if (!_frames.isClosed) _frames.add(frame);
  }

  // Both queries go out every beat because models answer different ones:
  // per Skydroid's SDK, VER works on the C12/C13/C14 and MOD on the
  // C10 Pro (fw 0.2.7+), C11, C12, C13 and C14. Either reply keeps the link up.
  void _heartbeat() {
    send(TpCommands.versionQuery());
    send(TpCommands.modelQuery());
  }

  void _checkLink() {
    if (_status.state != SkydroidLinkState.connected) return;
    if (_clock.elapsed - _lastSeenAt > linkTimeout) {
      _setStatus(_status.copyWith(state: SkydroidLinkState.lost));
    }
  }

  /// Queues [frame] for sending. With [replaceQueued], any not-yet-sent frame
  /// with the same command is dropped first, so a held control never builds
  /// up a backlog of stale speeds.
  void send(TpFrame frame, {bool replaceQueued = false}) {
    if (_socket == null) return;
    if (replaceQueued) {
      _queue.removeWhere((o) => o.command == frame.command);
    }
    _queue.add(_Outgoing(frame.command, frame.encode()));
    _pump();
  }

  void _pump() {
    if (_drainTimer != null || _queue.isEmpty) return;
    final wait = minSendInterval - (_clock.elapsed - _lastSendAt);
    if (wait > Duration.zero) {
      _drainTimer = Timer(wait, () {
        _drainTimer = null;
        _pump();
      });
      return;
    }
    final out = _queue.removeFirst();
    try {
      _socket?.send(out.bytes, _address!, port);
    } on SocketException catch (e) {
      _setStatus(_status.copyWith(error: e.message));
    }
    _lastSendAt = _clock.elapsed;
    if (_queue.isNotEmpty) _pump();
  }

  /// Sends [frame] and waits for the first reply with the same command.
  /// Returns null on timeout.
  Future<TpFrame?> request(
    TpFrame frame, {
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    if (_socket == null) return null;
    final completer = Completer<TpFrame>();
    final waiters = _pending.putIfAbsent(frame.command, () => []);
    waiters.add(completer);
    send(frame);
    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      return null;
    } finally {
      waiters.remove(completer);
    }
  }

  /// Closes the socket and stops all timers.
  Future<void> dispose() async {
    _heartbeatTimer?.cancel();
    _watchdogTimer?.cancel();
    _drainTimer?.cancel();
    _queue.clear();
    _socket?.close();
    _socket = null;
    _setStatus(_status.copyWith(state: SkydroidLinkState.stopped));
    await _frames.close();
    await _statusController.close();
  }
}
