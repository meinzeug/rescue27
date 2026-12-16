import 'dart:typed_data';
import 'package:app/mesh/mesh.dart';
import 'package:app/village/coordination.dart';
import 'package:app/village/mode.dart';
import 'package:app/village/village.dart';
import 'package:app/cloud.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pinenacl/x25519.dart' show PineNaClUtils;
import 'package:cloud_functions/cloud_functions.dart';

class MemoryStore implements MeshStore {
  Uint8List? bytes;
  final _key = PineNaClUtils.randombytes(32);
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

Future<MeshService> phone(String name) =>
    MeshService.open(profile: name, name: name, store: MemoryStore());
Future<void> trust(MeshService a, MeshService b) async {
  await a.trustCard(b.publicCard);
  await b.trustCard(a.publicCard);
}

Future<void> deliver(MeshService a, MeshService b) async {
  for (final p in a.pendingPackets.where((e) => e['to'] == b.id)) {
    await b.receivePacket(p);
  }
}

void main() {
  final now = DateTime(2026, 12, 15, 12);
  DateTime after(int sec) => now.add(Duration(seconds: sec));
  test(
    'Kurzer Ausfall, 60s Unterbrechung, stabile Rückkehr, laufende Hilfe',
    () {
      final state = Mode();
      void ping(int t, bool ok, {bool active = false}) =>
          state.record(ok, after(t), coordinating: active);
      ping(0, true);
      ping(10, false);
      ping(69, false);
      expect(state.village, false);
      ping(70, true);
      ping(71, false);
      ping(130, false);
      expect(state.village, false);
      ping(131, false);
      expect(state.village, true);
      ping(132, true);
      ping(191, true);
      expect(state.village, true);
      ping(192, true, active: true);
      expect(state.village, true);
      ping(195, true);
      expect(state.village, false);
    },
  );
  test('Kaltstart offline, Katalog, manuell, Vordergrund und Ausstieg', () {
    final mode = Mode()..record(false, now, coordinating: false);
    expect(mode.village, true);
    mode.inspectCatalog = true;
    expect(mode.village, false);
    mode.enter();
    mode.record(true, after(1), coordinating: false);
    mode.record(true, after(90), coordinating: false);
    expect(mode.village, true);
    mode.leave();
    expect(mode.village, false);
    mode.record(false, after(91), coordinating: false);
    mode.record(false, after(155), coordinating: false, foreground: false);
    mode.record(false, after(156), coordinating: false);
    expect(mode.village, false);
    mode.record(false, after(220), coordinating: false);
    expect(mode.village, true);
    mode.leave();
    mode.record(false, after(300), coordinating: false);
    expect(mode.village, false);
  });
  test('Anmeldefehler ist kein Netzausfall', () async {
    expect(
      await probe(
        (_) async => throw FirebaseFunctionsException(
          code: 'unauthenticated',
          message: 'test',
        ),
      ),
      true,
    );
    expect(
      await probe(
        (_) async => throw FirebaseFunctionsException(
          code: 'unavailable',
          message: 'test',
        ),
      ),
      false,
    );
  });
  test(
    'Zwei Powerbanks, private Hinweise, ausdrückliche Zusagen, konkurrierende Aufgaben',
    () async {
      final a = await phone('A'), b = await phone('B'), c = await phone('C');
      await trust(a, b);
      await trust(a, c);
      await a.send(
        recipients: [b.id, c.id],
        kind: 'help',
        data: {'text': 'Handyakku fast leer'},
      );
      await deliver(a, b);
      await deliver(a, c);
      expect(Coordination(a).jobs.length, 1);
      for (final listener in [b, c]) {
        final local = Coordination(listener);
        expect(
          local.suggestion(local.suggested!, ['Solar-Powerbank']),
          contains('geladen'),
        );
        expect(listener.events.any((e) => e.author == listener.id), false);
      }
      await deliver(b, a);
      expect(
        Coordination(a).jobs.single.busy,
        false,
        reason: 'Quittung ist keine Zusage',
      );
      var board = Coordination(b);
      await board.respond(board.jobs.single, 'yes');
      await deliver(b, a);
      expect(Coordination(a).jobs.single.yes, [b.id]);
      board = Coordination(c);
      await board.respond(board.jobs.single, 'yes');
      await deliver(c, a);
      board = Coordination(a);
      expect(board.jobs.single.conflict, true);
      await board.decide(board.jobs.single, b.id);
      await deliver(a, c);
      await deliver(a, b);
      for (final participant in [a, b, c]) {
        final j = Coordination(participant).jobs.single;
        expect(j.assigned, 'B');
        expect(j.conflict, false);
      }
      board = Coordination(a);
      await board.decide(board.jobs.single, null, done: true);
      await deliver(a, b);
      await deliver(a, c);
      for (final p in [a, b, c]) {
        expect(Coordination(p).active, false);
      }
    },
  );
  test('Fremde Zusage und veraltete Antwort bleiben ohne Wirkung', () async {
    final a = await phone('A'), b = await phone('B'), c = await phone('C');
    await trust(a, b);
    await trust(a, c);
    final id = await a.send(
      recipients: [b.id],
      kind: 'urgent',
      data: {'text': 'Dringend'},
    );
    final board = Coordination(a), job = board.jobs.single;
    await c.send(
      recipients: [a.id],
      kind: 'reply',
      id: board.replyId(job),
      data: {...job.reference, 'answer': 'yes'},
    );
    await deliver(c, a);
    expect(Coordination(a).jobs.single.busy, false);
    await deliver(a, b);
    final other = Coordination(b);
    await other.respond(other.jobs.single, 'yes');
    await a.send(
      recipients: [b.id],
      kind: 'urgent',
      id: id,
      version: 2,
      data: {'text': 'Geändert'},
    );
    await deliver(b, a);
    expect(Coordination(a).jobs.single.busy, false);
    expect(
      Coordination(a, time: DateTime.now().add(const Duration(days: 2))).jobs,
      isEmpty,
    );
  });
  testWidgets(
    'Kleines Display, keine automatische Nachricht, kein Zugriff ohne Empfänger',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 680);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final m = await phone('Test');
      final s = VillageSession(
        profile: 'test',
        mesh: m,
        alias: 'Test',
        mail: null,
        mode: Mode()..enter(),
        inventory: () => [],
        showCatalog: () {},
        leave: () async {},
        guest: false,
      );
      await t.pumpWidget(MaterialApp(home: Village(session: s)));
      await t.pumpAndSettle();
      expect(find.text('Bist du gerade in Sicherheit?'), findsOneWidget);
      final help = find.text('Brauche Hilfe');
      expect(help.hitTestable(), findsOneWidget);
      expect(find.text('An Freunde · kein Notruf'), findsOneWidget);
      await t.tap(help);
      await t.pumpAndSettle();
      expect(find.text('Geht nur an ausgewählte Freunde'), findsOneWidget);
      expect(m.events, isEmpty);
      expect(m.pendingPackets, isEmpty);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('0 offene Aufgaben'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('0 offene Aufgaben'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Offen · 0'))
            .selected,
        isTrue,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Dorfmodus'), findsOneWidget);
      expect(m.events, isEmpty);
      for (final label in ['Freunde', 'Aufgaben', 'Nachrichten', 'Übersicht']) {
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }
    },
  );
}
