import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show ChangeNotifier, ValueNotifier;
import 'package:flutter/services.dart'
    show HapticFeedback, SystemSound, SystemSoundType;
import '../cloud.dart' show Gateway, JsonMap;
import '../mesh/mesh.dart';
import 'audio.dart';
import 'camera.dart';
import 'cipher.dart';

enum Phase { outgoing, incoming, joining, active, finished }

class CallContact {
  const CallContact(this.id, this.name, {this.local = false});
  final String id, name;
  final bool local;
}

/// An active call owns its native devices and ephemeral keys. Neither media
/// nor signalling enter the durable messaging queue.
class Conversation {
  Conversation(
    this.person,
    this.video,
    this.phase,
    this.route, {
    this.id,
    this.remoteKey,
  }) : caller = phase == Phase.outgoing;
  final CallContact person;
  final bool caller;
  final String route;
  final keys = CallKeys();
  final audio = CallAudio();
  final camera = CallCamera();
  final localImage = ValueNotifier<Uint8List?>(null),
      remoteImage = ValueNotifier<Uint8List?>(null);
  String? id, remoteKey;
  CallCipher? cipher;
  Phase phase;
  String? note;
  bool video,
      muted = false,
      speaker = false,
      cameraOn = false,
      startingCamera = false;
  bool mic = false;
  int duration = 0;
  final clock = Stopwatch()..start();
  final lastMedia = Stopwatch()..start();
  final lastVideo = Stopwatch()..start();
  int rejected = 0;
  Timer? pulse;
  StreamSubscription<Uint8List>? audioSub, videoSub;
  void release() {
    pulse?.cancel();
    unawaited(audioSub?.cancel());
    unawaited(videoSub?.cancel());
    audio.dispose();
    camera.dispose();
    localImage.value = null;
    remoteImage.value = null;
    cipher = null;
  }
}

class CallService extends ChangeNotifier {
  CallService(this.mesh, {this.socketFactory, this.gateway}) {
    _radio = mesh.liveFrames.listen(_direct);
    mesh.addListener(_changed);
    if (socketFactory != null) unawaited(connect());
  }
  final MeshService mesh;
  final Future<WebSocket> Function()? socketFactory;
  final Gateway? gateway;
  final friends = <CallContact>[];
  List<CallContact> get peers => [
    for (final p in mesh.peers) CallContact(p.id, p.name, local: true),
  ];
  bool online = false,
      loading = false,
      _closed = false,
      _opening = false,
      _foreground = true,
      _replaced = false;
  int _epoch = 0;
  Timer? _retry;
  WebSocket? _socket;
  late final StreamSubscription<MeshLiveFrame> _radio;
  Conversation? current;
  bool get busy => current != null;
  void Function(Conversation call)? present;
  String? transport(CallContact p) => p.local
      ? mesh.liveTransport(p.id)
      : online
      ? 'Dorfspy'
      : null;
  bool withVideo(CallContact p) => !p.local || transport(p) == 'WLAN';
  void _changed() {
    if (_closed) return;
    final c = current;
    if (c != null &&
        c.person.local &&
        c.phase != Phase.finished &&
        !mesh.peers.any((p) => p.id == c.person.id)) {
      _finish('Freigabe beendet.', send: false);
      return;
    }
    notifyListeners();
  }

  Future<void> connect({bool explicit = false}) async {
    if (explicit) _replaced = false;
    if (_closed ||
        _replaced ||
        !_foreground ||
        _opening ||
        _socket != null ||
        socketFactory == null) {
      return;
    }
    _retry?.cancel();
    _opening = true;
    final epoch = ++_epoch;
    try {
      final socket = await socketFactory!();
      if (_closed || !_foreground || epoch != _epoch) {
        unawaited(socket.close());
        return;
      }
      _socket = socket;
      void lost() {
        if (_socket != socket || _closed) return;
        _replaced = socket.closeCode == 4001 || socket.closeCode == 4003;
        _socket = null;
        online = false;
        if (current?.person.local == false) {
          _finish('Verbindung zum Server unterbrochen.', send: false);
        }
        _changed();
        _retryLater();
      }

      socket.listen(
        (data) {
          if (_socket != socket || _closed) return;
          if (data is String && data.length <= 2048) {
            try {
              _signal(jsonDecode(data) as JsonMap, null);
            } catch (_) {}
          } else if (data is Uint8List && current?.person.local == false) {
            _receive(data);
          }
        },
        onDone: lost,
        onError: (Object _) => lost(),
        cancelOnError: true,
      );
    } catch (_) {
      _retryLater();
    } finally {
      _opening = false;
      _changed();
    }
  }

