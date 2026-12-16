# RESCUE27 · Funkprotokoll und Geräteprüfung

Stand 15. Dezember 2026. **Der physische Funknachweis ist offen.** Für diesen Lauf standen keine für den Test freigegebenen Handys oder iPhones bereit. Alle Probeläufe verwenden ausschließlich fiktive Kontakte und lokale Testdaten. Die Demo bleibt vom Produktionsnetz getrennt.

## Reproduzierbare Softwaretests

Im Verzeichnis `mobile` ausführen.

```sh
flutter analyze lib/mesh test/mesh_test.dart
flutter test --no-pub test/mesh_test.dart --reporter expanded
flutter test --no-pub --dart-define=DEMO=true test/mesh_test.dart --reporter expanded
flutter test --no-pub --dart-define=DEMO=true test/places_test.dart --reporter expanded
```

Die Tests erzeugen je Durchlauf frische Schlüssel und verschlüsselte Zustände im Arbeitsspeicher. Lokale TCP-Sockets verbinden die Instanzen auf demselben Linux-Rechner. Für simuliertes Bluetooth werden die Daten vor der Verarbeitung in kleine Segmente zerlegt. Das prüft den Paketparser, die kryptografischen Protokolle und den Wechsel zwischen den Wegen. Die native Funkhardware, die Dienstsuche und der iOS-Build benötigen eigene Abnahmeläufe.

| Versuch | Soll | Gemessen |
| --- | --- | --- |
| Persönliche QR-Codes | Beide Seiten sehen denselben Prüfcode. Falsche, fremde, verbrauchte und abgelaufene Codes scheitern. | Bestanden |
| Signatur und Bestätigung | Eine Serverannahme reicht für „Unterwegs“. Manipulierte Pakete und falsche Quittungen bleiben wirkungslos. Das Ziel verarbeitet eine Wiederholung einmal. | Bestanden |
| Zwei parallele TCP-Wege | Eine Nachricht und eine Antwort, jeweils mit Zielquittung | Bestanden |
| Sechs Instanzen A bis F | A und C haben keinen direkten Kontakt. B transportiert die Kopie nach einem Neustart weiter und bringt die Quittung zurück. D, E und F erhalten keine Nutzlast. | Bestanden |
| Warteschlange und Rücknahme | Nach Neustart hat die Rücknahme Vorrang. Ein älterer Stand kann den Bedarf nicht reaktivieren. | Bestanden |
| Abgelaufene Sendung | Unversendet und unklar werden unterschieden. Beim erneuten Senden steigt die Version. | Bestanden |
| Austritt und Rufname | Positionen verschwinden aus dem Zustand. Widerruf und Versionsschutz bleiben erhalten. Ein neuer Name behält die Schlüssel. | Bestanden |
| Drei Übungshandys | Ein persönlicher Übungscode pro Handy, je Empfänger einmal nutzbar. Außerhalb der Demo ist diese Funktion gesperrt. | Bestanden |
| Begrenzte Übergabe | Von vier freiwilligen Kurieren erhalten höchstens zwei eine Kopie. Bei direkter Verbindung geht eine Rücknahme direkt ans Ziel. | Bestanden |
| Simulierter Akkustand | Bei 25 % sinkt die Suchhäufigkeit. Bei 12 % und 15 % Reserve pausiert der Funk. Externe Versorgung erlaubt eine freiwillige Verstärkung. | Bestanden, keine Verbrauchsmessung |
| Kurze BLE-Fragmente | Die Übungsnachricht und ihre Quittung bleiben von der Cloud ausgeschlossen. Empfang nach Aufteilung in 20-Byte-Segmente. | Bestanden im TCP-Modell |
| Schutz lokaler Daten | Geänderte Dateien und falsche Schlüssel verhindern das Entschlüsseln. | Bestanden |
| Gleichzeitige Starts | Drei Startanforderungen erzeugen nur eine Aktivierung. Nach simulierter verweigerter Freigabe lässt sich auf WLAN wechseln. | Bestanden mit nachgebildeter Plattformbrücke |
| Auftragskennungen | Fremde oder falsch zusammengesetzte Ereigniskennungen werden abgelehnt. Nach Rücknahme und Neustart bleiben verspätete Zusagen unwirksam. | Bestanden |

