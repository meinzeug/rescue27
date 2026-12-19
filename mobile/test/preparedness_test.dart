import 'dart:convert';
import 'dart:ui' as ui;

import 'package:app/main.dart';
import 'package:app/preparedness/handbook.dart';
import 'package:app/preparedness/knowledge.dart';
import 'package:app/preparedness/pantry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late GuideLibrary library;
  setUpAll(() async {
    library = await GuideLibrary.load();
  });
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'Alle Bereiche, eindeutige Titel, vollständige Anleitungen und Quellen',
    () {
      expect(library.cards.length, greaterThanOrEqualTo(5000));
      final ids = <String>{}, titles = <String>{}, bodies = <String>{};
      for (final c in library.cards) {
        expect(ids.add(c.id), isTrue, reason: c.id);
        expect(titles.add(normalize(c.title)), isTrue, reason: c.title);
        expect(bodies.add(c.steps.join()), isTrue, reason: c.id);
        expect(c.art.length, 3, reason: c.id);
        expect(c.steps.toSet().length, 3, reason: c.id);
        expect(c.art.every(illustrations.contains), isTrue, reason: c.id);
        expect(c.steps.every((s) => s.trim().length > 8), isTrue, reason: c.id);
        expect(c.tip.length, greaterThan(8), reason: c.id);
        expect(c.topic, isNotEmpty);
        expect(c.source, isNotEmpty);
        expect(Uri.parse(c.url).scheme, 'https', reason: c.id);
        expect(Uri.parse(c.url).host, isNotEmpty, reason: c.id);
      }
      for (final key in areaLabels.keys) {
        expect(library.find(area: key).length, greaterThanOrEqualTo(100));
        expect(library.find(area: key, urgentOnly: true), isNotEmpty);
      }
    },
  );

  test('Praxis, Grundwissen und Rezeptideen bleiben getrennt durchsuchbar', () {
    expect(
      library.find(collection: 'basics').length,
      greaterThanOrEqualTo(350),
    );
    expect(
      library.find(collection: 'meals').length,
      greaterThanOrEqualTo(1500),
    );
    expect(
      library.find(collection: 'practice', area: 'haus').length,
      greaterThanOrEqualTo(1500),
    );
    expect(
      library.find(collection: 'practice', area: 'wildnis').length,
      greaterThanOrEqualTo(1500),
    );
    expect(
      library
          .find(urgentOnly: true)
          .every((card) => card.collection == 'basics'),
      isTrue,
    );
    for (final kind in collectionLabels.keys) {
      final c = library.find(collection: kind).last;
      expect(library.find(query: c.title, limit: 4).first.id, c.id);
      expect(library.find(marked: {c.id}).single.title, c.title);
    }
    expect(library.find(query: 'Wasser', limit: 4), hasLength(4));
    expect(
      library.find(query: 'Wasser', limit: 4).toList(),
      library.find(query: 'Wasser').take(4).toList(),
    );
  });
  testWidgets(
    'Schnellzugriff öffnet den gewählten Artikel aus dem lokalen Handbuch',
    (t) async {
      final card = library.find(collection: 'practice', area: 'wildnis').first;
      await t.pumpWidget(
        MaterialApp(
          theme: rescueTheme(),
          home: HandbookScreen(
            profile: 'offline',
            destination: 'entry:${card.id}',
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(card.title), findsOneWidget);
      expect(
        find.textContaining('Übung mit Beispielsituation'),
        findsOneWidget,
      );
      expect(find.text(card.steps.first), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(
        find.text('${library.cards.length} Wissenskarten'),
        findsOneWidget,
      );
    },
  );
  test(
    'Alle 54 Motive lassen sich offline aus sechs quadratischen Bildtafeln lesen',
    () async {
      expect(illustrations.toSet().length, 54);
      for (int i = 1; i <= 6; i++) {
        final bytes = await rootBundle.load('assets/fieldart/tafel$i.webp');
        final codec = await ui.instantiateImageCodec(
          bytes.buffer.asUint8List(),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, frame.image.height);
        expect(frame.image.width, greaterThanOrEqualTo(900));
        frame.image.dispose();
        codec.dispose();
      }
    },
  );
  test('Suchbegriffe, Themen und gespeicherte Karten sind kombinierbar', () {
    for (final q in [
      'Stromausfall',
      'Wasser',
      'Hochwasser',
      'Hitze',
      'Kälte',
      'Verirrt',
      'Notgepäck',
      'Blackout',
      'kein Strom',
      '112',
    ]) {
      expect(library.find(query: q), isNotEmpty, reason: q);
    }
    expect(library.find(query: 'VERLAUFEN', area: 'wildnis'), isNotEmpty);
    expect(library.find(query: 'wasserturmxy'), isEmpty);
    final one = library.cards.first;
    expect(
      library.find(area: one.area, topic: one.topic, marked: {one.id}).single,
      one,
    );
    expect(library.find(marked: {}), isEmpty);
    expect(library.find(urgentOnly: true).every((g) => g.urgent), isTrue);
  });

  test(
    'Katalog, Rezepte und Offline-Illustrationen stecken im selben Paket',
    () async {
      final html = await rootBundle.loadString('assets/pantry/index.html');
      for (final match in RegExp(r'(?:src|href)="([^"]+)"').allMatches(html)) {
        final path = match.group(1)!;
        expect(Uri.parse(path).hasScheme, isFalse);
        expect(
          (await rootBundle.load('assets/pantry/$path')).lengthInBytes,
          greaterThan(50),
        );
      }
      for (final f in [
        'img/pantry.webp',
        'img/meals.webp',
        'fonts/manrope.woff2',
      ]) {
        expect(
          (await rootBundle.load('assets/pantry/$f')).lengthInBytes,
          greaterThan(200),
        );
      }
      expect(html, contains("connect-src 'none'"));
    },
  );

  test(
    'Nur verfügbare, nicht abgelaufene Hilfsmittel fließen in Vorschläge ein',
    () {
      final rows = [
        {'product': 'torch', 'qty': 1, 'place': 'Regal'},
        {'product': 'torch', 'qty': 1, 'place': 'Regal'},
        {'product': 'radio', 'qty': 0, 'place': 'Regal'},
        {'product': 'water', 'qty': 10, 'place': 'Regal', 'date': '2019-01-01'},
        {'product': 'powerbank', 'qty': 1, 'place': 'Regal'},
        {'product': 'milk', 'qty': 8, 'place': 'Regal'},
        {'product': 'water', 'qty': 1, 'place': 'Kühlschrank'},
        {'name': 'Privater Name', 'qty': 1, 'place': 'Regal'},
      ];
      expect(PantryStore.available(rows, DateTime(2026, 1, 1)), [
        'Taschenlampe',
        'Powerbank',
      ]);
    },
  );
  test(
    'Bestand im Profil bleibt nach mehreren Änderungen erhalten und ist löschbar',
    () async {
      String snapshot(int n) => jsonEncode({
        'stock': [
          {'qty': n, 'place': 'Regal', 'product': 'water'},
        ],
        'cart': [],
        'people': 2,
        'days': 14,
      });
      await Future.wait([
        PantryStore.save('a', snapshot(1)),
        PantryStore.save('a', snapshot(3)),
      ]);
      expect((await PantryStore.read('a'))!['stock'].single['qty'], 3);
      expect(PantryStore.equipment('a'), ['Trinkwasser']);
      expect(await PantryStore.read('b'), isNull);
      await expectLater(PantryStore.save('a', '{}'), throwsFormatException);
      expect((await PantryStore.read('a'))!['stock'].single['qty'], 3);
      await PantryStore.erase('a');
      expect(await PantryStore.read('a'), isNull);
      expect(PantryStore.equipment('a'), isEmpty);
    },
  );

  testWidgets('Themenregal öffnet erst Unterthemen, dann Karten', (t) async {
    t.view.physicalSize = const Size(320, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final recipe = library
        .find(collection: 'meals', topic: 'Suppen und Eintöpfe')
        .first;
    await t.pumpWidget(
      MaterialApp(
        theme: rescueTheme(),
        home: const HandbookScreen(profile: 'shelves'),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Akute Situationen'), findsOneWidget);
    expect(find.text(recipe.title), findsNothing);
    final kitchen = find.text('Vorratsküche');
    await t.dragUntilVisible(
      kitchen.hitTestable(),
      find.byType(ListView),
      const Offset(0, -315),
    );
    await t.pumpAndSettle();
    await t.tap(kitchen);
    await t.pumpAndSettle();
    expect(find.text('8 Themen · 1600 Karten'), findsOneWidget);
    expect(find.text(recipe.title), findsNothing);
    final soup = find.text('Suppen und Eintöpfe');
    await t.dragUntilVisible(
      soup.hitTestable(),
      find.byType(ListView),
      const Offset(0, -315),
    );
    await t.pumpAndSettle();
    await t.tap(soup);
    await t.pumpAndSettle();
    expect(find.text('Vorratsküche · 200 Karten'), findsOneWidget);
    expect(find.text(recipe.title), findsOneWidget);
    await t.tap(find.text(recipe.title));
    await t.pumpAndSettle();
    expect(find.text(recipe.steps.first), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Zur Kategorie'));
    await t.pumpAndSettle();
    expect(find.text('8 Themen · 1600 Karten'), findsOneWidget);
    expect(find.text(recipe.title), findsNothing);
    await t.tap(find.text('Zur Übersicht'));
    await t.pumpAndSettle();
    expect(find.text('Themen entdecken'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Akute Situationen sind direkt erreichbar und begrenzt', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        theme: rescueTheme(),
        home: const HandbookScreen(profile: 'urgent'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Akute Situationen'));
    await t.pumpAndSettle();
    expect(
      find.text('${library.find(urgentOnly: true).length} Karten'),
      findsOneWidget,
    );
    expect(find.textContaining('Eigenschutz zuerst'), findsOneWidget);
    expect(find.text('Weitere Karten anzeigen'), findsNothing);
    await t.tap(find.text('Zur Übersicht'));
    await t.pumpAndSettle();
    expect(find.text('Themen entdecken'), findsOneWidget);
  });

  testWidgets(
    'Kleines Display, Suche, Detail, Merkliste und Neustart ohne Netz',
    (t) async {
      t.view.physicalSize = const Size(340, 755);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Future<void> start() async {
        await t.pumpWidget(
          MaterialApp(
            theme: rescueTheme(),
            home: const HandbookScreen(profile: 'test'),
          ),
        );
        await t.pumpAndSettle();
      }

      await start();
      expect(find.text('Wohnung & Alltag'), findsOneWidget);
      final c = library.cards.first;
      await t.enterText(
        find.byType(TextField),
        c.title.substring(0, c.title.length - 1),
      );
      await t.pumpAndSettle();
      expect(find.text(c.title), findsOneWidget);
      await t.tap(find.text(c.title));
      await t.pumpAndSettle();
      expect(find.text(c.steps.first), findsOneWidget);
      await t.tap(find.byTooltip('Auf Merkliste'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Von Merkliste entfernen'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      await start();
      await t.tap(find.byTooltip('Merkliste'));
      await t.pumpAndSettle();
      expect(find.text(c.title), findsOneWidget);
      expect(t.takeException(), isNull);
      await HandbookScreen.erase('test');
    },
  );
}
