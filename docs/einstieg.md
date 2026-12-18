# RESCUE27 · Erste Schritte mit Android 2.7

Lade die [APK für Android ab 8.0](https://rescue.dorfspy.de/download/rescue27.apk) auf der [Startseite](https://rescue.dorfspy.de/) ohne Konto herunter. Die [zugehörige Prüfsumme](https://rescue.dorfspy.de/download/rescue27.apk.sha256) lässt sich unter Linux im selben Verzeichnis wie die APK mit `sha256sum -c rescue27.apk.sha256` vergleichen. Diese Testversion verwendet dieselbe Signatur wie die 2.6.0-Dorfspy-APK. Bei einer Warnung über eine abweichende Signatur die alte App samt Daten behalten und die Quelle prüfen.

## Schnellzugriff und Moduswechsel

1. **Schnellzugriff** steht oben in der App, auch auf Unterseiten. Suche beispielsweise nach „Prüftermine“, „Gasspeicher“ oder „Hochwasser“. Ab drei Zeichen erscheinen auch passende Artikel aus dem Handbuch. Mit angeschlossener Tastatur öffnet Strg + K oder ⌘ + K die Suche.
2. **Handbuch** öffnet die lokal gespeicherten 5.110 Karten. Du kannst im Normalbetrieb, im Dorfmodus und ohne Konto nachlesen und Lesezeichen setzen. Wähle „Akute Situationen“ für dringende Themen oder filtere nach Grundwissen, Übungen und Mahlzeiten.
3. **Vom linken Rand nach rechts wischen** wechselt in den Krisenmodus. Beginne beim kleinen Pfeil auf halber Höhe. Mit derselben Bewegung kommst du zurück. Alternativ tippst du oben links auf „Normal“ oder „Krise“. An den übrigen Randabschnitten kann Android die Zurück-Geste abfangen.
4. **Offene Vorgänge** bleiben geschützt. Schließe zuerst Dialoge oder laufende Gespräche. Bestätige bei einem geänderten Nachrichtentext oder einer offenen Vorratseingabe, ob du sie verwerfen willst. Bei laufender Koordination fragt die App vor dem Beenden nach. Wenn du den Dorfmodus beendest, enden Standortfreigaben und Weiterleitung.

Die Suche funktioniert ohne Internet. Bei der Energielage siehst du offline den letzten gespeicherten Stand, sofern die App bereits Daten geladen hat. Geschützte Bereiche erfordern weiterhin die passende Anmeldung und Rolle. Die Suche allein sendet keine Nachricht und gibt keinen Standort frei.

## Kennzahlen öffnen

Tippe auf **Trinkwasser**, **Essen** oder **Ausstattung**, um den passenden Bestand zu sehen. Im Familienplan öffnet dieselbe Menge die Aufschlüsselung nach Haushalt. Geplante Einkäufe stehen getrennt vom vorhandenen Bestand. Bei anderen Haushalten bedeutet „Nicht geteilt“, dass du die Menge nicht kennst.

Im Web bringt dich **Schnellzugriff** direkt in eine Ansicht. Im Browser kannst du mit „Zurück“ und „Vorwärts“ zwischen Bereichen und gespeicherten Filtern wechseln. Die Adresse enthält keine Namen, Freitextsuchen oder Haushaltskennungen. Deshalb führt ein geteilter Link immer in den eigenen zugänglichen Bereich. Personenbezogene Filter wählst du nach einem Neuladen erneut aus.

Unter **Energielage** zeigt ein Tipp auf einen Messwert den Datenstand und die Quelle. Die Quelldatei oder Webseite braucht Internet. Auf dem Handy kannst du die zuvor gespeicherten Meldungen offline lesen. Beachte den Zeitpunkt des letzten erfolgreichen Abrufs.

## Einrichtung

1. **Ohne Konto loslegen.** Auf der Startseite kannst du [Vorräte](vorrat.md), das Handbuch und den Dorfmodus öffnen. Das Gastprofil bleibt auf dem Gerät. Wenn du zwischen Handy und Browser wechseln möchtest, lege vor der ersten gemeinsamen Planung ein Konto an.
2. **Geräte verbinden.** Wähle in der App und unter [rescue.dorfspy.de](https://rescue.dorfspy.de) dasselbe Google-Konto. Die erste Anmeldung legt einen Zugang an. Du kannst im Profil den Anzeigenamen ändern. Alternativ verwendest du einen Benutzernamen und ein eigenes langes Passwort. Beide Anmeldearten führen zu getrennten Konten. Für Passwortkonten gibt es keine Wiederherstellung per E-Mail. Das Dashboard ist ein privater Testbetrieb. Nutze Beispieldaten.
3. **Vorräte abgleichen.** Öffne „Vorräte“, stelle die Personenzahl ein und erfasse etwa eine Packung Trinkwasser. Nach erfolgreichem Abgleich im Dashboard aktualisieren. Ohne Internet bleibt die App lokal nutzbar. Ein neuer Serverstand wird beim nächsten Abgleich angeboten. Bei zwei geänderten Listen prüfe beide Stände, bevor du einen auswählst.
4. **Eigene Artikel erfassen.** Öffne „Vorräte“ → „Heute“ → „Einlagern“. Wähle „Eigener Artikel“ oder nutze online „Barcode scannen“. Prüfe den Entwurf anhand der Packung und bestätige mit „Einlagern“.
5. **Mit der Familie planen.** Öffne „Familienverbund“ auf der Startseite oder im Dorfmodus unter „Übersicht“. Für eine Onlinegruppe braucht jeder Haushalt ein eigenes Dorfspy-Konto. Unter „Vor Ort“ könnt ihr mit bestätigten Funkkontakten planen. Was du teilst, bestimmst du unter „Freigabe“. Das [Beispiel mit drei Haushalten](vorrat.md#familienverbund) zeigt, wie ihr doppelte Einkäufe vermeidet.
6. **Freunde einladen.** Mit Anmeldung und Internet unter **Freunde → Freund einladen** einen einmaligen Code erstellen. In der Android-App und im Web lässt er sich über **E-Mail**, **WhatsApp** oder **Telegram** vorbereiten. In Android öffnet **Weitere Apps** das System-Teilen-Menü. Wähle die Person im jeweiligen Dienst und sende die Einladung selbst. Wenn kein Dienst verfügbar ist, kopiere den Code. Für direkten Funk im Dorfmodus stattdessen **Vor Ort verbinden** wählen und die persönlichen QR-Codes miteinander abgleichen. Standortfreigaben bleiben freiwillig.
7. **Telefonieren.** Das Hörersymbol öffnet [Sprach- und Videoanrufe](anrufe.md). Im Dorfmodus braucht es eine aktive Direktverbindung. Beide Apps geöffnet lassen. Mit einer vorher vereinbarten Testnachricht prüfen, wie die Gruppe bei unterbrochenem Live-Kontakt weiterarbeitet.

Für den Wechsel vom eigenständigen Vorratsprogramm oder einer Demo in die Variante `org.rescue27.app.dorf` gibt es keine automatische Datenübernahme. Die frühere Installation behalten, bis die eigenen Daten geprüft sind.

## Vorsorge und Energielage ausprobieren

Öffne unter **Vorräte** die [BBK-Empfehlungen](vorrat.md#bbk-empfehlungen). Lass ein Kind oder einen Gast mit dir prüfen, ob alle die Taschenlampe im Dunkeln finden. Trage ein, was schon da ist. Markiere für den nächsten Einkauf nur das, was noch fehlt.

Öffne die **Energielage** einmal mit Internet. Prüfe bei den Strommeldungen, welche Regionen tatsächlich erfasst sind. Vergleiche bei den Gasspeichern den Messtag mit der letzten Serverprüfung. Schalte dann WLAN und mobile Daten aus und öffne die App erneut. Der letzte heruntergeladene Bericht bleibt auf diesem Gerät für alle lokalen Profile sichtbar. Die Uhrzeit zeigt, wie alt der Stand ist. Aktuelle amtliche Warnungen bekommst du bei Netzausfall gegebenenfalls über ein batteriebetriebenes Radio.

## Übung mit der lokalen Demo

**Version 2.0.0 (20) · lokale Android-Demo.** Die Flutter-App verbindet einen privaten Geräteverleih mit einem Dorfmodus für gegenseitige Hilfe. Der Verleih in der Demo nutzt Beispieldaten auf jedem einzelnen Handy. Für örtlichen Funk hat jede Installation eigene Schlüssel. Die Demo hat keinen Zugriff auf die Daten des Dorfspy-Dienstes.

## Erster Durchlauf

1. Installiere auf beiden Android-Handys die gleiche signierte Demo. Beim ersten Start ist kein Konto nötig. Die App hat die Kennung `org.rescue27.app.demo`. Vorhandene Installationen der älteren Vorrats-App bleiben getrennt.
2. Suche als Alex nach „Flex“, öffne den Winkelschleifer und tippe auf „Ausleihen?“. Gehe zurück und wechsle über „Wechseln“ zu Ben. „Klar“ verbucht die Zusage. Unter „Ausleihen“ schließt „Wieder da“ den Vorgang ab.
3. Öffne „Geräte“ und „Etiketten drucken“. Wähle die Geräte und dann „Vorschau“, „Drucken“ oder „PDF exportieren“. Zwei gleiche Modelle erhalten eigene Aufkleber. „Code ersetzen“ macht den vorigen Code ungültig. Ein Scan allein bucht keinen Vorgang.
4. Über das Profilsymbol und „Mein Dorf“ legst du einen Rufnamen fest. Wähle auf beiden Geräten „Nur WLAN“ oder „WLAN + Bluetooth“. Das System fragt erforderliche Berechtigungen ab. Für WLAN reicht ein gemeinsamer Router oder Hotspot, der die Verbindung unter Teilnehmern zulässt. Ein Internetzugang ist dafür nicht erforderlich.
5. Öffne „Handys verbinden“. A zeigt den persönlichen QR. B scannt, prüft den Kontakt und zeigt seine Antwort. A scannt diese Antwort. Vergleicht dabei den Prüfcode persönlich. A bestätigt und B scannt den Abschlusscode und bestätigt. Die Bestätigung gilt nur für den Dorfkontakt.
6. Unter „Dorfmodus“ gibt es vier Bereiche. „Übersicht“ startet mit der Frage nach der eigenen Sicherheit. „Freunde“ zeigt Kontakte, Karte und Funkprobe. „Aufgaben“ enthält Bitten und ausdrückliche Zusagen. „Nachrichten“ enthält private Texte. Das Umschalten allein sendet nichts und schaltet keine Ortung ein.

## Netz ohne Mobilfunk

Für einen **direkten Test am Fenster** mobile Daten ausschalten. Öffne die App auf beiden Handys. Unter „Mein Dorf“ die Weiterleitung für den direkten Test ausschalten. Starte im selben Raum. Wähle in „Funkprobe“ den Empfänger und sende die gekennzeichnete Testnachricht. Wiederhole die Probe an beiden Fenstern in beide Richtungen. Bei der reinen Bluetooth-Probe WLAN zusätzlich am Betriebssystem ausschalten. Teste danach nur WLAN. Die Anzeige misst die Zeit bis zur echten Empfangsbestätigung einschließlich Wartezeit und Rückweg. Der Abstand allein belegt keine Erreichbarkeit. Auch Sichtkontakt garantiert keine 200 Meter.

Für den **Test mit einem fremden Zwischenhandy** bleiben nur A und C miteinander gekoppelt. Auf B das Netz aktivieren und „Nachrichten weitertragen“ einschalten. Ein eigener Freundeskreis auf B ist dafür unnötig. Zuerst bleibt C außer Reichweite oder mit abgeschaltetem Funk. A sendet eine Testnachricht an C und trifft B. Nach der Übergabe zeigt A höchstens „Unterwegs“. A trennt nun den Funk. B darf neu gestartet werden. Anschließend treffen sich B und C. C liest die Nachricht, B sieht keinen Inhalt. B braucht erneut Kontakt zu A, um die Zielquittung zurückzubringen. Erst dann erscheint „Zugestellt“. Gibt es keine geeignete Begegnung, bleibt die Zustellung offen. Mit einer vierten Person lässt sich die Kette verlängern.

Teilnehmer können eigene Nachrichten senden, ohne fremde zu tragen. Der Hintergrundbetrieb ist freiwillig. Android zeigt dafür eine stille, sichtbare Systemmitteilung. Die Geräte können den Betrieb pausieren oder beenden. Im Zweifel die App geöffnet lassen. Akkureserve und externe Stromversorgung beeinflussen die Suche. „Häufiger weiterleiten“ wirkt nur beim Laden. Eine Solaranlage oder ein Generator versorgt allenfalls das Ladegerät bzw. den Router. Die App steuert keine Stromerzeuger. Verbrennungsgeräte niemals in Innenräumen betreiben.

Für den **Test der Umschaltung** im Demo-Profil „Netzausfall üben“ verwenden. Die Auswahl simuliert allein die Erreichbarkeit des Onlinedienstes. Der Wechsel erfolgt nach einer Minute anhaltenden Ausfalls im Vordergrund. In der Onlinevariante zählt eine echte Dienstprüfung. Ein manuell gestarteter Dorfmodus bleibt aktiv. Bei laufender Koordination gibt es keine automatische Rückkehr. „Geräte ansehen“ bleibt über das Menü möglich.

## Standort und Krisenstab

Unter „Freunde → Karte und Liste“ lassen sich zuerst Orte und eine belegte lokale Anlaufstelle vorbereiten. Die Offlinekarte enthält 13.340 Ortsnamen von [© GeoNames](https://www.geonames.org/) unter [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) sowie Grenzen und Gewässer von [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/). Sie hat keine Straßennavigation und gibt keine sicheren Wege vor. [Kartenausschnitt und Änderungen](../mobile/assets/maps/QUELLEN.txt).

**So können dich ausgewählte Menschen finden**

1. Öffne „Treffpunkt oder Position teilen“. Für einen Treffpunkt genügt Text. Er gilt wahlweise 15, 30 oder 60 Minuten. Ein Kartenpunkt ist freiwillig.
2. Für den eigenen Standort wähle den groben Bereich oder die genaue Position. Tippe auf „Einmal orten“ und prüfe die Vorschau. Erst das Teilen sendet eine Nachricht an die angekreuzten Personen.
3. Wähle eine einzelne Messung oder „Bis auf Widerruf“ in der aktuellen Dorfsitzung. Die laufende Freigabe ersetzt die letzte Messung ungefähr alle fünf Minuten, im Sparbetrieb alle acht Minuten. Nach zehn Minuten gilt ein Messwert als veraltet, nach höchstens 15 Minuten läuft er ab.
4. Für den Betrieb bei gesperrtem Android-Handy aktiviere den Hintergrundbetrieb für Funk und für die Standortmessung getrennt. Es erscheinen sichtbare Mitteilungen. Unter iOS pausieren die Messungen im Hintergrund. Ohne frische Messung oder Übertragungsweg ist eine Ortung nicht gewährleistet.
5. In „Standortfreigabe aktiv“ kannst du einzelne Personen entfernen oder alle Messungen stoppen. Auch Modusende, Abmeldung, App-Neustart und Erreichen der Akkureserve ohne Ladegerät beenden die laufende Freigabe. Ein Widerruf erreicht ein getrenntes Gerät erst beim nächsten Kontakt. Die bisherige Position läuft auch ohne Netz ab.

Über „Krisenstab“ im Menü des Dorfmodus öffnet sich die Verwaltung. In der Demo wird jede Übungsrolle auf diesem Handy separat eingerichtet. Wähle einen persönlichen Code aus 8 bis 16 Ziffern und bestätige ihn. Ein gemeinsamer Standardcode ist nicht hinterlegt. In der Onlinevariante muss der Server zuerst Konto, Mitgliedschaft und Rolle prüfen.

| Rolle | Aufgabe |
| --- | --- |
| Leitung | Team und Zugänge verwalten, Aufgaben verteilen und Übergaben führen |
| Koordination | Freigegebene Lage einsehen, Aufgaben und Übergaben bearbeiten |
| Lage | Autorisierte Informationen lesen |

Für die Lageansicht muss der Sender zusätzlich „Auch für die Lageansicht der ausgewählten Teammitglieder“ einschalten. Die Freigabe erreicht ausschließlich die gewählten Handys. Es gibt keine zentrale Ortung aller Nutzer. Die Offlineberechtigung eines zuvor bestätigten Live-Zugangs ist auf 24 Stunden begrenzt. Ohne Dienst bleibt der gespeicherte Teamstand schreibgeschützt. Lokale Nachrichten und freiwillige Hilfe funktionieren getrennt davon. Eine Rollenänderung wird einem offline befindlichen Gerät erst bei erneutem Abgleich bekannt.

Die Netzpost an Dorfkontakte ist Ende-zu-Ende verschlüsselt. Aufgaben und Journal des Onlineteams kann der Server lesen. Übernimm dort keine persönlichen Standortdaten oder vertraulichen Nachrichten. Ein bereits informierter Empfänger kann Informationen behalten.

**Bei akuter Gefahr zuerst Eigenschutz beachten. Bei Brand oder medizinischem Notfall in Deutschland sofort 112 versuchen.** Keine Gruppe garantiert Empfang oder Rettung. Die App ist ein Hilfsmittel für private, freiwillige Hilfe. Weder eine Warnung noch eine Entwarnung wird aus der Netzlage abgeleitet. Die Offline-Hinweise beruhen auf [BBK · Stromausfall](https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/Stromausfall/stromausfall_node.html) und [BBK · In der Krise informiert sein](https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/In-der-Krise-informiert-sein/in-der-krise-informiert-sein_node.html).

## Projekt und Nachweise

- [Aktueller Prüfstand](UMSETZUNG.md) und [Geräteprotokoll](funkpruefung.md)
- [Autonomes Netz und Datenschutz](netz.md)
- [Flutter-Projekt](../mobile/) mit [Android-, iOS- und Konfigurationsskripten](../mobile/tool/README.md)
- [Backend](../backend/README.md) mit [Emulatorprotokoll](../backend/TESTS.md)
- [Frühere Vorrats-App](vorrat.md) in `app/`. Das ursprüngliche Gradle-Projekt bleibt erhalten. Nutze für die Flutter-App ausschließlich das Unterverzeichnis `mobile/`.

Die Demo ist ein Teststand. Installiere sie nur aus vertrauenswürdiger Quelle und mit dem angegebenen Zertifikat. Spätere APK-Updates benötigen dieselbe App-Kennung, einen höheren Versionscode und denselben Signierschlüssel. Der private Schlüssel gehört weder in dieses Repository noch in die Übergabedatei.