## Fünf zusätzliche Prüfungen für das autonome Netz

Mit `flutter test --no-pub --dart-define=DEMO=true test/network_test.dart` liefen fünf weitere Softwarefälle. Nur die beiden Endgeräte sind zuvor gekoppelt. Die Testgeräte verbinden sich auf dem Entwicklungsrechner über getrennte lokale Sockets.

| Fall | Prüfung und Ergebnis |
| --- | --- |
| A über B und D an C | Zwei fremde Kuriere, einmal Neustart, Wechsel von segmentierter Übertragung auf TCP, Rückweg nach zwei Stunden simulierter Zeit. Die Zwischenhandys haben weder Kontakte noch lesbare Ereignisse. Bestanden. |
| Freiwilligkeit | Ein Gerät ohne aktive Weiterleitung speichert keine fremde Sendung. Der Absender erhält keine falsche Quittung. Bestanden. |
| Brückenpostfach | Richtungsabhängige Tageskennung über Mitternacht, fremder Schlüssel, beschädigter Umschlag und wiederholte Übertragung. Nur die erste gültige Kopie des richtigen Ziels wird wirksam. Bestanden. |
| Offline-Test | Ein fremder Kurier speichert das Paket. Es ist für die Internetbrücke ausgeschlossen. Abschalten leert das Kurierfach. Bestanden. |
| Zwei Funkinseln | Zwei Endgeräte ohne direkte Verbindung, zwei freiwillige IP-Brücken und ein nachgebildetes Postfach. Der signierte Rückweg ist für die Zustellanzeige erforderlich. Bestanden. |

Für den Praxistest mit einem **unbekannten Kurier** auf A und C die persönliche Kopplung ausführen. B bleibt ungepaart und aktiviert das Netz mit Weiterleitung. Den Versuch mit getrennten Kontakten A und B, dann B und C und wieder B und A ausführen. Für die zusätzliche Prüfung unter vorab bekannten Nachbarn können stattdessen alle drei Handys wie unten beschrieben gekoppelt werden.

## Zwei oder drei Handys vorbereiten

1. Auf allen Handys dieselbe **Demo-Version** installieren. Pro Gerät einen eindeutigen Rufnamen wie „Übung A“, „Übung B“ oder „Übung C“ wählen. Keinen echten Hilferuf senden und keinen Notruf auslösen.
2. Im Dorfmodus unter **Freunde → Mein Dorf → Handys verbinden** auf jedem Gerät **Übungsgruppe mit mehreren Handys** öffnen. Jedes Gerät zeigt seinen eigenen, zehn Minuten gültigen Code. Jedes Paar scannt in beiden Richtungen. Den Prüfcode auf beiden Displays vergleichen und nur bei Übereinstimmung bestätigen. Bei drei Geräten brauchen A und C ebenfalls eine direkte bestätigte Beziehung. Die spätere Übertragung selbst läuft über B.
3. Alternativ bei der persönlichen Kopplung A den QR zeigen lassen, B scannt und bestätigt. A scannt Bs Antwort, vergleicht den Prüfcode und bestätigt. B scannt zum Schluss den Abschlusscode von A. Ein Geräteetikett und ein Einladungslink sind dafür ungültig.
4. Bei den Funkversuchen zuerst **Nachrichten weitertragen** ausschalten. Für den Drei-Geräte-Versuch nur B aktivieren. Vor jedem Durchgang die Uhrzeiten vergleichen. Unter **Mein Dorf → Offline testen** einen Adressaten wählen und eine eindeutig nummerierte Übungsnachricht senden. Solche Tests und ihre Bestätigungen sind von der Cloud-Zustellung ausgeschlossen.
5. Die App für den ersten Durchlauf geöffnet lassen. Erst danach mit gesperrtem Bildschirm und im Hintergrund wiederholen. Die Anzeige „Verbunden über …“ gibt authentifizierte Verbindungen an. Für den Nachweis eines einzelnen Funkwegs alle Alternativen deaktivieren.

