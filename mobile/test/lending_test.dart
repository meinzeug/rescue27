import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:app/lending/controller.dart';
import 'package:app/lending/core.dart';
import 'package:app/lending/demo.dart';
import 'package:app/lending/lending.dart' show cleanDeviceImage;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

class MemoryStore implements LoanStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  final denied = throwsA(isA<LoanError>());
  late PracticeNetwork n;
  late int time;
  late bool offline;
  late MemoryStore store;
  LendingController client(
    String uid, {
    MemoryStore? storage,
    LoanGateway? gateway,
  }) => LendingController(
    userId: uid,
    name: n.people[uid]['name'],
    store: storage ?? store,
    clock: () => time,
    gateway:
        gateway ??
        (p) async {
          if (offline) throw const SocketException('test');
          return n.callAs(uid, p);
        },
  );
  Future<Json> get(String uid, String action, [Json args = const {}]) =>
      n.callAs(uid, {'action': action, ...args});
  Future<List<Json>> search(String user, [String query = '']) async =>
      rows((await get(user, 'search', {'query': query}))['items']);
  Future<Json> flex(String uid) async => (await search(uid, 'Flex')).single;
  setUp(() {
    time = DateTime(2026, 12, 15).millisecondsSinceEpoch;
    n = PracticeNetwork(now: () => time);
    store = MemoryStore();
    offline = false;
  });

  test(
    'A–F: one device per person, exact radius 1 to 4, shortest path without duplicates',
    () async {
      n.items.clear();
      for (final id in n.people.keys) {
        await get(id, 'save', {'name': 'Gerät $id', 'share': 4});
      }
      for (int depth = 1; depth <= 4; depth++) {
        await get('A', 'profile', {'depth': depth});
        final visible = (await search('A')).where((v) => v['ownerId'] != 'A');
        expect(visible.length, depth);
        expect(visible.any((d) => d['ownerId'] == 'F'), isFalse);
      }
      n.connect('A', 'D');
      final result = await search('A');
      expect(result.singleWhere((v) => v['ownerId'] == 'D')['degree'], 1);
      expect(result.singleWhere((v) => v['ownerId'] == 'F')['degree'], 3);
    },
  );

  test(
    'Per-device reach, friend consent, direct photo and detail checks',
    () async {
      final device = await get('C', 'save', {
        'name': 'Privater Sauger',
        'photo': 'AA==',
      });
      await get('A', 'profile', {'depth': 4});
      for (final action in ['detail', 'photo', 'request']) {
        await expectLater(get('A', action, {'id': device['id']}), denied);
      }
      await get('C', 'save', {
        'name': device['name'],
        'id': device['id'],
        'share': 2,
      });
      expect((await search('A', 'Sauger')).single['degree'], 2);
      expect((await get('A', 'photo', {'id': device['id']}))['photo'], 'AA==');
      await get('B', 'profile', {'relay': false});
      expect(await search('A', 'Sauger'), isEmpty);
      await expectLater(get('A', 'detail', {'id': device['id']}), denied);
      expect((await flex('A'))['ownerName'], 'Ben');
    },
  );

  test(
    'Alternative path and bilateral block invalidate an old detail view',
    () async {
      n.connect('A', 'D');
      await get('A', 'profile', {'depth': 4});
      final c = client('A');
      addTearDown(c.dispose);
      await c.start();
      final device = c.results.singleWhere((v) => v['ownerId'] == 'C');
      await c.watch(device['id']);
      await get('A', 'removeFriend', {'uid': 'B'});
      await c.refresh();
      expect(c.device(device['id'])?['degree'], 2);
      n.connect('A', 'B');
      await get('C', 'block', {'uid': 'A'});
      await expectLater(get('A', 'request', {'id': device['id']}), denied);
      await c.refresh();
      expect(c.device(device['id']), isNull);
    },
  );

  test(
    'Two requests stay open, exactly one approval, no private borrower data leaks',
    () async {
      n.connect('B', 'D');
      final id = (await flex('A'))['id'];
      for (final who in ['A', 'C']) {
        await get(who, 'request', {'id': id});
      }
      expect((await flex('A'))['loaned'], isFalse);
      final approval = await Future.wait(
        ['A', 'C'].map((who) async {
          try {
            await get('B', 'approve', {'id': id, 'uid': who});
            return 'ok';
          } on LoanError catch (e) {
            return e.message;
          }
        }),
      );
      expect(approval, unorderedEquals(['ok', 'Schon vergeben']));
      final observer = await flex('D');
      expect(observer['loaned'], isTrue);
      expect(observer.containsKey('borrowerName'), isFalse);
      expect(observer.containsKey('borrowerId'), isFalse);
      expect(rows((await get('B', 'loans'))['items']), hasLength(1));
      await get('B', 'return', {'id': id});
      expect((await flex('A'))['loaned'], isFalse);
    },
  );

  test(
    'Flex in two sessions, approve, restore the same loan and return',
    () async {
      var a = client('A'), b = client('B');
      await Future.wait([a.start(), b.start()]);
      await a.refresh(search: 'Flex');
      final device = a.results.single;
      await a.act('request', device, message: 'Am Samstag?');
      expect(a.requests.single['message'], 'Am Samstag?');
      await b.refresh();
      expect(b.requests.single['name'], 'Alex');
      await b.act('approve', b.requests.single, peer: 'A', peerName: 'Alex');
      a.dispose();
      b.dispose();
      a = client('A');
      b = client('B');
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await Future.wait([a.start(), b.start()]);
      expect(a.loans.single['id'], b.loans.single['id']);
      expect(b.loans.single['borrowerName'], 'Alex');
      await b.act('return', b.loans.single);
      await a.refresh();
      expect(a.loans, isEmpty);
      expect(b.loans, isEmpty);
    },
  );

  test(
    'Manual assignment, report, preserving a return path across revocation',
    () async {
      final a = client('A'), b = client('B');
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await b.start();
      await a.start();
      await b.act('assign', b.own.first, peer: 'A', peerName: 'Alex');
      await a.refresh();
      expect(a.loans.single['manual'], isTrue);
      await a.act('report', a.loans.single);
      await b.refresh();
      expect(b.loans.single['reported'], isTrue);
      await b.online({'action': 'block', 'uid': 'A'});
      await a.refresh();
      expect(a.loans.single['restricted'], isTrue);
      expect(a.results.any((v) => v['ownerId'] == 'B'), isFalse);
      await b.act('return', b.loans.single);
      await a.refresh();
      expect(a.loans, isEmpty);
    },
  );

  test(
    'QR type separation, scan privacy, repeat scans, rename, code rotation and number search',
    () async {
      final x = await get('A', 'save', {'name': 'Akkuschrauber'});
      final y = await get('A', 'save', {'name': 'Akkuschrauber'});
      expect(x['code'], isNot(y['code']));
      expect(parseInvite(deviceTag(x['code'])), isNull);
      expect(parseDevice(inviteTag(randomInvite())), isNull);
      expect(parseDevice('https://unrelated.example/path'), isNull);
      expect(
        parseInvite('https://unrelated.example/invite/ABC1234567'),
        isNull,
      );
      for (final who in ['A', 'B', 'B']) {
        final view = await get(who, 'scan', {'code': x['code']});
        expect(view['id'], x['id']);
        expect(view['loaned'], isFalse);
        expect(view['requested'], isFalse);
      }
      await expectLater(get('F', 'scan', {'code': x['code']}), denied);
      final renamed = await get('A', 'save', {
        'id': x['id'],
        'name': 'Schrauber 1',
      });
      expect(renamed['code'], x['code']);
      expect((await search('B', x['number'])).single['id'], x['id']);
      await get('A', 'replaceCode', {'id': x['id']});
      await expectLater(get('B', 'scan', {'code': x['code']}), denied);
      expect((await get('B', 'scan', {'code': y['code']}))['id'], y['id']);
    },
  );

  test(
    'Single-use invitation requires acceptance, refuses self, duplicates and expiry',
    () async {
      final invitation = await get('A', 'invite');
      final code = invitation['code'];
      expect(parseInvite(inviteTag(code)), code);
      expect(parseInvite(code.toString().toLowerCase()), code);
      await expectLater(get('A', 'accept', {'code': code}), denied);
      await expectLater(get('B', 'accept', {'code': code}), denied);
      expect((await get('F', 'preview', {'code': code}))['name'], 'Alex');
      expect(n.people['F']['friends'], isNot(contains('A')));
      await get('F', 'accept', {'code': code});
      expect(n.people['A']['friends'], contains('F'));
      expect(n.people['F']['friends'], contains('A'));
      await expectLater(get('D', 'accept', {'code': code}), denied);
      final expired = await get('D', 'invite');
      time = expired['expires'];
      await expectLater(get('A', 'preview', {'code': expired['code']}), denied);
    },
  );

  test(
    'Known scans and requests survive an offline restart, expired proofs and unknown labels fail closed',
    () async {
      var a = client('A');
      await a.start();
      final tag = deviceTag((await flex('B'))['code']);
      final id = await a.scan(tag);
      await a.watch(id);
      a.unwatch(id);
      await a.refresh();
      offline = true;
      expect(await a.scan(tag), id);
      await expectLater(a.scan(deviceTag(randomRef())), denied);
      await a.act('request', a.device(id)!);
      expect(a.waiting, 1);
      a.dispose();
      a = client('A');
      addTearDown(a.dispose);
      await a.start();
      expect(a.waiting, 1);
      expect(a.requests, hasLength(1));
      time += const Duration(hours: 25).inMilliseconds;
      await expectLater(a.scan(tag), denied);
      expect(a.device(id), isNull);
      offline = false;
      await a.refresh();
      expect(a.requests, hasLength(1));
      expect(a.waiting, 0);
    },
  );

  test(
    'Lost response uses the same durable operation ID, server applies once',
    () async {
      final ops = <String>[];
      final b = client(
        'B',
        gateway: (payload) async {
          final result = await n.callAs('B', payload);
          if (payload['action'] == 'assign') {
            ops.add(payload['opId']);
            if (ops.length == 1) throw TimeoutException('lost reply');
          }
          return result;
        },
      );
      addTearDown(b.dispose);
      await b.start();
      final d = b.own.first;
      await b.act('assign', d, peer: 'A', peerName: 'Alex');
      expect(b.waiting, 1);
      await b.refresh();
      expect(ops.length, 2);
      expect(ops.toSet(), hasLength(1));
      expect(b.loans.single['version'], d['version'] + 1);
      expect(b.waiting, 0);
    },
  );

  test(
    'Two offline owner phones create a visible conflict, owner resolves with one choice',
    () async {
      final left = client('B'), right = client('B', storage: MemoryStore());
      addTearDown(left.dispose);
      addTearDown(right.dispose);
      await left.start();
      await right.start();
      offline = true;
      await left.act('assign', left.own.first, peer: 'A', peerName: 'Alex');
      await right.act('assign', right.own.first, peer: 'C', peerName: 'Carla');
      expect(left.loans.single['borrowerId'], 'A');
      expect(right.loans.single['borrowerId'], 'C');
      offline = false;
      await left.refresh();
      await right.refresh();
      expect(rows(right.loans.single['conflict']), hasLength(2));
      await expectLater(right.act('return', right.loans.single), denied);
      await right.act('resolve', right.loans.single, peer: 'C');
      await left.refresh();
      expect(left.loans.single['borrowerId'], 'C');
      expect(left.loans.single['conflict'], isEmpty);
    },
  );

  test('Offline loss of rights is reported to the user on reconnect', () async {
    final a = client('A');
    addTearDown(a.dispose);
    await a.start();
    final item = a.results.firstWhere((v) => v['ownerId'] == 'B');
    offline = true;
    await a.act('request', item);
    await get('B', 'block', {'uid': 'A'});
    offline = false;
    await a.refresh();
    expect(a.issues, hasLength(1));
    expect(a.device(item['id']), isNull);
  });

  test('Gallery import strips EXIF and text fields', () {
    final img = im.Image(width: 20, height: 30);
    img.exif.imageIfd.make = 'EXIF_MARKER';
    img.exif.gpsIfd[1] = 'N';
    img.textData = {'Location': 'SENSITIVE'};
    final source = im.encodeJpg(img);
    expect(latin1.decode(source), contains('EXIF_MARKER'));
    final result = cleanDeviceImage(source);
    expect(latin1.decode(result), isNot(contains('EXIF_MARKER')));
    expect(im.decodeJpg(result)!.exif.gpsIfd.isEmpty, isTrue);
  });
}
