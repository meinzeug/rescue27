import 'dart:io';
import 'dart:ui' as ui;
import 'package:app/main.dart' show rescueTheme;
import 'package:app/village/coordination.dart';
import 'package:app/village/mode.dart';
import 'package:app/village/village.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'village_test.dart' show phone, trust, deliver;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await (FontLoader('Manrope')
          ..addFont(rootBundle.load('assets/fonts/Manrope-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Manrope-Bold.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  test(
    'Freiwillige mit passendem Angebot vorschlagen und bei eigener Bitte ausnehmen',
    () async {
      final a = await phone('A'), b = await phone('B'), c = await phone('C');
      await trust(a, b);
      await trust(a, c);
      expect(Coordination(a).volunteer('Akku'), isNull);
      await b.send(
        recipients: [a.id],
        kind: 'offer',
        data: {'text': 'Decken und Wasser'},
      );
      await c.send(
        recipients: [a.id],
        kind: 'offer',
        data: {'text': 'Geladene Powerbank'},
      );
      await deliver(b, a);
      await deliver(c, a);
      expect(Coordination(a).volunteer('Akku')!.peer.id, c.id);
      await c.send(
        recipients: [a.id],
        kind: 'help',
        data: {'text': 'Ich brauche selbst Hilfe'},
      );
      await deliver(c, a);
      expect(Coordination(a).volunteer('Akku')!.peer.id, b.id);
      expect(a.events.where((e) => e.author == a.id), isEmpty);
    },
  );

  testWidgets(
    'Funkprobe, persönliche QR-Kopplung und ausdrückliche Empfängerauswahl',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(375, 812);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final m = await phone('Übung A'), other = await phone('Übung B');
      await trust(m, other);
      var inviteOpened = 0;
      final session = VillageSession(
        profile: 'exercise',
        alias: 'Übung A',
        mesh: m,
        mail: null,
        mode: Mode()..enter(),
        inventory: () => ['Solar-Powerbank'],
        showCatalog: () {},
        leave: () async {},
        guest: false,
        inviteFriend: (_) async {
          inviteOpened++;
        },
      );
      final key = GlobalKey();
      Future<void> capture(String label) async {
        if (!const bool.fromEnvironment('FIELD_SHOTS')) return;
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '/tmp/rescue27-$label.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      Future<void> tap(String label) async {
        final f = find.text(label).first;
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: rescueTheme(),
            home: Village(session: session),
          ),
        ),
      );
      await t.pumpAndSettle();
      await capture('dorf');
      await tap('Starten');
      await tap('Abbrechen');
      expect(m.active, false);
      expect(m.relay, false);
      await tap('Ja');
      expect(m.events, isEmpty);
      await tap('Brauche Hilfe');
      await tap('Handyakku fast leer');
      expect(m.events, isEmpty);
      await tap('Übung B');
      await tap('An 1 senden');
      expect(m.events.single.status, 'Wartet auf Verbindung');
      await tap('Aufgaben');
      await capture('aufgabe');
      await tap('Freunde');
      expect(inviteOpened, 0);
      await tap('Freund einladen');
      expect(inviteOpened, 1);
      expect(find.text('Vor Ort verbinden'), findsOneWidget);
      await tap('Funkprobe');
      await capture('probe');
      expect(find.text('0 von 0 bestätigt'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap('Vor Ort verbinden');
      await tap('Persönlichen QR zeigen');
      await capture('dorfqr');
      expect(m.peers.length, 1);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Mein Dorf'));
      await t.pumpAndSettle();
      await capture('funk');
      expect(find.text('RESCUE27-Netz'), findsWidgets);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      m.dispose();
      other.dispose();
    },
  );
}
