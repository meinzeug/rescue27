import 'dart:convert';

import 'package:app/mesh/mesh.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinenacl/x25519.dart' show PineNaClUtils;

class _MemoryStore implements MeshStore {
  Uint8List? bytes;
  final _key = PineNaClUtils.randombytes(32);
  @override
  Future<Uint8List> key() async => _key;
  @override
  Future<void> put(Uint8List encrypted) async {
    bytes = Uint8List.fromList(encrypted);
  }

  @override
  Future<Uint8List?> read() async => bytes;
  @override
  Future<void> erase() async {
    bytes = null;
  }
}

Future<void> _until(bool Function() condition) async {
  final timer = Stopwatch()..start();
  while (!condition() && timer.elapsedMilliseconds < 8000) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(
    condition(),
    isTrue,
    reason: 'Keine bestätigte Übergabe innerhalb der Prüffrist.',
  );
}

Future<void> _pair(MeshService a, MeshService b) async {
  final invite = a.invitation();
  final question = b.inspect(invite);
  expect(question.stage, 'invite');
  final reply = await b.confirm(question);
  expect(b.peers.any((p) => p.id == a.id), isFalse);
  final check = a.inspect(reply!);
  expect(check.fingerprint, question.fingerprint);
  final finish = await a.confirm(check);
  expect(await b.confirm(b.inspect(finish!)), isNull);
  expect(() => a.inspect(reply), throwsFormatException);
  expect(() => b.inspect(invite), throwsFormatException);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<_MemoryStore> stores;
  late DateTime clock;
  Future<MeshService> phone(int i) => MeshService.open(
    profile: 'exercise-$i',
    name: 'Übung $i',
    store: stores[i],
    clock: () => clock,
  );
  setUp(() {
    clock = DateTime(2026, 12, 15, 12);
    stores = List.generate(6, (_) => _MemoryStore());
  });
  test(
    'Doppelstart und rascher Funkwechsel behalten genau einen Plattformkanal, auch bei verweigertem BLE',
    () async {
      const channel = MethodChannel('org.rescue27.app/radio');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'power') {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return {'charging': false, 'battery': 55, 'aware': true};
        }
        if (call.method == 'start') {
          final options = Map<String, dynamic>.from(call.arguments as Map);
          calls.add(options['ble'] ? 'all' : 'wifi');
          if (options['ble']) throw PlatformException(code: 'denied');
        }
        if (call.method == 'stop') calls.add('stop');
        return null;
      });
      final a = await phone(0);
      addTearDown(() async {
        await a.stop();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await Future.wait([a.start(), a.start(), a.start()]);
      expect(calls, ['all']);
      expect(a.radioStatus, contains('Funkfreigaben'));
      await Future.wait([
        a.start(bluetooth: false),
        a.stop(),
        a.start(bluetooth: false),
      ]);
      expect(calls, ['all', 'stop', 'wifi', 'stop', 'wifi']);
      expect(a.bluetooth, isFalse);
      expect(a.active, isTrue);
      expect(a.wifiAware, isTrue);
    },
  );
  test(
    'Nur eigene Ereignis-IDs und passende Aufgabenreferenzen. Neustart belebt keinen Widerruf wieder',
    () async {
      final a = await phone(0), b = await phone(1);
      await _pair(a, b);
      final job = await a.send(
        recipients: [b.id],
        kind: 'help',
        data: {'text': 'Übung'},
      );
      final initial = a.pendingPackets.single;
      expect(await b.receivePacket(initial), isTrue);
      for (final id in ['fremd', job, 'r-${a.id}-$job-1', 'a' * 22]) {
        await expectLater(
          b.send(recipients: [a.id], kind: 'help', data: {}, id: id),
          throwsFormatException,
        );
      }
      final ref = {'owner': a.id, 'task': job, 'revision': 1, 'answer': 'yes'};
      await expectLater(
        b.send(
          recipients: [a.id],
          kind: 'reply',
          id: 'r-${a.id}-$job-2',
          data: ref,
        ),
        throwsFormatException,
      );
      await b.send(
        recipients: [a.id],
        kind: 'reply',
        id: 'r-${a.id}-$job-1',
        data: ref,
      );
      final delayed = b.pendingPackets.last;
      await a.send(
        recipients: [b.id],
        kind: 'help',
        data: {},
        revoked: true,
        id: job,
        version: 2,
      );
      await b.receivePacket(a.pendingPackets.single);
      expect(b.events.single.revoked, isTrue);
      expect(b.pendingPackets.any((p) => p['id'] == delayed['id']), isFalse);
      final freshA = await phone(0), freshB = await phone(1);
      expect(await freshA.receivePacket(delayed), isFalse);
      await freshB.receivePacket(initial);
      expect(freshA.events.single.revoked, isTrue);
      expect(freshB.events.single.revoked, isTrue);
      await expectLater(
        freshA.send(
          recipients: [b.id],
          kind: 'help',
          data: {},
          id: job,
          version: 3,
        ),
        throwsFormatException,
      );
      await expectLater(
        freshB.send(
          recipients: [a.id],
          kind: 'reply',
          id: 'r-${a.id}-$job-1',
          version: 2,
          data: ref,
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'Offline-Test und seine Quittung bleiben auch mit Internet auf lokalen Wegen. BLE-Fragmente mit 20 Byte',
    () async {
      final a = await phone(0), b = await phone(1);
      await _pair(a, b);
      final text = 'ÜBUNG 🌿 ' * 112;
      await a.send(recipients: [b.id], kind: 'test', data: {'text': text});
      expect(a.pendingPackets.length, 1);
      expect(a.pendingCloudPackets, isEmpty);
      expect(await b.receivePacket(a.pendingPackets.single), isFalse);
      expect(b.events, isEmpty);
      bool ackObserved = false;
      b.addListener(() {
        if (b.pendingPackets.isNotEmpty) {
          ackObserved = true;
          expect(b.pendingCloudPackets, isEmpty);
        }
      });
      final close = await connectMeshLoopback(a, b, simulatedBlePayload: 20);
      addTearDown(close);
      await _until(() => a.events.single.status == 'Zugestellt');
      expect(ackObserved, isTrue);
      expect(a.testsSent, 1);
      expect(a.testsDelivered, 1);
      expect(b.testsSent, 0);
      expect((await phone(0)).testsDelivered, 1);
      expect(b.events.single.data['text'], text);
      expect(a.radioStatus, contains('Bluetooth LE'));
      expect(b.radioStatus, contains('Bluetooth LE'));
    },
  );
  test(
    'Geänderte lokale Datei oder falscher Schlüssel entschlüsselt keine Warteschlange',
    () async {
      final a = await phone(0), b = await phone(1);
      await _pair(a, b);
      await a.send(
        recipients: [b.id],
        kind: 'message',
        data: {'text': 'Übung'},
      );
      final valid = stores[0].bytes!;
      stores[2].bytes = Uint8List.fromList(valid);
      await expectLater(phone(2), throwsA(anything));
      stores[0].bytes![valid.length - 1] ^= 1;
      await expectLater(phone(0), throwsA(anything));
    },
  );
  test(
    'Austritt löscht Positionen, behält Versionsmarker und Widerruf, Pseudonym ändert keine Identität',
    () async {
      final a = await phone(0), b = await phone(1);
      final key = a.id;
      await a.rename('Test A');
      final saved = await phone(0);
      expect(saved.id, key);
      expect(b.inspect(saved.invitation()).name, 'Test A');
      await _pair(saved, b);
      final id = await saved.send(
        recipients: [b.id],
        kind: 'location',
        data: {'lat': 49.0},
      );
      final old = saved.pendingPackets.single;
      await b.receivePacket(old);
      await b.purgeLocations();
      final fresh = await phone(1);
      await fresh.receivePacket(old);
      expect(fresh.events, isEmpty);
      await saved.send(
        recipients: [b.id],
        kind: 'location',
        data: {},
        id: id,
        version: 2,
        revoked: true,
      );
      await saved.purgeLocations();
      expect(saved.pendingPackets.length, 1);
      expect(await fresh.receivePacket(saved.pendingPackets.single), isTrue);
      expect(fresh.events.single.revoked, isTrue);
      expect(fresh.events.single.data, isEmpty);
    },
  );
  test(
    'Nur die getrennte Demo erlaubt persönliche Dreier-Übung mit je einer öffentlichen Karte',
    () async {
      final phones = await Future.wait(List.generate(3, phone));
      if (!const bool.fromEnvironment('DEMO')) {
        expect(phones.first.exerciseCode, throwsStateError);
        return;
      }
      final codes = phones.map((p) => p.exerciseCode()).toList();
      for (var i = 0; i < 3; i++) {
        for (var j = 0; j < 3; j++) {
          if (i == j) continue;
          final pair = phones[i].inspect(codes[j]);
          expect(pair.stage, 'exercise');
          expect(await phones[i].confirm(pair), isNull);
          expect(() => phones[i].inspect(codes[j]), throwsFormatException);
        }
        expect(phones[i].peers.length, 2);
      }
      expect(phones.map((p) => p.id).toSet().length, 3);
      expect(
        phones[0].peers.first.fingerprint,
        phones[1].peers.first.fingerprint,
      );
    },
  );
  test(
    'Nur zwei freiwillige Kuriere pro Übergabe, direktes Ziel hat Vorrang und Rücknahme wird zuerst weitergereicht',
    () async {
      final phones = await Future.wait(List.generate(6, phone));
      final a = phones.first, c = phones.last;
      await _pair(a, c);
      final couriers = phones.sublist(1, 5);
      for (final b in couriers) {
        await _pair(a, b);
        await _pair(b, c);
        await b.configure(relay: true);
        addTearDown(await connectMeshLoopback(a, b));
      }
      await _until(() => a.peers.where((p) => p.direct).length == 4);
      await a.send(recipients: [c.id], kind: 'help', data: {'text': 'Übung'});
      await _until(() => couriers.where((b) => b.relayCount > 0).length >= 2);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(couriers.where((b) => b.relayCount > 0).length, 2);
      final b = couriers.firstWhere((b) => b.relayCount == 1);
      await b.configure(relay: false);
      expect(b.relayCount, 0);
      addTearDown(await connectMeshLoopback(a, c));
      await _until(() => a.events.single.status == 'Zugestellt');
      final original = a.events.single;
      await a.send(
        recipients: [c.id],
        kind: 'help',
        id: original.id,
        version: 2,
        revoked: true,
        data: {},
      );
      await _until(() => c.events.single.revoked);
      expect(couriers.where((b) => b.relayCount > 0).length, 1);
    },
  );
  test(
    'Batteriesimulation an der nativen Schnittstelle prüft Sparbetrieb, Reserve und freiwillige Verstärkung',
    () async {
      const channel = MethodChannel('org.rescue27.app/radio');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var charging = false;
      int level = 25;
      var mode = <String, dynamic>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'power') {
          return {'charging': charging, 'battery': level, 'aware': true};
        }
        if (call.method == 'start') {
          mode = Map<String, dynamic>.from(call.arguments as Map);
        }
        return null;
      });
      final a = await phone(0);
      addTearDown(() async {
        await a.stop();
        messenger.setMockMethodCallHandler(channel, null);
      });
      await a.start(bluetooth: false);
      expect(mode['ble'], isFalse);
      expect(mode['prompt'], isFalse);
      expect(mode['gap'], 45);
      await a.start();
      expect(mode['prompt'], isTrue);
      level = 12;
      await a.configure(reserve: 15, boost: true);
      expect(mode['paused'], isTrue);
      expect(mode['ble'], isFalse);
      charging = true;
      await a.configure();
      expect(mode['paused'], isFalse);
      expect(mode['gap'], 5);
      await a.configure(boost: false);
      expect(mode['gap'], 15);
    },
  );
  test(
    'Persönliche QR-Verbindung bindet zwei Schlüssel einmalig und lehnt falsche QR-Arten ab',
    () async {
      final a = await phone(0), b = await phone(1), c = await phone(2);
      expect(() => b.inspect('RESCUE27:GERAET:1:42'), throwsFormatException);
      final old = a.invitation();
      expect(() => a.inspect(old), throwsFormatException);
      clock = clock.add(const Duration(minutes: 11));
      expect(() => b.inspect(old), throwsFormatException);
      final fresh = a.invitation(), reply = await b.confirm(b.inspect(fresh));
      expect(() => c.inspect(reply!), throwsFormatException);
      expect(() => b.inspect(fresh), throwsFormatException);
      expect(a.peers, isEmpty);
      await _pair(a, c);
      expect(a.peers.single.id, c.id);
      expect(a.cardId(c.publicCard), c.id);
    },
  );
  test(
    'Nur das Ziel quittiert. Server, Manipulation, Fremde und Replay erzeugen keine zweite Nutzlast',
    () async {
      final a = await phone(0), b = await phone(1), c = await phone(2);
      await _pair(a, b);
      await a.send(
        recipients: [b.id, b.id],
        kind: 'help',
        data: {'text': 'Übung: Strom für die Pumpe'},
      );
      final p = a.pendingPackets.single;
      expect(jsonEncode(p), isNot(contains('Strom')));
      expect(
        utf8.decode(stores[0].bytes!, allowMalformed: true),
        isNot(contains('Pumpe')),
      );
      expect(await c.receivePacket(p), isFalse);
      await a.markSent(p['id']);
      expect(a.events.single.status, 'Unterwegs');
      for (final key in ['sig', 'id', 'box', 'to', 'expires', 'priority']) {
        final q = {
          ...p,
          key: key == 'expires'
              ? p[key] + 1
              : key == 'priority'
              ? 2
              : 'a${p[key].toString().substring(1)}',
        };
        if (q[key] == p[key]) q[key] = 'b${p[key].toString().substring(1)}';
        expect(await b.receivePacket(q), isFalse);
      }
      expect(b.events, isEmpty);
      expect(await b.receivePacket(p), isTrue);
      expect(await b.receivePacket(p), isTrue);
      expect(b.events.length, 1);
      final ack = b.pendingPackets.single;
      expect(await a.receivePacket({...ack, 'sig': p['sig']}), isFalse);
      expect(a.events.single.status, 'Unterwegs');
      expect(a.events.single.acknowledgedAt, isNull);
      clock = clock.add(const Duration(seconds: 13));
      final firstAck = clock;
      expect(await a.receivePacket(ack), isTrue);
      expect(a.events.single.acknowledgedAt, firstAck);
      expect(b.events.single.acknowledgedAt, isNull);
      clock = clock.add(const Duration(minutes: 3));
      expect(await a.receivePacket(ack), isTrue);
      expect(a.events.single.acknowledgedAt, firstAck);
      expect(a.events.single.status, 'Zugestellt');
      expect(a.pendingPackets, isEmpty);
      final restarted = await phone(0);
      expect(restarted.events.single.status, 'Zugestellt');
      expect(restarted.events.single.acknowledgedAt, firstAck);
      expect(restarted.id, a.id);
    },
  );
  test(
    'Echte TCP-Loopback-Verbindung übergibt Nachricht und Antwort je einmal trotz zweier Verbindungen',
    () async {
      final a = await phone(0), b = await phone(1);
      await _pair(a, b);
      final end = await connectMeshLoopback(a, b);
      final alternate = await connectMeshLoopback(a, b);
      addTearDown(end);
      addTearDown(alternate);
      await _until(() => a.peers.single.direct && b.peers.single.direct);
      await a.send(
        recipients: [b.id],
        kind: 'message',
        data: {'text': 'Übung: Strom?'},
      );
      await _until(() => a.events.single.status == 'Zugestellt');
      await b.send(
        recipients: [a.id],
        kind: 'message',
        data: {'text': 'Übung: Ja'},
      );
      await _until(() => b.events.last.status == 'Zugestellt');
      expect(a.events.length, 2);
      expect(b.events.length, 2);
      expect(a.events.last.data['text'], 'Übung: Ja');
    },
  );
  test(
    'Übung mit sechs Handys, zwei getrennten Gruppen, zeitversetztem Kontakt, Neustart und ACK-Rückweg',
    () async {
      final all = await Future.wait(List.generate(6, phone));
      final [a, b, c, d, e, f] = all;
      for (final (x, y) in [(a, b), (b, c), (a, c), (c, d), (e, f)]) {
        await _pair(x, y);
      }
      await b.configure(relay: true);
      final foreign = await connectMeshLoopback(a, e);
      final other = await connectMeshLoopback(e, f);
      final isolated = await connectMeshLoopback(c, d);
      await _until(() => e.peers.single.direct && c.peers.last.direct);
      await a.send(
        recipients: [c.id],
        kind: 'help',
        data: {'text': 'Übung: Akku leer'},
      );
      expect(a.events.single.status, 'Wartet auf Verbindung');
      final first = await connectMeshLoopback(a, b, simulatedBlePayload: 20);
      await _until(
        () => a.events.single.status == 'Unterwegs' && b.relayCount == 1,
      );
      expect(b.events, isEmpty);
      expect(b.pendingPackets, isEmpty);
      await first();
      await isolated();
      await foreign();
      await other();
      final courier = await phone(1);
      expect(courier.relayCount, 1);
      clock = clock.add(const Duration(hours: 2));
      final second = await connectMeshLoopback(courier, c);
      await _until(
        () =>
            c.events.length == 1 &&
            courier.relayCount == 1 &&
            c.pendingPackets.isNotEmpty,
      );
      expect(c.events.single.data['text'], 'Übung: Akku leer');
      expect(c.peers.firstWhere((p) => p.id == a.id).viaRelay, isFalse);
      expect(a.events.single.status, 'Unterwegs');
      await Future<void>.delayed(const Duration(milliseconds: 160));
      await second();
      final back = await connectMeshLoopback(
        courier,
        a,
        simulatedBlePayload: 182,
      );
      await _until(() => a.events.single.status == 'Zugestellt');
      await back();
      expect(c.events.length, 1);
      expect(courier.events, isEmpty);
      for (final stranger in [d, e, f]) {
        expect(stranger.events, isEmpty);
        expect(stranger.relayCount, 0);
      }
    },
  );
  test(
    'Funk aus, Warteschlange bleibt, Rücknahme geht vor, alte Version und abgelaufene Kopien bleiben unwirksam',
    () async {
      final a = await phone(0), b = await phone(1);
      await _pair(a, b);
      final eid = await a.send(
        recipients: [b.id],
        kind: 'help',
        data: {'text': 'Übung: Wasser'},
      );
      final old = a.pendingPackets.single;
      final restored = await phone(0);
      expect(restored.pendingPackets.single, old);
      await restored.send(
        recipients: [b.id],
        kind: 'help',
        data: {},
        id: eid,
        version: 2,
        revoked: true,
      );
      expect(restored.pendingPackets.length, 1);
      expect(await b.receivePacket(restored.pendingPackets.single), isTrue);
      expect(await b.receivePacket(old), isFalse);
      final restarted = await phone(1);
      expect(await restarted.receivePacket(old), isFalse);
      expect(restarted.events.single.revoked, isTrue);
      expect(restarted.events.single.data, isEmpty);
      clock = clock.add(const Duration(days: 2));
      expect(await restarted.receivePacket(old), isFalse);
      expect(restored.pendingPackets, isEmpty);
      expect(restored.events.single.status, 'Nicht versendet');
    },
  );
  test(
    'Ablauf löscht Standortdaten. Unklare Zustellung bleibt ehrlich und lässt sich erneut senden',
    () async {
      final a = await phone(0), b = await phone(1);
      await _pair(a, b);
      await a.send(
        recipients: [b.id],
        kind: 'location',
        data: {'point': 'Übung: Park'},
        ttl: const Duration(minutes: 5),
      );
      await b.receivePacket(a.pendingPackets.single);
      await a.send(
        recipients: [b.id],
        kind: 'message',
        data: {'text': 'Übung'},
        ttl: const Duration(minutes: 5),
      );
      await a.markSent(a.pendingPackets.last['id']);
      clock = clock.add(const Duration(minutes: 6));
      expect(a.events.single.status, 'Zustellung unklar');
      expect(b.events, isEmpty);
      final fresh = await phone(1);
      expect(fresh.events, isEmpty);
      await a.retry(a.events.single);
      expect(a.events.single.version, 2);
      expect(a.events.single.status, 'Wartet auf Verbindung');
      await a.forget(b.id);
      expect(a.pendingPackets, isEmpty);
      expect(a.peers, isEmpty);
      await a.erase();
      expect(stores[0].bytes, isNull);
    },
  );
}
