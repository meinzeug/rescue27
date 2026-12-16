# Abnahme des lokalen RESCUE27-Backends

Am 15. Dezember 2026 lief `npm test` unter Linux mit Node.js 22.23.1, JBR 25.0.4, Firebase CLI 15.40.0, Firebase Functions 7.4.1, Admin SDK 14.7.0 und sharp 0.35.6. Isoliert liefen Auth, Callable Functions, Firestore 1.22.0, Storage-Regelruntime 1.1.3 und Hosting für `demo-rescue27`. Alle Konten und Gerätedaten wurden für die Übung neu erzeugt. Die Auth-Zugangsdaten existierten nur im laufenden Test.

Beim Abschlusslauf um 22:25 Uhr bestanden alle 26 Prüfungen. Keine Fehler, keine abgebrochenen oder übersprungenen Fälle. Der Node-Testteil lief rund 51,2 Sekunden. Die Emulatoren wurden anschließend vollständig beendet. Im ersten Durchlauf verwendete der Storage-Test ein ungültiges Listenpräfix. Der korrigierte Test prüft die tatsächliche Berechtigungsverweigerung mit regulärem Objektpfad.

| Nr. | Erwartung | Ergebnis im Emulator |
| --- | --- | --- |
| 01 | Auth-Schutz und bewusst bestätigte Einmal-Einladung | Ping öffentlich, Suche ohne Login gesperrt. Vorschau ohne Verbindung, Selbstannahme, doppelte Freundschaft und Wiederverwendung gesperrt. |
| 02 | A–F in einer Kette | A sieht je nach Stufe genau 1, 2, 3 und 4 fremde Geräte. F bleibt unsichtbar. |
| 03 | Zusätzlicher direkter Weg A–D | D genau einmal mit Grad 1, F mit Grad 3. |
| 04 | Aktuelle Freigabe für Details, Foto, Etikett, Anfrage und Zusage | Grad 1 verbirgt C, Grad 2 erlaubt den Zugriff. Entzug der Vermittlung oder Suchweite sperrt ihn wieder. Testmetadaten aus dem Foto entfernt. |
| 05 | Zwei Pfade und Sperre | Ein Restpfad genügt. Danach sperrt eine Blockierung beide Wege und alte Ansichten. |
| 06 | Nahezu gleichzeitige Zusagen | Eine Ausleihe, genau einmal „Schon vergeben“. Dritte erfahren keinen Entleiher. Rückgabe gibt das Gerät frei. |
| 07 | Zwei Sitzungen, Flex, Wiederholung | Anfrage, Zusage und Rückgabe jeweils per Einzelaufruf. Wiederholte Vorgangsnummern erzeugen keine zweite Buchung. |
| 08 | Direkte Zuordnung, Irrtum und Rückgabe | Manueller Eintrag sichtbar, Meldung beim Eigentümer. Blockierung und Entfernen lassen die eingeschränkte Rückgabe bestehen. |
| 09 | Zwei gleichnamige Geräte | Zwei unterschiedliche Codes, unverändert bei Umbenennung. Nur der ersetzte Code wird ungültig. |
| 10 | Scan ohne Zustandsänderung | Eigentümer und Berechtigter sehen das Gerät, Fremde bleiben ausgeschlossen. Rückzug und Ablehnung entfernen die Anfrage. |
| 11 | Offline-Konflikt | Zwei abweichende Zusagen auf demselben Ausgangsstand sperren das Gerät. Nach Auswahl bleibt genau ein Entleiher. |
| 12 | Dorfzustimmung und privates Postfach | Einseitige Zustimmung reicht nicht. Falsche Signaturen und fremde Schlüssel abgewiesen. Gerätepostfächer getrennt. Löschung, Wiederholung, Ablauf und Widerruf geprüft. |
| 13 | Kontolöschung | Alte Anmeldung abgelehnt, Freund entfernt, anonymisierte Rückgabe weiterhin möglich. |
| 14 | Firestore-Regeln | Direkter Lese-, Listen-, Schreib- und Löschzugriff ohne Login und mit echtem Emulator-Eigentümertoken abgewiesen. |
| 15 | Storage-Regeln | Für dieselben Rollen waren Byteabruf, Metadaten, Liste, Upload und Löschen gesperrt. |
| 16 | Verzweigte Suche | Alle 120 Geräte in sechs Seiten ohne Duplikate ermittelt. Messwerte unten. |
| 17 | Hosting | Lokale Einladungsroute und beide JSON-Zuordnungsdateien erreichbar. Keine Freischaltung einer Domain. |
| 18 | Zwei fremde Konten transportieren verschlüsselte Umschläge | Ohne Login gesperrt. Exakt ein unveränderter Umschlag trotz Wiederholung und abweichender Sprungzahl. Fremder Tagescode liefert keine Daten. Kein direktes Lesen, Auflisten oder Löschen. Keine Kontokennung des Relais im Dokument. |
| 19 | Eingabegrenzen und Integrität | Falsche Inhalts-ID, Zeitgrenze, unerwartete Felder, falsche Sprungzahl, zu große Sendung und unzulässige Tagescodes abgelehnt. Grenzgröße und 25 gezielte Codes akzeptiert. |
| 20 | Abgelaufene Einträge blockieren die Brücke nicht | 52 gültige Umschläge in drei Seiten mit 25, 25 und 2 Einträgen. Neuester zuerst. 60 bereits abgelaufene Dokumente blieben unsichtbar. Keine Doppelungen, kein Seitenwechsel auf fremde Codes. |
| 21 | Verbrauch je Konto begrenzen | Tageslimits für Uploads, Abrufe und Datenvolumen mit gezielt vorbelegten Zählern geprüft. Anderes Konto bleibt nutzbar. Folgetag beginnt neu. |
| 22 | Privater Krisenstab | Zwei getrennte Leitungen. Selbst gewählte Rollen und fremde Einladungen abgewiesen. Beitritt erst nach eigener Bestätigung der einmaligen Einladung. Mit veralteter Team-ID sind Journal und Auflösung nach einem Teamwechsel gesperrt. |
| 23 | Aufgaben, Rollenwechsel und Journal | Lage ändert nur den Status eigener Zuweisungen. Koordination bearbeitet Aufgaben. Leitung entzieht Rechte unmittelbar. Versionskonflikt erkannt, Journal nicht verdoppelt, unerwartete Standortfelder abgewiesen. |
| 24 | Entzug und Ablauf | Ablehnung, Rücknahme, Ablauf, Entfreundung und Blockierung der Leitung schließen alte Zugänge. |
| 25 | Austritt, Auflösung und Kontolöschung | Verbindungen und Einladungen gelöst. Nach Wegfall der Leitung kein Zugriff mehr. Eine Neugründung bleibt möglich. |
| 26 | Direkter Zugriff und Speichergrenzen | Selbst die Leitung kann Teamdokumente nicht direkt lesen oder löschen. Auch fremde Konten ausgeschlossen. Höchstens 100 Aufgaben und die jüngsten 100 Journaleinträge. |

