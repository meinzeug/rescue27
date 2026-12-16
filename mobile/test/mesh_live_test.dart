import 'dart:typed_data';

import 'package:app/mesh/mesh.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store implements MeshStore {
  int writes = 0;
  @override
  Future<Uint8List> key() async => Uint8List(32);
  @override
  Future<Uint8List?> read() async => null;
  @override
  Future<void> put(Uint8List encrypted) async {
    writes++;
  }

  @override
  Future<void> erase() async {}
}

Future<void> _until(bool Function() check) async {
  final watch = Stopwatch()..start();
  while (!check() && watch.elapsedMilliseconds < 7000) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(check(), isTrue);
}

Future<void> _pair(MeshService a, MeshService b) async {
  final response = await b.confirm(b.inspect(a.invitation()));
  final result = await a.confirm(a.inspect(response!));
  await b.confirm(b.inspect(result!));
}

Uint8List _bytes(int length, [int seed = 0]) =>
    Uint8List.fromList(List.generate(length, (n) => (n + seed) & 255));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MeshService a, b;
  late _Store left, right;
  late List<MeshLiveFrame> receivedA, receivedB;
  setUp(() async {
    left = _Store();
    right = _Store();
    a = await MeshService.open(profile: 'live-a', name: 'A', store: left);
    b = await MeshService.open(profile: 'live-b', name: 'B', store: right);
    receivedA = [];
    receivedB = [];
    a.liveFrames.listen(receivedA.add);
    b.liveFrames.listen(receivedB.add);
    addTearDown(() async {
      await a.stop();
      await b.stop();
      a.dispose();
      b.dispose();
    });
  });
  test(
    'Live-Daten bleiben aus Relays und dem persistenten Postfach heraus',
    () async {
      await a.setNetwork(true);
      await b.setNetwork(true);
      await a.configure(relay: true);
      await b.configure(relay: true);
      addTearDown(await connectMeshLoopback(a, b));
      await _until(() => a.networkLinked && b.networkLinked);
      expect(a.liveTransport(b.id), isNull);
      expect(a.sendLive(b.id, _bytes(20), signal: true), isFalse);
      expect(b.sendLive(a.id, _bytes(210)), isFalse);
      expect(a.pendingPackets, isEmpty);
      expect(a.bridgeParcels, isEmpty);
      expect(receivedA, isEmpty);
      expect(receivedB, isEmpty);
    },
  );
  test(
    'TCP transportiert Signale, Ton und ein segmentiertes 34-KiB-Bild neben Nachrichten',
    () async {
      await _pair(a, b);
      expect(a.sendLive(b.id, _bytes(10)), isFalse);
      final raw = <Uint8List>[];
      final end = await connectMeshLoopback(
        a,
        b,
        interceptLeft: (bytes) {
          if (bytes.first == 0) raw.add(bytes);
          return bytes;
        },
      );
      addTearDown(end);
      await _until(() => a.canSendLive(b.id) && b.canSendLive(a.id));
      expect(a.liveTransport(b.id), 'WLAN');
      expect(a.sendLive(b.id, Uint8List(0)), isFalse);
      expect(a.sendLive(b.id, _bytes(1025), signal: true), isFalse);
      expect(a.sendLive(b.id, _bytes(34 * 1024 + 1)), isFalse);
      final before = (left.writes, right.writes);
      final signal = _bytes(1024);
      final video = _bytes(34 * 1024);
      expect(a.sendLive(b.id, video), isTrue);
      expect(a.sendLive(b.id, _bytes(210)), isTrue);
      expect(a.sendLive(b.id, signal, signal: true), isTrue);
      signal.fillRange(0, signal.length, 0);
      expect(b.sendLive(a.id, _bytes(164, 50)), isTrue);
      await _until(() => receivedA.isNotEmpty && receivedB.length >= 3);
      expect(receivedB.map((f) => f.signal), [true, false, false]);
      expect(receivedB.map((f) => f.peerId).toSet(), {a.id});
      expect(receivedB.first.bytes, _bytes(1024));
      expect(receivedB[1].bytes, _bytes(210));
      expect(receivedB[2].bytes, video);
      expect(receivedA.single.peerId, b.id);
      expect(receivedA.single.bytes, _bytes(164, 50));
      expect(raw.first.length, 1024 + 24);
      expect(raw.first.sublist(24), isNot(_bytes(1024)));
      expect((left.writes, right.writes), before);
      expect(a.events, isEmpty);
      expect(a.pendingPackets, isEmpty);
      await a.send(
        recipients: [b.id],
        kind: 'message',
        data: {'text': 'Nach dem Anruf'},
      );
      await _until(() => a.events.single.status == 'Zugestellt');
      expect(b.events.single.data['text'], 'Nach dem Anruf');
      await end();
      expect(b.canSendLive(a.id), isFalse);
    },
  );
  test(
    'BLE und Wi-Fi Aware tragen nur Sprache und Signale, WLAN hat Vorrang',
    () async {
      await _pair(a, b);
      addTearDown(await connectMeshLoopback(a, b, simulatedBlePayload: 1));
      await _until(() => a.canSendLive(b.id) && b.canSendLive(a.id));
      expect(a.liveTransport(b.id), 'Bluetooth');
      expect(a.sendLive(b.id, _bytes(211)), isFalse);
      expect(a.sendLive(b.id, _bytes(210)), isTrue);
      expect(b.sendLive(a.id, _bytes(380), signal: true), isTrue);
      await _until(() => receivedA.length == 1 && receivedB.length == 1);
      expect(receivedA.single.bytes, _bytes(380));
      expect(receivedB.single.bytes, _bytes(210));
      final aware = await connectMeshLoopback(
        a,
        b,
        simulatedAware: true,
        simulatedBlePayload: 180,
      );
      addTearDown(aware);
      await _until(() => a.liveTransport(b.id) == 'Wi-Fi Aware');
      expect(a.sendLive(b.id, _bytes(1024)), isFalse);
      expect(a.sendLive(b.id, _bytes(200)), isTrue);
      await _until(() => receivedB.length == 2);
      final tcp = await connectMeshLoopback(a, b);
      addTearDown(tcp);
      await _until(() => a.liveTransport(b.id) == 'WLAN');
      await tcp();
      expect(a.liveTransport(b.id), 'Wi-Fi Aware');
      await aware();
      expect(a.liveTransport(b.id), 'Bluetooth');
      await a.forget(b.id);
      expect(a.sendLive(b.id, _bytes(200)), isFalse);
      await _until(() => !b.canSendLive(a.id));
    },
  );
  test(
    'Bei Rückstau erhält das Anrufsignal Vorrang und nur aktuelle Sprachdaten bleiben',
    () async {
      await _pair(a, b);
      addTearDown(
        await connectMeshLoopback(
          a,
          b,
          simulatedBlePayload: 20,
          writeDelay: const Duration(milliseconds: 4),
        ),
      );
      await _until(() => a.canSendLive(b.id) && b.canSendLive(a.id));
      for (var i = 0; i < 100; i++) {
        expect(a.sendLive(b.id, _bytes(202, i)), isTrue);
      }
      expect(a.sendLive(b.id, _bytes(70), signal: true), isTrue);
      await _until(() => receivedB.length >= 3);
      expect(receivedB.first.signal, isTrue);
      expect(receivedB[1].bytes[0], 97);
      expect(receivedB[2].bytes[0], 98);
      await _until(() => receivedB.length == 4);
      expect(receivedB.last.bytes[0], 99);
      for (var i = 0; i < 5; i++) {
        expect(a.sendLive(b.id, _bytes(205, i)), isTrue);
        await _until(() => receivedB.length == 5 + i);
      }
      await a.stop();
      expect(a.canSendLive(b.id), isFalse);
      expect(a.pendingPackets, isEmpty);
    },
  );
  test('Manipulierte Steuerdaten werden nicht als Anruf zugestellt', () async {
    await _pair(a, b);
    addTearDown(
      await connectMeshLoopback(
        a,
        b,
        interceptLeft: (bytes) {
          if (bytes.first == 0) bytes[bytes.length - 1] ^= 1;
          return bytes;
        },
      ),
    );
    await _until(() => a.canSendLive(b.id) && b.canSendLive(a.id));
    expect(a.sendLive(b.id, _bytes(109), signal: true), isTrue);
    await _until(() => !b.canSendLive(a.id));
    expect(receivedB, isEmpty);
    expect(b.events, isEmpty);
  });

  test('Ein altes Anrufsignal ist nach Neuverbindung ungültig', () async {
    await _pair(a, b);
    Uint8List? recorded;
    final end = await connectMeshLoopback(
      a,
      b,
      interceptLeft: (bytes) {
        if (bytes.first == 0) recorded ??= Uint8List.fromList(bytes);
        return bytes;
      },
    );
    addTearDown(end);
    await _until(() => a.canSendLive(b.id) && b.canSendLive(a.id));
    expect(a.sendLive(b.id, _bytes(59), signal: true), isTrue);
    await _until(() => receivedB.length == 1);
    await end();
    expect(recorded, isNotNull);
    addTearDown(
      await connectMeshLoopback(
        a,
        b,
        interceptLeft: (bytes) => bytes.first == 0 ? recorded! : bytes,
      ),
    );
    await _until(() => a.canSendLive(b.id) && b.canSendLive(a.id));
    expect(a.sendLive(b.id, _bytes(59), signal: true), isTrue);
    await _until(() => !b.canSendLive(a.id));
    expect(receivedB.length, 1);
  });

  test(
    'Ein langsames Gegenüber begrenzt das Sendefenster auch nach nativer Annahme',
    () async {
      await _pair(a, b);
      int sent = 0;
      addTearDown(
        await connectMeshLoopback(
          a,
          b,
          interceptLeft: (bytes) {
            if (bytes.first != 0) return bytes;
            sent++;
            return Uint8List(0);
          },
        ),
      );
      await _until(() => a.canSendLive(b.id) && b.canSendLive(a.id));
      for (var i = 0; i < 15; i++) {
        expect(a.sendLive(b.id, _bytes(200, i)), isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(sent, 3);
      for (var i = 0; i < 4; i++) {
        expect(a.sendLive(b.id, _bytes(20, i), signal: true), isTrue);
      }
      expect(a.sendLive(b.id, _bytes(20), signal: true), isFalse);
      await _until(() => sent == 5);
      expect(receivedB, isEmpty);
      expect(a.events, isEmpty);
    },
  );
}
