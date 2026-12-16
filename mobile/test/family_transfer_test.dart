import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:app/family/catalog.dart';
import 'package:app/family/controller.dart';
import 'package:app/family/transfer.dart';
import 'package:app/mesh/mesh.dart';
import 'package:app/preparedness/sync.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinenacl/x25519.dart' show PineNaClUtils;

// Each phone has an independent encrypted mesh store, also across restarts.
// The Flutter secure-storage test adapter provides the two profile vaults.
class _Store implements MeshStore {
  final _key = PineNaClUtils.randombytes(32);
  Uint8List? bytes;

  @override
  Future<Uint8List> key() async => _key;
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

Future<void> _until(bool Function() check, String description) async {
  final elapsed = Stopwatch()..start();
  while (!check() && elapsed.elapsedMilliseconds < 9000) {
    await Future<void>.delayed(const Duration(milliseconds: 12));
  }
  expect(check(), isTrue, reason: description);
}

MeshMap _custom(
  String id,
  String name, {
  String category = 'Ausrüstung',
  String unit = 'kg',
  num qty = 1,
  String place = 'Regal',
}) => {
  'id': id,
  'name': name,
  'unit': unit,
  'qty': qty,
  'category': category,
  'place': place,
};

MeshMap _stock({String petName = 'Tierfutter'}) => {
  'people': 2,
  'days': 14,
  'market': 'Netto',
  'prices': {'Netto|water': 99},
  'favorites': ['paprika'],
  'stock': [
    {'id': 'w', 'product': 'water', 'qty': 4, 'place': 'Regal'},
    {'id': 'b', 'product': 'bread', 'qty': 2, 'place': 'Regal'},
    {'id': 't', 'product': 'torch', 'qty': 1, 'place': 'Regal'},
    {'id': 's', 'product': 'soap', 'qty': 3, 'place': 'Regal'},
    {'id': 'med', 'product': 'firstaid', 'qty': 1, 'place': 'Regal'},
    _custom('pet', petName, qty: 1.5),
    _custom('more', '  TIERFUTTER ', unit: 'KG', qty: 2),
    _custom('other', 'Tierfutter', unit: 'Dosen', qty: 3),
    _custom('private', 'Private Notiz'),
    _custom('rx', 'Arzneimittel', category: 'Gesundheit'),
    _custom('cold', 'Gekühlt', category: 'Essen', place: 'Kühlschrank'),
    _custom('frozen', 'Gefroren', category: 'Essen', place: 'Gefrierfach'),
    _custom('recipe', 'Gericht', category: 'Gekocht')..['recipe'] = 'paprika',
    _custom('old', 'Überfällig')..['date'] = '2000-01-01',
    _custom('late', 'Frist überschritten')..['deadline'] = 1,
    _custom('jug', 'Wasserkanister', category: 'Wasser', unit: 'Kanister')
      ..['liters'] = 5,
    _custom('extra', 'Riegel', category: 'Essen', unit: 'Stück', qty: 2)
      ..['kcal'] = 180,
  ],
  'cart': [
    {'product': 'water', 'qty': 6, 'checked': true},
    {'product': 'water', 'qty': 1, 'checked': false},
    {'product': 'bread', 'qty': 2},
    {'product': 'firstaid', 'qty': 5},
    {'name': 'Privater Einkauf', 'qty': 30, 'unit': 'Stück'},
  ],
};

MeshMap _member(FamilyController controller, String id) =>
    (controller.selected!['members'] as List).cast<MeshMap>().singleWhere(
      (m) => m['id'] == id,
    );

bool _isFragment(MeshLiveFrame f) =>
    f.signal &&
    f.bytes.length > 24 &&
    f.bytes[0] == 0xf7 &&
    f.bytes[1] == 0x27 &&
    f.bytes[2] == 1 &&
    f.bytes[3] == 1;

bool _isAck(MeshLiveFrame f) =>
    f.signal &&
    f.bytes.length == 24 &&
    f.bytes[0] == 0xf7 &&
    f.bytes[1] == 0x27 &&
    f.bytes[2] == 1 &&
    f.bytes[3] == 2;

class _Pair {
  final _storeA = _Store(), _storeB = _Store();
  late MeshService a, b;
  late FamilyController source, target;
  Future<void> Function()? _disconnect;
  bool paused = false;
  final fragments = <Uint8List>[];

  MeshMap get remote => _member(target, a.id);
  MeshMap? get summary => remote['summary'] as MeshMap?;

