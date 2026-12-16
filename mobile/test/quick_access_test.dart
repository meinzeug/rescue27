import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:app/cloud.dart' show demo;
import 'package:app/lending/lending.dart';
import 'package:app/main.dart';
import 'package:app/mesh/mesh.dart';
import 'package:app/quick_access.dart';
import 'package:app/preparedness/knowledge.dart';
import 'package:app/quick_catalog.dart';
import 'package:app/village/village.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _LocalStore implements MeshStore {
  Uint8List? bytes;
  @override
  Future<Uint8List> key() async => Uint8List(32);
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

const screenshots = bool.fromEnvironment('QUICK_SHOTS');
Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  if (!screenshots) return;
  await tester.runAsync(() async {
    await Future.wait([
      for (var i = 1; i <= 6; i++)
        precacheImage(
          ResizeImage.resizeIfNeeded(
            900,
            null,
            AssetImage('assets/fieldart/tafel$i.webp'),
          ),
          tester.element(find.byType(Scaffold).first),
        ),
    ]);
  });
  await tester.pumpAndSettle();
  final target =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await target.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    await File(
      '/tmp/rescue27-quick-$name.png',
    ).writeAsBytes(png!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await GuideLibrary.load();
    if (!screenshots) return;
    await (FontLoader('Manrope')
          ..addFont(rootBundle.load('assets/fonts/Manrope-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/Manrope-Bold.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('Eindeutige Ziele und tolerante Suchbegriffe', () {
    expect(quickTargets.map((t) => t.key).toSet().length, quickTargets.length);
    expect(quickTargets.length, greaterThanOrEqualTo(145));
    expect(searchFunctions('Wasser').first.id, 'water');
    expect(searchFunctions('prueftermine').first.id, 'due');
    expect(searchFunctions('Gasspeicher').first.id, 'storage');
    expect(searchFunctions('wissen').any((t) => t.key == 'book.home'), isTrue);
    expect(searchFunctions('Gefüllte Paprika').first.id, 'recipe:paprika');
    for (final item in quickTargets) {
      if (item.group == QuickGroup.lending) {
        expect(LendingShortcut.values.byName(item.id).name, item.id);
      }
      if (item.group == QuickGroup.village) {
        expect(VillageShortcut.values.byName(item.id).name, item.id);
      }
    }
  });

  test(
    'Alle Bezeichnungen des Web-Schnellzugriffs erreichen ihr Android-Ziel',
    () {
      const destinations = {
        'Bestand': 'pantry.stock',
        'Wasser': 'pantry.water',
        'Lebensmittel': 'pantry.food',
        'Prüftermine': 'pantry.due',
        'Ausstattung': 'pantry.equipment',
        'Gekochte Portionen': 'pantry.cooked',
        'Hygiene': 'pantry.hygiene',
        'Gesundheit': 'pantry.health',
        'Vier-Wochen-Plan': 'basket.plan',
        'Einkaufsliste': 'basket.shop',
        'BBK-Checkliste': 'pantry.bbk',
        'Haushalte': 'family.households',
        'Gemeinsame Ausstattung': 'family.kit',
        'Eigene Artikel': 'family.custom',
        'Gemeinsame Einkäufe': 'family.cart',
        'Geräte finden': 'lending.search',
        'Meine Geräte': 'lending.mine',
        'Ausleihen und Anfragen': 'lending.loans',
        'Freundeskreis': 'lending.friends',
        'Aufgaben und Teamjournal': 'team.journal',
        'Meine Aufgaben': 'team.mine',
        'Überfällige Aufgaben': 'team.late',
        'Stromausfälle': 'energy.power',
        'Gasspeicher': 'energy.storage',
        'Gasversorgung': 'energy.gas',
        'Meldungen': 'energy.news',
      };
      for (final entry in destinations.entries) {
        expect(
          searchFunctions(entry.key).take(4).map((t) => t.key),
          contains(entry.value),
          reason: entry.key,
        );
      }
    },
  );

  testWidgets('Schnellzugriff über Unterseiten, Modal und linke Wischzone', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 680);
    addTearDown(t.view.reset);
    final routes = QuickRoutes();
    int toggles = 0;
    QuickTarget? selected;
    await t.pumpWidget(
      MaterialApp(
        theme: rescueTheme(),
        navigatorObservers: [routes],
        builder: (context, child) => QuickAccessLayer(
          routes: routes,
          hasAccount: true,
          onSwitch: () async {
            if (await routes.toStart(
              closeEditor: () async => true,
              protected: () => false,
            )) {
              toggles++;
              routes.crisis.value = !routes.crisis.value;
            }
          },
          onOpen: (item) async {
            selected = item;
          },
          child: child!,
        ),
        home: const Scaffold(body: Text('Start')),
      ),
    );
    await t.pumpAndSettle();
    routes.navigator!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('Detail'))),
    );
    await t.pumpAndSettle();
    expect(find.text('Detail'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('rescue-quick-button')));
    await t.pumpAndSettle();
    expect(find.byType(QuickMenu), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Wasser');
    await t.pump();
    final water = find.byKey(const ValueKey('pantry.water'));
    await t.ensureVisible(water);
    await t.pumpAndSettle();
    await t.tap(water);
    await t.pumpAndSettle();
    expect(selected?.id, 'water');
    expect(find.text('Detail'), findsOneWidget);
    await t.dragFrom(const Offset(160, 340), const Offset(145, 0));
    await t.dragFrom(const Offset(9, 340), const Offset(18, 110));
    await t.dragFrom(const Offset(9, 340), const Offset(42, 0));
    await t.pumpAndSettle();
    expect(toggles, 0);
    await t.dragFrom(const Offset(9, 340), const Offset(185, 8));
    await t.pumpAndSettle();
    expect(toggles, 1);
    expect(find.text('Start'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('rescue-quick-button')));
    await t.pumpAndSettle();
    expect(find.text('Zum Normalbetrieb'), findsOneWidget);
    await t.dragFrom(const Offset(9, 340), const Offset(185, 0));
    await t.pumpAndSettle();
    expect(toggles, 2);
    expect(find.byType(QuickMenu), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Im Gastprofil aus der Anmeldung sofort ins Dorf und zurück in die Offline-Übersicht',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 780);
      addTearDown(t.view.reset);
      final shot = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: shot,
          child: RescueApp(connected: false, guestStore: _LocalStore()),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('rescue-quick-button')), findsOneWidget);
      Future<void> swipe() async {
        await t.dragFrom(const Offset(12, 390), const Offset(190, 2));
        await t.pumpAndSettle(
          const Duration(milliseconds: 80),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 4),
        );
      }

      await swipe();
      expect(find.byType(Village), findsOneWidget);
      expect(find.text('Bist du gerade in Sicherheit?'), findsOneWidget);
      await capture(t, shot, 'crisis');
      await swipe();
      expect(find.text('Normalbetrieb'), findsOneWidget);
      await capture(t, shot, 'normal');
      expect(find.text('Handbuch'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('rescue-quick-button')));
      await t.pumpAndSettle();
      await capture(t, shot, 'menu');
      Navigator.pop(t.element(find.byType(QuickMenu)));
      await t.pumpAndSettle();
      await t.tap(find.text('Handbuch'));
      await t.pumpAndSettle();
      final library = await GuideLibrary.load();
      expect(
        find.text('${library.cards.length} Wissenskarten'),
        findsOneWidget,
      );
      await capture(t, shot, 'book');
      final card = library.find(collection: 'meals').last;
      final quickSearch = find.descendant(
        of: find.byType(QuickMenu),
        matching: find.byType(TextField),
      );
      await t.tap(find.byKey(const ValueKey('rescue-quick-button')));
      await t.pumpAndSettle();
      await t.enterText(quickSearch, card.title);
      await t.pump(const Duration(milliseconds: 260));
      await t.pumpAndSettle();
      await t.tap(find.byKey(ValueKey('book.entry:${card.id}')));
      await t.pumpAndSettle();
      expect(find.text(card.title), findsWidgets);
      expect(find.text(card.steps.first), findsOneWidget);
      await t.tap(find.byTooltip('Auf Merkliste'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Von Merkliste entfernen'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Merkliste'));
      await t.pumpAndSettle();
      expect(find.text(card.title), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('rescue-quick-button')));
      await t.pumpAndSettle();
      await t.enterText(quickSearch, 'Dorfaufgaben');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('village.tasks')));
      await t.pumpAndSettle();
      expect(find.text('Aufgaben'), findsWidgets);
      expect(find.byType(Village), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.takeException(), isNull);
    },
    skip: demo,
  );
}
