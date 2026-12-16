import 'dart:convert';
import 'package:app/cloud.dart' show JsonMap;
import 'package:app/family/controller.dart';
import 'package:app/family/access.dart';
import 'package:app/family/view.dart';
import 'package:app/mesh/mesh.dart';
import 'package:app/preparedness/sync.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Peer extends Fake implements MeshPeer {
  _Peer(this.id, this.name);
  @override
  final String id;
  @override
  final String name;
  @override
  String get fingerprint => 'Code $id';
}

class _Mesh extends Fake implements MeshService {
  @override
  String get id => 'our-phone';
  @override
  List<MeshPeer> get peers => [
    _Peer('mother', 'Mama'),
    _Peer('brother', 'Tom'),
  ];
  @override
  Stream<MeshLiveFrame> get liveFrames => const Stream.empty();
  @override
  bool canSendLive(String id) => false;
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

class _Screen {
  _Screen(this.tester);
  final WidgetTester tester;
  final requests = <JsonMap>[];
  late final c = FamilyController('screen', _Mesh(), gateway: request);
  final stamp = DateTime.now().millisecondsSinceEpoch;
  bool privateBrother = false;
  bool stale = false;
  List<String> shared = [], customIds = [];
  JsonMap get group => {
    'id': 'g1',
    'name': 'Familie',
    'owner': true,
    'me': 'self',
    'invites': [],
    'members': [
      {
        'id': 'self',
        'label': 'Zuhause',
        'owner': true,
        'categories': shared,
        'customIds': customIds,
        'summary': null,
      },
      {
        'id': 'a',
        'label': 'Mama',
        'owner': false,
        'categories': ['Wasser', 'Essen'],
        'summary': {
          'liters': 9,
          'kcal': 5000,
          'people': 1,
          'days': 7,
          'updatedAt': stale ? 1 : stamp,
          'counts': {'water': 6},
          'pending': {'water': 4},
          'custom': [
            {'name': 'KATZENFUTTER', 'unit': 'dose', 'qty': 3},
          ],
        },
      },
      {
        'id': 'b',
        'label': 'Tom',
        'owner': false,
        'categories': privateBrother ? [] : ['Wasser', 'Essen'],
        'summary': privateBrother
            ? null
            : {
                'liters': 6,
                'kcal': 6000,
                'people': 2,
                'days': 14,
                'updatedAt': stamp,
                'counts': {'water': 4},
                'pending': {},
                'custom': [],
              },
      },
    ],
  };
  Future<JsonMap> request(JsonMap data) async {
    requests.add(data);
    if (data['action'] == 'familyShare') {
      shared = List<String>.from(data['categories']);
      customIds = List<String>.from(data['customIds']);
    }
    if (data['action'] == 'familyPreview') {
      return {
        'name': 'Wochenende',
        'ownerLabel': 'Ruth',
        'expires': stamp + 3600000,
      };
    }
    return {
      'groups': [group],
    };
  }

  Future<void> start({
    double scale = 1,
    Size size = const Size(390, 790),
    String initialTab = 'plan',
  }) async {
    FlutterSecureStorage.setMockInitialValues({
      'r27.pantry.1.screen': jsonEncode({
        'format': 2,
        'changed': stamp,
        'version': 9,
        'state': {
          'people': 2,
          'days': 10,
          'market': 'Netto',
          'cart': [],
          'stock': [
            {'id': 'tap', 'product': 'water', 'qty': 8, 'place': 'Regal'},
            {
              'id': 'cat',
              'name': 'Katzenfutter',
              'unit': 'Dose',
              'qty': 2,
              'category': 'Ausrüstung',
              'place': 'Regal',
            },
            {
              'id': 'med',
              'name': 'Privater Artikel',
              'unit': 'Stück',
              'qty': 5,
              'category': 'Gesundheit',
              'place': 'Regal',
            },
          ],
        },
      }),
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await c.open();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: FamilyPage(c, initialTab: initialTab),
      ),
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );
    expect(c.selectedId, 'g1');
  }

  Future<void> visible(Finder f) async {
    if (f.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        f,
        210,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 50,
      );
    }
    await tester.ensureVisible(f);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );
  }

  Future<void> tap(Finder f) async {
    await visible(f);
    expect(f.hitTestable(), findsOneWidget);
    await tester.tap(f);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );
  }

  Future<void> hit(String label) => tap(find.text(label));
}

