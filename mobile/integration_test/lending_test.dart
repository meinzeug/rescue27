import 'package:app/lending/controller.dart';
import 'package:app/lending/core.dart' show Json, operationId;
import 'package:app/lending/lending.dart' show LendingHome;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Uses a fresh encrypted namespace on the actual device. It cannot reach a
/// server, reuse a real account or modify the normal demonstration catalogue.
class _TestVault implements LoanStore {
  final key = 'integration.lending.${operationId()}';
  static const store = FlutterSecureStorage();
  @override
  Future<String?> read(String _) => store.read(key: key);
  @override
  Future<void> write(String _, String value) =>
      store.write(key: key, value: value);
  Future<void> clear() => store.delete(key: key);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('RESCUE27 · Flex anfragen, zusagen, nach Neustart zurückgeben', (
    tester,
  ) async {
    final vault = _TestVault();
    addTearDown(vault.clear);
    Future<Json> offline(Json _) async =>
        throw StateError('Diese Übung darf kein Netzwerk benutzen.');
    Future<void> until(bool Function() check, String text) async {
      for (int i = 0; i < 150; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (check()) return;
      }
      fail('Zeitüberschreitung bei $text');
    }

    Future<LendingController> launch() async {
      final c = LendingController(
        userId: 'local-test',
        name: 'Alex',
        demo: true,
        gateway: offline,
        store: vault,
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        MaterialApp(
          title: 'RESCUE27',
          theme: ThemeData(useMaterial3: true, fontFamily: 'Manrope'),
          home: LendingHome(
            controller: c,
            userId: 'local-test',
            name: 'Alex',
            demo: true,
            openVillage: () {},
            openProfile: () {},
            callBackend: offline,
            onInventory: (_) {},
          ),
        ),
      );
      await until(() => c.ready && !c.busy, 'Start');
      expect(c.problem, isNull);
      return c;
    }

    Future<void> tap(String text) async {
      final target = find.text(text).first;
      await until(() => target.evaluate().isNotEmpty, text);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    var c = await launch();
    await tester.enterText(find.byType(TextField), 'Flex');
    await until(() => c.query == 'Flex' && !c.busy, 'Suche');
    await tap('Winkelschleifer');
    await until(
      () => find
          .ancestor(
            of: find.text('Ausleihen?'),
            matching: find.byWidgetPredicate(
              (w) => w is FilledButton && w.onPressed != null,
            ),
          )
          .evaluate()
          .isNotEmpty,
      'Gerätefreigabe',
    );
    await tap('Ausleihen?');
    await until(() => !c.busy && c.requests.length == 1, 'Anfrage');
    expect(c.requests.single['ownerName'], 'Ben');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap('Wechseln');
    await tap('Ben');
    await until(() => !c.busy && c.displayName == 'Ben', 'Wechsel zu Ben');
    expect(find.text('Kann ich mir deine Flex ausleihen?'), findsOneWidget);
    await tap('Klar');
    await until(() => !c.busy && c.loans.isNotEmpty, 'Zusage');
    expect(c.loans.single['borrowerName'], 'Alex');
    final device = c.loans.single['id'];
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    c = await launch();
    expect(c.displayName, 'Ben');
    expect(c.loans.single['id'], device);
    await tap('Ausleihen');
    await tap('Wieder da');
    await until(() => !c.busy && c.loans.isEmpty, 'Rückgabe');
    await tap('Wechseln');
    await tap('Alex');
    await until(() => !c.busy && c.displayName == 'Alex', 'Wechsel zu Alex');
    expect(c.loans, isEmpty);
    expect(c.requests, isEmpty);
    expect(c.device(device)?['loaned'], isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
