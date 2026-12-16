<p align="center"><img src="docs/bilder/rescue27.svg" width="100%" alt="RESCUE27 – Gemeinsam vorbereitet. Auch ohne Internet."></p>

<p align="center">
  <strong>Android ab 8.0</strong> &nbsp;·&nbsp; Flutter &nbsp;·&nbsp; Deutsch &nbsp;·&nbsp; <strong>Online und offline</strong>
</p>

<p align="center">
  <a href="https://rescue.dorfspy.de">Dashboard</a> &nbsp;·&nbsp;
  <a href="docs/anrufe.md">Telefonieren</a> &nbsp;·&nbsp;
  <a href="docs/einstieg.md">Erste Schritte</a> &nbsp;·&nbsp;
  <a href="docs/funkpruefung.md">Funkprobe</a> &nbsp;·&nbsp;
  <a href="docs/netz.md">Verschlüsselung</a> &nbsp;·&nbsp;
  <a href="docs/UMSETZUNG.md">Prüfbericht</a>
</p>

# RESCUE27

Wer in der Nähe hat eine geladene Powerbank? Wer kann der Nachbarin einen Kanister Wasser bringen? Wie kommt eine Nachricht an, wenn zwei Handys zu unterschiedlichen Zeiten am selben Ort sind?

RESCUE27 verbindet **Vorräte, ein bebildertes Handbuch, Geräteverleih und einen Dorfmodus für gegenseitige Hilfe**. Das Android-Testpaket 2.2 bündelt diese Bereiche und ermöglicht Sprach- und Videoanrufe. Die 350 Anleitungen für Wohnung, Haus und Wildnis liegen samt den Bildern direkt auf dem Handy.

## Ein Haushalt, zwei Wege zur Verbindung