void main() {
  final scenarios = <String, Future<void> Function(_Screen)>{};
  void exercise(String name, Future<void> Function(_Screen) check) {
    scenarios[name] = check;
  }

  exercise('Schnellzugriff öffnet nur die gewählte Familienansicht', (s) async {
    await s.start();
    final t = s.tester;
    await t.pumpWidget(
      MaterialApp(
        home: FamilyAccess(
          family: s.c,
          child: const Scaffold(body: Text('Einstieg')),
        ),
      ),
    );
    await t.pumpAndSettle();
    final origin = t.element(find.text('Einstieg'));
    for (final (tab, index) in [
      ('cart', 2),
      ('share', 3),
      ('households', 1),
      ('kit', 0),
      ('custom', 0),
      ('plan', 0),
      ('unbekannt', 0),
    ]) {
      final closed = showFamily(origin, tab: tab);
      await t.pumpAndSettle();
      expect(
        t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        index,
      );
      expect(find.text('Privater Artikel'), findsNothing);
      if (tab == 'kit' || tab == 'custom') {
        expect(find.text('Wer kommt zusammen?'), findsNothing);
        expect(find.text('Gesamter Plan'), findsOneWidget);
        expect(
          find.text(tab == 'kit' ? 'Gemeinsame Ausstattung' : 'Eigene Artikel'),
          findsOneWidget,
        );
      }
      expect(s.shared, isEmpty);
      expect(s.customIds, isEmpty);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await closed;
    }
    expect(s.requests.where((r) => r['action'] != 'familyGet'), isEmpty);
    await showFamily(t.element(find.byType(Navigator)), tab: 'share');
    await t.pumpAndSettle();
    expect(find.byType(FamilyPage), findsNothing);
  });

  exercise('Ausstattung zeigt Details und schützt fehlende Freigaben', (
    s,
  ) async {
    await s.start(initialTab: 'kit');
    final t = s.tester;
    expect(find.text('Gemeinsame Ausstattung'), findsOneWidget);
    expect(find.text('27 l'), findsNothing);
    await s.hit('Taschenlampe');
    expect(find.text('Taschenlampe nach Haushalt'), findsOneWidget);
    expect(find.text('Nicht geteilt'), findsNWidgets(2));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    // Both other households share food and water only.
    await s.c.include({'a', 'b'});
    await t.pumpAndSettle();
    await s.visible(find.text('Taschenlampe'));
    expect(find.text('Stand offen · Bedarf 2 Stück'), findsOneWidget);
    expect(find.byTooltip('Taschenlampe einplanen'), findsNothing);
    await t.drag(find.byType(ListView).first, const Offset(0, 800));
    await t.pumpAndSettle();
    await s.hit('Gesamter Plan');
    expect(find.text('Wer kommt zusammen?'), findsOneWidget);
    expect(s.requests.where((r) => r['action'] != 'familyGet'), isEmpty);
  });

  exercise('Eigene Artikel folgen der Auswahl und zeigen einen leeren Stand', (
    s,
  ) async {
    await s.start(initialTab: 'custom');
    final t = s.tester;
    await s.visible(find.text('Katzenfutter'));
    expect(find.text('5 Dose'), findsOneWidget);
    expect(find.text('Privater Artikel'), findsNothing);
    expect(find.text('Ausrüstung'), findsNothing);
    await s.c.include({'b'});
    await t.pumpAndSettle();
    expect(find.text('Katzenfutter'), findsNothing);
    expect(
      find.textContaining('keine eigenen Artikel sichtbar'),
      findsOneWidget,
    );
    await s.visible(find.text('Eigenen Artikel anlegen'));
    await s.hit('Plan');
    expect(find.text('Wer kommt zusammen?'), findsOneWidget);
    expect(s.customIds, isEmpty);
    expect(s.requests.where((r) => r['action'] != 'familyGet'), isEmpty);
  });

  exercise(
    'open water contributions and follow shopping link without changing inventory',
    (s) async {
      await s.start();
      await s.hit('27 l');
      expect(find.text('Trinkwasser nach Haushalt'), findsOneWidget);
      expect(find.text('9 l vorhanden · 6 l geplant'), findsOneWidget);
      await s.tap(find.text('Einkäufe abstimmen').last);
      await s.visible(find.text('Trinkwasser einplanen'));
      await s.tester.binding.handlePopRoute();
      await s.tester.pumpAndSettle();
      expect(find.text('Es fehlen 73 l'), findsOneWidget);
    },
  );

  exercise(
    'water already stored and promised shopping remain separate for three households',
    (s) async {
      await s.start();
      expect(find.text('3 Haushalte · 5 Personen · 10 Tage'), findsOneWidget);
      expect(find.text('27 l'), findsOneWidget);
      expect(find.text('Es fehlen 73 l'), findsOneWidget);
      expect(find.text('Mama · 9 l · 6 l geplant'), findsOneWidget);
      expect(find.textContaining('noch 67 l'), findsOneWidget);
      await s.hit('Einkauf');
      await s.hit('Trinkwasser einplanen');
      final field = s.tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, '45');
      await s.hit('Auf meine Liste');
      final state = (await PantryStore.read('screen'))!;
      final row = (state['cart'] as List).single;
      expect(row['product'], 'water');
      expect(row['qty'], 45);
      await s.hit('Plan');
      expect(find.text('27 l'), findsOneWidget);
      expect(find.text('Es fehlen 73 l'), findsOneWidget);
    },
  );

  exercise(
    'people without stock count towards demand and saved plans restore the duration',
    (s) async {
      await s.start();
      await s.hit('Auswahl & Szenarien');
      await s.tap(find.byType(DropdownButton<String>).at(1));
      await s.tap(find.text('Ohne Vorräte').last);
      await s.hit('14 Tage');
      await s.visible(find.byType(TextField));
      await s.tester.enterText(find.byType(TextField), 'Zu Hause');
      await s.hit('Auswahl übernehmen');
      expect(s.c.withoutStock, {'a'});
      expect(find.text('3 Haushalte · 5 Personen · 14 Tage'), findsOneWidget);
      expect(find.text('18 l'), findsOneWidget);
      await s.hit('Auswahl & Szenarien');
      await s.hit('Nur ich');
      await s.hit('7 Tage');
      await s.hit('Auswahl übernehmen');
      expect(s.c.included, {'self'});
      expect(find.text('1 Haushalt · 2 Personen · 7 Tage'), findsOneWidget);
      await s.hit('Auswahl & Szenarien');
      await s.hit('Zu Hause');
      expect(s.c.targetDays, 14);
      expect(s.c.withoutStock, {'a'});
      expect(find.text('18 l'), findsOneWidget);
    },
  );

  exercise(
    'the owner can consent to one category and one private article, cancel and revoke',
    (s) async {
      await s.start();
      await s.hit('Freigabe');
      await s.hit('Freigabe auswählen');
      expect(find.text('Privater Artikel'), findsNothing);
      await s.hit('Wasser');
      await s.hit('Abbrechen');
      expect(s.requests.where((r) => r['action'] == 'familyShare'), isEmpty);
      await s.hit('Freigabe auswählen');
      await s.hit('Wasser');
      await s.hit('Katzenfutter');
      await s.hit('Freigabe speichern');
      expect(s.requests.last, {
        'action': 'familyShare',
        'id': 'g1',
        'categories': ['Wasser'],
        'customIds': ['cat'],
        'pantryVersion': 9,
      });
      await s.hit('Freigabe beenden');
      await s.tap(find.text('Freigabe beenden').last);
      expect(s.shared, isEmpty);
      expect(s.customIds, isEmpty);
    },
  );

  exercise(
    'offline sharing names one recipient and never changes the online group',
    (s) async {
      await s.start();
      await s.hit('Familie');
      await s.hit('Vor Ort');
      await s.hit('Freigabe');
      expect(s.c.selectedId, 'local');
      await s.tap(find.text('Freigabe auswählen').first);
      expect(find.text('Freigabe für Mama'), findsOneWidget);
      await s.hit('Ausrüstung');
      await s.hit('Freigabe speichern');
      final members = s.c.selected!['members'] as List;
      expect(members[1]['toPeer'], ['Ausrüstung']);
      expect(members[1]['toPeerCustom'], isEmpty);
      expect(members[2]['toPeer'], isEmpty);
      expect(s.requests.where((r) => r['action'] != 'familyGet'), isEmpty);
    },
  );

  exercise(
    'own rows combine only by name and unit, the deficit becomes a private shopping entry',
    (s) async {
      await s.start();
      await s.c.customGoal('Katzenfutter', 'Dose', 8);
      await s.tester.pumpAndSettle();
      await s.visible(find.text('Katzenfutter'));
      expect(find.text('5 von 8 Dose'), findsOneWidget);
      expect(find.text('Es fehlen 3 Dose'), findsOneWidget);
      await s.hit('Einkauf planen');
      await s.hit('Auf meine Liste');
      final state = await PantryStore.read('screen');
      final row = (state!['cart'] as List).single;
      expect(row['name'], 'Katzenfutter');
      expect(row['qty'], 3);
      expect(row.containsKey('product'), isFalse);
    },
  );

  exercise(
    'small screen with larger type exposes stale and unknown facts and allows estimates',
    (s) async {
      s.stale = true;
      s.privateBrother = true;
      await s.start(size: const Size(320, 480), scale: 1.75);
      await s.visible(find.textContaining('Personenzahl.'));
      await s.visible(find.textContaining('über sieben Tage'));
      await s.visible(find.text('Tom · Nicht geteilt'));
      await s.hit('Haushalte');
      await s.visible(find.textContaining('Stand prüfen'));
      await s.hit('Plan');
      await s.hit('Auswahl & Szenarien');
      await s.tap(find.byTooltip('Eine Person mehr bei Tom'));
      await s.hit('Auswahl übernehmen');
      expect(s.c.peopleOverride['b'], 1);
      expect(find.text('3 Haushalte · 4 Personen · 10 Tage'), findsOneWidget);
    },
  );

  exercise('the invite preview precedes membership and can be cancelled', (
    s,
  ) async {
    await s.start();
    await s.hit('Familie');
    await s.hit('Mit Code beitreten');
    await s.tester.enterText(
      find.byType(TextField).first,
      'abcd efgh-jklm npqr',
    );
    await s.tester.pumpAndSettle();
    await s.hit('Einladung prüfen');
    expect(s.requests.last, {
      'code': 'ABCDEFGHJKLMNPQR',
      'action': 'familyPreview',
    });
    expect(find.textContaining('Einladung von Ruth'), findsOneWidget);
    await s.hit('Abbrechen');
    expect(s.requests.where((r) => r['action'] == 'familyJoin'), isEmpty);
  });

  exercise(
    'a changed private item requires fresh consent before a radio share',
    (s) async {
      await s.start();
      await s.hit('Familie');
      await s.hit('Vor Ort');
      await s.hit('Freigabe');
      await s.tap(find.text('Freigabe auswählen').first);
      await s.hit('Katzenfutter');
      final state = (await PantryStore.read('screen'))!;
      final row = (state['stock'] as List).singleWhere((r) => r['id'] == 'cat');
      row['name'] = 'Neue Bezeichnung';
      await PantryStore.save('screen', jsonEncode(state));
      await s.c.refresh();
      await s.tester.pumpAndSettle();
      expect(s.c.pantryVersion, 9);
      await s.hit('Freigabe speichern');
      expect(
        find.textContaining('Der Vorrat hat sich geändert'),
        findsOneWidget,
      );
      final recipients = s.c.selected!['members'] as List;
      expect(recipients[1]['toPeerCustom'], isEmpty);
      expect(recipients[2]['toPeerCustom'], isEmpty);
    },
  );

  // The actual pantry serializes writes on a shared future. Keep the scenarios
  // on a single fake clock so a previous test zone cannot strand a queued read.
  testWidgets(
    'Family plans, purchases, invites and consent on the real controller',
    (tester) async {
      for (final scenario in scenarios.entries) {
        final screen = _Screen(tester);
        try {
          await scenario.value(screen);
          expect(tester.takeException(), isNull, reason: scenario.key);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          screen.c.dispose();
          await tester.pump();
        }
      }
    },
  );
}
