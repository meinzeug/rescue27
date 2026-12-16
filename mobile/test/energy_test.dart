import 'dart:async';
import 'dart:io';
import 'package:app/energy/data.dart';
import 'package:app/energy/feed.dart';
import 'package:app/energy/view.dart';
import 'package:app/preparedness/handbook.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 16, 11, 42);

EnergyReport report({int age = 0, bool stale = false, bool empty = false}) {
  final time = now.subtract(Duration(minutes: age)).millisecondsSinceEpoch;
  return EnergyReport.parse({
    'checkedAt': time,
    'intervalSeconds': 120,
    'sources': [
      {
        'id': 'grid',
        'name': 'Netzüberblick',
        'kind': 'power',
        'coverage': 'Nur regionale Betreiber',
        'lastSuccess': empty ? 0 : time - 60000,
        'stale': stale,
        'url': 'https://example.org/strom',
        'rows': [
          if (!empty) ...[
            {
              'country': 'Deutschland',
              'code': 'DE',
              'title': 'Meldezahl liegt nicht vor',
              'count': null,
              'date': '2026-12-14',
              'url': 'http://example.org/warnung',
            },
            {
              'country': 'Schweden',
              'code': 'SE',
              'title': 'Zwei Meldungen',
              'count': 2,
              'date': '2026-02-31',
            },
          ],
        ],
      },
      {
        'id': 'gas',
        'kind': 'storage',
        'name': 'Speicherübersicht',
        'url': 'https://name:pass@example.org',
        'lastSuccess': time,
        'stale': false,
        'coverage': 'Tagesmeldung',
        'rows': [
          {
            'country': 'Europa',
            'code': 'EU',
            'title': 'Füllstand',
            'percent': 100.4,
            'url': 'javascript:unsupported',
          },
        ],
      },
    ],
  });
}

class Fixture implements EnergyRepository {
  int fetches = 0, saves = 0, cancels = 0;
  bool offline = false, full = false;
  SavedEnergy? cached;
  Completer<EnergyReport>? waiting;
  EnergyReport fresh = report();

  @override
  Future<SavedEnergy?> read() async => cached;
  @override
  Future<void> save(SavedEnergy value) async {
    if (full) throw const FileSystemException();
    saves++;
    cached = value;
  }

  @override
  Future<EnergyReport> fetch() async {
    fetches++;
    if (offline) throw const SocketException('offline');
    return await (waiting?.future ?? Future.value(fresh));
  }

  @override
  void cancel() => cancels++;
}

