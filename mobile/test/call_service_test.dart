import 'dart:async';
import 'dart:convert';

import 'package:app/calls/audio.dart';
import 'package:app/calls/cipher.dart';
import 'package:app/calls/service.dart';
import 'package:app/calls/view.dart';
import 'package:app/mesh/mesh.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _VolatileStore implements MeshStore {
  @override
  Future<Uint8List> key() async => Uint8List(32);
  @override
  Future<Uint8List?> read() async => null;
  @override
  Future<void> put(Uint8List encrypted) async {}
  @override
  Future<void> erase() async {}
}

Future<void> _until(bool Function() check, String description) async {
  final watch = Stopwatch()..start();
  while (!check() && watch.elapsedMilliseconds < 7000) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(check(), isTrue, reason: description);
}

const _mic = MethodChannel('org.rescue27.app/call_audio');
const _camera = MethodChannel('org.rescue27.app/call_camera');

// CallCapture purposely grants the physical microphone to one foreground
// session per isolate. For connected media tests the remote peer speaks the
// actual signalling and CallCipher protocols without claiming that device.
class _Pair {
  _Pair(this.local, this.remote) : phone = CallService(local) {
    remote.liveFrames.listen((frame) {
      if (frame.peerId != local.id) return;
      if (frame.signal) {
        controls.add(jsonDecode(utf8.decode(frame.bytes)) as MeshMap);
      } else {
        media.add(frame.bytes);
      }
    });
    phone.present = presented.add;
  }

  final MeshService local, remote;
  final CallService phone;
  final presented = <Conversation>[];
  final controls = <MeshMap>[];
  final media = <Uint8List>[];
  Future<void> Function()? disconnect;
  static Future<_Pair> open({bool connected = true, bool ble = false}) async {
    Future<MeshService> endpoint(String name) =>
        MeshService.open(profile: name, name: name, store: _VolatileStore());
    final local = await endpoint('Anna');
    final remote = await endpoint('Bert');
    final response = await remote.confirm(remote.inspect(local.invitation()));
    final finish = await local.confirm(local.inspect(response!));
    await remote.confirm(remote.inspect(finish!));
    final pair = _Pair(local, remote);
    if (connected) {
      pair.disconnect = await connectMeshLoopback(
        local,
        remote,
        simulatedBlePayload: ble ? 20 : null,
      );
      await _until(
        () => local.canSendLive(remote.id) && remote.canSendLive(local.id),
        'Beide Endpunkte haben sich gegenseitig bestätigt.',
      );
    }
    return pair;
  }

  void signal(String type, String id, [MeshMap extra = const {}]) {
    expect(
      remote.sendLive(
        local.id,
        utf8.encode(jsonEncode({'type': type, 'id': id, ...extra})),
        signal: true,
      ),
      isTrue,
    );
  }

  Future<String> offer(CallKeys keys, {required bool video}) async {
    final id = newCallId();
    signal('incoming', id, {'key': keys.public, 'video': video});
    await _until(
      () => phone.current?.phase == Phase.incoming,
      'Eingehendes Gespräch',
    );
    return id;
  }

