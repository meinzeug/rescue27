<p align="center"><img src="docs/bilder/rescue27.svg" width="100%" alt="RESCUE27 – Gemeinsam vorbereitet. Auch ohne Internet."></p>

<p align="center">
  <strong>Android ab 8.0</strong> &nbsp;·&nbsp; Flutter &nbsp;·&nbsp; Deutsch &nbsp;·&nbsp; <strong>Online und offline</strong>
</p>

<p align="center">
  <a href="docs/einstieg.md">Erste Schritte</a> &nbsp;·&nbsp;
  <a href="docs/funkpruefung.md">Funkprobe</a> &nbsp;·&nbsp;
  <a href="docs/netz.md">Verschlüsselung</a> &nbsp;·&nbsp;
  <a href="docs/UMSETZUNG.md">Prüfbericht</a>
</p>

# RESCUE27

Wer in der Nähe hat eine geladene Powerbank? Wer kann der Nachbarin einen Kanister Wasser bringen? Wie kommt eine Nachricht an, wenn zwei Handys zu unterschiedlichen Zeiten am selben Ort sind?

RESCUE27 verbindet **Vorräte, ein bebildertes Handbuch, Geräteverleih und einen Dorfmodus für gegenseitige Hilfe**. Das Android-Testpaket 2.1 bündelt diese Bereiche. Die 350 Anleitungen für Wohnung, Haus und Wildnis liegen samt den Bildern direkt auf dem Handy.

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

| Situation | Vorgesehenes Verhalten |
| --- | --- |
| Internet vorhanden | Nach der Anmeldung werden der eigene Vorrat und Geräteänderungen abgeglichen. Der Server prüft Freigaben und entscheidet konkurrierende Ausleihen. |
| WLAN ohne Internet | Der letzte lokale Stand bleibt zugänglich. Eigene Änderungen warten auf den Abgleich. Bestätigte Kontakte können sich lokal erreichen. |
| Mobilfunk und Router ausgefallen | Das bebilderte Handbuch bleibt lesbar. Unterstützte Handys suchen nach aktivierter Freigabe über Bluetooth und verfügbare lokale Funkwege nach weiteren Teilnehmern. |
| Verbindung kehrt zurück | Der Client überträgt ausstehende Änderungen. Wiederholungen sollen keine doppelte Buchung erzeugen. Bei widersprüchlichen Änderungen bleibt die Entscheidung beim Nutzer. |

Ein erreichbares WLAN allein belegt keine Verbindung zum Server. Ein abgelaufener Zugang muss getrennt von einem Netzausfall behandelt werden. Auch bei Internet dürfen Zwischenstationen keine privaten Dorfmeldungen lesen. Der persönliche Vorrat bleibt auf den eigenen Zugang beschränkt. Für eine Standortfreigabe sind Empfänger, Genauigkeit und Dauer weiterhin ausdrücklich auszuwählen.

> [!IMPORTANT]
> Die App ist ein privater Teststand. Bei akuter Gefahr zuerst auf die eigene Sicherheit achten und in Deutschland bei Brand oder medizinischem Notfall sofort **112** versuchen. Auf eine Antwort aus dem Dorf zu warten kann gefährlich sein.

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

**Konzept der nächsten Android-Version.** Im Freundeskreis wählst du zuerst die Person und dann **Sprachanruf** oder **Videoanruf**. Der Empfänger kann annehmen, nur mit Ton beitreten oder ablehnen. Die Kamera bleibt bis zur Zustimmung aus. Während des Gesprächs lassen sich Mikrofon, Kamera und Lautsprecher steuern.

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
| Nur Bluetooth | Das Gespräch priorisiert Sprache. Durchsatz und Laufzeit hängen von den beteiligten Handys ab. Für Video ist eine schnellere Verbindung vorgesehen. |
| Kein gemeinsamer Live-Weg | Die App bietet eine verschlüsselte Nachricht an. Freiwillige Zwischenstationen können sie später weitertragen. |

Bei Anrufen müssen beide Handys gleichzeitig erreichbar und die Apps geöffnet sein. Für Gespräche sind weder Aufzeichnung noch ein späteres Weiterreichen von Bild und Ton vorgesehen. Ein abgelehnter Videozugriff soll ein reines Sprachgespräch erlauben. Die erste Version verspricht keine Anrufe bei gesperrtem Bildschirm, über Funkrelais oder an öffentliche Rufnummern. **Die Funktion ersetzt keinen Notruf.**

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

## Geprüfter Ausgangsstand · Demo 2.0

| Bereich | Stand |
| --- | --- |
| Android | Signierte Demo, Installation und Offline-Neustart im Android-15-Emulator geprüft |
| Funk | Verschlüsselte Weitergabe und Rückquittung in Software mit sechs Instanzen geprüft. Reichweite, Akkulaufzeit und Hintergrundbetrieb auf echten Geräten sind offen. |
| Krisenstab | Persönliche Gerätecodes und Rollentrennung. Im Onlinesystem sind Aufgaben und Journal für das Backend lesbar. |
| Backend | Tests in der Firebase Emulator Suite. Kein öffentlicher Server, keine verifizierte Einladungsdomain. |
| iOS | Quellcode und Buildskript vorhanden. Build, Signierung und Gerätetest auf Apple-Hardware stehen aus. |
| Vorräte | [Vierwochenplan, Rezepte und Einkauf](docs/vorrat.md) sind in diesem Stand noch eine eigene Android-App. |

## Lokal starten

Für die Demo genügen Flutter, ein eingerichtetes Android-SDK und ein Emulator oder Testhandy. Die Demo benötigt kein Firebase-Projekt. Die [Buildanleitung](mobile/tool/README.md) beschreibt die getrennten Varianten für lokale Übungen, die Emulator-Suite und den Livebetrieb.

```bash
cd mobile
flutter pub get
flutter run --flavor demo --dart-define=DEMO=true
```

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
| [backend](backend/) | Firebase-Funktionen, Regeln, Indizes und [Testprotokoll](backend/TESTS.md) |
| [app](app/) | Ursprüngliche Android-Vorratsplanung mit lokalen Illustrationen |
| [docs](docs/) | Anleitungen, Grenzen und [Versuchsplan für zwei oder drei Handys](docs/funkpruefung.md) |

Die Offlinekarte verwendet [Natural Earth und GeoNames](mobile/assets/maps/QUELLEN.txt). Die Orientierungshilfen für Deutschland beziehen sich auf das BBK, unter anderem auf [Stromausfall](https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/Stromausfall/stromausfall_node.html) und [Information in der Krise](https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/In-der-Krise-informiert-sein/in-der-krise-informiert-sein_node.html).
