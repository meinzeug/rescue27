import 'dart:io';
import 'package:app/cloud.dart' show Gateway, JsonMap;
import 'package:app/preparedness/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Lookup {
  _Lookup(this.tester);
  final WidgetTester tester;
  final requests = <JsonMap>[];
  JsonMap? result;
  bool returned = false;
  Future<void> start(
    Gateway reply, {
    Future<String?> Function(BuildContext)? camera,
  }) async {
    tester.view.physicalSize = const Size(320, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await scanPantryCode(context, (q) async {
                  requests.add(q);
                  return reply(q);
                }, camera: camera);
                returned = true;
              },
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );
    await tap('Öffnen');
  }

  Future<void> tap(String label) async {
    final found = find.text(label);
    await tester.ensureVisible(found);
    await tester.pumpAndSettle();
    await tester.tap(found);
    await tester.pumpAndSettle();
  }

  Future<void> input(String code) async {
    await tester.enterText(find.byType(TextField), code);
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    await tap('Produkt suchen');
  }
}

void main() {
  testWidgets(
    'one camera scan opens the product draft without typing or a search tap',
    (tester) async {
      final app = _Lookup(tester);
      final product = <String, dynamic>{
        'found': true,
        'barcode': '3017624010701',
        'name': 'Aufstrich',
        'unit': 'g',
        'quantity': 400,
      };
      await app.start(
        (_) async => product,
        camera: (_) async => '3017624010701',
      );
      await app.tap('Mit Kamera scannen');
      expect(app.requests, [
        {'action': 'productLookup', 'barcode': '3017624010701'},
      ]);
      expect(app.result, product);
      expect(app.returned, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  test('GTIN lengths, leading zeros and checksum are validated locally', () {
    for (final gtin in [
      '96385074',
      '036000291452',
      '4006381333931',
      '10012345000017',
    ]) {
      expect(pantryGtin(gtin), gtin);
      expect(pantryGtin('${gtin.substring(0, gtin.length - 1)}0'), isNull);
    }
    expect(pantryGtin('4006 3813-33931'), '4006381333931');
    for (final invalid in [
      '',
      '00000000',
      'abc96385074',
      '400638133393',
      '123456789',
      'https://shop/96385074',
    ]) {
      expect(pantryGtin(invalid), isNull);
    }
  });

  testWidgets(
    'manual lookup waits for confirmation and shows origin, units and licence',
    (tester) async {
      final app = _Lookup(tester);
      final entry = <String, dynamic>{
        'found': true,
        'barcode': '4006381333931',
        'name': 'Testbrot',
        'brand': 'Mühle',
        'quantity': 500,
        'unit': 'g',
        'kcal100': 235,
      };
      await app.start((_) async => entry);
      await app.input('4006381333931');
      expect(app.requests, [
        {'action': 'productLookup', 'barcode': '4006381333931'},
      ]);
      expect(find.text('Testbrot'), findsOneWidget);
      expect(find.text('Packung · 500 g'), findsOneWidget);
      expect(find.textContaining('ODbL'), findsOneWidget);
      expect(find.textContaining('235 kcal'), findsOneWidget);
      expect(app.returned, isFalse);
      await app.tap('Angaben übernehmen');
      expect(app.result, entry);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a non-food hit displays the matching source and optional fields can be absent',
    (tester) async {
      final app = _Lookup(tester);
      final item = <String, dynamic>{
        'barcode': '96385074',
        'found': true,
        'name': 'Seife',
        'brand': null,
        'quantity': null,
        'unit': null,
        'kcal100': null,
        'source': 'Open Beauty Facts · ODbL',
        'url': 'https://world.openbeautyfacts.org/product/96385074',
      };
      await app.start((_) async => item);
      await app.input('96385074');
      expect(find.text('Packungsgröße fehlt'), findsOneWidget);
      expect(
        find.textContaining('Open Beauty Facts und Mitwirkende'),
        findsOneWidget,
      );
      expect(find.textContaining('kcal je'), findsNothing);
      await app.tap('Angaben übernehmen');
      expect(app.result, item);
    },
  );

  for (final offline in [false, true]) {
    testWidgets(
      offline
          ? 'offline preserves a validated manual code'
          : 'unknown product preserves the barcode',
      (tester) async {
        final app = _Lookup(tester);
        await app.start((q) async {
          if (offline) throw const SocketException('offline');
          return {'found': false, 'barcode': q['barcode']};
        });
        await app.input('036000291452');
        expect(
          find.textContaining(offline ? 'nicht erreichbar' : 'Kein Treffer'),
          findsOneWidget,
        );
        await app.tap('Artikel selbst eintragen');
        expect(app.returned, isTrue);
        expect(app.result, {'found': false, 'barcode': '036000291452'});
      },
    );
  }
  testWidgets(
    'camera unavailable, invalid checksum and cancellation never trigger a request',
    (tester) async {
      final app = _Lookup(tester);
      await app.start(
        (_) async => throw StateError('unexpected network request'),
      );
      if (!Platform.isAndroid && !Platform.isIOS) {
        await app.tap('Mit Kamera scannen');
        expect(find.textContaining('Kamera nicht verfügbar'), findsOneWidget);
      }
      await app.input('4006381333930');
      expect(find.textContaining('letzte Ziffer'), findsOneWidget);
      expect(app.requests, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(app.returned, isTrue);
      expect(app.result, isNull);
    },
  );
}