void main() {
  test(
    'Unknown counts stay unknown and unsafe links and invalid dates are dropped',
    () {
      final data = report();
      final grid = data.sources.first;
      expect(grid.rows.first.count, isNull);
      expect(grid.url?.scheme, 'https');
      expect(grid.rows.first.url, isNull);
      expect(grid.rows.first.date, '14.12.2026');
      expect(grid.rows.last.date, isNull);
      expect(data.sources.last.rows.single.percent, 100.4);
      expect(data.sources.last.rows.single.url, isNull);
      expect(data.sources.last.url, isNull);
      expect(() => EnergyReport.parse({}), throwsFormatException);
      expect(
        () => EnergyReport.parse({
          'checkedAt': 0,
          'sources': [42],
        }),
        throwsFormatException,
      );
      expect(report(age: 5).outdated(now), isFalse);
      expect(report(age: 6).outdated(now), isTrue);
    },
  );

  test(
    'Public cache persists without a profile and remembers failed source timestamps',
    () async {
      final dir = await Directory.systemTemp.createTemp('rescue27-energy-');
      addTearDown(() => dir.delete(recursive: true));
      final repo = PublicEnergy(directory: () async => dir);
      expect(await repo.read(), isNull);
      final old = report(age: 75);
      await repo.save((report: old, savedAt: now));
      final copy = await PublicEnergy(directory: () async => dir).read();
      expect(copy!.report.sources.first.rows.last.count, 2);
      expect(copy.savedAt, now);
      final update = report(stale: true, empty: true).withFallback(copy.report);
      expect(update.sources.first.stale, isTrue);
      expect(update.sources.first.lastSuccess, old.sources.first.lastSuccess);
      expect(update.sources.first.rows.last.country, 'Schweden');
      expect(update.sources.last.stale, isFalse);
      await repo.save((report: update, savedAt: now));
      expect((await repo.read())!.report.sources.first.stale, isTrue);
      final file = dir.listSync().whereType<File>().single;
      await file.writeAsString('not JSON');
      await expectLater(repo.read(), throwsFormatException);
    },
  );

  testWidgets(
    'Direkteinstieg wählt den gewünschten Energiefilter und bleibt änderbar',
    (t) async {
      final api = Fixture();
      final feed = EnergyFeed(repository: api, clock: () => now);
      addTearDown(feed.dispose);
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: Text('Einstieg'))),
      );
      final origin = t.element(find.text('Einstieg'));
      for (final tab in [
        ...EnergyKind.values.map((kind) => kind.name),
        'unknown',
      ]) {
        final closed = showEnergy(
          origin,
          profile: 'guest',
          tab: tab,
          feed: feed,
        );
        await t.pumpAndSettle();
        final kind = EnergyKind.values.where((k) => k.name == tab).firstOrNull;
        final selected = t
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .singleWhere((c) => c.selected);
        expect((selected.label as Text).data, kind?.title ?? 'Alle');
        if (kind == EnergyKind.storage) {
          expect(find.text('Netzüberblick'), findsNothing);
          expect(find.text('Speicherübersicht'), findsOneWidget);
        }
        if (kind == EnergyKind.news || kind == EnergyKind.gas) {
          expect(
            find.text('Keine passenden Daten für diese Auswahl.'),
            findsOneWidget,
          );
          await t.tap(find.text('Alle Quellen zeigen'));
          await t.pumpAndSettle();
          expect(find.text('Netzüberblick'), findsOneWidget);
        }
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        await closed;
      }
      expect(api.fetches, 5);
    },
  );

  testWidgets(
    'Foreground prefetch and active page share requests and survive closing the page',
    (t) async {
      final api = Fixture()..waiting = Completer<EnergyReport>();
      final feed = EnergyFeed(repository: api, clock: () => now);
      addTearDown(feed.dispose);
      feed.start();
      await t.pump();
      expect(api.fetches, 1);
      await t.pumpWidget(MaterialApp(home: EnergyPage(feed: feed)));
      final first = feed.refresh();
      expect(identical(first, feed.refresh()), isTrue);
      expect(api.fetches, 1);
      api.waiting!.complete(report());
      api.waiting = null;
      await t.pumpAndSettle();
      expect(api.saves, 1);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 118));
      expect(api.fetches, 1);
      await t.pump(const Duration(seconds: 2));
      expect(api.fetches, 2);
      expect(api.cached?.savedAt, now);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(minutes: 8));
      expect(api.fetches, 2);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(api.fetches, 3);
      feed.stop();
      await t.pump(const Duration(minutes: 4));
      expect(api.fetches, 3);
    },
  );

  testWidgets(
    'An interrupted page-only fetch cannot replace a newer snapshot',
    (t) async {
      final pending = Completer<EnergyReport>();
      final api = Fixture()..waiting = pending;
      final feed = EnergyFeed(repository: api, clock: () => now);
      addTearDown(feed.dispose);
      await t.pumpWidget(MaterialApp(home: EnergyPage(feed: feed)));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(api.cancels, greaterThan(0));
      api.waiting = null;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      pending.complete(report(age: 15));
      await t.pump();
      expect(api.saves, 1);
      expect(feed.outdated, isFalse);
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        nav.push<void>(MaterialPageRoute(builder: (_) => const Scaffold())),
      );
      await t.pumpAndSettle();
      await t.pump(const Duration(minutes: 4));
      expect(api.fetches, 2);
      nav.pop();
      await t.pumpAndSettle();
      expect(api.fetches, 3);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 3));
      expect(api.fetches, 3);
    },
  );

  testWidgets(
    'Guest access, offline restart, stale notice and optional retry',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: PreparednessLinks('guest'))),
      );
      expect(find.text('Energielage'), findsOneWidget);
      expect(find.text('Vorräte'), findsOneWidget);
      expect(find.text('Handbuch'), findsOneWidget);
      final api = Fixture()
        ..offline = true
        ..cached = (
          report: report(age: 65, stale: true),
          savedAt: now.subtract(const Duration(minutes: 64)),
        );
      final feed = EnergyFeed(repository: api, clock: () => now);
      addTearDown(feed.dispose);
      await t.pumpWidget(MaterialApp(home: EnergyPage(feed: feed)));
      await t.pumpAndSettle();
      expect(find.text('Veralteter Stand'), findsOneWidget);
      expect(find.textContaining('Abruf fehlgeschlagen'), findsOneWidget);
      expect(find.textContaining('Lokal gespeichert'), findsOneWidget);
      expect(find.textContaining('Serverprüfung'), findsOneWidget);
      expect(find.textContaining('Quelle veraltet'), findsOneWidget);
      expect(find.text('Nur regionale Betreiber'), findsOneWidget);
      expect(
        find.textContaining('Anzahl der Meldungen unbekannt'),
        findsOneWidget,
      );
      expect(find.textContaining('0 Störungsmeldungen'), findsNothing);
      expect(api.saves, 0);
      api.offline = false;
      api.full = true;
      await t.tap(find.byTooltip('Aktualisieren'));
      await t.pumpAndSettle();
      expect(api.fetches, 2);
      expect(
        find.textContaining('Lokaler Speicher nicht verfügbar'),
        findsOneWidget,
      );
      expect(find.text('Veralteter Stand'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Reading details lead to the corresponding country filter', (
    t,
  ) async {
    final feed = EnergyFeed(repository: Fixture(), clock: () => now);
    addTearDown(feed.dispose);
    await t.pumpWidget(MaterialApp(home: EnergyPage(feed: feed)));
    await t.pumpAndSettle();
    final row = find.text('Schweden · SE');
    await t.scrollUntilVisible(
      row,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
    final all = find.text('Alle Energiedaten für Schweden');
    expect(all, findsOneWidget);
    await t.ensureVisible(all);
    await t.tap(all);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'SE');
    expect(find.text('Deutschland · DE'), findsNothing);
  });
  testWidgets(
    'Small screens, large text, exact country codes, filters and above-capacity values',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 680);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = Fixture();
      final feed = EnergyFeed(repository: api, clock: () => now);
      addTearDown(feed.dispose);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: EnergyPage(feed: feed),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.byType(TextField),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.enterText(find.byType(TextField), 'de');
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Deutschland · DE'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Schweden · SE'), findsNothing);
      await t.scrollUntilVisible(
        find.byType(TextField),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.enterText(find.byType(TextField), 'EU');
      await t.pumpAndSettle();
      final chip = find.widgetWithText(ChoiceChip, 'Gasspeicher');
      await t.scrollUntilVisible(
        chip,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(chip);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('100,4 %'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Deutschland · DE'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