  Future<void> open({bool restart = false}) async {
    a = await MeshService.open(profile: 'a', name: 'Anna', store: _storeA);
    b = await MeshService.open(profile: 'b', name: 'Bert', store: _storeB);
    if (!restart) {
      final reply = await b.confirm(b.inspect(a.invitation()));
      final check = await a.confirm(a.inspect(reply!));
      await b.confirm(b.inspect(check!));
    }
    source = FamilyController('a', a, paused: () => paused);
    target = FamilyController('b', b);
    b.liveFrames.where(_isFragment).listen((f) => fragments.add(f.bytes));
    await source.open();
    await target.open();
  }

  Future<void> connect({bool ble = false}) async {
    _disconnect = await connectMeshLoopback(
      a,
      b,
      simulatedBlePayload: ble ? 20 : null,
    );
    await _until(
      () => a.canSendLive(b.id) && b.canSendLive(a.id),
      'Bestätigte Direktverbindung',
    );
  }

  Future<void> disconnect() async {
    await _disconnect?.call();
    _disconnect = null;
  }

  Future<void> shutdown() async {
    source.dispose();
    target.dispose();
    await disconnect();
    await a.stop();
    await b.stop();
    a.dispose();
    b.dispose();
  }

  void noMail() {
    for (final m in [a, b]) {
      expect(m.events, isEmpty);
      expect(m.pendingPackets, isEmpty);
      expect(m.bridgeParcels, isEmpty);
      expect(m.relayCount, 0);
    }
  }
}

void main() {
  test('cached family permissions bind to the item, not just its id', () {
    final item = {
      'id': 'a',
      'name': 'Lampe',
      'unit': 'Set',
      'category': 'Ausrüstung',
    };
    final member = {
      'customIds': ['a'],
      'customGrants': [item],
    };
    List<String> testRow(Map<String, dynamic> change) => matchingFamilyGrants({
      'stock': [
        {...item, ...change},
      ],
    }, member);
    expect(testRow({'qty': 3}), ['a']);
    expect(testRow({'name': 'Privat'}), isEmpty);
    expect(testRow({'unit': 'Karton'}), isEmpty);
    expect(testRow({'category': 'Hygiene'}), isEmpty);
    member.remove('customGrants');
    expect(testRow({}), isEmpty);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<_Pair> pair({MeshMap? stock, bool ble = false}) async {
    await PantryStore.save('a', jsonEncode(stock ?? _stock()));
    final p = _Pair();
    await p.open();
    addTearDown(p.shutdown);
    await p.connect(ble: ble);
    return p;
  }

  test(
    'Nur erlaubte Regalartikel und getrennte Einkaufszusagen verlassen den Haushalt',
    () {
      final s = _stock();
      // Imported data can contradict the catalog. Never reinterpret a private
      // health item as a public water supply just because the ID says water.
      for (final section in ['stock', 'cart']) {
        s[section].add({
          'id': 'conflict',
          'product': 'water',
          'category': 'Gesundheit',
          'place': 'Regal',
          'qty': 19,
        });
      }
      expect(familySummary(s, [], [], 42), isNull);
      expect(familySummary(s, [], ['rx', 'late'], 42), isNull);
      final data = familySummary(s, shareCategories, [
        'pet',
        'more',
        'other',
        'jug',
        'extra',
        'rx',
        'med',
        'cold',
        'frozen',
        'recipe',
        'old',
        'late',
      ], 42)!;
      expect(data['liters'], 11);
      expect(data['kcal'], 1380);
      expect(data['counts'], {'water': 4, 'bread': 2, 'torch': 1, 'soap': 3});
      expect(data['pending'], {'water': 7, 'bread': 2});
      final rows = (data['custom'] as List).cast<MeshMap>();
      expect(rows, hasLength(4));
      expect(rows.first, {'name': 'Tierfutter', 'unit': 'kg', 'qty': 3.5});
      expect(rows[1], {'name': 'Tierfutter', 'unit': 'Dosen', 'qty': 3});
      final text = jsonEncode(data);
      for (final private in [
        'Private Notiz',
        'Privater Einkauf',
        'Arzneimittel',
        'firstaid',
        'Gekühlt',
        'Gefroren',
        'Gericht',
        'Überfällig',
        'Frist überschritten',
        'Netto',
        'paprika',
        'prices',
        'favorites',
        'deadline',
      ]) {
        expect(text, isNot(contains(private)));
      }
      final isolated = familySummary(s, [], ['extra', 'jug'], 42)!;
      expect(isolated['liters'], isNull);
      expect(isolated['kcal'], isNull);
      expect(isolated['counts'], isEmpty);
      expect(isolated['pending'], isEmpty);
      expect(isolated['custom'], hasLength(2));
    },
  );

  test(
    'Kopplung allein teilt nichts. Freigabe je Kontakt und Widerruf über BLE',
    () async {
      final p = await pair(ble: true);
      await p.source.labelLocal('Bei Anna');
      await p.source.refresh();
      await p.target.refresh();
      expect(p.source.selectedId, 'local');
      expect(_member(p.source, 'me')['summary']['liters'], 11);
      expect(p.summary, isNull);
      expect(p.remote['label'], 'Anna');
      expect(p.fragments, isEmpty);
      for (final id in [
        'med',
        'rx',
        'cold',
        'frozen',
        'recipe',
        'old',
        'late',
      ]) {
        await expectLater(
          p.source.shareLocal(p.b.id, [], customIds: [id]),
          throwsException,
        );
      }
      await expectLater(
        p.source.shareLocal(p.b.id, ['Gesundheit']),
        throwsException,
      );
      await expectLater(
        p.source.shareLocal('unknown', ['Wasser']),
        throwsException,
      );
      expect(p.fragments, isEmpty);
      await p.source.shareLocal(p.b.id, ['Wasser'], customIds: ['pet']);
      await _until(() => p.summary != null, 'Erste persönliche Freigabe');
      expect(p.remote['label'], 'Bei Anna');
      expect(p.remote['categories'], ['Wasser']);
      expect(p.summary!['liters'], 6);
      expect(p.summary!['kcal'], isNull);
      expect(p.summary!['counts'], {'water': 4});
      expect(p.summary!['pending'], {'water': 7});
      expect(p.summary!['custom'], [
        {'name': 'Tierfutter', 'unit': 'kg', 'qty': 1.5},
      ]);
      expect(_member(p.source, p.b.id)['summary'], isNull);
      await p.source.shareLocal(p.b.id, []);
      await _until(() => p.summary == null, 'Widerruf statt altem Stand');
      expect(p.remote['categories'], isEmpty);
      expect(p.remote['label'], 'Anna');
      expect(_member(p.source, p.b.id)['toPeerCustom'], isEmpty);
      p.noMail();
    },
  );

  test(
    'Bestätigter Widerruf wird nach kurzer Trennung ohne privaten Namen wiederholt',
    () async {
      final p = await pair();
      var receipts = 0;
      final acks = p.a.liveFrames.where(_isAck).listen((_) => receipts++);
      addTearDown(acks.cancel);
      await p.source.labelLocal('Bei Anna');
      await p.source.shareLocal(p.b.id, ['Wasser']);
      await _until(() => receipts == 1, 'Empfang der Freigabe bestätigt');
      expect(p.remote['label'], 'Bei Anna');
      await p.source.shareLocal(p.b.id, []);
      await _until(() => receipts == 2, 'Empfang des Widerrufs bestätigt');
      expect(p.remote['label'], 'Anna');
      await p.source.labelLocal('Neuer privater Haushaltsname');
      await p.disconnect();
      expect(p.a.canSendLive(p.b.id), isFalse);
      await p.connect();
      await _until(
        () => receipts >= 3,
        'Widerruf auch nach kurzer Trennung erneut zugestellt',
      );
      for (final packet in p.fragments.skip(1)) {
        final text = utf8.decode(packet.sublist(24));
        expect(text, isNot(contains('Bei Anna')));
        expect(text, isNot(contains('Neuer privater Haushaltsname')));
        final doc = jsonDecode(text);
        expect(doc['categories'], isEmpty);
        expect(doc['summary'], isNull);
      }
      expect(p.remote['label'], 'Anna');
      expect(p.summary, isNull);
      p.noMail();
    },
  );

  test(
    'Neues Ziel bekommt den gleichen Stand, alte Übertragung wird gestoppt',
    () async {
      final p = await pair();
      final c = await MeshService.open(
        profile: 'c',
        name: 'Carla',
        store: _Store(),
      );
      addTearDown(() async {
        await c.stop();
        c.dispose();
      });
      final reply = await c.confirm(c.inspect(p.a.invitation()));
      final check = await p.a.confirm(p.a.inspect(reply!));
      await c.confirm(c.inspect(check!));
      addTearDown(await connectMeshLoopback(p.a, c));
      await _until(
        () => p.a.canSendLive(c.id) && c.canSendLive(p.a.id),
        'Drittes Gerät',
      );
      final gotB = <MeshMap>[], gotC = <MeshMap>[], receipts = <String>[];
      final sender = FamilyTransfer(p.a, (_, _) => false);
      final receiverB = FamilyTransfer(p.b, (peer, data) {
        gotB.add(data);
        return true;
      });
      final receiverC = FamilyTransfer(c, (peer, data) {
        gotC.add(data);
        return true;
      });
      addTearDown(sender.dispose);
      addTearDown(receiverB.dispose);
      addTearDown(receiverC.dispose);
      final acks = p.a.liveFrames
          .where(_isAck)
          .listen((f) => receipts.add(f.peerId));
      addTearDown(acks.cancel);
      void choose(String peer, String value) {
        sender.set({
          'gruppe/mitglied': (
            peer: peer,
            data: <String, dynamic>{'value': value},
          ),
        });
      }

      choose(p.b.id, 'gleich');
      await _until(() => receipts.contains(p.b.id), 'Erstes Gerät bestätigt');
      choose(c.id, 'gleich');
      await _until(
        () => receipts.contains(c.id),
        'Zweites Gerät bestätigt identischen Inhalt',
      );
      expect(gotB.single['value'], 'gleich');
      expect(gotC.single, gotB.single);
      final longValue = 'x' * 4300;
      final first = p.b.liveFrames.where(_isFragment).first;
      choose(p.b.id, longValue);
      await first.timeout(const Duration(seconds: 5));
      choose(c.id, longValue);
      await _until(
        () => gotC.length == 2,
        'Neues Gerät erhält kompletten Folgestand',
      );
      expect(gotC.last['value'], longValue);
      expect(gotB, hasLength(1));
      expect(p.fragments, hasLength(2));
      expect(c.events, isEmpty);
      p.noMail();
    },
  );

  test(
    'Umbenennung hebt die einzelne Freigabe auf, Einkauf bleibt Zusage',
    () async {
      final p = await pair();
      await p.source.shareLocal(p.b.id, ['Wasser'], customIds: ['pet']);
      await _until(() => p.summary != null, 'Vorheriger Stand');
      await PantryStore.save(
        'a',
        jsonEncode(_stock(petName: 'Neuer privater Name')),
      );
      await _until(
        () => p.summary?['custom']?.isEmpty == true,
        'Einzelfreigabe entfernt',
      );
      expect(_member(p.source, p.b.id)['toPeerCustom'], isEmpty);
      expect(jsonEncode(p.summary), isNot(contains('Neuer privater Name')));
      await p.source.buy('water', 3);
      await _until(
        () => p.summary?['pending']?['water'] == 10,
        'Aktualisierte Einkaufsliste',
      );
      await p.source.buyCustom('Freier Eintrag', 'Sack', 2.5);
      expect(p.summary!['liters'], 6);
      expect(jsonEncode(p.summary), isNot(contains('Freier Eintrag')));
      expect((await PantryStore.read('a'))!['cart'].last['qty'], 2.5);
      p.noMail();
    },
  );

  test(
    'Neustart ohne Netz behält Stand und Szenario, Widerruf folgt nach Wiederverbindung',
    () async {
      final p = await pair();
      await p.source.shareLocal(
        p.b.id,
        ['Wasser', 'Essen'],
        customIds: ['jug'],
      );
      await _until(() => p.summary?['liters'] == 11, 'Freigegebener Kanister');
      await p.target.include({'me', p.a.id});
      await p.target.options(
        withoutStock: {p.a.id},
        peopleOverride: {'me': 1},
        targetDays: 10,
      );
      await p.target.saveScenario('Nur eine Person bringt Vorrat mit');
      await p.target.customGoal('Tierfutter', 'kg', 4.5);
      final ids = (p.a.id, p.b.id);
      await p.shutdown();
      await p.open(restart: true);
      expect((p.a.id, p.b.id), ids);
      expect(p.a.canSendLive(p.b.id), isFalse);
      expect(p.summary!['liters'], 11);
      expect(p.target.withoutStock, {p.a.id});
      expect(p.target.peopleOverride, {'me': 1});
      expect(p.target.targetDays, 10);
      expect(p.target.goalFor('TIERFUTTER', 'KG'), 4.5);
      await p.target.include({'me'});
      await p.target.applyScenario('Nur eine Person bringt Vorrat mit');
      expect(p.target.included, {'me', p.a.id});
      expect(_member(p.source, p.b.id)['toPeerCustom'], ['jug']);
      await p.source.shareLocal(p.b.id, []);
      expect(p.summary!['liters'], 11);
      await p.connect();
      await p.source.refresh();
      await _until(() => p.summary == null, 'Widerruf nach Funkunterbrechung');
      await p.target.saveScenario('Nach dem Widerruf');
      await p.shutdown();
      await p.open(restart: true);
      expect(p.summary, isNull);
      p.noMail();
    },
  );

  test(
    'Große Freigabe erscheint erst nach dem letzten Fragment und vollständig',
    () async {
      final rows = [
        for (var i = 0; i < 32; i++)
          _custom('id$i', 'Ausrüstung $i · ${'ä' * 40}', qty: i + 1),
      ];
      final p = await pair(stock: _stock()..['stock'] = rows);
      final ids = rows.map((r) => r['id'] as String).toList();
      final sizes = <int>[];
      p.target.addListener(() {
        if (p.summary != null) sizes.add((p.summary!['custom'] as List).length);
      });
      await expectLater(
        p.source.shareLocal(p.b.id, [], customIds: [...ids, 'too-many']),
        throwsException,
      );
      await p.source.shareLocal(p.b.id, [], customIds: ids);
      await _until(
        () => sizes.isNotEmpty,
        'Vollständiger Empfang des mehrteiligen Pakets',
      );
      expect(sizes.toSet(), {32});
      expect(p.fragments.length, greaterThan(3));
      var offset = 0;
      final length = ByteData.sublistView(p.fragments.first).getUint16(20);
      for (final bytes in p.fragments) {
        expect(ByteData.sublistView(bytes).getUint16(22), offset);
        expect(bytes.length, lessThanOrEqualTo(874));
        offset += bytes.length - 24;
      }
      expect(offset, length);
      expect(p.summary!['custom'].last['qty'], 32);
      expect(p.summary!['liters'], isNull);
      p.noMail();
    },
  );

  test(
    'Abbruch im ersten Fragment gibt keine Teildaten preis, Folgestand ersetzt das Paket',
    () async {
      final rows = [
        for (var i = 0; i < 20; i++)
          _custom('large$i', 'Ausrüstung $i · ${'x' * 95}'),
      ];
      final p = await pair(stock: _stock()..['stock'].addAll(rows));
      final ids = rows.map((r) => r['id'] as String).toList();
      final partial = Completer<void>();
      final watch = p.b.liveFrames.where(_isFragment).listen((f) {
        if (!partial.isCompleted) {
          p.paused = true;
          partial.complete();
        }
      });
      addTearDown(watch.cancel);
      await p.source.shareLocal(p.b.id, ['Wasser'], customIds: ids);
      await partial.future.timeout(const Duration(seconds: 5));
      await p.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(p.summary, isNull);
      expect(p.fragments, hasLength(1));
      await p.source.shareLocal(p.b.id, ['Essen']);
      await p.connect();
      p.paused = false;
      await p.source.refresh();
      await _until(
        () => p.summary?['kcal'] == 1020,
        'Frische Freigabe nach Verbindungsabbruch',
      );
      expect(p.summary!['custom'], isEmpty);
      expect(p.summary!['liters'], isNull);
      expect(p.remote['categories'], ['Essen']);
      p.noMail();
    },
  );

  test(
    'Falscher Absender und unzulässige Gesundheitsdaten werden nicht als Familienstand übernommen',
    () async {
      final p = await pair();
      final sender = FamilyTransfer(p.a, (_, _) => false);
      addTearDown(sender.dispose);
      final snapshot = familySummary(_stock(), ['Wasser'], [], 123)!;
      void send(String from, MeshMap summary) {
        sender.set({
          'local': (
            peer: p.b.id,
            data: <String, dynamic>{
              'group': 'local',
              'from': from,
              'to': p.b.id,
              'label': 'Prüfhaushalt',
              'categories': ['Wasser'],
              'summary': summary,
            },
          ),
        });
      }

      send(p.b.id, snapshot);
      await _until(() => p.fragments.length == 1, 'Absenderprüfung');
      expect(p.summary, isNull);
      send(p.a.id, {
        ...snapshot,
        'counts': {'firstaid': 1},
      });
      await _until(() => p.fragments.length == 2, 'Ungültige Kategorie');
      expect(p.summary, isNull);
      send(p.a.id, snapshot);
      await _until(() => p.summary?['liters'] == 6, 'Gültiger Folgestand');
      await p.b.forget(p.a.id);
      expect((p.target.selected!['members'] as List), hasLength(1));
      p.noMail();
    },
  );
}
