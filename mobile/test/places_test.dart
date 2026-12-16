import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app/mesh/mesh.dart';
import 'package:app/village/places.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinenacl/x25519.dart' show PineNaClUtils;

class _Store implements MeshStore {
  Uint8List? bytes;
  final _key = PineNaClUtils.randombytes(32);
  @override
  Future<Uint8List> key() async => _key;
  @override
  Future<Uint8List?> read() async => bytes;
  @override
  Future<void> put(Uint8List encrypted) async {
    bytes = encrypted;
  }

  @override
  Future<void> erase() async {
    bytes = null;
  }
}

Future<MeshService> _phone(String name, {DateTime Function()? clock}) =>
    MeshService.open(profile: name, name: name, store: _Store(), clock: clock);

class _Device extends PlaceDevice {
  @override
  DateTime now = DateTime(2026, 12, 15, 14);
  @override
  bool visible = true;
  @override
  bool supportsBackground = true;
  bool permission = true, power = true, granted = true, running = false;
  int measures = 0;
  Completer<PlaceFix?>? pending;
  final measuring = Completer<void>();
  Future<void> Function(MethodCall)? callback;
  @override
  void listen(Future<void> Function(MethodCall)? handler) => callback = handler;
  @override
  Future<bool> permitted() async => permission;
  @override
  Future<bool> aboveReserve(MeshService mesh) async => power;
  @override
  Future<bool> background(String command) async {
    if (command == 'start') running = granted && visible && permission;
    if (command == 'stop') running = false;
    return running;
  }