## Geräteprotokoll zum Ausfüllen

Je Testlauf Modell, Betriebssystemversion, App-Version beziehungsweise APK-SHA-256, Funkfreigaben, gewählte Akkureserve, Uhrzeiten und beobachtete Einschränkungen notieren. Keine persönlichen Nachrichten oder privaten Schlüssel in die Protokolle aufnehmen.

| Gerätepaar | WLAN | Bluetooth LE | Über B | Betrieb gesperrt / Hintergrund |
| --- | --- | --- | --- | --- |
| Android ↔ Android | offen | offen | offen | offen |
| Android ↔ iPhone | offen | offen | offen | offen |
| iPhone ↔ iPhone | offen | offen | offen | offen |
| Zwei Android-Geräte ab Android 13 mit Wi-Fi Aware | ohne Router offen | Für diesen Versuch ausschalten | offen | offen |

| Fall | Durchführung und Abnahmekriterium | Ist |
| --- | --- | --- |
| Lokales WLAN | Router vom Internet trennen, mobile Daten und Bluetooth aus, WLAN an. Beide wählen „Nur WLAN“. Nachricht, Antwort und Zielquittungen prüfen. App beenden und neu öffnen. Gespräch und Status bleiben erhalten. | offen |
| Hotspot | A richtet einen Hotspot ohne Internet ein, B verbindet sich damit. Wenn der Hotspot die Geräte voneinander abschottet, bleibt die Nachricht ausstehend. Alternativ einen gemeinsamen dritten Hotspot verwenden. | offen |
| BLE allein | Mobile Daten und WLAN in den Systemeinstellungen ausschalten, Bluetooth aktivieren, „WLAN + Bluetooth“ auswählen. Die Geräte müssen Bluetooth LE als Verbindung anzeigen. Nachricht, Antwort und Quittungen in beiden Richtungen prüfen. | offen |
| Wi-Fi Aware | Auf zwei unterstützten Android-Geräten WLAN ohne Router aktivieren und „WLAN + Bluetooth“ wählen. Freigabe für Geräte in der Nähe erteilen. Bluetooth im System ausgeschaltet lassen. Nur eine angezeigte Aware-Verbindung und bestätigte Nachrichten werten. | offen |
| Zeitversetzte Übergabe | C mit Funk „Aus“. A sendet eine Übung an C. A darf zunächst höchstens „Unterwegs“ melden. B muss eine fremde Sendung zählen und darf den Text nicht lesen. A ausschalten, B neu starten, C hinzuschalten. C erhält die Übung einmal. C abschalten und B erneut mit A verbinden. Erst die Zielquittung ergibt „Zugestellt“. Einmal nur mit BLE und einmal mit Wechsel auf WLAN wiederholen. | offen |
| Widerruf und Neustart | Alle Funkwege trennen. Übung im privaten Testkreis erstellen, App neu starten, Meldung zurücknehmen. Anschließend WLAN und BLE zusammen aktivieren. Keine doppelte Anzeige, auch nach erneutem Start. | offen |
| Verweigerte Freigaben | Bluetooth verweigern und danach einen isolierenden Gastzugang verwenden. Fehlende Verbindung muss sichtbar bleiben. Nach Freigabe und erneutem Öffnen Wiederanlauf prüfen. | offen |
| Bildschirm und Energie | Je 30 Minuten bei aktiver App, gesperrtem Gerät und App im Hintergrund beobachten. Jeweils zehn nummerierte Testsendungen mit gleichem Zeitabstand vorsehen. Nach jeder Phase Batterie, Zahl der Zielquittungen, Zeit bis zur Quittung und nötige Bedienhandlungen notieren. Danach mit Lademöglichkeit und freiwilliger Verstärkung wiederholen. | offen |

Die Laufzeit und der reale Energieverbrauch sind nicht gemessen. Zu protokollieren sind Akkustand zu Beginn und Ende, Laufzeit, Ladezustand, Zustellquote als bestätigte Sendungen geteilt durch gesendete Nachrichten sowie mittlere und längste Verzögerung. Ein fehlender Kontakt ist kein Beleg für eine Gefährdung.

