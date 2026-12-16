import 'dart:convert';
import 'dart:typed_data';
import 'package:app/mesh/mesh.dart';
import 'package:app/bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinenacl/x25519.dart' show PineNaClUtils;

class Vault implements MeshStore {
  Uint8List? bytes;
  final secret = PineNaClUtils.randombytes(32);
  @override
  Future<Uint8List> key() async => secret;
  @override
  Future<Uint8List?> read() async => bytes;
  @override
  Future<void> put(Uint8List encrypted) async {
    bytes = Uint8List.fromList(encrypted);
  }

  @override
  Future<void> erase() async {
    bytes = null;
  }
}

Future<void> until(bool Function() check) async {
  for (int n = 0; n < 300; n++) {
    if (check()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(check(), isTrue);
}

void main() {
  late List<Vault> vaults;
  late MeshService a, b, c, d;
  late DateTime clock;
  Future<MeshService> open(int i) async {
    final m = await MeshService.open(
      profile: 'phone$i',
      name: 'Person Nr. $i',
      store: vaults[i],
      clock: () => clock,
    );
    await m.setNetwork(true);
    return m;
  }

  setUp(() async {
    clock = DateTime.utc(2026, 12, 15, 23, 45);
    vaults = List.generate(4, (_) => Vault());
    a = await open(0);
    b = await open(1);
    c = await open(2);
    d = await open(3);
    await a.trustCard(c.publicCard);
    await c.trustCard(a.publicCard);
    await b.configure(relay: true);
  });
  test(
    'Fremde Kuriere verbinden zwei bestätigte Endpunkte ohne Adressbuchzugriff',
    () async {
      await a.send(
        recipients: [c.id],
        kind: 'message',
        data: {'text': 'Akku in der Werkstatt'},
      );
      final disconnect = await connectMeshLoopback(
        a,
        b,
        simulatedBlePayload: 20,
      );
      await until(
        () => a.events.single.status == 'Unterwegs' && b.relayCount == 1,
      );
      expect(b.peers, isEmpty);
      expect(b.events, isEmpty);
      expect(b.networkLinked, true);
      final outer = jsonEncode(b.bridgeParcels);
      for (final secret in [
        a.id,
        c.id,
        'Werkstatt',
        'Person Nr.',
        a.pendingPackets.single['id'],
      ]) {
        expect(outer, isNot(contains(secret)));
      }
      await disconnect();
      b.dispose();
      clock = clock.add(const Duration(hours: 2));
      b = await open(1);
      expect(b.relayCount, 1);
      await d.configure(relay: true);
      final later = await connectMeshLoopback(b, d);
      await until(() => d.relayCount == 1);
      await later();
      final arrived = await connectMeshLoopback(d, c);
      await until(() => c.events.length == 1 && d.relayCount == 2);
      expect(c.events.single.data['text'], 'Akku in der Werkstatt');
      await arrived();
      final back = await connectMeshLoopback(d, a);
      await until(() => a.events.single.status == 'Zugestellt');
      expect(a.events.single.acknowledgedAt, clock.toLocal());
      expect(a.peers.length, 1);
      expect(d.peers, isEmpty);
      expect(d.events, isEmpty);
      await back();
    },
  );
  test(
    'Ohne Zustimmung kein Zwischenspeicher, keine falsche Zustellung',
    () async {
      await a.send(recipients: [c.id], kind: 'help', data: {'text': 'Akku'});
      final disconnect = await connectMeshLoopback(a, d);
      await until(() => d.networkLinked);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(d.events, isEmpty);
      expect(d.relayCount, 0);
      expect(a.events.single.status, 'Wartet auf Verbindung');
      await disconnect();
    },
  );
  test(
    'Internetbrücke erkennt zeitversetzte Tagescodes, manipulierte Pakete und Kopien',
    () async {
      await a.send(
        recipients: [c.id],
        kind: 'message',
        data: {'text': 'Treffen'},
      );
      final close = await connectMeshLoopback(a, b);
      await until(() => b.bridgeParcels.length == 1);
      final p = b.bridgeParcels.single;
      await close();
      clock = clock.add(const Duration(hours: 1));
      expect(c.bridgeBuckets, contains(p['bucket']));
      expect(d.bridgeBuckets, isEmpty);
      expect(await d.fromBridge(p), false);
      expect(await c.fromBridge({...p, 'sealed': 'geändert'}), false);
      expect(await c.fromBridge(p), true);
      expect(await c.fromBridge(p), false);
      expect(c.events.single.data['text'], 'Treffen');
      expect(a.events.single.status, isNot('Zugestellt'));
      await b.configure(relay: false);
      expect(b.relayCount, 0);
      expect(b.bridgeParcels, isEmpty);
    },
  );
  test(
    'Funkprobe erreicht fremden Kurier, aber niemals dessen Internetbrücke',
    () async {
      await a.send(recipients: [c.id], kind: 'test', data: {'text': 'TEST'});
      final close = await connectMeshLoopback(a, b);
      await until(() => b.relayCount == 1);
      await close();
      expect(b.bridgeParcels, isEmpty);
      await b.setNetwork(false);
      expect(b.relayCount, 0);
    },
  );

  test(
    'Zwei getrennte Funkinseln verbinden sich über zwei freiwillige IP-Brücken, inklusive signiertem Rückweg',
    () async {
      final cloud = <String, MeshMap>{};
      Future<MeshMap> gateway(MeshMap request) async {
        if (request['action'] == 'bridgePut') {
          cloud.putIfAbsent(
            request['id'],
            () => Map.of(request)..remove('action'),
          );
          return {'ok': true};
        }
        final buckets = request['buckets'] as List;
        return {
          'items': cloud.values
              .where((row) => buckets.contains(row['bucket']))
              .toList(),
        };
      }

      await d.configure(relay: true);
      final first = InternetBridge('b', b, gateway)..enabled = true;
      final second = InternetBridge('d', d, gateway)..enabled = true;
      await first.sync();
      await second.sync();
      await a.send(
        recipients: [c.id],
        kind: 'message',
        data: {'text': 'Jenseits des Ortes'},
      );
      final ab = await connectMeshLoopback(a, b);
      await until(
        () => b.relayCount == 1 && a.events.single.status == 'Unterwegs',
      );
      await ab();
      await first.sync();
      expect(cloud.length, 1);
      expect(jsonEncode(cloud), isNot(contains('Jenseits')));
      expect(jsonEncode(cloud), isNot(contains(c.id)));
      final cd = await connectMeshLoopback(c, d, simulatedBlePayload: 20);
      await until(() => c.events.length == 1 && d.relayCount == 1);
      await cd();
      expect(c.events.single.data['text'], 'Jenseits des Ortes');
      await second.sync();
      expect(cloud.length, 2);
      expect(a.events.single.status, 'Unterwegs');
      final back = await connectMeshLoopback(a, b);
      await until(() => a.events.single.status == 'Zugestellt');
      expect(b.events, isEmpty);
      expect(d.events, isEmpty);
      await back();
    },
  );
}
