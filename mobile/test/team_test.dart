import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:app/cloud.dart';
import 'package:app/mesh/mesh.dart';
import 'package:app/team/access.dart';
import 'package:app/team/desk.dart';
import 'package:app/team/repository.dart';
import 'package:app/village/places.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store implements MeshStore {
  @override
  Future<Uint8List> key() async => Uint8List(32);
  @override
  Future<Uint8List?> read() async => null;
  @override
  Future<void> put(Uint8List encrypted) async {}
  @override
  Future<void> erase() async {}
}

class _Device extends PlaceDevice {
  @override
  bool get visible => true;
  @override
  bool get supportsBackground => false;
  @override
  Future<bool> permitted() async => true;
  @override
  Future<bool> aboveReserve(MeshService mesh) async => true;
}

Future<MeshService> _phone(String name) async {
  final phone = await MeshService.open(
    profile: name,
    name: name,
    clock: DateTime.now,
    store: _Store(),
  );
  addTearDown(phone.dispose);
  return phone;
}

JsonMap _live({String role = 'Lage'}) => {
  'uid': 'abc',
  'invites': [],
  'friends': [],
  'team': {
    'id': 'one',
    'name': 'Private Runde',
    'role': role,
    'members': [
      {'uid': 'abc', 'role': role, 'name': 'Berta'},
    ],
    'tasks': [],
    'notes': [],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
    'Übung bleibt lokal. Leitung verwaltet Beitritte, Lage nur eigene Aufgaben.',
    () async {
      final r = DeskRepository('profile', 'Alex', null);
      await r.refresh();
      await r.change('teamInvite', {'uid': 'peer5', 'role': 'Koordination'});
      expect(r.pending.single['name'], 'Emil');
      await r.change('simulateJoin', {'uid': 'peer5'});
      await r.change('teamMember', {'uid': 'peer5', 'role': 'Lage'});
      await r.change('teamTask', {
        'title': 'Batterien erfassen',
        'uid': 'peer5',
        'note': 'Vorräte',
        'due': 0,
        'status': 'Offen',
      });
      await r.change('teamMember', {'uid': 'peer5', 'role': 'remove'});
      expect(r.tasks.first['uid'], '');
      await r.change('teamNote', {'text': 'Alles vorbereitet'});
      final again = DeskRepository('profile', 'Alex', null)..seat = 'Lage';
      await again.refresh();
      expect(again.notes.single['text'], 'Alles vorbereitet');
      expect(again.tasks.first['title'], 'Batterien erfassen');
      expect(again.manages, isFalse);
      await expectLater(
        again.change('teamMember', {'uid': 'peer4', 'role': 'remove'}),
        throwsA(isA<DeskException>()),
      );
      await expectLater(
        again.change('teamTask', {
          'id': 'second',
          'version': 1,
          'status': 'Erledigt',
        }),
        throwsA(isA<DeskException>()),
      );
      await again.change('teamTask', {
        'id': 'first',
        'version': 1,
        'status': 'In Arbeit',
      });
      expect(again.tasks.first['status'], 'In Arbeit');
      await expectLater(
        again.change('teamTask', {
          'id': 'first',
          'version': 1,
          'status': 'Erledigt',
        }),
        throwsA(isA<DeskException>()),
      );
      again.seat = 'Koordination';
      expect(again.coordinates, isTrue);
      expect(again.manages, isFalse);
      expect(
        jsonEncode(await vault.readAll()),
        isNot(contains('Batterien erfassen')),
      );
      await TeamDesk.erase('profile');
      expect(await vault.readAll(), isEmpty);
    },
  );

  test(
    'Live übernimmt keine ungültige Rolle oder fremde UID, selbst bei alter Berechtigung.',
    () async {
      JsonMap answer = _live();
      Object? problem;
      final repo = DeskRepository('abc', 'Berta', (data) async {
        if (problem != null) throw problem;
        return answer;
      });
      await repo.refresh();
      expect(repo.canRead, isTrue);
      answer['uid'] = 'fremd';
      await expectLater(repo.refresh(), throwsA(isA<DeskException>()));
      expect(repo.canRead, isFalse);
      expect(await repo.access.confirmed(), isNull);
      answer = _live();
      answer['team']['role'] = 'Leitung';
      await expectLater(repo.refresh(), throwsA(isA<DeskException>()));
      expect(repo.manages, isFalse);
      answer = _live();
      await repo.refresh();
      problem = FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'Gesperrt',
      );
      await expectLater(
        repo.refresh(),
        throwsA(isA<FirebaseFunctionsException>()),
      );
      expect(await repo.access.confirmed(), isNull);
      problem = const SocketException('aus');
      await expectLater(repo.refresh(), throwsA(isA<DeskException>()));
    },
  );

  test(
    'Live sendet erwartetes Team und keine Gerätecodes, veraltete Offline-Berechtigung erlischt.',
    () async {
      int now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
      final storage = DeskAccess('abc', clock: () => now);
      final calls = <JsonMap>[];
      bool offline = false;
      final repo = DeskRepository('abc', 'Berta', (input) async {
        calls.add(input);
        if (offline) throw TimeoutException('Netz getrennt');
        return input['action'] == 'teamGet'
            ? _live(role: 'Leitung')
            : {'ok': true};
      }, storage: storage);
      await repo.refresh();
      await repo.change('teamNote', {'text': 'Stand'});
      expect(calls[1]['expectedTeam'], 'one');
      expect(
        calls[1].keys,
        unorderedEquals(['action', 'expectedTeam', 'text', 'opId']),
      );
      expect(calls[2], {'action': 'teamGet'});
      await storage.unlock('live', '50819476', create: true);
      expect(await storage.hasCode('Koordination'), isFalse);
      expect(jsonEncode(await vault.readAll()), isNot(contains('50819476')));
      expect(
        jsonEncode(await vault.readAll()),
        isNot(contains('Private Runde')),
      );
      offline = true;
      now += const Duration(hours: 23).inMilliseconds;
      await repo.refresh();
      expect(repo.canRead, isTrue);
      expect(repo.offline, isTrue);
      expect(repo.manages, isFalse);
      final before = calls.length;
      await expectLater(
        repo.change('teamNote', {'text': 'nicht senden'}),
        throwsA(isA<DeskException>()),
      );
      expect(calls.length, before);
      now += const Duration(hours: 1).inMilliseconds;
      expect(repo.canRead, isFalse);
      await expectLater(repo.refresh(), throwsA(isA<DeskException>()));
      expect(await storage.confirmed(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'Fehlversuche sperren den Code auch nach erneutem Start, ausschließlich je Rolle.',
    () async {
      final storage = DeskAccess('demo');
      expect(DeskAccess.allowedCode('12345678'), isFalse);
      expect(DeskAccess.allowedCode('77777777'), isFalse);
      await storage.unlock('Lage', '91364872', create: true);
      await expectLater(
        storage.unlock('Lage', '89019191', create: false),
        throwsA(isA<DeskException>()),
      );
      final copy = DeskAccess('demo');
      await expectLater(
        copy.unlock('Lage', '91364872', create: false),
        throwsA(
          isA<DeskException>().having(
            (e) => e.message,
            'Hinweis',
            contains('Sekunden'),
          ),
        ),
      );
      expect(await copy.hasCode('Leitung'), isFalse);
      expect(await copy.hasCode('live'), isFalse);
      expect(await DeskAccess('other').hasCode('Lage'), isFalse);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'Nur aktuelle explizite Freigaben erscheinen beim Empfänger. Widerruf entfernt den Punkt.',
    () async {
      final a = await _phone('Alex'),
          b = await _phone('Ben'),
          c = await _phone('Carla');
      await a.trustCard(b.publicCard);
      await b.trustCard(a.publicCard);
      final now = DateTime.now();
      final data = PlaceFix(52.51, 13.43, 12, now).message(true);
      final id = await a.send(recipients: [b.id], kind: 'location', data: data);
      expect(await b.receivePacket(a.pendingPackets.single), isTrue);
      expect(currentDeskPlaces(b, now), isEmpty);
      await a.send(
        recipients: [b.id],
        kind: 'location',
        id: id,
        version: 2,
        data: {...data, 'desk': true},
      );
      final packet = a.pendingPackets.single;
      expect(await b.receivePacket(packet), isTrue);
      expect(await c.receivePacket(packet), isFalse);
      expect(currentDeskPlaces(c, now), isEmpty);
      expect(currentDeskPlaces(a, now).single.mine, isTrue);
      expect(currentDeskPlaces(b, now).single.name, 'Alex');
      expect(
        currentDeskPlaces(b, now.add(const Duration(minutes: 10))),
        isEmpty,
      );
      await a.send(
        recipients: [b.id],
        kind: 'location',
        id: id,
        version: 3,
        revoked: true,
        data: {},
      );
      expect(await b.receivePacket(a.pendingPackets.single), isTrue);
      expect(currentDeskPlaces(b, now), isEmpty);
      expect(currentDeskPlaces(a, now), isEmpty);
    },
  );

  testWidgets('Bei verweigertem Teamzugriff ist kein Schnellziel sichtbar', (
    t,
  ) async {
    final mesh = await _phone('Test');
    var requests = 0;
    Future<JsonMap> denied(JsonMap data) async {
      requests++;
      throw FirebaseFunctionsException(
        code: 'permission-denied',
        message: 'Gesperrt',
      );
    }

    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Start'))));
    final origin = t.element(find.text('Start'));
    void open(String tab) => unawaited(
      showTeamDesk(
        origin,
        TeamDesk(
          mesh: mesh,
          profile: 'abc',
          name: 'Test',
          gateway: denied,
          initialTab: tab,
          openTasks: () {},
          openPlaces: () {},
        ),
      ),
    );
    open('tasks');
    open('members');
    await t.pumpAndSettle();
    open('map');
    await t.pumpAndSettle();
    expect(requests, 1);
    expect(find.byType(TeamDesk, skipOffstage: false), findsOneWidget);
    expect(find.text('Erneut prüfen'), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Neue Aufgabe'), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets(
    'Kleines Display, lokaler Code, Aufgabenboard, Journal und Sperre',
    (tester) async {
      tester.view.physicalSize = const Size(340, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final mesh = await _phone('Alex');
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Start'))),
      );
      final origin = tester.element(find.text('Start'));
      void open(String tab) => unawaited(
        showTeamDesk(
          origin,
          TeamDesk(
            mesh: mesh,
            profile: 'sample',
            name: 'Alex',
            gateway: null,
            initialTab: tab,
            openPlaces: () {},
            openTasks: () {},
          ),
        ),
      );
      open('members');
      open('tasks');
      await tester.pumpAndSettle();
      expect(find.byType(TeamDesk, skipOffstage: false), findsOneWidget);
      expect(find.text('Neue Aufgabe'), findsNothing);
      open('journal');
      await tester.pumpAndSettle();
      expect(find.text('Neuer Eintrag'), findsNothing);
      expect(find.text('Zugang einrichten'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('Zugangscode')),
        '52943810',
      );
      await tester.enterText(
        find.byKey(const ValueKey('Code wiederholen')),
        '52943810',
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView), const Offset(0, -250));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Code festlegen'));
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Neuer Eintrag').evaluate().isNotEmpty) break;
        // PBKDF2 runs on a real isolate, outside Flutter's simulated time.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 90)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('Neuer Eintrag'), findsOneWidget);
      for (final (target, label) in [
        ('mine', 'Meine'),
        ('late', 'Überfällig'),
      ]) {
        open(target);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
              .selected,
          isTrue,
        );
        expect(find.text('Rückmeldungen der Nachbarn bündeln'), findsNothing);
        expect(find.byType(TeamDesk, skipOffstage: false), findsOneWidget);
      }
      for (final (tab, index) in [
        ('members', 4),
        ('tasks', 1),
        ('map', 2),
        ('overview', 0),
      ]) {
        open(tab);
        await tester.pumpAndSettle();
        expect(find.byType(TeamDesk, skipOffstage: false), findsOneWidget);
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          index,
        );
      }
      expect(find.text('Übung Nachbarschaft'), findsOneWidget);
      await tester.tap(find.text('In Arbeit').first);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'In Arbeit'))
            .selected,
        isTrue,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Übung Nachbarschaft'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.checklist_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Neue Aufgabe'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.menu_book_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Neuer Eintrag'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Lager geschlossen');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Lager geschlossen'), findsOneWidget);
      final peer = await _phone('Bea');
      await mesh.trustCard(peer.publicCard);
      final sharing = LocationSharing.bind(
        mesh,
        allowed: () => true,
        device: _Device(),
      );
      addTearDown(() => LocationSharing.detach(mesh));
      await sharing.publish(
        recipient: peer.id,
        consentEpoch: sharing.epoch,
        desk: true,
        precise: true,
        repeat: true,
        background: false,
        fix: PlaceFix(52.5, 13.4, 10, DateTime.now()),
      );
      await tester.tap(find.byIcon(Icons.map_outlined));
      await tester.pumpAndSettle();
      expect(sharing.ongoing(peer.id), isTrue);
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Freigabe widerrufen'));
      await tester.pumpAndSettle();
      expect(sharing.ongoing(peer.id), isFalse);
      expect(mesh.events.single.revoked, isTrue);
      tester.view.physicalSize = const Size(840, 390);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      await tester.pump(DeskAccess.inactivity);
      await tester.pumpAndSettle();
      open('journal');
      await tester.pumpAndSettle();
      expect(find.byType(TeamDesk, skipOffstage: false), findsOneWidget);
      expect(find.text('Entsperren'), findsOneWidget);
      expect(find.text('Lager geschlossen'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
