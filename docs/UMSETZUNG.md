# RESCUE27 · Android 2.7.0

Am 16. Dezember 2026 wurden der [Schnellzugriff](../README.md#direkt-zur-passenden-ansicht), der Wechsel zwischen Normalbetrieb und Krise sowie das erweiterte Offline-Handbuch mit lokalen Testdaten geprüft. Die Android-Testversion trägt den Versionscode 27.

| Bereich | Ergebnis |
| --- | --- |
| Navigation | 145 lokale Ziele in zehn Bereichen. Die Bezeichnungen aller 26 Web-Schnellzugriffe wurden auf passende Android-Treffer geprüft. Die feste Leiste lässt die Inhalte frei. Eine Suche im Gastprofil führte aus dem Handbuch direkt in die Detailansicht einer Mahlzeit. Das gesetzte Lesezeichen erschien nach dem Rückweg auch im zuvor geöffneten Handbuch. |
| Moduswechsel | Die Wischgeste führte vom Anmeldebildschirm ins Dorf und zurück in den Normalbetrieb ohne Konto. Auch eine Unterseite und der geöffnete Schnellzugriff wurden geprüft. Kurze, senkrechte und mittig begonnene Bewegungen lösten keinen Wechsel aus. |
| Eingaben und Berechtigungen | Alle 76 Vorratsziele haben eine Entsprechung in der eingebetteten Offline-Ansicht. Sie verwendet beim Sprung denselben Editor. Die simulierte Android-Schnittstelle und der Browsertest decken auch offene Eingaben ab. Dorfaktionen erfordern weiterhin Empfänger und Bestätigung. Der Einstieg ins Lagezentrum respektiert die Rollenprüfung. |
| Wissen | 350 Grundanleitungen, 1.600 Vorsorgeübungen, 1.560 Tourenübungen und 1.600 Rezeptvarianten. Alle 5.110 Karten besitzen unterschiedliche Kennungen, normalisierte Titel und vollständige Schrittfolgen. Die 22 akuten Themen stammen aus dem Grundwissen. Alle sechs Bildtafeln mit 54 Motiven konnten lokal dekodiert werden. |
| Reproduzierbarkeit | Die drei ergänzenden Dateien wurden in einem getrennten Verzeichnis [neu erzeugt](../mobile/tool/README.md#offline-handbuch-aktualisieren) und bytegenau verglichen. Die Strukturprüfung umfasst keine fachliche Freigabe und keine praktischen Kochtests. |
| Flutter | Die Analyse von Anwendung und Tests meldete keine Befunde. Im Demo-Lauf bestanden 161 Tests, vier wurden konfigurationsbedingt ausgelassen. In der Dorfspy-Konfiguration bestanden 77 Tests einschließlich der Gastnavigation und der Anmeldewege. Die Durchläufe überschneiden sich. |
| Browser und Server | 34 Tests der Vorratslogik bestanden. Browserprüfungen deckten 20 mobile Layouts und die Dashboard-Navigation bei 320, 360 und 1280 Pixeln ab. 63 Servertests bestanden. Der optionale Live-Abruf von BFE und Bundesnetzagentur wurde ausgelassen. |

Die Dorfspy-APK für Android ab 8.0 umfasst 90.660.900 Byte und verwendet dasselbe Testzertifikat wie 2.6.0. Der SHA-256-Wert lautet `9fa21b98f3055a43b7fc0a7214c7b935102a1407a4fb8324754f0853007391fc`. Das Paket wurde für ARMv7, ARM64 und x86-64 geprüft. Die 30 eingebetteten Dateien aus Handbuch, Bildtafeln und Vorrat stimmen bytegenau mit den lokalen Dateien überein.

Für Android mit Gestensteuerung ist der mittlere Abschnitt des linken Randes reserviert. Wie das Gerät die Geste mit seinem Systemmenü abgleicht, muss auf dem jeweiligen Handy überprüft werden. Auf dem Galaxy wurde für dieses Release kein manueller Bedienungstest durchgeführt.

## Vorheriger Teststand mit Web- und Android-Navigation 2.6.0

Am 16. Dezember 2026 wurden die [Direktlinks im Dashboard](../README.md#direkt-zur-passenden-ansicht) und die mobilen Detailansichten mit Testdaten geprüft. Die Android-Testversion trägt den Versionscode 26 und verwendet dasselbe Testzertifikat wie 2.5.0.

| Bereich | Geprüfte Wege |
| --- | --- |
| Dashboard | Chrome bei 320, 360 und 1280 Pixeln. Schnellzugriff per Tastatur, Zurück, Vorwärts und Neuladen, direkte Ziele, Mengen, Einkaufspreise und leere Listen. Unbekannte Parameter werden verworfen. |
| Familienverbund | Anzeige freigegebener Mengen und zugesagter Einkäufe pro Haushalt, Sprung in die Einkaufsliste, Rückweg und Prüfung der Freigaben. |
| Geräte und Lagezentrum | Geräte im Freundeskreis, offene und laufende Ausleihen, Aufgaben nach Status und Person, Detailansicht einer fremden Aufgabe ohne Bearbeitungsrecht, Teamjournal. |
| Energie | Messwert, Quellenhinweis, Länderfilter und Rückweg aus der Checkliste. Ein fehlender Wert bleibt unbekannt. Die Prüfung der Navigation verwendet lokale Testdaten. |
| Offlinebetrieb | 32 Tests zur Vorratslogik, 20 mobile Layouts und eine simulierte Android-Schnittstelle ohne Internet. Das Öffnen von Filtern und Hinweisen ändert den Bestand nicht. |
| Android | Analyse von Anwendung und Tests. 151 Tests im Demo-Durchlauf bestanden, drei konfigurationsbedingt übersprungen. 39 Tests in der Dorfspy-Konfiguration bestanden. Die Hilfeschaltfläche ist auch bei 320 × 680 ohne Scrollen erreichbar. Der Klick öffnet den Entwurf und versendet keine Nachricht. |
| Server | 63 Tests bestanden. Der optionale Live-Abruf von BFE und Bundesnetzagentur wurde ausgelassen. |
| APK | Alle drei Prozessorvarianten, das Signaturzertifikat, die Offlinekarte und 27 eingebettete Dateien aus Handbuch, Illustrationen und Vorratsansicht geprüft. |

Die APK 2.6.0 hat 90.022.045 Byte und den SHA-256-Wert `2e04fdc7327c3cdc9f4ef7fe586d054e3f5d9f647514b04de0c2145f5926e07f`. Die verlinkte [Prüfsumme](https://rescue.dorfspy.de/download/rescue27.apk.sha256) bezieht sich jeweils auf den aktuell angebotenen Download.

Die Tests für den Browser liegen in [dashboard_navigation.cjs](../tests/dashboard_navigation.cjs) und [pantry_navigation.cjs](../tests/pantry_navigation.cjs). Beide benötigen `playwright-core` mit einem passenden Chromium-Browser. Das Dashboard verwendet isolierte Antworten. Der Vorratstest simuliert die lokale Flutter-Schnittstelle. Für die Funktionsprüfung benötigt man kein persönliches Konto.

```bash
node tests/dashboard_navigation.cjs
node tests/pantry_navigation.cjs
node tests/ui.cjs
node --test tests/*.test.js
(cd backend/standalone && npm test)
```

## Vorheriger Teststand mit Google-Anmeldung und Android 2.5.0

Am 16. Dezember 2026 wurde die Anmeldung am [Dorfspy-Dashboard](https://rescue.dorfspy.de/) mit dem Google-Konto des Projektinhabers erfolgreich durchgeführt. Nach der Zustimmung zu den Basisangaben erschien „Mein Vorrat“. Ein Neuladen erhielt die Sitzung. Der Zugang verwendet einen zufälligen Anzeigenamen. Google-Kennungen erscheinen weder im Benutzernamen noch in der angezeigten Identität.

| Prüfung | Umfang |
| --- | --- |
| Google Auth Platform | Projekt `rescue27`, Publikum extern, Veröffentlichungsstatus „In Produktion“. Web- und Android-Client mit derselben Ziel-ID. Startseite und Datenschutzhinweise sind hinterlegt. |
| Backend | 63 Tests bestanden. Ein optionaler Live-Abruf von Gasdaten war deaktiviert. Lokale RSA-Signaturen, Zertifikatsprüfung, Ablaufzeiten, einmalige Nachweise, getrennte Konten, Sitzung nach Neustart und erneute Bestätigung für die Löschung. |
| Web | Anmeldung und Registrierung auf vier Bildschirmbreiten geprüft. Die Löschprüfung mit abweichendem Google-Konto und die erfolgreiche Löschung liefen ausschließlich gegen lokale Testkonten mit simulierten Google-Antworten. |
| Android | 22 gezielte Flutter-Tests für Anmeldung und vorhandene Serverkonten. Auf einem Samsung Galaxy mit Android 14 stimmte die installierte APK mit der veröffentlichten Prüfsumme überein. „Mit Google fortfahren“ öffnete die native Kontoauswahl der Google Play-Dienste. Nach Auswahl desselben Google-Kontos wie im Browser zeigte die App die angemeldete Startseite. |
| Sitzungen | Der Live-Server bestätigte eine zusätzliche Sitzung für das bereits im Browser angemeldete Konto. Nach vollständigem Beenden und erneutem Start der App blieb der Zugang auf dem Galaxy erhalten. |
| APK-Auslieferung | Die ohne Anmeldung über HTTPS abgerufene APK war bytegleich mit dem lokalen Build. Auch die Teilabfrage stimmte. Auf Android 15 ließ sich diese Kopie über Version 2.4.0 installieren und starten. Die installierte Datei hatte dieselbe SHA-256-Prüfsumme. Paketname, Testzertifikat und Version 25 wurden geprüft. |

Die [APK 2.5.0](https://rescue.dorfspy.de/download/rescue27.apk) hatte bei der Abnahme 89.819.750 Byte und den SHA-256-Wert `51f7e55e6b5ea39118e1d2f5323c37c2a6110d04e4d6593d5baff4d6819912ff`. Der Downloadpfad wird für Updates wiederverwendet.

Das Wort „Produktion“ bezeichnet die Freigabe bei Google. Die Dorfspy-APK hat weiterhin eine Testsignatur. Die [Hinweise zum Testbetrieb](https://rescue.dorfspy.de/datenschutz.html) gelten weiterhin.

## Vorheriger Teststand 2.4 vom 16. Dezember 2026

Der Dienst unter [rescue.dorfspy.de](https://rescue.dorfspy.de) stellt Web-Dashboard, HTTPS-API und WebSocket-Vermittlung bereit. Der frühere Abnahmebericht darunter bezieht sich ausschließlich auf die getrennte Demo 2.0.

Die Flutter-Analyse meldete keine Befunde. Im Demo-Lauf bestanden 142 Tests. Die beiden dort ausgelassenen Anmeldetests liefen im Dorfspy-Durchgang mit 38 erfolgreichen Tests. Weitere 32 Tests prüften die Vorratslogik und die Anbindung an Android. Im eigenständigen Serverpaket bestanden 45 Tests einschließlich des Live-Abrufs amtlicher Gasdaten. Alle 26 geprüften Dateien für Vorrat, Handbuch und Bildtafeln waren bytegenau in der APK enthalten. Die Prüfsumme der im Emulator installierten Version 2.4.0 entsprach dem ausgelieferten Paket.

| Geprüfter Bereich | Ergebnis |
| --- | --- |
| BBK-Auswahl | Alle 87 Vorschläge in 15 Gruppen mit 40 Tipps. Übernahme in die Einkaufsliste, Teilkauf, späteres Einlagern, 3- und 10-Tage-Rechnung sowie Schutz privater Bestände geprüft. Auf dem Live-Dashboard waren alle 87 Vorschläge verfügbar. |
| Energielage | Zwei aufeinanderfolgende Abrufe der fünf Quellen auf Dorfspy im Abstand von 119,5 Sekunden. Die Betreiberübersicht enthielt 20 europäische Länder mit unterschiedlicher regionaler Abdeckung. Die Speicherquelle meldete fünf Regionen einschließlich der EU. Im Browser Länderfilter mit echten Daten geprüft. |
| Ausfall einer Quelle | Simulierte Verbindungsfehler behielten den letzten Erfolg der einzelnen Quelle mit Kennzeichnung. Andere Quellen blieben abrufbar. Ein Dienstneustart bewahrte den letzten Bericht. Erfolgreich geprüfte ältere Messwerte behalten ihr eigenes Messdatum. |
| Konto und Verleih | Zwei temporäre Konten am Live-Dienst. Einladung, Freigabe, Rückgabe und Kontolöschung bestätigt. Fremder Löschversuch abgewiesen. |
| Web | Anmeldung und Beispielvorrat im Browser am Live-Dienst. Im lokalen Browser zusätzlich Konfliktauflösung, Einkauf, Leihvorgang, Team und Rollen geprüft. |
| Haushaltsdaten | Lokale Tests für Änderungen während der Übertragung, verlorene Bestätigungen, Konfliktentscheidungen nach Neustart und Trennung der Profile. |
| Familienverbund | Zwei getrennte Testhaushalte am Live-Dienst. Nach Beitritt zunächst keine Bestandsdaten. Nach Freigabe waren 18 Liter und 2,5 Paar des ausgewählten Artikels sichtbar. Der Gesundheitseintrag blieb privat. Der Widerruf blendete die Daten beim nächsten Abruf aus. |
| Familienfunk | Lokale Tests mit mehreren Teilnehmern für verschlüsselte Übertragung, Abbruch, Empfängerwechsel, Neuanmeldung und Widerruf. Veränderte Namen, Kategorien oder Einheiten übernehmen keine alte Einzelfreigabe. Die Funkstrecke war simuliert. |
| Barcode | Beispielnummer im Android-Emulator eingegeben und online über Dorfspy abgefragt. Für 400 g und 539 kcal pro 100 g übernahm der Entwurf 2.156 kcal je Packung. Nach Bestätigung genau einmal auf dem Server gespeichert. Artikel und Barcode blieben für den zweiten Haushalt unsichtbar. Kameraübergabe simuliert. Die optische Erkennung an einem realen Produkt bleibt offen. |
| Offline-Anzeige | In der App zwei Haushalte mit zusammen 30 Litern geprüft. Nach Abschalten von WLAN und Mobilfunk blieben Mengen, Einkaufszusagen und Zeitpunkt des letzten Abgleichs sichtbar. |
| Handbuch | 350 Einträge, 1.050 Schritte, 54 Motive. Suche und Merkliste mit lokalem Datenpaket geprüft. Strukturprüfungen ersetzen keine fachliche Abnahme. |
| Telefonie | WSS-Vermittlung an zwei Testkonten mit Videoannahme und Nur-Ton-Auswahl geprüft. Ein Android-Emulator zeigte das Testbild der Gegenstelle. Diese entschlüsselte 336 Audio- und 96 Videopakete des Emulators. Das prüft den Datenweg. Gesprächsqualität, Bild und Echo im Feld sind offen. |
| Funk | Lokales TCP und fragmentierte Testübertragungen mit Schlüsselaustausch geprüft. Offene Feldtests siehe [Funkprobe](funkpruefung.md) und [Anrufe](anrufe.md). |

Vor einem regulären Betrieb fehlen unter anderem reale Geräte- und Ausfalltests, unabhängige Sicherheits- und Inhaltsprüfung, Release-Signatur, vollständige Betreiberangaben und ein geprüftes externes Wiederherstellungsverfahren.

---

# RESCUE27 · Abnahme vom 15. Dezember 2026

**Nur lokale Demo.** Die Flutter-App hat die Version 2.0.0, Build 20. Die ältere Vorrats-App bleibt als eigenes Android-Projekt erhalten. Im neuen Projekt laufen Geräteverleih und Rollenübung mit lokalen Beispieldaten. Jede Installation erzeugt eigene Schlüssel für den Funk. Konten, Rollen und Verleihdaten der Demo werden nicht zwischen Handys synchronisiert.

## Erledigte Etappen

- [x] Bestand und Entwicklungsumgebung aufgenommen. Flutter 3.47.7, Dart 3.13.5, Android SDK 36, Java 17 unter Linux.
- [x] Geräte, Freundeskreis, Verleih, Druckvorlagen und QR-Zuordnung.
- [x] Signierte Nachrichten, zeitversetzte Weitergabe und Rückquittungen im Softwareversuch.
- [x] Dorfmodus, freiwillige Hilfszusagen, BBK-Hinweise, Offlinekarte und widerrufbare Standorte.
- [x] Krisenstab mit persönlichen Gerätecodes, Aufgaben, Rollen und Übergaben.
- [x] Lokales Backend mit getrennten Konten, Zugriffsregeln, Teamrollen und Internetbrücke.
- [x] Bereinigtes Quellarchiv einschließlich beider Apps, Backend, Regeln, Indizes und Tests vorbereitet.
- [x] Android-Integration und Abnahme der signierten Testdatei auf einem Emulator.

## Ausgelieferte Android-Demo

| Merkmal | Befund |
| --- | --- |
| APK | `RESCUE27-2.0.0-demo.apk` mit 83.932.531 Bytes |
| App | `org.rescue27.app.demo`, Version `2.0.0-demo`, Versionscode 20 |
| Systeme | Android ab API 26, Ziel-API 36, ARM64, ARMv7 und x86_64 |
| SHA-256 der APK | `c114acbba3c881efc5242f53076bb56920d97078f028f1049241440dabd61aef` |
| Signatur | APK Signature Scheme v2, ein lokales Android-Debugzertifikat mit 2048-Bit-RSA. Die Demo wurde im Release-Modus gebaut. |
| SHA-256 des Zertifikats | `c502e1d41e96ae235998d8e1d43be5e05caa6be20df3d6a80dd7eddfdace56b9` |

`apksigner verify --verbose --print-certs` meldete eine gültige Signatur. `aapt dump badging` bestätigte Kennung, Version und Architekturen. Für jede Architektur sind App und Flutter-Laufzeit enthalten. Die ZIP-Prüfung bestand, die DEX-Datei enthielt keine Registrierung des Integrationstest-Plugins. Offlinekarte, Quellen und beide Schriftschnitte sind in der APK enthalten. Die Kopie im Übergabeverzeichnis wurde byteweise mit dem Build verglichen.

Genau diese Datei wurde auf dem zuvor bereinigten Android-15-Emulator installiert. Die App öffnete die lokale Suche als Alex. Nach dem Wechsel in den Dorfmodus, Abschalten von WLAN und mobilen Daten sowie vollständigem Stoppen und erneutem Starten der App blieb der Dorfmodus erhalten. Die Anzeige lautete „Netz ausgeschaltet“. Der persönliche Übungscode der Leitung öffnete das Lagezentrum. Ohne aktive Ortsfreigaben zeigte es null Orte. Beim Wechsel in den Hintergrund sperrte es sich. Die Prüfung des Codes dauerte auf dem Emulator mehrere Sekunden.

Für Demo-Updates die Testkennung und denselben geschützten Schlüssel weiterverwenden und den Versionscode erhöhen. Der Schlüssel ist nicht im ZIP enthalten. Ein anderer Schlüssel erfordert eine neue Installation und kann zum Verlust lokaler Daten führen. Für Produktion sind eine eigene Signierung und eine eigene Kennung vorgesehen.

Bei der ersten erneuten Codeeingabe endete der Emulator vor der Bildschirmkontrolle. Nach dem vollständigen Neustart desselben virtuellen Geräts blieb der manuell gewählte Dorfmodus erhalten. Die Leitung war gesperrt. Der zuvor eingerichtete persönliche Code öffnete das Lagezentrum auch offline wieder. Die auf Android installierte `base.apk` hatte dieselbe SHA-256-Prüfsumme wie die übergebene APK.

Ohne erteilte Standortberechtigung zeigte „Freunde → Karte und Liste“ die mitgelieferte Karte. Unter „Treffpunkt oder Position teilen“ war zunächst der Treffpunkt gewählt. Nach Auswahl von „Genaue Position“ und „Bis auf Widerruf“ waren die Optionen für den Sperrbildschirm und für die Lageansicht ausgeschaltet. Ohne bestätigten Empfänger war der Versand gesperrt. Es wurde kein echter Standort versendet. Die Wirkung einer erteilten Freigabe wurde zwischen simulierten Teilnehmern geprüft.

## Prüfungen

| Bereich | Ergebnis | Umfang und Grenze |
| --- | --- | --- |
| Entwicklungsumgebung | `flutter doctor -v` ausgeführt | Lokaler Flutter-Pfad und getrennte Android-SDKs. Warnungen zu Suchpfad, ADB und teilweise unbestätigten Lizenzen. Xcode steht unter Linux nicht zur Verfügung. |
| Flutter-Analyse | Keine Beanstandung | `flutter analyze --no-pub` |
| Flutter-Suite | 60 bestanden | 16 Verleih, 14 Funkprotokoll, 5 autonomes Netz, 10 Standorte und Karte, 6 Team, 8 Dorf und Oberfläche, 1 Gastzugang. Die acht Oberflächen- und Dorfprüfungen liefen nach der letzten Anpassung erneut erfolgreich. |
| Backend | 26 bestanden | [Einzelprotokoll](../backend/TESTS.md) mit Auth, Firestore, Functions, Storage und Hosting in der Firebase Emulator Suite. Kein Produktivzugriff. |
| Build-Werkzeuge | 6 bestanden | Varianten, Konfiguration, Projektzuordnung und Schutz vor unverifizierten Einladungslinks mit Testdaten. |
| Android-Integration | 1 bestanden | Isolierter Android-15-Emulator, API 35, x86_64. Alex sucht die Flex und fragt Ben. Ben bestätigt. Nach erneutem Laden aus dem geschützten Android-Speicher verbucht Ben die Rückgabe. Beide Ansichten sind wieder frei. |
| QR und PDF | Bestanden | Drei A4-Bögen mit je zwei gleichen Modellen, mit Poppler bei 180 dpi gerendert. ZXing-C++ las alle sechs QR-Codes und ordnete sie den erwarteten Geräten zu. Nachdruck stabil, beim Ersetzen änderte sich nur der erste Code. Auch ein gerenderter persönlicher Dorfcode war lesbar. Keine Messung per Kamera oder Papier. |
| Softwareübung | Bestanden | Sechs fiktive Instanzen mit eigenen Schlüsseln. Getrennte Gruppen, Wiederkontakt, selektive Freigabe und Rücknahme. Lokale TCP-Verbindungen und simulierte Bluetooth-Segmente. Die IP-Brücke lief mit einem simulierten Transport. |
| Akku und Hintergrund | Teilprüfung | Sparintervalle, Reserve, sichtbare Freigabe und Stoppen per Mitteilung sind in der Logik geprüft. Physische Laufzeit, Zustellquoten, Verzögerungen und Verhalten bei gesperrtem Display fehlen. |

Die Ausführungen sind getrennt zu bewerten. Eine im Emulator bestätigte Berechtigung belegt keine Funkreichweite. Eine geprüfte Empfangsquittung belegt keine Übernahme eines Hilfeauftrags.

Der abgeschlossene Gerätetest meldete beim Aufräumen die fehlende Basispaketkennung. Installiert war nur die Testkennung mit dem Zusatz `.demo`. Diese wurde auf dem isolierten Testgerät erfolgreich entfernt. Ein Release-Versuch mit `--no-pub` übernahm die Testregistrierung und brach beim Java-Compiler ab. Der reguläre Flutter-Build regeneriert die Pluginliste ohne das Testmodul.

## Noch ausstehende Praxisprüfungen

| Thema | Grund | Kleinster nächster Schritt |
| --- | --- | --- |
| Bluetooth LE, lokales WLAN, Wi-Fi Aware, Hotspot und Neustart | Keine zwei physischen Android-Handys verfügbar | Dieselbe APK auf zwei kompatiblen Handys installieren, offline koppeln und jeden Funkweg einzeln in beide Richtungen prüfen. Erst nahe beieinander, danach an den Fenstern. |
| Weiterleitung ohne direkten Kontakt | Kein drittes physisches Handy verfügbar | Ein ungekoppeltes Handy freiwillig als Kurier aktivieren. A und C zeitlich getrennt mit B verbinden, B neu starten und das Ergebnis bis zur Zielquittung prüfen. |
| Standort und Akkubetrieb | Android-Emulation liefert keine reale Langzeitmessung | Testfreigabe für eine Person bei gesperrtem Display erneuern, aus der Mitteilung stoppen und Ablauf auf dem getrennten Empfänger prüfen. [Messplan](funkpruefung.md) ausfüllen. |
| Papier und Kamera | Kein Drucker und kein Testhandy mit Kamera | Einen A4-Bogen ohne Skalierung drucken und beide Etiketten mit einem berechtigten und einem unberechtigten Konto prüfen. Dorf-QR an einem zweiten Bildschirm testen. |
| Firebase und Internetbrücke | CLI-Anmeldung angestoßen, kein bestätigtes Konto. Für das gewählte Functions- und Storage-Backend ist eine Abrechnung erforderlich. Keine Abrechnung aktiviert. | Für den Test ohne Abrechnung die Emulatoren nutzen. Für Livebetrieb wäre ein separat freigegebenes geeignetes Backend nötig. Danach mit zwei registrierten Clients ausleihen und mit getrennten Brücken die Endquittung prüfen. |
| Starlink und Reichweite | Kein Satellitenzugang oder Feldversuch | Nach Bereitstellung der Brücke zwei getrennte lokale Gruppen über verschiedene Internetzugänge verbinden, davon einen per Starlink. Ein vorhandener Internetzugang belegt keine Ende-zu-Ende-Zustellung. |
| Einladungsdomain und Live-Signatur | Keine verifizierte Domainzuordnung oder Produktionsschlüssel | Domaininhaberschaft und Plattformzuordnung für die tatsächlichen App-Kennungen nachweisen. Erst dann App-Links aktivieren. Den Live-Schlüssel geschützt bereitstellen. |
| iOS | Weder macOS noch autorisierte Apple-Signierung verfügbar | [Buildskript](../mobile/tool/README.md) auf einem Mac zuerst für den Simulator ausführen. Für Installation und Funkprüfung anschließend mit Apple-Team und registriertem iPhone signieren. |
| Einsatzreife | Keine unabhängige Sicherheitsprüfung und kein belastbarer Felddatensatz | Protokoll und Schlüsselverwaltung unabhängig prüfen. Übungen mit mehreren Gerätemodellen und längeren Unterbrechungen durchführen. Für Notfälle weiterhin amtliche Nachrichten und reguläre Notrufwege nutzen. |

## Nachvollziehen

Die [Startanleitung](../README.md) beschreibt den ersten Verleih, das persönliche Koppeln, die Lageansicht sowie den Versuch mit zwei und drei Handys. Unter [Netz](netz.md) stehen Vertraulichkeit, Speichergrenzen und Restrisiken. Die [Entwickleranleitung](../mobile/README.md) enthält die Befehle für die Tests und den Bau der Varianten.
