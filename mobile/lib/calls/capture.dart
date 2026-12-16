import 'dart:async';

import 'package:flutter/services.dart';

/// One foreground owner per Android device. The generation also travels over
/// the platform channel so delayed replies never cross between two calls.
abstract base class CallCapture {
  CallCapture(this._channel);
  final MethodChannel _channel;
  static final _owners = <String, CallCapture>{};
  static int _sequence = 0;
  int? _session;
  bool _disposed = false;
  Future<void>? _opening;
  final _listeners = <MultiStreamController<Uint8List>>{};

  /// Drop frames for paused listeners instead of building a media archive.
  late final Stream<Uint8List> frames = Stream<Uint8List>.multi((sink) {
    if (_disposed) {
      sink.close();
      return;
    }
    _listeners.add(sink);
    sink.onCancel = () => _listeners.remove(sink);
  }, isBroadcast: true);

  Uint8List? packet(Uint8List bytes);

  Future<void> start() async {
    if (_disposed) throw StateError('Gerät wurde bereits freigegeben.');
    if (_session != null) return _opening;
    if (_owners.containsKey(_channel.name)) {
      throw PlatformException(
        code: 'busy',
        message: 'Gerät bereits in Benutzung.',
      );
    }
    final id = ++_sequence;
    _owners[_channel.name] = this;
    _session = id;
    _channel.setMethodCallHandler((call) async {
      final args = call.arguments;
      if (_session != id || args is! Map || args['session'] != id) return;
      if (call.method == 'interrupted') {
        _detach(id);
        final error = PlatformException(
          code: args['code'] as String? ?? 'interrupted',
          message: args['message'] as String? ?? 'Übertragung beendet.',
        );
        for (final sink in _listeners.toList()) {
          if (!sink.isClosed) sink.addError(error);
        }
      } else if (call.method == 'frame' && args['bytes'] is Uint8List) {
        final data = packet(args['bytes'] as Uint8List);
        if (data == null) return;
        for (final sink in _listeners.toList()) {
          if (!sink.isClosed && !sink.isPaused) sink.add(data);
        }
      }
    });
    try {
      final start = _open(id);
      _opening = start;
      await start;
    } catch (_) {
      _detach(id);
      rethrow;
    } finally {
      if (_session == id) _opening = null;
    }
  }

  Future<void> _open(int id) async {
    await _channel.invokeMethod<void>('start', {'session': id});
    if (id != _session) {
      throw PlatformException(code: 'cancelled', message: 'Freigabe beendet.');
    }
  }

  Future<void> send(String method, Map<String, Object> args) async {
    final id = _session;
    if (id == null) return;
    await _channel.invokeMethod<void>(method, {'session': id, ...args});
  }

  void _detach(int id) {
    if (id != _session) return;
    _session = null;
    _opening = null;
    _owners.remove(_channel.name);
    _channel.setMethodCallHandler(null);
  }

  Future<void> stop() async {
    final id = _session;
    if (id == null) return;
    _detach(id);
    await _channel.invokeMethod<void>('stop', {'session': id});
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(stop().catchError((Object _) {}));
    for (final sink in _listeners.toList()) {
      sink.close();
    }
    _listeners.clear();
  }
}
