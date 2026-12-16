import 'dart:io';
import 'dart:ui' as ui;
import 'package:app/lending/controller.dart';
import 'package:app/lending/lending.dart'
    show LendingHome, LendingHomeState, LendingShortcut;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'lending_test.dart' show MemoryStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final frame = GlobalKey();
  Future<LendingController> open(
    WidgetTester tester, {
    double width = 390,
    double scale = 1,
    MemoryStore? storage,
    GlobalKey<LendingHomeState>? navigation,
    VoidCallback? profile,
  }) async {
    tester.view.physicalSize = Size(width, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = LendingController(
      userId: 'demo',
      name: 'Alex',
      demo: true,
      gateway: (_) async => throw StateError('Unexpected server call'),
      store: storage ?? MemoryStore(),
    );
    addTearDown(c.dispose);
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff173f32)),
      fontFamily: 'Manrope',
      useMaterial3: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme.copyWith(
          navigationBarTheme: NavigationBarThemeData(
            labelTextStyle: WidgetStateProperty.all(
              const TextStyle(fontFamily: 'Manrope', fontSize: 11),
            ),
          ),
        ),
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 840),
            textScaler: TextScaler.linear(scale),
          ),
          child: RepaintBoundary(
            key: frame,
            child: LendingHome(
              key: navigation,
              controller: c,
              userId: 'demo',
              demo: true,
              name: 'Alex',
              openVillage: () {},
              openProfile: profile ?? () {},
              callBackend: (_) async => {},
              onInventory: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    final match = find.text(text).first;
    await tester.ensureVisible(match);
    await tester.tap(match);
    await tester.pumpAndSettle();
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('R27_CAPTURE')) return;
    await tester.runAsync(() async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '/tmp/rescue27-$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  setUpAll(() async {
    final font = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Manrope-Bold.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  testWidgets('Schnellzugriff öffnet nur Ansichten und erstellt keinen Code', (
    t,
  ) async {
    final key = GlobalKey<LendingHomeState>();
    var profileOpened = false;
    final c = await open(
      t,
      navigation: key,
      profile: () => profileOpened = true,
      width: 320,
    );
    Future<void> jump(LendingShortcut target) async {
      key.currentState!.openShortcut(target);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await jump(LendingShortcut.search);
    expect(find.text('Was brauchst du?'), findsOneWidget);
    expect(find.text('Anfragen'), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Anfragen'), findsOneWidget);
    for (final (target, label) in [
      (LendingShortcut.requests, 'Anfragen'),
      (LendingShortcut.borrowed, 'Geliehen'),
      (LendingShortcut.lent, 'Verliehen'),
    ]) {
      await jump(target);
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '$label · 0'))
            .selected,
        isTrue,
      );
    }
    for (final (target, label) in [
      (LendingShortcut.invite, 'Einladungscode erstellen'),
      (LendingShortcut.scan, 'Kamera öffnen'),
      (LendingShortcut.enterCode, 'Freundescode eingeben'),
      (LendingShortcut.addDevice, 'Gerätename'),
      (LendingShortcut.labels, 'Vorschau · 0 ausgewählt'),
    ]) {
      await jump(target);
      expect(find.text(label), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }
    expect(c.practice!.data['invites'], isEmpty);
    expect(c.requests, isEmpty);
    expect(profileOpened, isFalse);
    await jump(LendingShortcut.profile);
    expect(profileOpened, isTrue);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Startzahlen filtern Ausleihen und Freundschaft öffnet erlaubte Geräte',
    (t) async {
      final c = await open(t);
      await tap(t, 'Anfragen');
      expect(find.text('Alle Ausleihen'), findsOneWidget);
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Anfragen · 0'))
            .selected,
        isTrue,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Was brauchst du?'), findsOneWidget);
      await tap(t, 'Freunde');
      await tap(t, 'Ben');
      expect(find.text('Direkte Freundschaft'), findsOneWidget);
      expect(find.text('Anrufen'), findsNothing);
      expect(find.text('Winkelschleifer'), findsOneWidget);
      await tap(t, 'Winkelschleifer');
      expect(find.text('Ausleihen?'), findsOneWidget);
      expect(c.requests, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'One-tap Flex request, switch to Ben, approve, return and view cleared requests',
    (tester) async {
      final c = await open(tester);
      expect(find.text('Was brauchst du?'), findsOneWidget);
      expect(find.text('Scannen'), findsOneWidget);
      await capture(tester, 'suche');
      await tester.enterText(find.byType(TextField), 'Flex');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(c.results.single['name'], 'Winkelschleifer');
      await tap(tester, 'Winkelschleifer');
      await tap(tester, 'Ausleihen?');
      expect(find.text('Anfrage zurückziehen'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'Wechseln');
      await tap(tester, 'Ben');
      expect(c.displayName, 'Ben');
      expect(find.text('Kann ich mir deine Flex ausleihen?'), findsOneWidget);
      await capture(tester, 'anfrage');
      await tap(tester, 'Klar');
      expect(c.loans.single['borrowerName'], 'Alex');
      await tap(tester, 'Wieder da');
      expect(c.loans, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Small phone and enlarged text can reach devices, add by name and select for labels',
    (tester) async {
      final c = await open(tester, width: 320, scale: 1.55);
      await capture(tester, 'kompakt');
      await tap(tester, 'Geräte');
      await tap(tester, 'Gerät eintragen');
      await tester.enterText(find.byType(TextField).first, 'Handkreissäge');
      await tap(tester, 'Speichern');
      expect(c.own.any((e) => e['name'] == 'Handkreissäge'), isTrue);
      await tap(tester, 'Etiketten drucken');
      expect(find.text('Alle angezeigten auswählen'), findsOneWidget);
      await tap(tester, 'Alle angezeigten auswählen');
      expect(find.text('Vorschau · 3 ausgewählt'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'Freunde');
      await tap(tester, 'Freund einladen');
      expect(find.text('Kopieren'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Two people use a single-use friend code in the isolated demo and reopen it',
    (tester) async {
      final store = MemoryStore();
      final c = await open(tester, storage: store);
      final invitation = await c.online({'action': 'invite'});
      await c.changePerson('F');
      await tester.pumpAndSettle();
      await tap(tester, 'Freunde');
      await tap(tester, 'Code eingeben');
      await tester.enterText(find.byType(TextField), invitation['code']);
      await tap(tester, 'Weiter');
      expect(find.text('Einladung von Alex'), findsOneWidget);
      expect(c.friends.any((f) => f['id'] == 'A'), isFalse);
      await tap(tester, 'Annehmen');
      expect(c.friends.any((f) => f['id'] == 'A'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      final restored = await open(tester, storage: store);
      expect(restored.displayName, 'Finn');
      expect(restored.friends.any((f) => f['id'] == 'A'), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
