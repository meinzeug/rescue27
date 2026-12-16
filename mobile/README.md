# RESCUE27 für Android und iOS

Die [deutsche Startanleitung](../README.md) beschreibt den Einsatz. Die frühere Vorrats-App ist ein eigenes Projekt im Elternordner. Die aktuelle Flutter-App wird in diesem Verzeichnis gebaut.

## Entwicklung

Entwicklungsstand mit Flutter 3.47.7, Dart 3.13.5, Android SDK 36 und Java 17. Die Abhängigkeiten sind in `pubspec.lock` festgelegt. Für den optionalen Kompatibilitätstest mit dem Backend zuerst dessen Node-Abhängigkeiten installieren.

```bash
flutter doctor -v
flutter pub get
flutter analyze
flutter test --dart-define=DEMO=true
flutter test --dart-define=DEMO=true --dart-define=CHECK_CLOUD_ENVELOPE=true test/places_test.dart
flutter test --flavor demo --dart-define=DEMO=true -d DEVICE_ID integration_test/lending_test.dart
flutter build apk --release --flavor demo --dart-define=DEMO=true
```

Der letzte Befehl erzeugt die universelle APK für die Übung. Die Demo wird für private Tests mit dem vorhandenen Android-Testschlüssel signiert. Die Kennung weicht von der Online-App ab. Schlüssel niemals ins Repository übernehmen. Der Debugschlüssel ist für eine öffentliche Veröffentlichung ungeeignet.

Beim Wechsel vom Integrationstest zum Release den Build mit der normalen Paketauflösung starten. Mit `--no-pub` kann die für den Gerätetest erzeugte Pluginliste stehen bleiben. Dann verweist der Java-Code auf das im Release ausgeschlossene Testmodul und der Build schlägt fehl. Für einen späteren Gerätetest ebenfalls die Pluginliste mit dem oben angegebenen vollständigen Aufruf neu erzeugen lassen.

Die [Werkzeuge](tool/README.md) trennen Demo, Emulator und Live-Projekt. Die Live-App benötigt eine explizite Firebase-Konfiguration und ein gesondertes Release-Zertifikat. Ein fehlender Backendzugang gibt keine Berechtigung, Testidentitäten in einer produktiven App zu verwenden. Keine Abrechnung oder Bereitstellung wird durch die Tests aktiviert.

## Wichtige Dateien

- `lib/main.dart`, `auth.dart`, `cloud.dart` und `bridge.dart` steuern Sitzung, Anmeldung und Abgleich.
- `lib/lending` enthält Suche, Verleih, Druck, lokale Nachweise und die isolierten Beispielkonten.
- `lib/mesh` enthält Identitäten, Verschlüsselung, Funkprotokoll und anonyme Weitergabe. Die Plattformbrücken liegen in `android/app/src/main/kotlin/org/rescue27/app` und `ios/Runner/AppDelegate.swift`.
- `lib/village` enthält Dorfmodus, Koordinationsregeln, Ortsfreigaben, Funkprobe und Hilfekarten.
- `lib/team` enthält die geschützte Lageansicht, Rollen, Aufträge und das Journal.

Die Zeitgrenzen für den automatischen Moduswechsel heißen `OFFLINE_SECONDS` und `ONLINE_SECONDS`. Beide sind standardmäßig 60 Sekunden. Zur Prüfung lassen sich die Werte per Dart-Define setzen. Die App handhabt Netzverlust und Störungen der Anmeldung getrennt.