Der eigene Dienst unter **[rescue.dorfspy.de](https://rescue.dorfspy.de)** verbindet das Web-Dashboard und die Android-Variante `dorf` über dieselbe API und Datenbank. Der Gastzugang und die Übungsvariante bleiben lokal.

```mermaid
flowchart TD
    A["Handy · Vorräte, Geräte, Handbuch"] --- B["Lokaler Speicher und offene Änderungen"]
    B --> C{"Dienst über HTTPS erreichbar?"}
    C -->|Ja| D["rescue.dorfspy.de · API"]
    D <--> E[("Private Datenbank")]
    F["Web-Dashboard mit Anmeldung"] <--> D
    C -->|Nein| G["Offline weiterarbeiten"]
    G --> H["Bluetooth und lokales WLAN"]
    H <--> I["Weitere freiwillige Handys"]
    G -->|Später abgleichen| B
```

| Situation | Verhalten |
| --- | --- |
| Internet vorhanden | Nach der Anmeldung werden der eigene Vorrat und Geräteänderungen abgeglichen. Der Server prüft Freigaben und entscheidet konkurrierende Ausleihen. |
| WLAN ohne Internet | Der letzte lokale Stand bleibt zugänglich. Eigene Änderungen warten auf den Abgleich. Bestätigte Kontakte können sich lokal erreichen. |
| Mobilfunk und Router ausgefallen | Das bebilderte Handbuch bleibt lesbar. Unterstützte Handys suchen nach aktivierter Freigabe über Bluetooth und verfügbare lokale Funkwege nach weiteren Teilnehmern. |
| Verbindung kehrt zurück | Der Client überträgt ausstehende Änderungen. Vorgangskennungen schützen vor Doppelbuchungen. Bei widersprüchlichen Änderungen bleibt die Entscheidung beim Nutzer. |

Ein erreichbares WLAN allein belegt keine Verbindung zum Server. Ein abgelaufener Zugang muss getrennt von einem Netzausfall behandelt werden. Auch bei Internet dürfen Zwischenstationen keine privaten Dorfmeldungen lesen. Der persönliche Vorrat bleibt auf den eigenen Zugang beschränkt. Für eine Standortfreigabe sind Empfänger, Genauigkeit und Dauer weiterhin ausdrücklich auszuwählen.

> [!IMPORTANT]
> Die App ist ein privater Teststand. Bei akuter Gefahr zuerst auf die eigene Sicherheit achten und in Deutschland bei Brand oder medizinischem Notfall sofort **112** versuchen. Auf eine Antwort aus dem Dorf zu warten kann gefährlich sein.

## Vier Wochen für den eigenen Haushalt

Stelle Personen, Ziel und bevorzugten Markt ein. Der [Vorratsplan](docs/vorrat.md) verteilt Fehlmengen und Aufgaben auf vier Wochen. Das Ziel lässt sich zwischen 7 und 90 Tagen wählen. Du kannst direkt mit dem beginnen, was bereits im Haus ist. Die Einkaufsliste führt Netto, NP und Kaufland getrennt. Preise gibst du selbst ein. Die App ruft keine aktuellen Filialpreise ab.

Im Kochkalender lassen sich 28 Abende planen. Zwölf Rezepte rechnen die Zutaten pro Portion hoch. Kühl- und Tiefkühlvorrat erscheinen getrennt von Wasser und ungekühlt verzehrfertigem Essen. Der Ratgeber erklärt, warum sich Fleischgerichte und säurearmes Gemüse aus dem üblichen Wasserbad nicht als sicherer Langzeitvorrat anrechnen lassen.

<p align="center"><img src="docs/bilder/RESCUE27-Dashboard.png" width="100%" alt="Privater Beispielhaushalt im Web-Dashboard mit Reichweite, Einkauf, Geräten und Lagezentrum"></p>

Im Browser und der Android-App gilt dasselbe Konto. Bei einem Konflikt zeigt die App beide Stände. Du entscheidest, welcher gesamte Haushalt übernommen wird. Android speichert Änderungen auch ohne Internet. Der Browser benötigt den Dienst. Der Inhalt des Vorratsschranks wird nicht an Freunde im Dorf verteilt.

## Das Handbuch ohne Netz

<img src="docs/bilder/RESCUE27-Handbuch.png" width="188" align="right" alt="Start des Offline-Handbuchs mit 350 Anleitungen">

**113 Anleitungen für die Wohnung, 117 für das Haus und 120 für die Wildnis** sind direkt im Android-Paket enthalten. Die Suche, die Ansicht für akute Situationen und persönliche Lesezeichen funktionieren auch im Gastprofil.

Jede Anleitung hat drei Schritte, einen Tipp und einen Quellenhinweis. 54 wiederverwendbare [Illustrationen](docs/handbuch-bildquellen.md) begleiten die Schritte. Die Illustrationen dienen zur Orientierung. Für das Öffnen externer Quellen ist Internet notwendig. Die Sammlung wurde nicht unabhängig fachlich freigegeben.

Teste den Ernstfall schon vorher. Schalte WLAN und mobile Daten aus, öffne das Handbuch und suche nach „Stromausfall“. Speichere die relevanten Anleitungen und bespreche die Aufgaben mit den Personen in deinem Haushalt.

<br clear="right">

## Ein Blick in die App

| Im Alltag | Im Dorf | Orientierung | Im Krisenstab |
| :---: | :---: | :---: | :---: |
| <img src="docs/bilder/RESCUE27-Suche.png" alt="Gerätesuche mit verfügbaren Werkzeugen" width="208"> | <img src="docs/bilder/RESCUE27-Dorfmodus.png" alt="Sicherheitsfrage, Hilferuf und Hilfsangebot" width="208"> | <img src="docs/bilder/RESCUE27-Offlinekarte.png" alt="Lokale Übersichtskarte ohne Straßennavigation" width="208"> | <img src="docs/bilder/RESCUE27-Lagezentrum.png" alt="Übungsleitung mit Aufgaben und freigegebenen Orten" width="208"> |

Die Bildschirmaufnahmen stammen aus der installierten Android-Demo. Die Übung verwendet fiktive Personen. Verleih und Teamverwaltung laufen in dieser Variante getrennt auf jedem Gerät.

## Vom ersten Kontakt zur Hilfe

1. **Vorbereiten.** Unter „Mein Dorf“ einen Rufnamen wählen. Über „Vor Ort verbinden“ die persönlichen QR-Codes austauschen und den Prüfcode miteinander vergleichen.
2. **Erreichbarkeit prüfen.** WLAN oder Bluetooth aktivieren und im Dorfmodus eine gekennzeichnete Funkprobe schicken. Erst das Zielgerät kann den Empfang bestätigen.
3. **Hilfe abstimmen.** Eine Bitte an ausgewählte Freunde schicken. „Übernehme ich“ ist eine ausdrückliche Zusage. Eine zugestellte Nachricht allein sagt nichts darüber aus, ob jemand kommt.
4. **Standort selbst bestimmen.** Treffpunkt, groben Bereich oder genaue Position wählen. Die Freigabe lässt sich je Person stoppen. Für die Lageansicht und für Messungen bei gesperrtem Android-Handy gibt es getrennte Schalter.

Die [ausführliche Anleitung](docs/einstieg.md) führt auch durch den ersten Verleih, das Drucken der Geräteetiketten und die persönliche Anmeldung für Leitung, Koordination und Lage.

## Sprach- und Videoanrufe

Über das **Hörersymbol** in der Android-App erreichst du das [Anrufmenü](docs/anrufe.md). Im Freundeskreis wählst du zuerst die Person und dann **Sprachanruf** oder **Videoanruf**. Der Empfänger kann annehmen, nur mit Ton beitreten oder ablehnen. Die Kamera bleibt bis zur Zustimmung aus. Während des Gesprächs lassen sich Mikrofon, Kamera und Lautsprecher steuern.

```mermaid
flowchart LR
    A["Freund auswählen"] --> B{"Sprache oder Video?"}
    B --> C["Internet · Vermittlung über Dorfspy"]
    B --> D["Dorfmodus · direkte Funkverbindung"]
    C --> E{"Anruf angenommen?"}
    D --> E
    E -->|Ja| F["Verschlüsselte Live-Übertragung"]
    E -->|Nein| G["Verbindung schließen"]
    F --> H["Bei schwacher Verbindung mit Ton weiterreden"]
```

| Verbindung | Gesprächsweg |
| --- | --- |
| Internet erreichbar | Der Dorfspy-Server vermittelt zwischen angemeldeten Freunden. Die Handys verschlüsseln Bild und Ton vor der Übertragung. |
| WLAN ohne Internet | Persönlich bestätigte Kontakte nutzen eine bestehende direkte Verbindung für Ton und bei ausreichender Bandbreite auch für Video. |
| Nur Bluetooth | Bluetooth LE und der Wi-Fi-Aware-Entdeckungskanal unterstützen nur Sprache. Der Durchsatz beider Handys muss dafür ausreichen. |
| Kein gemeinsamer Live-Weg | Für bestätigte Kontakte vor Ort bietet die App eine verschlüsselte Nachricht an. Freiwillige Zwischenstationen können sie später weitertragen. |

Bei Anrufen müssen beide Handys gleichzeitig erreichbar und die Apps geöffnet sein. RESCUE27 zeichnet Bild und Ton nicht auf und reicht sie nicht zeitversetzt weiter. Wenn du den Kamerazugriff ablehnst, kannst du mit Ton weiterreden. Anrufe erfordern eine App im Vordergrund und eine durchgehende Verbindung. Funkrelais und öffentliche Rufnummern sind für Gespräche nicht verfügbar. **Die Funktion ersetzt keinen Notruf.**

## Wenn sich die Handys nicht direkt erreichen

```mermaid
sequenceDiagram
    participant A as Alex
    participant B as Freiwilliges Zwischenhandy
    participant C as Carla
    A->>B: Verschlüsselte Nachricht
    Note over A,B: Alex geht außer Reichweite
    B->>C: Spätere Begegnung
    C-->>B: Signierte Empfangsbestätigung
    B-->>A: Rückweg beim nächsten Kontakt
    Note over A: Erst jetzt zugestellt
```

Alex und Carla bestätigen sich persönlich. Das Zwischenhandy kann eine verschlossene Kopie freiwillig weitertragen, ohne die beiden zu kennen. Es sieht keine Nachrichtentexte. Zeit und Größe der Übertragung können sichtbar bleiben. Die [Netzdokumentation](docs/netz.md) erläutert Speichergrenzen, Schlüssel und die optionale Internetbrücke.

## Teststand 2.2 und Grenzen

| Bereich | Geprüft und noch offen |
| --- | --- |
| Android | Testsignatur, Android ab 8.0. Vor öffentlicher Verteilung eigenen dauerhaften Schlüssel einrichten. |
| Server | HTTPS, Anmeldung, private Vorräte, Verleih mit Rückgabe, Rollen und Kontolöschung. Auf dem eigenen Server laufen Node.js und SQLite. |
| Gespräche | Live-Vermittlung mit Testkonten, verschlüsselte Testpakete im lokalen Netzwerk und simulierte Android-Mediengeräte. Verständlichkeit, Bildrate, Stromverbrauch und Funkreichweite mit zwei echten Handys bleiben zu prüfen. |
| Krisenstab | Persönliche Codes für die lokale Rollenansicht. Die Webverwaltung nutzt Konten und serverseitige Teamrollen. Sie hat keinen zentralen Zugriff auf alle Standorte. |
| Datenschutz | Der Server kann Haushaltsdaten, Verleih, Aufgaben und Journal lesen. Ausschließlich fiktive Testdaten verwenden. [Datenschutzhinweise](https://rescue.dorfspy.de/datenschutz.html) |
| iOS | Grundprojekt vorhanden. Die neuen Kamera- und Audiotreiber sind Android-spezifisch. Auf iPhones wurde diese Version nicht geprüft. |

## Lokal starten

Für die verbundene Android-Version Flutter, JDK und Android-SDK einrichten. Das Skript prüft die Testsignatur und Paketkennung. Die [Buildanleitung](mobile/tool/README.md) beschreibt weitere Varianten.

```bash
cd mobile
flutter pub get
flutter run --flavor dorf --dart-define=DORF=true
./tool/build_android.sh dorf
```

Die APK liegt unter `build/app/outputs/flutter-apk/app-dorf-release.apk`. Für den Gastzugang direkt „Dorfmodus ohne Anmeldung“, „Vorräte“ oder „Handbuch“ wählen. Zum Synchronisieren dasselbe Konto wie im Web-Dashboard verwenden. Die getrennte Übungsvariante startest du mit `flutter run --flavor demo --dart-define=DEMO=true`.

<details>
<summary><strong>Tests und signierte Android-Testdatei</strong></summary>

Im Verzeichnis `mobile` ausführen.

```bash
flutter analyze
flutter test --dart-define=DEMO=true
flutter test --flavor demo --dart-define=DEMO=true -d DEVICE_ID integration_test/lending_test.dart
./tool/build_android.sh demo
```

Für den Integrationstest `DEVICE_ID` durch die Kennung aus `flutter devices` ersetzen. Die universelle APK liegt anschließend unter `build/app/outputs/flutter-apk/app-demo-release.apk`. Für ein Update derselben Installation den ursprünglichen Signierschlüssel sicher aufbewahren. Private Schlüssel und lokale Zugangsdaten gehören nicht ins Repository.

</details>

## Im Repository

| Pfad | Inhalt |
| --- | --- |
| [mobile](mobile/) | Flutter-App, Android- und iOS-Anbindung, Tests und Offlinekarte |
| [backend](backend/) | [Eigener Dienst](backend/standalone/), [Dashboard](backend/dashboard/), SQLite, WebSocket und optionale Firebase-Variante |
| [app](app/) | Ursprüngliche Android-Hülle mit denselben [Vorratsdateien](mobile/assets/pantry/) wie die integrierte App |
| [docs](docs/) | Anleitungen, Grenzen und [Versuchsplan für zwei oder drei Handys](docs/funkpruefung.md) |

Die Offlinekarte verwendet [Natural Earth und GeoNames](mobile/assets/maps/QUELLEN.txt). Die Orientierungshilfen für Deutschland beziehen sich auf das BBK, unter anderem auf [Stromausfall](https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/Stromausfall/stromausfall_node.html) und [Information in der Krise](https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/In-der-Krise-informiert-sein/in-der-krise-informiert-sein_node.html).
