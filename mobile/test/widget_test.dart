import 'package:app/auth.dart';
import 'package:app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Ohne Backend bleiben die Gastfunktionen ohne Passwort erreichbar',
    (tester) async {
      bool guest = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: rescueTheme(),
          home: Login(connected: false, guest: () => guest = true),
        ),
      );
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Dorfmodus ohne Anmeldung'));
      expect(guest, isTrue);
    },
  );
}