## Zwei getrennte Freigaben für den Hintergrund

**Funk auf Android.** Zuerst den lokalen Funk bei sichtbarer App einschalten und dann den Hintergrundbetrieb aktivieren. Der [Android-Dienst für verbundene Geräte](https://developer.android.com/develop/background-work/services/fgs/service-types) startet erst nach Bestätigung. Die stille Mitteilung „RESCUE27-Netz aktiv“ enthält keine Namen, Ortsdaten oder Nachrichtentexte. Wird die Anzeige von Mitteilungen verweigert, bleibt dieser Dienst aus. Android erlaubt zwar unter Umständen [einen Dienst ohne sichtbaren Eintrag im Benachrichtigungsbereich](https://developer.android.com/develop/ui/views/notifications/notification-permission), RESCUE27 verlangt hier bewusst einen sichtbaren Eintrag. „Hintergrund aus“ beendet den Dienst. In der geöffneten App bleibt der lokale Funk nutzbar. Ohne Freigabe ruht er, sobald die App nicht mehr sichtbar ist.

**Bluetooth auf dem iPhone.** Nach ausdrücklicher Aktivierung bleiben die Bluetooth-Rollen für Nachrichten verfügbar, soweit iOS Ereignisse zustellt. Die lokale WLAN-Suche und WLAN-Verbindungen pausieren. [Apple beschreibt begrenzte Ausführungszeit, zusammengefasste Funde und langsamere Suche](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html). Im Hintergrund annoncierte Dienste sind nur für andere iOS-Geräte sichtbar, die gezielt nach der Dienstkennung suchen. Besonders beim ersten Kontakt mit Android beide Apps öffnen.

**Standort.** Die Funkfreigabe erlaubt keine Standortmessung. Unter „Karte und Orte“ zunächst Genauigkeit, Empfänger und Messung auswählen. „Bis auf Widerruf“ gilt in der laufenden Dorfsitzung. Ein separater, zunächst ausgeschalteter Schalter erlaubt die Lageansicht nur für die gewählten Empfänger. Eine weitere eigene Zustimmung ermöglicht auf Android die Messung bei gesperrtem Display. Dann erscheint eine zweite Mitteilung mit „Freigabe stoppen“. Der [Standortdienst startet nur aus der sichtbaren App](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start) mit erlaubter Ortung und erlaubten Mitteilungen. Die App fordert keine dauerhafte Hintergrund-Standortberechtigung an. Auf dem iPhone sind neue Messungen nur bei geöffneter App vorgesehen.

Die App versucht etwa alle fünf Minuten eine einzelne Messung, im Sparbetrieb etwa alle acht Minuten. Sie ersetzt die vorherige Version pro Empfänger. Nach zehn Minuten wird die Messung nicht mehr zur Entfernung oder als aktuelle Position auf der Karte genutzt. Nach spätestens 15 Minuten läuft diese einzelne Position ab. Ein Widerruf stoppt weitere Messungen für die gewählte Person sofort. Unterwegs befindliche Daten verschwinden beim Empfänger mit Eingang des Widerrufs oder mit Ablauf der Position. Bei Modusende, Abmeldung und Neustart erfolgen keine neuen Messungen ohne erneute Auswahl. Das Betriebssystem kann beide Dienste auch früher anhalten. Die App setzt keine Wecksperre und beantragt keine Ausnahme vom Energiesparen.

| Getrennt auf echten Geräten prüfen | Erwartetes Ergebnis | Stand |
| --- | --- | --- |
| Funk aus, dann nur Funk im Hintergrund zulassen | Nur die Funkmitteilung erscheint. Es erfolgt keine Messung. Nach Sperren und Entsperren die Zustellquote vergleichen. | offen |
| Standortmessung für A erlauben, zusätzlich Hintergrund nur für B | Bei gesperrtem Android-Handy erneuern sich nur die Angaben für B. Die Zustellung braucht weiterhin einen Übertragungsweg. | offen |
| Bei aktiven Diensten nur die Standortmitteilung stoppen | Standortfreigaben enden, der Funk bleibt unabhängig aktiv. Keine erneute Messung nach dem Öffnen. | offen |
| Mitteilungs- oder Standortrecht entziehen, Akkureserve erreichen und App neu starten | Kein stiller Wiederanlauf. Abgelaufene Angaben dürfen nicht als aktuell erscheinen. | offen |

## Transport und Grenzen

- Der Anwendungscode nutzt [Android NSD](https://developer.android.com/develop/connectivity/wifi/use-nsd) und Bonjour mit einem zufälligen Dienstnamen und TCP über IPv4. Der Router oder Hotspot muss direkte Verbindungen und lokale Dienstsuche erlauben. Die lokale Suche veröffentlicht weder Namen noch Kontokennungen.
- Android und iOS bieten BLE als GATT-Zentrale und Peripheriegerät an. Schreibvorgänge mit Antwort und Benachrichtigungen transportieren den Datenstrom. Geräte, die keine BLE-Werbung unterstützen, benötigen eine erreichbare Gegenstelle mit dieser Fähigkeit. Die Weiterleitung ist ein RESCUE27-Protokoll. Eine Kompatibilität zum Bluetooth-SIG-Mesh-Standard ist nicht vorgesehen.
- Die Android-Brücke prüft ab Android 13 die Unterstützung und Verfügbarkeit von [Wi-Fi Aware](https://developer.android.com/develop/connectivity/wifi/wifi-aware). Sie überträgt kleine nummerierte Segmente als Discovery-Nachrichten. Die Plattform kann diese verwerfen. Ein Erfolg der Funk-API ersetzt keine Zielquittung. Routerfreies Wi-Fi Aware zu iOS ist hier nicht implementiert.
- Für Bluetooth fragt Android je nach Plattform nach [Geräten in der Nähe beziehungsweise bei alten Android-Versionen nach der für BLE-Scans erforderlichen Standortfreigabe](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions). Das löst keine Positionsabfrage aus. Unter iOS sind „Lokales Netzwerk“ und Bluetooth separat freizugeben. Besonders bei [iOS im Hintergrund](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html) sind Suche und Datenübertragung eingeschränkt. Es gibt keine Garantie für Dauerbetrieb, Reichweite, Zustellung oder Rettung.
- Die gegenseitige Authentifizierung nutzt frische Zufallswerte und HMAC-SHA-256 mit einem vom jeweiligen Schlüsselpaar abgeleiteten Geheimnis. Der verschlüsselte Funkkanal hat eine Sitzungskennung und laufende Zähler. Jede adressierte Kopie wird separat mittels NaCl-Box (X25519, XSalsa20 und Poly1305) verschlüsselt und mit Ed25519 signiert. Zwischenstationen sehen zur Weiterleitung die pseudonymen Schlüsselkennungen, Priorität und Ablaufzeit. Der Inhalt bleibt verschlüsselt. Schlüssel und Zustände liegen in einer verschlüsselten Datei, deren zufälliger Schlüssel über den sicheren Betriebssystemspeicher verwaltet wird.
- Bei einem direkten Kontakt wird das Ziel bevorzugt. Für bestätigte private Nachbarn allein gilt das ältere Protokoll mit höchstens vier Funkstrecken. Im autonomen RESCUE27-Netz müssen nur A und C einander bestätigen. B kann auch als vorher unbekanntes Handy verschlossene Nachrichten nach eigener Zustimmung transportieren. Bis zu zwölf Strecken, höchstens 128 fremde Umschläge im Kurierfach und 24 Stunden Aufbewahrung pro Kurier begrenzen das autonome Netz. [Details zu Kopien, Zeitgrenzen und Brücken](netz.md).
- Standardmäßig läuft die Suche mit einem Zielintervall von 15 Sekunden, im Sparbetrieb 45 Sekunden. Unter externer Versorgung mit aktivierter Verstärkung sinkt der Zielwert auf fünf Sekunden. Einzelne Plattformen drosseln Funkvorgänge zusätzlich. An der gewählten Akkureserve pausieren die Funkwege ohne Ladeversorgung. Die App liest den Akkustand bei der Aktivierung und danach in etwa minütlich.