  @override
  Future<PlaceFix?> measure(bool precise) async {
    measures++;
    if (!measuring.isCompleted) measuring.complete();
    if (pending != null) return pending!.future;
    return PlaceFix(52.523451, 13.418751, 7.5, now);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('Standortfreigabe nach ausdrücklicher Auswahl', () {
    late _Device device;
    late MeshService a, b, c;
    late LocationSharing sharing;
    late bool village;
    setUp(() async {
      village = true;
      device = _Device();
      a = await _phone('A', clock: () => device.now);
      b = await _phone('B', clock: () => device.now);
      c = await _phone('C', clock: () => device.now);
      for (final contact in [b, c]) {
        await a.trustCard(contact.publicCard);
        await contact.trustCard(a.publicCard);
      }
      sharing = LocationSharing.bind(a, allowed: () => village, device: device);
    });
    tearDown(() {
      LocationSharing.detach(a);
      a.dispose();
      b.dispose();
      c.dispose();
    });
    Future<void> grant(
      MeshService peer, {
      bool desk = false,
      bool precise = false,
      bool background = false,
      bool repeat = true,
    }) => sharing.publish(
      recipient: peer.id,
      consentEpoch: sharing.epoch,
      desk: desk,
      precise: precise,
      repeat: repeat,
      background: background,
      fix: PlaceFix(52.511111, 13.411111, 12, device.now),
    );
    MeshEvent current(MeshService who) =>
        a.events.singleWhere((e) => e.recipient == who.id);
    void advance(int minutes) {
      device.now = device.now.add(Duration(minutes: minutes));
    }

    test(
      'Nur ein Stand je Person, getrennte Lageansicht, Version und Widerruf',
      () async {
        await grant(b);
        await grant(c, desk: true, precise: true);
        final old = current(b);
        expect(old.data['desk'], isFalse);
        expect(old.data['lat'], 52.52);
        expect(
          old.expires.difference(old.created),
          const Duration(minutes: 15),
        );
        expect(current(c).data['desk'], isTrue);
        expect(current(c).data['lat'], 52.511111);
        advance(4);
        await sharing.check();
        expect(device.measures, 0);
        advance(1);
        await sharing.check();
        expect(device.measures, 1);
        expect(current(b).id, old.id);
        expect(current(b).version, 2);
        expect(current(c).data['desk'], isTrue);
        expect(current(b).data['desk'], isFalse);
        expect(current(c).data['measured'], device.now.millisecondsSinceEpoch);
        expect(a.pendingPackets, hasLength(2));
        for (final packet in a.pendingPackets.where((p) => p['to'] == b.id)) {
          expect(await b.receivePacket(packet), isTrue);
        }
        expect(b.events.single.data['lat'], 52.52);
        await sharing.revoke(b.id);
        advance(6);
        await sharing.check();
        expect(current(b).revoked, isTrue);
        expect(current(c).version, 3);
        await grant(c, repeat: false);
        expect(sharing.active, isFalse);
        expect(current(c).data['desk'], isFalse);
        advance(15);
        expect(a.events.where((e) => !e.revoked), isEmpty);
        await sharing.check();
        expect(device.measures, 2);
      },
    );
    test(
      'Android nur bei Zusatzfreigabe. Stopp aus der Mitteilung sperrt erneute Messungen',
      () async {
        device.granted = false;
        await expectLater(grant(b, background: true), throwsStateError);
        expect(a.events, isEmpty);
        device.granted = true;
        await grant(b, background: true);
        await grant(c);
        expect(device.running, isTrue);
        device.visible = false;
        advance(5);
        await device.callback!(const MethodCall('tick'));
        expect(current(b).version, 2);
        expect(current(c).version, 1);
        device.running = false;
        await device.callback!(const MethodCall('stopped'));
        expect(sharing.active, isFalse);
        expect(a.events.every((e) => e.revoked), isTrue);
        advance(6);
        device.visible = true;
        await sharing.check();
        expect(device.measures, 1);
      },
    );
    test(
      'Einmalige Messung läuft ab Messzeit ab. Nur die bestätigte Lageansicht erhält sie',
      () async {
        final measured = device.now;
        advance(8);
        await sharing.publish(
          recipient: b.id,
          consentEpoch: sharing.epoch,
          desk: true,
          precise: true,
          repeat: false,
          background: false,
          fix: PlaceFix(51.5, 12.22, 19, measured),
        );
        final e = current(b);
        expect(e.data['desk'], isTrue);
        expect(e.expires.difference(measured), const Duration(minutes: 15));
        expect(sharing.active, isFalse);
        expect(device.running, isFalse);
        advance(2);
        expect(PlaceFix.parse(e.data)!.validAt(device.now), isFalse);
        advance(5);
        expect(a.events, isEmpty);
        expect(a.pendingPackets, isEmpty);
      },
    );
    test(
      'Ohne Zusatzfreigabe pausieren Messungen. Rechteentzug und Akkureserve beenden sie',
      () async {
        await grant(c);
        device.visible = false;
        advance(16);
        await sharing.check();
        expect(device.measures, 0);
        expect(a.events, isEmpty);
        device.visible = true;
        await sharing.check();
        expect(current(c).version, 2);
        device.permission = false;
        await sharing.check();
        expect(current(c).revoked, isTrue);
        device.permission = true;
        advance(6);
        await sharing.check();
        expect(device.measures, 1);
        await grant(b, background: true);
        device.power = false;
        await sharing.check();
        expect(device.running, isFalse);
        expect(current(b).revoked, isTrue);
      },
    );
    test(
      'Laufende Messung kann einen Widerruf oder Profilwechsel nicht überholen',
      () async {
        await grant(b, background: true);
        device.pending = Completer<PlaceFix?>();
        advance(5);
        final work = sharing.check();
        await device.measuring.future;
        await sharing.revoke(b.id);
        device.pending!.complete(PlaceFix(52, 13, 12, device.now));
        await work;
        expect(current(b).revoked, isTrue);
        expect(device.running, isFalse);
        final oldEpoch = sharing.epoch;
        await grant(c);
        village = false;
        await LocationSharing.stop(a);
        village = true;
        await expectLater(
          sharing.publish(
            recipient: c.id,
            consentEpoch: oldEpoch,
            desk: false,
            precise: true,
            repeat: true,
            background: false,
            fix: PlaceFix(52, 13, 12, device.now),
          ),
          throwsStateError,
        );
        expect(a.events.every((e) => e.revoked), isTrue);
        await grant(c, background: true);
        LocationSharing.detach(a);
        expect(device.running, isFalse);
        expect(LocationSharing.of(a), isNull);
        await expectLater(grant(b), throwsStateError);
      },
    );
  });

  testWidgets('Kleines Display zeigt laufende Freigaben und Stopp pro Person', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final device = _Device();
    final a = await _phone('A', clock: () => device.now);
    final b = await _phone('B', clock: () => device.now);
    final c = await _phone('C', clock: () => device.now);
    await a.trustCard(b.publicCard);
    await a.trustCard(c.publicCard);
    final sharing = LocationSharing.bind(
      a,
      allowed: () => true,
      device: device,
    );
    MeshEvent current(MeshService peer) =>
        a.events.singleWhere((e) => e.recipient == peer.id);
    for (final peer in [b, c]) {
      await sharing.publish(
        recipient: peer.id,
        consentEpoch: sharing.epoch,
        desk: peer == c,
        precise: false,
        repeat: true,
        background: peer == b,
        fix: PlaceFix(52, 13, 12, device.now),
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [LocationSharingBanner(mesh: a)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Standortfreigabe aktiv'), findsOneWidget);
    await tester.tap(find.byTooltip('Freigabe für B stoppen'));
    await tester.pumpAndSettle();
    expect(current(b).revoked, isTrue);
    expect(device.running, isFalse);
    expect(sharing.ongoing(c.id), isTrue);
    await tester.tap(find.text('Stoppen'));
    await tester.pumpAndSettle();
    expect(current(c).revoked, isTrue);
    expect(find.text('Standortfreigabe aktiv'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    LocationSharing.detach(a);
    a.dispose();
    b.dispose();
    c.dispose();
    await tester.pump();
  });
  test(
    'Grober Bereich überträgt keine genaue Position. Alte oder ungültige Messungen geben keine Entfernung.',
    () {
      final now = DateTime(2026, 12, 15, 14);
      final here = PlaceFix(52.523451, 13.418751, 7.5, now);
      final far = PlaceFix(52.533451, 13.418751, 12, now);
      final area = here.message(false);
      expect(area['lat'], 52.52);
      expect(area['lon'], 13.42);
      expect(area['accuracy'], greaterThanOrEqualTo(1600));
      expect(jsonEncode(area), isNot(contains('52.523451')));
      expect(PlaceFix.parse(here.message(true))!.latitude, here.latitude);
      expect(here.metersFrom(far, now), closeTo(1112, 5));
      expect(here.metersFrom(null, now), isNull);
      expect(
        here.metersFrom(far, now.add(const Duration(minutes: 10))),
        isNull,
      );
      expect(here.metersFrom(PlaceFix(100, 120, 1, now), now), isNull);
      expect(here.metersFrom(PlaceFix(52, 13, 0, now), now), isNull);
      expect(PlaceFix.parse({'mode': 'meeting', 'lat': 52, 'lon': 13}), isNull);
      expect(
        meetingPoint({'mode': 'meeting', 'lat': 52, 'lon': 13}),
        const Offset(13, 52),
      );
      expect(
        meetingPoint({'mode': 'meeting', 'lat': double.nan, 'lon': 13}),
        isNull,
      );
    },
  );

  test(
    'Karte und Quellen sind im Paket enthalten. Berlin und München sind offline auffindbar.',
    () async {
      final base = jsonDecode(
        await rootBundle.loadString('assets/maps/central-europe.json'),
      );
      final towns = base['cities'] as List;
      expect(towns.length, greaterThan(10000));
      expect(towns.any((t) => t[2] == 'Berlin'), isTrue);
      expect(towns.any((t) => t[2] == 'München'), isTrue);
      for (final key in ['germany', 'land', 'rivers', 'lakes']) {
        expect(base[key], isNotEmpty);
        expect((base[key] as List).every((line) => line.length.isEven), isTrue);
      }
      final notice = await rootBundle.loadString('assets/maps/QUELLEN.txt');
      expect(notice, contains('GeoNames'));
      expect(notice, contains('Creative Commons'));
    },
  );

  test(
    'Übung mit sechs Geräten, gezielter Treffpunkt, Widerruf, Ablauf und kein Klartext unterwegs',
    () async {
      var time = DateTime(2026, 12, 15, 14);
      final devices = await Future.wait(
        List.generate(6, (i) => _phone('Übung $i', clock: () => time)),
      );
      for (final phone in devices) {
        addTearDown(phone.dispose);
      }
      final a = devices[0], b = devices[1];
      for (final peer in devices.skip(1).take(3)) {
        await a.trustCard(peer.publicCard);
        await peer.trustCard(a.publicCard);
      }
      final meeting = await a.send(
        recipients: [b.id],
        kind: 'location',
        data: {'mode': 'meeting', 'text': 'Am Rathaustor'},
        ttl: const Duration(minutes: 15),
      );
      final packet = a.pendingPackets.single;
      expect(jsonEncode(packet), isNot(contains('Rathaustor')));
      if (const bool.fromEnvironment('CHECK_CLOUD_ENVELOPE')) {
        final check = await Process.start('node', [
          '../backend/scripts/check-mesh.js',
        ]);
        check.stdin.write(
          jsonEncode({
            'sender': {'keyId': a.id, 'card': a.publicCard},
            'recipient': {'keyId': b.id, 'card': b.publicCard},
            'packet': packet,
          }),
        );
        await check.stdin.close();
        final problem = await utf8.decoder.bind(check.stderr).join();
        expect(await check.exitCode, 0, reason: problem);
      }
      expect(await b.receivePacket(packet), isTrue);
      for (final peer in devices.skip(2)) {
        expect(await peer.receivePacket(packet), isFalse);
        expect(peer.events, isEmpty);
      }
      expect(b.events.single.data['text'], 'Am Rathaustor');
      await a.send(
        recipients: [b.id],
        id: meeting,
        version: 2,
        revoked: true,
        kind: 'location',
        data: {},
      );
      expect(await b.receivePacket(a.pendingPackets.single), isTrue);
      expect(b.events.single.revoked, isTrue);
      expect(b.events.single.data, isEmpty);
      await b.receivePacket(packet);
      expect(b.events.single.revoked, isTrue);
      await a.send(
        recipients: [b.id],
        kind: 'location',
        data: PlaceFix(52.51, 13.44, 15, time).message(false),
        ttl: const Duration(minutes: 15),
      );
      expect(await b.receivePacket(a.pendingPackets.last), isTrue);
      expect(b.events.where((e) => !e.revoked), hasLength(1));
      time = time.add(const Duration(minutes: 15));
      expect(b.events.where((e) => !e.revoked), isEmpty);
      expect(a.events.where((e) => !e.revoked), isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'Kleines Display, Ortsansicht und Treffpunkt funktionieren ohne Standortabfrage',
    (tester) async {
      tester.view.physicalSize = const Size(340, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final a = await _phone('Alex'), b = await _phone('Ben');
      await a.trustCard(b.publicCard);
      LocationSharing.bind(a, allowed: () => true, device: _Device());
      // AssetBundle decodes large strings on an isolate outside fake test time.
      await tester.runAsync(PlacesPage.prepareMap);
      await tester.pumpWidget(
        MaterialApp(
          home: PlacesPage(mesh: a, profile: 'exercise'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Liste'), findsOneWidget);
      expect(find.byTooltip('Vergrößern'), findsOneWidget);
      await tester.tap(find.text('Liste'));
      await tester.pumpAndSettle();
      expect(find.text('Entfernung unbekannt'), findsOneWidget);
      expect(find.text('Ben'), findsOneWidget);
      await tester.tap(find.text('Treffpunkt oder Position teilen'));
      await tester.pumpAndSettle();
      expect(a.events, isEmpty);
      await tester.enterText(find.byType(TextField), 'Am Brunnen');
      await tester.drag(find.byType(ListView), const Offset(0, -510));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.pump();
      await tester.tap(find.text('Ben'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('An 1 senden'));
      await tester.tap(find.text('An 1 senden'));
      await tester.pumpAndSettle();
      expect(a.events.single.data['mode'], 'meeting');
      expect(a.events.single.data['desk'], isFalse);
      expect(a.events.single.data.containsKey('lat'), isFalse);
      expect(a.events.single.recipient, b.id);
      await tester.tap(find.byTooltip('Freigabe widerrufen'));
      await tester.pumpAndSettle();
      expect(a.events.single.revoked, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      LocationSharing.detach(a);
      a.dispose();
      b.dispose();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