  void _retryLater() {
    if (_closed || _replaced || !_foreground || socketFactory == null) return;
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 15), () => unawaited(connect()));
  }

  void foreground(bool visible) {
    _foreground = visible;
    if (visible) {
      unawaited(connect());
      return;
    }
    _epoch++;
    _retry?.cancel();
    _finish('App im Hintergrund · Gespräch beendet.');
    unawaited(_socket?.close());
    _socket = null;
    online = false;
    _changed();
  }

  Future<void> loadFriends() async {
    if (loading || gateway == null || _closed) return;
    loading = true;
    _changed();
    try {
      await connect(explicit: true);
      final result = await gateway!({'action': 'friends'});
      if (_closed) return;
      friends
        ..clear()
        ..addAll([
          for (final m in result['friends'] as List)
            CallContact(m['uid'] ?? m['id'], m['name']),
        ]);
    } catch (_) {
      friends.clear();
    } finally {
      loading = false;
      _changed();
    }
  }

  bool _control(CallContact p, JsonMap control) {
    try {
      final text = jsonEncode(control);
      if (p.local) return mesh.sendLive(p.id, utf8.encode(text), signal: true);
      if (!online || _socket == null) return false;
      _socket!.add(text);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _direct(MeshLiveFrame f) {
    if (_closed || !_foreground) return;
    if (!f.signal) {
      if (current?.person.local == true && current?.person.id == f.peerId) {
        _receive(f.bytes);
      }
      return;
    }
    if (f.bytes.length > 1024) return;
    try {
      _signal(jsonDecode(utf8.decode(f.bytes)) as JsonMap, f.peerId);
    } catch (_) {}
  }

  final _recent = <String, DateTime>{};
  void _signal(JsonMap m, String? peer) {
    final type = m['type'], id = m['id'], local = peer != null;
    if (!local && type == 'ready') {
      online = true;
      _changed();
      return;
    }
    if (!_foreground || _closed) return;
    final c = current;
    if (type == 'incoming' &&
        validCallId(id) &&
        m['key'] is String &&
        m['key'].length == 43 &&
        m['video'] is bool) {
      final p = local
          ? peers.where((p) => p.id == peer).firstOrNull
          : CallContact(m['uid'], m['name']);
      if (p == null) return;
      if (c != null) {
        _control(p, {'type': 'decline', 'id': id});
        return;
      }
      if (local) {
        final now = DateTime.now();
        _recent.removeWhere((_, v) => now.difference(v).inSeconds > 60);
        if (_recent.containsKey(id)) return;
        if (_recent.containsKey(p.id)) {
          _control(p, {'type': 'decline', 'id': id});
          return;
        }
        _recent[id as String] = now;
        _recent[p.id] = now.subtract(const Duration(seconds: 55));
      }
      final route = transport(p);
      if (route == null) return;
      _show(
        Conversation(
          p,
          m['video'] && withVideo(p),
          Phase.incoming,
          route,
          id: id,
          remoteKey: m['key'],
        ),
      );
      return;
    }
    if (c == null ||
        c.phase == Phase.finished ||
        local != c.person.local ||
        local && peer != c.person.id) {
      return;
    }
    if (!local && type == 'error' && c.phase != Phase.active) {
      _finish(switch (m['reason']) {
        'busy' => 'Gerade im Gespräch.',
        'rate-limit' => 'Zu viele Anrufe. Bitte später versuchen.',
        _ => 'Freund gerade nicht erreichbar.',
      }, send: false);
      return;
    }
    if (!local &&
        type == 'ringing' &&
        c.phase == Phase.outgoing &&
        c.id == null &&
        m['uid'] == c.person.id &&
        validCallId(id)) {
      c.id = id;
      _changed();
      return;
    }
    if (c.id == null || c.id != id) return;
    if (local && (type == 'decline' || type == 'hangup') ||
        !local && type == 'ended') {
      _finish(switch (m['reason'] ?? type) {
        'declined' || 'decline' => 'Anruf abgelehnt.',
        'timeout' => 'Keine Antwort.',
        'disconnected' => 'Verbindung unterbrochen.',
        'revoked' => 'Freigabe beendet.',
        _ => 'Gespräch beendet.',
      }, send: false);
      return;
    }
    if (local && type == 'accept' && c.phase == Phase.outgoing ||
        !local &&
            type == 'connected' &&
            m['uid'] == c.person.id &&
            (c.phase == Phase.outgoing || c.phase == Phase.joining)) {
      if (m['key'] is! String ||
          m['video'] is! bool ||
          c.remoteKey != null && c.remoteKey != m['key']) {
        _finish('Schlüssel nicht bestätigt.');
        return;
      }
      c.video = c.video && m['video'] && withVideo(c.person);
      _join(c, m['key']);
    }
  }

  void dial(CallContact p, {required bool video}) {
    if (_closed || busy || !_foreground) return;
    final route = transport(p);
    final c = Conversation(
      p,
      video && withVideo(p),
      Phase.outgoing,
      route ?? 'Kein Live-Weg',
      id: p.local ? newCallId() : null,
    );
    _show(c);
    if (route == null ||
        !_control(p, {
          'type': p.local ? 'incoming' : 'call',
          if (p.local) 'id': c.id else 'uid': p.id,
          'key': c.keys.public,
          'video': c.video,
        })) {
      _finish('Keine direkte Verbindung.', send: false);
    }
  }

  void _show(Conversation c) {
    current = c;
    if (c.phase == Phase.incoming) _ring();
    c.pulse = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (c != current || _closed) {
        timer.cancel();
        return;
      }
      if (c.phase == Phase.active) {
        c.duration = c.clock.elapsed.inSeconds;
        if (c.lastMedia.elapsed.inSeconds >= 15) {
          _finish('Verbindung abgebrochen.');
          return;
        }
        if (c.lastVideo.elapsed.inSeconds >= 3) c.remoteImage.value = null;
        if (c.person.local &&
            c.video &&
            transport(c.person) != 'WLAN' &&
            c.cameraOn) {
          unawaited(camera(false));
        }
        if (timer.tick.isEven) _send(c, MediaKind.alive);
      } else if (c.clock.elapsed.inSeconds >= 32) {
        _finish('Keine Antwort.');
        return;
      } else if (c.phase == Phase.incoming && timer.tick % 4 == 0) {
        _ring();
      }
      _changed();
    });
    _changed();
    present?.call(c);
  }

  void _ring() {
    unawaited(HapticFeedback.heavyImpact().catchError((_) {}));
    unawaited(SystemSound.play(SystemSoundType.alert).catchError((_) {}));
  }

  void accept({required bool video}) {
    final c = current;
    if (c == null || c.phase != Phase.incoming) return;
    c.phase = Phase.joining;
    c.video = c.video && video && withVideo(c.person);
    _changed();
    if (!_control(c.person, {
      'type': 'accept',
      'id': c.id,
      'key': c.keys.public,
      'video': c.video,
    })) {
      _finish('Verbindung unterbrochen.', send: false);
      return;
    }
    if (c.person.local) _join(c, c.remoteKey!);
  }

  void _join(Conversation c, String peerKey) {
    try {
      c.cipher = c.keys.connect(
        peerKey: peerKey,
        callId: c.id!,
        caller: c.caller,
        video: c.video,
      );
    } catch (_) {
      _finish('Schlüssel nicht bestätigt.');
      return;
    }
    c.phase = Phase.active;
    c.clock.reset();
    c.lastMedia.reset();
    _changed();
    _send(c, MediaKind.alive);
    unawaited(_openMic(c));
  }

  bool _active(Conversation c) =>
      !_closed && current == c && c.phase == Phase.active;
  Future<void> _openMic(Conversation c) async {
    c.audioSub = c.audio.frames.listen(
      (bytes) {
        if (_active(c) && !c.muted && c.mic) _send(c, MediaKind.sound, bytes);
      },
      onError: (Object _) {
        if (_active(c)) _finish('Mikrofon oder Audioausgabe unterbrochen.');
      },
    );
    try {
      await c.audio.start();
      if (!_active(c)) return;
      c.mic = true;
      _changed();
      if (c.video) await camera(true);
    } catch (_) {
      if (_active(c)) {
        _finish('Kein Mikrofonzugriff. Bitte prüfe die Android-Berechtigung.');
      }
    }
  }

  Future<void> mute() async {
    final c = current;
    if (c == null || !_active(c) || !c.mic) return;
    c.muted = !c.muted;
    _changed();
    try {
      await c.audio.mute(c.muted);
    } catch (_) {
      if (_active(c)) _finish('Mikrofon konnte nicht umgeschaltet werden.');
    }
  }

  Future<void> speaker() async {
    final c = current;
    if (c == null || !_active(c) || !c.mic) return;
    try {
      await c.audio.speaker(!c.speaker);
      c.speaker = !c.speaker;
    } catch (_) {
      c.note = 'Lautsprecher nicht verfügbar.';
    }
    _changed();
  }

  Future<void> camera(bool enabled) async {
    final c = current;
    if (c == null || !_active(c) || !c.video || !c.mic || c.startingCamera) {
      return;
    }
    if (!enabled) {
      c.cameraOn = false;
      c.localImage.value = null;
      _send(c, MediaKind.cameraOff);
      _changed();
      try {
        await c.camera.stop();
      } catch (_) {
        if (_active(c)) _finish('Kamera konnte nicht ausgeschaltet werden.');
      }
      return;
    }
    if (!withVideo(c.person)) return;
    c.startingCamera = true;
    c.note = null;
    _changed();
    c.videoSub ??= c.camera.frames.listen(
      (jpeg) {
        if (!_active(c) || !c.cameraOn || !smallJpeg(jpeg)) return;
        c.localImage.value = jpeg;
        _send(c, MediaKind.picture, jpeg);
      },
      onError: (Object _) {
        if (!_active(c)) return;
        c.note = 'Kamera unterbrochen. Ton bleibt aktiv.';
        unawaited(camera(false));
      },
    );
    try {
      await c.camera.start();
      if (_active(c)) c.cameraOn = true;
    } catch (_) {
      if (_active(c)) c.note = 'Kein Kamerazugriff. Ton bleibt aktiv.';
    } finally {
      c.startingCamera = false;
      _changed();
    }
  }

  void _send(Conversation c, MediaKind kind, [Uint8List? payload]) {
    if (!_active(c)) return;
    try {
      final buf = c.cipher!.seal(kind, payload);
      if (c.person.local) {
        final ok = mesh.sendLive(c.person.id, buf);
        if (kind == MediaKind.picture) {
          c.rejected = ok ? 0 : c.rejected + 1;
          if (c.rejected >= 4) {
            c.note = 'Verbindung zu langsam. Video pausiert.';
            unawaited(camera(false));
          }
        }
      } else {
        _socket!.add(buf);
      }
    } catch (_) {
      _finish('Verbindung unterbrochen.', send: false);
    }
  }

  void _receive(Uint8List data) {
    final c = current;
    if (c == null || !_active(c)) return;
    final packet = c.cipher!.open(data);
    if (packet == null) return;
    c.lastMedia.reset();
    switch (packet.kind) {
      case MediaKind.sound:
        if (c.mic) {
          unawaited(
            c.audio.play(packet.data).catchError((Object _) {
              if (_active(c)) _finish('Audioausgabe unterbrochen.');
            }),
          );
        }
      case MediaKind.picture:
        c.lastVideo.reset();
        c.remoteImage.value = packet.data;
      case MediaKind.cameraOff:
        c.remoteImage.value = null;
      case MediaKind.alive:
        break;
    }
  }

  void hangup() {
    final c = current;
    if (c == null) return;
    _finish('Gespräch beendet.');
    current = null;
    _changed();
  }

  void _finish(String reason, {bool send = true}) {
    final c = current;
    if (c == null || c.phase == Phase.finished) return;
    if (send) {
      if (c.id == null) {
        _control(c.person, {'type': 'cancel'});
      } else {
        _control(c.person, {
          'type': c.phase == Phase.incoming ? 'decline' : 'hangup',
          'id': c.id,
        });
      }
    }
    c.phase = Phase.finished;
    c.note = reason;
    c.release();
    _changed();
  }

  @override
  void dispose() {
    _closed = true;
    _epoch++;
    _retry?.cancel();
    mesh.removeListener(_changed);
    unawaited(_radio.cancel());
    hangup();
    unawaited(_socket?.close());
    super.dispose();
  }
}