  Future<void> dispose() async {
    phone.dispose();
    await disconnect?.call();
    local.dispose();
    remote.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final audio = <MethodCall>[];
  final camera = <MethodCall>[];
  bool denyMic = false;
  setUp(() {
    audio.clear();
    camera.clear();
    denyMic = false;
    messenger.setMockMethodCallHandler(_mic, (call) async {
      audio.add(call);
      if (denyMic && call.method == 'start') {
        throw PlatformException(code: 'denied');
      }
      return null;
    });
    messenger.setMockMethodCallHandler(_camera, (call) async {
      camera.add(call);
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(_mic, null);
    messenger.setMockMethodCallHandler(_camera, null);
  });
  Future<_Pair> connect({bool connected = true, bool ble = false}) async {
    final pair = await _Pair.open(connected: connected, ble: ble);
    addTearDown(pair.dispose);
    return pair;
  }

  Future<void> sample(Uint8List pcm) async {
    final start = audio.firstWhere((call) => call.method == 'start');
    await messenger.handlePlatformMessage(
      _mic.name,
      _mic.codec.encodeMethodCall(
        MethodCall('frame', {
          'session': start.arguments['session'],
          'bytes': pcm,
        }),
      ),
      null,
    );
  }

  test(
    'Sprachanruf startet erst nach Annahme und überträgt verschlüsseltes Audio in beiden Richtungen',
    () async {
      final pair = await connect();
      final phone = pair.phone;
      final peer = phone.peers.single;
      expect(phone.transport(peer), 'WLAN');
      phone.dial(peer, video: false);
      await _until(
        () => pair.controls.isNotEmpty,
        'Angebot über den Direktkanal',
      );
      final offer = pair.controls.single;
      final id = offer['id'] as String;
      expect(offer['type'], 'incoming');
      expect(offer['video'], isFalse);
      expect(phone.current?.phase, Phase.outgoing);
      expect(audio, isEmpty);
      final keys = CallKeys();
      final remote = keys.connect(
        peerKey: offer['key'],
        callId: id,
        caller: false,
        video: false,
      );
      pair.signal('accept', id, {'key': keys.public, 'video': false});
      await _until(
        () => phone.current?.mic == true && pair.media.isNotEmpty,
        'Mikrofon und Sitzung aktiv',
      );
      final call = phone.current!;
      expect(call.phase, Phase.active);
      expect(pair.presented.single, same(call));
      expect(call.cipher!.code, remote.code);
      expect(remote.open(pair.media.first)?.kind, MediaKind.alive);
      final pcm = Uint8List(640)..[0] = 53;
      await sample(pcm);
      await _until(() => pair.media.length >= 2, 'Sprachblock beim Gegenüber');
      final sound = remote.open(pair.media[1])!;
      expect(sound.kind, MediaKind.sound);
      expect(sound.data, CallCodec.encode(pcm));
      expect(
        pair.remote.sendLive(
          pair.local.id,
          remote.seal(MediaKind.sound, sound.data),
        ),
        isTrue,
      );
      await _until(
        () => audio.any((e) => e.method == 'play'),
        'Lautsprecherausgabe',
      );
      expect(
        audio.singleWhere((e) => e.method == 'play').arguments['bytes'],
        CallCodec.decode(sound.data),
      );
      await phone.mute();
      expect(call.muted, isTrue);
      await sample(pcm);
      await phone.speaker();
      expect(call.speaker, isTrue);
      expect(audio.last.method, 'speaker');
      // A control for a different call must not terminate this one.
      pair.signal('hangup', newCallId());
      expect(
        pair.remote.sendLive(
          pair.local.id,
          remote.seal(MediaKind.sound, sound.data),
        ),
        isTrue,
      );
      await _until(
        () => audio.where((e) => e.method == 'play').length == 2,
        'Empfangen trotz stummgeschaltetem Mikrofon',
      );
      expect(call.phase, Phase.active);
      expect(
        pair.media
            .skip(2)
            .map(remote.open)
            .any((p) => p?.kind == MediaKind.sound),
        isFalse,
      );
      phone.hangup();
      await _until(
        () => pair.controls.last['type'] == 'hangup',
        'Auflegen übertragen',
      );
      expect(pair.controls.last['id'], id);
      expect(call.cipher, isNull);
      expect(phone.busy, isFalse);
      expect(audio.where((e) => e.method == 'stop'), hasLength(1));
      expect(camera, isEmpty);
      expect(pair.local.events, isEmpty);
      expect(pair.remote.pendingPackets, isEmpty);
    },
  );

  test(
    'Videoangebot mit Nur Ton bestätigt denselben Sprachschlüssel ohne Kamera',
    () async {
      final pair = await connect();
      final keys = CallKeys();
      final id = await pair.offer(keys, video: true);
      final phone = pair.phone;
      final incoming = pair.presented.single;
      expect(incoming.video, isTrue);
      expect(incoming.person.id, pair.remote.id);
      expect(audio, isEmpty);
      expect(camera, isEmpty);
      phone.accept(video: false);
      await _until(
        () => pair.controls.isNotEmpty && incoming.mic,
        'Nur Ton angenommen',
      );
      final accepted = pair.controls.single;
      expect(accepted['type'], 'accept');
      expect(accepted['id'], id);
      expect(accepted['video'], isFalse);
      final cipher = keys.connect(
        peerKey: accepted['key'],
        callId: id,
        caller: true,
        video: false,
      );
      expect(incoming.cipher!.code, cipher.code);
      expect(incoming.phase, Phase.active);
      expect(incoming.video, isFalse);
      await phone.camera(true);
      expect(camera, isEmpty);
      pair.signal('hangup', id);
      await _until(
        () => incoming.phase == Phase.finished,
        'Gegenstelle hat aufgelegt',
      );
      expect(incoming.cipher, isNull);
      expect(audio.last.method, 'stop');
      phone.hangup();
      expect(phone.current, isNull);
    },
  );

  test(
    'Zwei CallServices über BLE signalisieren Sprache und Ablehnen ohne Mikrofon',
    () async {
      final pair = await connect(ble: true);
      final other = CallService(pair.remote);
      addTearDown(other.dispose);
      final peer = pair.phone.peers.single;
      expect(pair.phone.transport(peer), 'Bluetooth');
      expect(pair.phone.withVideo(peer), isFalse);
      pair.phone.dial(peer, video: true);
      await _until(
        () => other.current?.phase == Phase.incoming,
        'Klingeln über Bluetooth',
      );
      expect(other.current!.video, isFalse);
      expect(other.current!.id, pair.phone.current!.id);
      other.hangup();
      await _until(
        () => pair.phone.current?.phase == Phase.finished,
        'Ablehnung über Bluetooth',
      );
      expect(pair.phone.current!.note, contains('abgelehnt'));
      expect(audio, isEmpty);
      expect(camera, isEmpty);
    },
  );

  test(
    'Ein verlorener oder entfernter Kontakt erzeugt keinen Anruf und keine Post',
    () async {
      final pair = await connect();
      final peer = pair.phone.peers.single;
      await pair.local.forget(peer.id);
      expect(pair.phone.peers, isEmpty);
      expect(pair.phone.transport(peer), isNull);
      pair.phone.dial(peer, video: false);
      expect(pair.phone.current!.phase, Phase.finished);
      expect(pair.phone.current!.note, contains('Freigabe beendet'));
      expect(pair.controls, isEmpty);
      expect(pair.local.events, isEmpty);
      expect(pair.local.pendingPackets, isEmpty);
      expect(audio, isEmpty);
    },
  );

  test('Ohne Netz und im Hintergrund wird kein Mikrofon geöffnet', () async {
    final pair = await connect(connected: false);
    final peer = pair.phone.peers.single;
    pair.phone.foreground(false);
    pair.phone.dial(peer, video: true);
    expect(pair.presented, isEmpty);
    pair.phone.foreground(true);
    expect(pair.phone.withVideo(peer), isFalse);
    pair.phone.dial(peer, video: true);
    expect(pair.phone.current!.phase, Phase.finished);
    expect(pair.phone.current!.note, contains('Keine direkte Verbindung'));
    expect(pair.phone.current!.cipher, isNull);
    expect(pair.local.pendingPackets, isEmpty);
    expect(audio, isEmpty);
    expect(camera, isEmpty);
  });

  test(
    'Verweigerter Mikrofonzugriff beendet die Sitzung vor dem Kamerastart',
    () async {
      final pair = await connect();
      final id = await pair.offer(CallKeys(), video: true);
      denyMic = true;
      pair.phone.accept(video: true);
      await _until(
        () => pair.controls.any((m) => m['type'] == 'hangup'),
        'Mikrofonfehler beim Gegenüber',
      );
      expect(pair.controls.last['id'], id);
      expect(pair.phone.current!.phase, Phase.finished);
      expect(pair.phone.current!.note, contains('Mikrofon'));
      expect(pair.phone.current!.cipher, isNull);
      expect(camera, isEmpty);
    },
  );

  test(
    'Kontaktentzug stoppt beide Aufnahmegeräte sofort und verwirft den Gesprächsschlüssel',
    () async {
      final pair = await connect();
      await pair.offer(CallKeys(), video: true);
      final call = pair.phone.current!;
      expect(audio, isEmpty);
      expect(camera, isEmpty);
      pair.phone.accept(video: true);
      await _until(
        () => call.mic && call.cameraOn,
        'Freigegebener Videoanruf ist aktiv',
      );
      expect(audio.where((e) => e.method == 'start'), hasLength(1));
      expect(camera.where((e) => e.method == 'start'), hasLength(1));
      expect(call.cipher, isNotNull);
      await pair.local.forget(pair.remote.id);
      // Inspect immediately, without advancing the 15-second media timeout.
      expect(call.phase, Phase.finished);
      expect(call.cipher, isNull);
      expect(call.pulse?.isActive, isFalse);
      expect(audio.last.method, 'stop');
      expect(camera.last.method, 'stop');
      expect(pair.phone.peers, isEmpty);
      expect(pair.local.pendingPackets, isEmpty);
    },
  );

  test(
    'Eine weitere Anfrage während des Klingelns kann das aktuelle Gespräch nicht ersetzen',
    () async {
      final pair = await connect();
      final first = await pair.offer(CallKeys(), video: false);
      final second = newCallId();
      pair.signal('incoming', second, {
        'key': CallKeys().public,
        'video': true,
      });
      await _until(
        () => pair.controls.any(
          (m) => m['id'] == second && m['type'] == 'decline',
        ),
        'Besetzt an die zweite Anfrage',
      );
      expect(pair.presented, hasLength(1));
      expect(pair.phone.current?.id, first);
      expect(pair.phone.current?.video, isFalse);
      expect(audio, isEmpty);
      expect(camera, isEmpty);
      pair.phone.hangup();
      await _until(
        () => pair.controls.any(
          (m) => m['id'] == first && m['type'] == 'decline',
        ),
        'Ursprüngliches Angebot abgelehnt',
      );
    },
  );

  testWidgets(
    'Anrufansicht nimmt ein Videoangebot nur mit Ton an und legt auf',
    (tester) async {
      final pair = (await tester.runAsync(() async {
        final p = await _Pair.open();
        await p.offer(CallKeys(), video: true);
        return p;
      }))!;
      addTearDown(pair.dispose);
      await tester.pumpWidget(MaterialApp(home: CallBook(pair.phone)));
      expect(find.text('Direkt verbunden'), findsOneWidget);
      final context = tester.element(find.byType(CallBook));
      unawaited(showCall(context, pair.phone, pair.phone.current!));
      await tester.pumpAndSettle();
      expect(find.text('Eingehender Videoanruf'), findsOneWidget);
      expect(find.text('Nur Ton'), findsOneWidget);
      expect(find.text('Mit Video'), findsOneWidget);
      await tester.ensureVisible(find.byIcon(Icons.call));
      await tester.tap(find.byIcon(Icons.call));
      await tester.pumpAndSettle();
      expect(pair.phone.current?.mic, isTrue);
      expect(pair.phone.current?.video, isFalse);
      expect(camera, isEmpty);
      expect(find.text('Stumm'), findsOneWidget);
      await tester.ensureVisible(find.byIcon(Icons.call_end));
      await tester.tap(find.byIcon(Icons.call_end));
      await tester.pumpAndSettle();
      expect(pair.phone.busy, isFalse);
      expect(find.byType(CallBook), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