## Suchmessung

Der reproduzierbare Baum hat drei Zweige je Knoten bis Grad vier und 121 Profile inklusive Wurzel. Die 120 übrigen Profile besitzen jeweils ein Gerät. Erste Seite mit 20 Treffern in 118 ms bei 121 Profilsnapshots und 25 Gerätesnapshots. Alle sechs Seiten zusammen benötigten 892 ms bei 726 Profil- und 182 Gerätesnapshots. Die Zähler erfassen die vom Suchcode gelesenen Dokumente inklusive erneut geprüfter Rechte. Sie sind keine Abrechnungsdaten. Netzwerk, Auslastung, Transaktionswiederholungen, leere Abfragen und Indizes können die tatsächlichen Kosten und Zeiten beeinflussen.

## Wiederholbarkeit und Grenzen

Die Erstprüfung mit 17 Fällen bestand bereits vor der Ergänzung von Brücke und Teams. Unter hoher Datenträgerlast dauerte das Laden der CLI bei niedriger Priorität so lange, dass der erste Wiederholungsversuch vor Testbeginn beendet wurde. Beim zweiten Start erreichte Firestore das 60-Sekunden-Zeitlimit. Für den erfolgreichen Abschlusslauf wurden die lokal vorliegenden Emulator-JARs vorab gelesen. Java war auf zwei Prozessoren und 768 MiB Heap je JVM beschränkt. Aus dem Verzeichnis `backend` nach erfolgter Erstinstallation und gesetztem `JAVA_HOME` war der Lauf wie folgt reproduzierbar.

```bash
cat .emulator-cache/*.jar > /dev/null
JAVA_TOOL_OPTIONS='-Xmx768m -XX:ActiveProcessorCount=2' npm test
```

Der Brückentest nutzt zufällig erzeugte Binärdaten im Transportformat. Er belegt die Serverprüfung der äußeren Inhalts-ID, die Seitenfolge und die Grenzen beim Transport. Das serverseitige TTL-Löschen selbst ist im lokalen Test nicht nachgebildet. Der Ablauf wird vor dem Abruf geprüft. Eine physische Starlink-Verbindung, Reichweite oder Gerätezustellung gehören nicht zu diesem Lauf. Der Tagescode ist jedem beteiligten Relais sichtbar. Zur Entschlüsselung sind getrennte, auf den Endgeräten gehaltene Schlüssel erforderlich.

## Ausdrücklich offen

Keine Live-Bereitstellung, keine echten Kundendaten, keine Firebase-Produktionsmessung und kein Test im Mobilfunknetz. Die Signaturtests arbeiten mit lokal erzeugten Ed25519-Schlüsseln und einem opaken Testinhalt. Zustellung, Entschlüsselung und Empfangsbestätigungen müssen die Empfängergeräte selbst leisten. Diese Suite belegt weder Funkverkehr noch Kameranutzung, Papierdruck, Plattformverknüpfungen, App-Store-Signaturen oder das Verhalten von TTL-Löschungen im Live-Dienst.

## Abgleich mit dem mobilen Protokoll

Der ergänzende Flutter-Lauf erzeugt für sechs fiktive Kontakte neue, isolierte Schlüssel. Der echte MeshService signiert eine versiegelte Treffpunktnachricht. Das lokale Prüfskript erhält über die Standardeingabe nur öffentliche Karten und das verschlüsselte Paket. Der in Cloud Functions verwendete Node-Code verifizierte im Test beide Karten und die Paketunterschrift einschließlich Zielkennung. Der ausgewählte Empfänger entschlüsselte das Paket, die vier übrigen Testgeräte erhielten keinen Inhalt. Widerruf, Wiederholung und Zeitablauf wurden lokal simuliert.

```bash
cd mobile
flutter test --dart-define=CHECK_CLOUD_ENVELOPE=true test/places_test.dart
```

Dafür müssen die Node-Abhängigkeiten des Backends installiert sein. Ohne das Define läuft derselbe Flutter-Test ohne das optionale Node-Unterprogramm.
