# RESCUE27 bauen

Alle Beispiele starten im Verzeichnis `mobile`. Die Skripte benötigen Bash, Python 3.9 oder neuer und Flutter im `PATH`. Android benötigt das JDK und `ANDROID_HOME` mit Build Tools. Für iOS sind macOS, Xcode und die von Flutter benötigten Apple-Werkzeuge erforderlich. Die Skripte laden keine App hoch und führen kein Firebase-Deployment aus.

## Android mit Dorfspy

```bash
flutter pub get
./tool/build_android.sh dorf
```

Die Variante `org.rescue27.app.dorf` verbindet sich über HTTPS und WSS mit [rescue.dorfspy.de](https://rescue.dorfspy.de). Die [Anrufe](../../docs/anrufe.md) benötigen für Sprache ein Mikrofon und für Video zusätzlich eine Frontkamera. Der Build setzt `--flavor dorf --dart-define=DORF=true` und erzeugt `build/app/outputs/flutter-apk/app-dorf-release.apk`. Diese Testvariante nutzt den lokalen Android-Debugschlüssel. Ein Firebase-Projekt ist dafür nicht erforderlich. Der Modus `live` weiter unten bezeichnet ausschließlich die alternative Firebase-Konfiguration.

## Offline-Handbuch aktualisieren

Die APK enthält alle sechs JSON-Dateien aus `assets/handbook` sowie die sechs Bildtafeln aus `assets/fieldart`. Beim ersten Zugriff bereitet die App die Suche in einem eigenen Isolat auf. Die drei ursprünglichen Sammlungen bleiben als Grundwissen erhalten. Die drei ergänzenden Dateien lassen sich ohne Netz mit Python erzeugen.

```bash
python3 tool/handbook_house.py
python3 tool/handbook_tours.py
python3 tool/handbook_meals.py
git diff --exit-code -- assets/handbook
flutter test --dart-define=DORF=true test/quick_access_test.dart test/preparedness_test.dart test/pantry_jump_test.dart
```

Bearbeite die Übungen und Rezepte in den Generatoren. Bestehende IDs müssen beim Hinzufügen von Beispielen stabil bleiben, damit persönliche Lesezeichen weiter zum richtigen Inhalt führen. Die Tests prüfen unter anderem Titel, Schrittfolgen, Bildverweise, Direktaufrufe und den Rückweg. Hintergrundquellen und Übungsannahmen müssen bei fachlichen Änderungen separat überprüft werden.

## Lokale Varianten

```bash
./tool/build_android.sh demo
./tool/build_android.sh emulator
./tool/build_ios.sh demo simulator
./tool/build_ios.sh emulator simulator
```

Die Demo verwendet eigene fiktive Daten und die Kennung `org.rescue27.app.demo`. Der Modus `emulator` nutzt `org.rescue27.app.emulator` und die [lokale Firebase-Suite](../../backend/README.md). Auf Android ist der Rechner unter `10.0.2.2`, im iOS-Simulator unter `127.0.0.1` erreichbar. Der Android-Aufruf setzt `--flavor demo --dart-define=DEMO=true` oder `--flavor emulator --dart-define=LOCAL_BACKEND=true`. Beide Android-Testvarianten sind mit dem lokalen Debug-Zertifikat signiert. Für ein Update derselben Installation den ursprünglichen Schlüssel sicher aufbewahren.

Android legt eine universelle APK unter `build/app/outputs/flutter-apk/` ab. Das Skript kontrolliert Paketkennung, ARM64 und Signatur. Auf dem Mac ändert das Skript die Bundle-ID ausschließlich in einer temporären Kopie. Geprüfte Ausgaben landen unter `build/rescue27/ios/`. Bei laufendem Simulator die ausgegebene App mit `xcrun simctl install booted "/absoluter/Pfad/Runner.app"` installieren und anschließend `xcrun simctl launch booted org.rescue27.app.demo` ausführen.

Für ein registriertes iPhone mit passendem Apple-Team, Zertifikat und Profil setzt du `APPLE_TEAM_ID`. Mit `./tool/build_ios.sh demo device` erhältst du eine signierte Geräte-App. Mit `./tool/build_ios.sh demo ipa` entsteht eine Ad-hoc-IPA für die im Profil enthaltenen Geräte. Die Simulatorprüfung belegt weder Signierung noch direkten Funkverkehr.

## Firebase für Live einrichten

Verwende nur das freigegebene Projekt mit je einer aktiven Android- und iOS-Registrierung für `org.rescue27.app`. Die Projekt-ID kommt in `PROJECT_ID`. Die Firebase CLI muss für das richtige Konto angemeldet sein. Installiere bei Bedarf die [FlutterFire CLI](https://firebase.google.com/docs/flutter/setup) mit `dart pub global activate flutterfire_cli`. Die [Parameternamen der CLI](https://github.com/invertase/flutterfire_cli/blob/main/README.md) und die registrierten App-IDs sind versionsabhängig zu prüfen.

```bash
./tool/configure_flutterfire.sh "${PROJECT_ID:?Projekt-ID fehlt}"
```

Dieser Schritt kontaktiert Firebase. Er prüft beide Registrierungen mit `firebase apps:list` vor dem Aufruf von `flutterfire configure` mit explizitem Projekt, beiden Plattformen und beiden Paketkennungen. Bei fehlender oder mehrdeutiger Zuordnung bricht er ab. Die Konfiguration läuft in einer Arbeitskopie. Das Skript vergleicht die erzeugten Projekt- und App-IDs mit den registrierten Werten und übernimmt nur die lokal ignorierten Dateien `lib/firebase_options.dart` und `lib/main_live.dart`. Das Live-Ziel übergibt die Optionen direkt an `launch`. Die Einrichtung von Authentication, Datenbank, Storage und Functions ist separat im [Backend](../../backend/README.md) beschrieben.

## Live-Build

Für Android liegt die lokale Datei `android/key.properties` außerhalb der Versionsverwaltung. Trage je eine Zeile mit `storeFile` als absolutem Pfad, `storePassword`, `keyAlias` und `keyPassword` im Format `name=wert` ein. Bewahre Schlüssel und Passwörter getrennt und geschützt auf. Der Schlüssel bestimmt, ob spätere Updates installierbar sind. Für [Android-Releases](https://docs.flutter.dev/deployment/android) weist das Skript Debug-Schlüssel ab und vergleicht den SHA-256-Fingerabdruck der fertigen APK-Signatur mit dem Zertifikat des ausgewählten Schlüssels.

Für die [iOS-Ad-hoc-Verteilung](https://docs.flutter.dev/deployment/ios) werden `APPLE_TEAM_ID`, ein Apple-Distributionszertifikat und ein zugehöriges Profil mit den vorgesehenen Geräten benötigt. Das Skript prüft Bundle-ID, Team, Signatur und die Berechtigung für Debugging an der exportierten IPA.

```bash
./tool/build_android.sh live "${PROJECT_ID:?Projekt-ID fehlt}"
./tool/build_ios.sh live ipa "${PROJECT_ID:?Projekt-ID fehlt}"
```

Erst nach Prüfung der Domain und beider Plattformzuordnungen `INVITE_DOMAIN_VERIFIED=true` setzen. `INVITE_DOMAIN` ist standardmäßig `friendshare.org`. Bis dahin werden ausschließlich QR und Kurzcode verwendet.

## Prüfungen ohne Anmeldung

`python3 -B tool/test_build_support.py -v` prüft die Schutzbedingungen mit fiktiven Firebase-Antworten und temporären Projektkopien. Reale Signaturen und den Livebetrieb auf zwei Geräten gesondert testen.

Für die QR-Prüfung werden Poppler, Pillow und zxing-cpp benötigt. Die folgenden Befehle erzeugen drei Testbögen für zwei gleichnamige Geräte, rendern sie erneut und lesen alle Codes unabhängig von der Dart-Bibliothek.

```bash
dart run tool/lending_labels.dart /tmp/rescue27-labels
python3 tool/lending_decode.py /tmp/rescue27-labels
```

Kamerascan auf echten Geräten und Papierdruck bleiben eigenständige Prüfungen.
