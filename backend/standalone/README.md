# RESCUE27 2.7.0 selbst betreiben

Der Standarddienst verbindet das Web-Dashboard und die Android-Variante `dorf`. Ein einzelner Node-Prozess bedient HTTP und WebSockets auf dem lokalen IPv4-Loopback-Port `18427`. Caddy übernimmt HTTPS und WSS. Beide SQLite-Datenbanken liegen auf dem lokalen Datenträger. Die [optionale Firebase-Variante](../README.md) hat eigene Konten und einen getrennten Datenbestand.

## Voraussetzungen

- Linux mit systemd, Caddy, Bash und Node.js 22 ab 22.16.0 mit npm und `node:sqlite`. Node 22 kann beim Start einen Hinweis zum experimentellen SQLite-Modul ausgeben.
- Die [systemd-Unit](deploy/rescue27.service) erwartet Node unter `/usr/local/bin/node`. Den Pfad und die Version vor der Installation prüfen. Bei einem anderen Installationsort die Unit anpassen. Ein Node-Binary im privaten Home-Verzeichnis ist durch `ProtectHome=yes` für den Dienst unzugänglich.
- Die [Caddy-Konfiguration](deploy/rescue27.caddy) verwendet `rescue.dorfspy.de`. Für diesen Namen müssen DNS und die Erreichbarkeit von Caddy auf den öffentlichen Ports 80 und 443 stimmen. Port 18427 bleibt lokal. Bei einem anderen Hostnamen müssen auch die feste Web-Origin in `server.js` und die Zieladresse im Android-Client zusammenpassen.
- Auf dem Datenlaufwerk deutlich mehr als 2 GiB frei halten. Bei höchstens 2 GiB freiem Speicher lehnt der Dienst Registrierungen und viele Schreibvorgänge mit HTTP 503 ab. Auch Protokolle, Sicherungen und SQLite-Begleitdateien brauchen Platz.

## Vor dem Ausliefern prüfen

Aus dem vollständigen Quellbaum auf einem Testsystem ausführen. Die Tests starten eigene lokale Server und verwenden temporäre Datenbanken. Für die Standardeinstellung bleibt `RESCUE27_SMOKE_URL` ungesetzt.

```bash
cd backend/standalone
npm ci --include=optional --ignore-scripts --no-audit --no-fund
npm test
node ../test/selfhost.test.js
env -u RESCUE27_SMOKE_URL node smoke.js
env -u RESCUE27_SMOKE_URL node call-smoke.js
```

`npm test` prüft die HTTP-Schnittstelle und die Anrufvermittlung einschließlich der echten Klingelzeit von 30 Sekunden. Außerdem prüft es Familienfreigaben, Kontolöschung und die Produktsuche. Die Produkttests simulieren die Antworten der externen Kataloge. Der SQLite-Test prüft unter anderem konkurrierende Ausleihen, Fotos, Berechtigungen und die Fortsetzung einer unterbrochenen Löschung. Bei einem langsamen Testdatenträger kann ein ausreichend großes flüchtiges Verzeichnis wie `TMPDIR=/dev/shm` die Tests beschleunigen.

## Paket mit den benötigten Dateien bauen

Die folgenden Bash-Befehle beginnen im Projektstamm. Die Verzeichnisstruktur ist wichtig. Die Bestandsprüfung lädt das Modell, die Vorratsplanung und die Rezepte aus den gemeinsam genutzten App-Dateien. Der Webserver veröffentlicht davon nur `model.js`, `bbk-data.js` und `supplies.js`. Für das Webhandbuch sind außerdem genau die sechs gemeinsamen Handbuchdateien und die sechs bebilderten Tafeln freigegeben.

```bash
set -euo pipefail
tar -czf rescue27-2.7.0.tar.gz \
  backend/standalone/{server.js,google.js,download.js,stock.js,calls.js,family.js,products.js,energy.js,energy-sources.js,energy-gas.js,package.json,package-lock.json} \
  backend/standalone/deploy/{rescue27.service,rescue27.caddy} \
  backend/functions/{account,bridge,catalog,lending,mail,runtime,selfhost,service,shared,social,sqlite-store,team,transport}.js \
  backend/dashboard/{index.html,datenschutz.html,dashboard.css,navigation.css,stock-links.css,access.css,datenschutz.css,energy.css,handbook.css,icon.svg,manrope.woff2,pantry.webp} \
  backend/dashboard/{app,access,bbk,energy,family,family-model,handbook,icons,lending,pantry,team,ui}.js \
  backend/dashboard/{LICENSE-Lucide,LICENSE-Manrope}.txt \
  mobile/assets/pantry/{model,recipes,supplies,bbk-data}.js \
  mobile/assets/handbook/{wohnung,haus,wildnis,vorsorge,touren,kueche}.json \
  mobile/assets/fieldart/tafel{1,2,3,4,5,6}.webp
sha256sum rescue27-2.7.0.tar.gz
```

Das Paket enthält weder Laufzeitdaten noch Zugangsdaten, Tests, lokale `node_modules` oder die Firebase-Einstiegsdatei. Die Prüfsumme über einen vertrauenswürdigen Weg mit der Datei am Ziel vergleichen. Bei Änderungen am Dashboard oder an Modulimporten die Dateiliste erneut prüfen.

## Google und Android-Download

Bei der [Google Auth Platform](https://console.cloud.google.com/auth/overview) im selben Projekt zwei OAuth-Clients anlegen. Der Webclient bekommt als autorisierte JavaScript-Quelle ausschließlich `https://rescue.dorfspy.de`. Der [Web-Button](https://developers.google.com/identity/gsi/web/guides/get-google-api-clientid) verwendet den JavaScript-Callback. Eine Umleitungs-URL und ein Clientgeheimnis werden dafür nicht benötigt. Der Android-Client ist an `org.rescue27.app.dorf` und den SHA-1-Fingerabdruck aus `apksigner verify --print-certs rescue27.apk` gebunden. Bei einem Wechsel des Signierschlüssels die Clientregistrierung prüfen.

Die Unit liest optional `/etc/rescue27/google.conf` (root, 0600). In zwei separaten Zeilen die öffentlichen IDs als `RESCUE27_GOOGLE_WEB_CLIENT_ID=…` und `RESCUE27_GOOGLE_ANDROID_CLIENT_ID=…` eintragen. Ohne Web-ID bleibt Google deaktiviert. Android holt die Web-ID als Ziel des ID-Tokens von `GET /api/auth/google/config`. Es gibt keine zusätzlichen Google-API-Berechtigungen.

`POST /api/auth/google/challenge` vergibt eine einmalige, fünf Minuten gültige Nonce. Der Browser erhält zusätzlich ein geschütztes Bindungscookie. `POST /api/auth/google` prüft das [Google-ID-Token](https://developers.google.com/identity/gsi/web/guides/verify-google-id-token) mit den öffentlichen Google-Schlüsseln und der Nonce. In der Kontodatenbank bleibt nur ein Hash der Google-Kennung als Zuordnung. Ein Serverneustart verwirft angefangene Anmeldungen, vorhandene Sitzungen bleiben erhalten. Für die Kontolöschung zusätzlich eine neue Challenge mit `{"purpose":"delete"}` in derselben Sitzung anfordern und den Nachweis an `/api/delete` senden. Keine Anmeldedaten oder Anfrageinhalte protokollieren.

Vor dem Aktivieren der Version die geprüfte APK und die Prüfsumme im echten Unterordner `download` des Releaseverzeichnisses ablegen, außerhalb von `backend/dashboard`. Nach dem Kopieren prüfen, dass beide Dateien regulär, für den Dienst lesbar und nur von root schreibbar sind. Ohne diese Dateien liefern die öffentlichen Downloadpfade HTTP 404. Beispiel nach dem Erstellen von `$release` aus dem Projektstamm auf einem Build- und Zielsystem mit Zugriff auf das signierte Artefakt.

```bash
sudo install -d -m 0755 "$release/download"
sudo install -m 0644 dist/RESCUE27-2.7.1-dorf.apk "$release/download/rescue27.apk"
(cd "$release/download" && sha256sum rescue27.apk | sudo tee rescue27.apk.sha256 && sha256sum -c rescue27.apk.sha256)
```

## Installation und Aktualisierung

Auf dem Zielsystem im Verzeichnis des geprüften Archivs als regulärer Installationsnutzer beginnen. npm installiert die gesperrten Versionen von `google-auth-library`, `sharp` und `ws`. Die optionalen plattformspezifischen Pakete werden für die Fotoverarbeitung gebraucht.

```bash
set -euo pipefail
work=$(mktemp -d)
tar -xzf rescue27-2.7.0.tar.gz -C "$work"
(
  cd "$work/backend/standalone"
  npm ci --include=optional --ignore-scripts --no-audit --no-fund
  node -e "require('node:sqlite'); require('sharp'); require('ws'); require('./server')"
)
sudo install -d -m 0755 /opt/rescue27/releases
release=$(sudo mktemp -d /opt/rescue27/releases/2.7.0.XXXXXXXX)
sudo cp -a "$work/." "$release/"
sudo chown -R root:root "$release"
sudo chmod -R a+rX,go-w "$release"
```

Für die Erstinstallation bei fehlendem Dienstkonto einmalig `sudo useradd --system --user-group --home-dir /var/lib/rescue27 --shell /usr/sbin/nologin rescue27` ausführen. Die Unit legt das private Zustandsverzeichnis mit Modus `0700` an. Sie setzt `UMask=0077`, `RESCUE27_SELFHOST=1` und `RESCUE27_DATA_DIR=/var/lib/rescue27`. Anwendungscode und Daten bleiben getrennt.

Bei einem Update zuerst die bisherige Version mit `readlink -f /opt/rescue27/current` festhalten, ein Wartungsfenster ankündigen und die [Sicherung](#sicherung-bei-gestopptem-dienst) durchführen. Den Dienst für den Wechsel gestoppt lassen. Ein Neustart trennt laufende Anrufe. Nie zwei Instanzen auf dasselbe Datenverzeichnis ansetzen.

In derselben Bash-Sitzung die vorbereitete Version aktivieren. `current` ist ein symbolischer Link. Ein schon vorhandenes Verzeichnis an dieser Stelle vor dem Wechsel prüfen.

```bash
sudo install -m 0644 "$release/backend/standalone/deploy/rescue27.service" /etc/systemd/system/rescue27.service
sudo ln -s "$release" /opt/rescue27/current.next
sudo mv -Tf /opt/rescue27/current.next /opt/rescue27/current
sudo systemctl daemon-reload
sudo systemctl enable --now rescue27.service
sudo systemctl is-active rescue27.service
curl --ipv4 --fail --silent --show-error --retry 5 --retry-connrefused --retry-delay 1 http://localhost:18427/api/health
```

Für ein Zurücksetzen die vorherige Version und die zugehörige Unit aufbewahren. Vor einem Versionswechsel die Kompatibilität der Datenbanken prüfen. Ein älterer Programmstand allein setzt geänderte Daten nicht zurück.

## Caddy und Erreichbarkeit

Die mitgelieferte Website-Konfiguration einmal in die bestehende Caddy-Konfiguration einbinden. Andere Websites und globale Optionen beibehalten. Im folgenden Beispiel steht im Hauptteil von `/etc/caddy/Caddyfile` außerhalb aller Website-Blöcke genau einmal die Zeile `import /etc/caddy/rescue27.caddy`. Bei einem passenden bestehenden Sammelimport genügt dieser.

```bash
sudo install -m 0644 /opt/rescue27/current/backend/standalone/deploy/rescue27.caddy /etc/caddy/rescue27.caddy
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo systemctl enable --now caddy
sudo systemctl reload caddy
curl --fail --silent --show-error https://rescue.dorfspy.de/api/health
```

Caddy leitet auch WebSocket-Upgrades weiter, begrenzt HTTP-Anfragen auf 4 MB und setzt HSTS für 180 Tage. Der Proxy überschreibt `X-Real-IP` mit der Adresse des unmittelbaren Gegenübers. Ein weiterer vorgeschalteter Proxy kann dadurch viele Personen in dieselbe Anmeldebegrenzung einordnen. Nur ausdrücklich vertrauenswürdige vorgeschaltete Proxys dürfen die ausgewertete Clientadresse vorgeben.

Ein erfolgreicher Gesundheitscheck liefert HTTP 200 und `{"ok":true,"service":"rescue27"}`. Er führt je eine einfache Abfrage über beide Datenbankverbindungen aus. Schreibbarkeit, freien Speicher, Benutzeranmeldung, Medienübertragung und Integrität der Daten prüft er nicht. Bei Fehlern zuerst den lokalen und den öffentlichen Abruf vergleichen. Anschließend `systemctl status rescue27.service`, `journalctl -u rescue27.service -n 50` und `df -h /var/lib/rescue27` prüfen. Keine Passwörter, Cookies, Autorisierungsheader, Nachrichten oder Anrufdaten in Diagnoseprotokolle aufnehmen.

## Anmeldung, Sitzungen und Grenzen

Die Anmeldung verwendet `username` und `password`. Für die Registrierung kommt `name` als Anzeigename hinzu. Nach der Anmeldung ruft der Client `POST /api/rescue` mit einem JSON-Objekt und dem Feld `action` auf. Bei HTTP 401 die Sitzung prüfen und bei Bedarf neu anmelden. HTTP 403 bedeutet fehlende Berechtigung und HTTP 429 eine überschrittene Ratenbegrenzung.

| Bereich | Verhalten im Betrieb |
| --- | --- |
| Registrierung und Anmeldung | `POST /api/register` und `POST /api/login` erwarten JSON und `X-Rescue-Client` mit `app` oder `web`. Nutzernamen haben 3 bis 40 Zeichen, Passwörter 12 bis 128. Der Dienst speichert einen zufälligen Salt und einen scrypt-Prüfwert. Pro Quelladresse sind höchstens acht Registrierungsversuche je Stunde und 18 Anmelde- oder Registrierungsversuche je fünf Minuten vorgesehen. |
| Sitzung | Die App sendet den Bearer-Token im Authorization-Header. Der Browser erhält das Cookie `__Host-rescue27` mit `Secure`, `HttpOnly` und `SameSite=Strict`. Für Web-POSTs gilt die feste Origin. Gespeichert wird der SHA-256-Wert des Sitzungsschlüssels. Pro Konto sind bis zu zwölf Sitzungen mit jeweils höchstens 90 Tagen Laufzeit möglich. |
| Abmeldung und Löschung | `GET /api/session` prüft die Sitzung. `POST /api/logout` beendet die aktuelle Sitzung. `POST /api/delete` verlangt zusätzlich das Passwort oder eine frische Bestätigung desselben Google-Kontos und entfernt das Konto mit seinen Sitzungen. Offene Löschaufträge werden beim Start und alle 15 Minuten erneut bearbeitet. |
| Vorräte und Geräte | Der private Haushaltsstand ist auf 1 MiB begrenzt. Versionskonflikte ergeben HTTP 409. Vor einem erneuten Speichern den aktuellen Stand laden und die Unterschiede klären. Der Server akzeptiert JSON bis 3.200.000 Byte. Gerätefotos dürfen vor der Base64-Kodierung bis 2 MiB und 16 Megapixel haben. |
| Persönliche Nachrichten | Im Postfach liegen verschlüsselte Umschläge mit höchstens sieben Tagen Laufzeit. Abgelaufene Einträge werden beim Lesen ausgeschlossen und stapelweise bereinigt. Haushaltsdaten, Freundschaften, Teamtexte und Gerätefotos sind für den Server lesbar. Datenverzeichnis und Sicherungen entsprechend schützen. |
| Anrufe | `/api/calls` verlangt WSS über den Proxy, den App-Header und einen gültigen Bearer-Token. Cookies, Origin und URL-Parameter sind ausgeschlossen. Nur direkt befreundete, gleichzeitig verbundene Personen können sich anrufen. Die zuletzt aufgebaute Verbindung ersetzt die vorherige desselben Kontos. Nach 30 Sekunden endet ein unbeantworteter Ruf. Video erfordert die Zustimmung beider Seiten. |
| Übertragung | Die Endgeräte verschlüsseln Bild und Ton. Der Dienst vermittelt binäre Pakete von 16 Byte bis 34 KiB und begrenzt je Verbindung auf 100 Pakete und 350 KiB pro Sekunde. Er speichert keine Gesprächsinhalte oder Anrufhistorie. Last und Rückstau können Pakete verwerfen. Ein Gespräch lässt sich nach einer Trennung nur durch einen neuen Anruf fortsetzen. |

Der Dienst ist für einen einzelnen Prozess ausgelegt. Verbindungen, Klingelzustand und Ratenbegrenzungen liegen im Arbeitsspeicher. SQLite-Dateien gehören auf einen lokalen Datenträger. Der Dienst bietet keine automatische Ausfallsicherung, keine Telefonnetzvermittlung und keinen Notruf.

## Familienverbünde über die API

Alle Aktionen verwenden die angemeldete Sitzung und `POST /api/rescue`. Pro Konto ist ein Haushalt in bis zu acht Verbünden möglich. Ein Verbund hat zwölf Plätze einschließlich offener Einladungen. Neue Mitglieder geben zunächst keine Vorratsdaten frei.

| Aktion | Eingabe und Wirkung |
| --- | --- |
| `familyGet`, `familyCreate` | Abruf ohne weitere Felder. Zum Anlegen `name` und das eigene Haushaltslabel `label` mit jeweils 1 bis 40 Zeichen senden. |
| `familyInvite`, `familyRevoke` | Nur der Ersteller kann für die Gruppen-ID `id` einen einmalig sichtbaren, 16-stelligen `code` erzeugen. Er gilt 48 Stunden. Nur sein Hash wird gespeichert. Zurückziehen mit `id` und `inviteId`. |
| `familyPreview`, `familyJoin` | Die Vorschau mit `code` liefert ausschließlich `name`, `ownerLabel` und `expires`. Für den Beitritt zusätzlich `label` angeben. Der erfolgreiche Beitritt verbraucht den Code. |
| `familyShare` | `id` und `categories` ersetzen die Freigabe für heutige und künftige Mitglieder. Mögliche Kategorien sind Wasser, Essen, Ausrüstung und Hygiene. Mit `customIds` bis zu 32 eigene Regalzeilen ausdrücklich auswählen. Ein fehlendes oder leeres `customIds` widerruft alle Einzelartikel. Die beim Öffnen gelesene `pantryVersion` schützt vor gleichzeitigen Änderungen. Bei HTTP 409 die Auswahl erneut prüfen. |
| `familyLabel`, `familyLeave` | Mit `id` und `label` den eigenen Haushalt umbenennen. Mitglieder können mit `id` austreten. |
| `familyRemove`, `familyDelete` | Nur der Ersteller kann mit `id` und `memberId` andere Haushalte entfernen oder mit `id` den Verbund auflösen. |

Außer der Vorschau liefern alle Antworten die aktuellen `groups` mit gruppenlokaler eigener Kennung `me`, `members` und den für den Ersteller sichtbaren `invites`. `summary` ist ohne freigegebenen Vorratsstand `null`. Sonst enthält sie den Speicherzeitpunkt `updatedAt` in Unix-Millisekunden, `people`, das Tagesziel `days`, `liters`, `kcal`, die Katalogmengen `counts`, die Einkaufsvorhaben `pending` und freigegebene Einzelartikel `custom`. Nicht geteilte Liter- oder Energiewerte sind `null`. Offene Einkaufszeilen zählen erst nach ihrer Übernahme ins Regal zum Vorrat.

Einzelartikel zeigen nur Name, Einheit und Gesamtmenge. Umbenennen, Wechsel der Einheit oder Kategorie und Entfernen aus dem Regal beenden die betreffende Freigabe. Liter und Energie eigener Artikel fließen nur bei zusätzlicher Freigabe der passenden Kategorie ein. Gesundheitsartikel, Preise, Lagerorte, Kochdaten und freie Einkaufszeilen bleiben privat. Bereits empfangene Informationen können nach einem Widerruf auf fremden Geräten verbleiben.

Nur der eigene Mitgliedseintrag enthält `customIds` und die zugehörigen `customGrants` mit Kennung, Name, Einheit und Kategorie. Android prüft diese Merkmale auch bei einer Mengenänderung ohne Internet. Fehlen sie im älteren Zwischenspeicher, bleibt der Einzelartikel bis zum aktuellen Abruf von der Funkübertragung ausgeschlossen.

## Öffentliche Energielage

Der Prozess aus `node server.js` lädt beim Start und alle 120 Sekunden die konfigurierten Quellen. Der öffentliche Lesezugriff über `GET /api/energy` liefert die gespeicherte Übersicht. Ein Seitenaufruf löst keinen zusätzlichen Abruf bei den externen Anbietern aus. „Alle Daten aktualisieren“ sendet im angemeldeten Webdashboard `POST /api/energy/refresh` mit leerem JSON-Objekt. Der Dienst fragt alle Quellen gemeinsam ab, teilt bereits laufende Prüfläufe und startet auch bei manuellen Anfragen höchstens einen Prüflauf pro Minute. Liegt der letzte Start weniger als eine Minute zurück, liefert er stattdessen den vorhandenen Prüfstand. `refreshStatus` unterscheidet `performed`, `shared`, `recent` und `unavailable`. Fehler einzelner Quellen lassen deren letzte Werte stehen und markieren sie als veraltet. Der Endpunkt braucht weder Cookie noch Zugangsschlüssel. Die Tests verwenden `createServer({dataDir, energySources})` mit isolierten Daten und simulierten Quellen. Ohne `energySources` bleibt die Fabrik offline.

| Feld | Bedeutung |
| --- | --- |
| `checkedAt`, `intervalSeconds` | Abschluss des letzten Durchlaufs in Unix-Millisekunden und Takt in Sekunden. 0 bedeutet noch kein Durchlauf. |
| `sources[]` | Je Quelle Kennung, Typ, Name, HTTPS-Link, Abdeckung, `lastSuccess` in Unix-Millisekunden, `stale` und `rows`. |
| `rows[]` | Land und Ländercode, Titel, Einordnung und je nach Quelle Link, fachliches Datum, Anzahl ungeplanter Ausfälle oder Speicherfüllstand in Prozent. Ein fehlender Wert ist unbekannt. |

Der Dienst speichert nur den letzten Bericht in `energy_snapshot`. Nach einem Neustart kennzeichnet er die zwischengespeicherten Quellen bis zum nächsten Erfolg als veraltet. Ein fehlgeschlagener Abruf setzt nur die betroffene Quelle auf veraltet. Der Dienst kennzeichnet auch mehr als fünf Minuten zurückliegende erfolgreiche Prüfungen. Zusätzlich haben die Anbieter eigene Zeitstände. Die [Quellenübersicht](../../README.md#energielage) erklärt Reichweite, Urheber und Aktualisierungsrhythmus.

Die Betreiberstatistik zählt ausschließlich ungeplante Unterbrechungen in aktiven, aktuellen und plausiblen Teilnetzen. Sie veröffentlicht keine Einzelstandorte. Ein fehlender oder fehlerhafter Betreiber ist keine Nullmeldung. Die Erkennung von Warntiteln und Pressemitteilungen anhand deutscher Schlüsselwörter kann Einträge übersehen oder zu viel erfassen. Der Gasadapter wertet die veröffentlichte Lagebeschreibung unabhängig von Speicherständen aus. Bei geänderten Formaten zuerst die Originalquelle und das jeweilige Abrufdatum prüfen. Der explizite Integrationstest mit den Gasquellen läuft mit `RESCUE27_GAS_LIVE=1 node --test energy-gas.test.js`.

## BBK-Vorschläge

`/pantry/bbk-data.js` stellt dieselben lokal mitgelieferten Vorschläge wie die Android-App bereit. Für reguläre Katalogartikel wird die bestehende Produktkennung wiederverwendet. Neue individuelle Einkaufseinträge enthalten `bbk`, eine feste Artikelkennung. Die Serverprüfung gleicht Name und Einheit mit dem Katalog ab. Der Kaufabschluss erzeugt daraus editierbare eigene Bestände. Gesundheitsartikel bleiben aus Familienansichten ausgeschlossen. Bei einer Änderung des Katalogs bereits verwendete Kennungen und Einheiten beibehalten oder kontrolliert migrieren.

## Produktsuche über die API

Für den Android-Scanner und das Gastprofil nimmt `POST /api/product` mit `X-Rescue-Client: app` und `Content-Type: application/json` den Inhalt `{"barcode":"3017624010701"}` entgegen. Der Endpunkt benötigt kein Konto und akzeptiert keine Cookies. Er begrenzt Anfragen je IP-Adresse. Das App-Kennzeichen ist öffentlich und kein Berechtigungsnachweis. Der Client überträgt weder das Kamerabild noch das Benutzerprofil. Für angemeldete Clients steht außerdem die Aktion `productLookup` unter `/api/rescue` bereit.

`productLookup` erwartet `barcode` als Zeichenfolge mit 8, 12, 13 oder 14 Ziffern einschließlich gültiger Prüfziffer. Die Antwort enthält `found`, `barcode`, `name`, `brand`, `quantity`, `unit`, `kcal100`, `source` und `url`. Fehlende Angaben bleiben `null`. Die Menge wird in Gramm oder Millilitern angegeben. Nur Lebensmittel können einen Energiewert je 100 g oder 100 ml erhalten. Angaben vor der Übernahme mit der Packung vergleichen.

Von den Nutzereingaben wird nur die Nummer an die [Produkt-API von Open Food Facts](https://openfoodfacts.github.io/documentation/docs/Product-Opener/v2/products/get-product-by-code/) übermittelt. Der externe Dienst sieht die Serveradresse und die öffentliche App-Kennung. Eine [Weiterleitung zu offiziellen Partnerkatalogen](https://openfoodfacts.github.io/openfoodfacts-server/api/tutorials/scanning-cosmetics-pet-food-and-other-products/) ist nur für dieselbe Nummer und bekannte HTTPS-Ziele möglich. Open Beauty Facts, Open Pet Food Facts und Open Products Facts sind experimentell. Ein Treffer ist nicht garantiert.

Der Prozess hält bis zu 512 Ergebnisse einschließlich negativer Treffer für höchstens 24 Stunden im Arbeitsspeicher. Gleichzeitige Suchen nach derselben Nummer teilen einen Abruf. Pro Minute gehen höchstens 15 Anfragen nach außen. Bei HTTP 429 später erneut versuchen. Die [API-Übersicht](https://openfoodfacts.github.io/documentation/docs/Product-Opener/api/) kennzeichnet Version 2 als veraltet. Änderungen an Endpunkten und Limits bei Aktualisierungen prüfen. Die [Nutzungsbedingungen der Datenbank](https://support.openfoodfacts.org/help/en-gb/12-api-data-reuse/94-are-there-conditions-to-use-the-api) nennen die ODbL mit Namensnennung und Weitergabe unter gleichen Bedingungen. Quelle und Produktlink bei der Anzeige beibehalten.

## Sicherung bei gestopptem Dienst

`accounts.sqlite` enthält Konten, Sitzungshashes, Vorräte, Familienverbünde und deren Freigaben. `village.sqlite` enthält unter anderem Profile, Kontakte, Ausleihen, Fotos, Teams, verschlüsselte Umschläge und offene Löschaufträge. Die beiden Dateien bilden zusammen einen Sicherungsstand. Beide verwenden das Write-Ahead Log von SQLite.

Den freien Platz für eine vollständige Kopie prüfen. Die folgenden Befehle in einer administrativen Bash ausführen. Sie stoppen den Dienst und kopieren das gesamte Datenverzeichnis einschließlich vorhandener `-wal`, `-shm` und sonstiger Begleitdateien. Ein Fehler lässt den Dienst zur Prüfung gestoppt.

```bash
set -euo pipefail
umask 077
install -d -m 0700 /var/backups/rescue27
backup=$(mktemp -d "/var/backups/rescue27/$(date -u +%Y%m%dT%H%M%SZ).XXXXXXXX")
systemctl stop rescue27.service
test "$(systemctl show -p ActiveState --value rescue27.service)" = inactive
test -s /var/lib/rescue27/accounts.sqlite
test -s /var/lib/rescue27/village.sqlite
readlink -f /opt/rescue27/current > "$backup/release-path"
cp -a /var/lib/rescue27 "$backup/state"
(
  cd "$backup"
  sha256sum release-path state/* > SHA256SUMS
  sha256sum --check SHA256SUMS
)
printf '%s\n' "$backup"
```

Nach einer reinen Sicherung `systemctl start rescue27.service` ausführen und den Gesundheitscheck wiederholen. Für ein Update mit dem Versionswechsel fortfahren. Das Beispiel erstellt eine lokale Arbeitskopie. Eine verschlüsselte Kopie auf einem getrennten Medium aufbewahren, den Zugriff einschränken und die Aufbewahrungsdauer festlegen. Prüfsummen erkennen Übertragungsfehler. Die Herkunft der Sicherung muss zusätzlich vertrauenswürdig sein.

## Vorsichtige Wiederherstellung

1. Den öffentlichen Zugriff für das Wartungsfenster sperren. Zuerst eine eigene Sicherung des aktuellen Zustands anlegen und den Dienst gestoppt lassen. Die gewünschte ältere Sicherung anhand des Datums und des gespeicherten Versionspfads auswählen.
2. Beide Datenbanken aus demselben geprüften Sicherungsverzeichnis in ein neues, leeres Verzeichnis kopieren. Die folgenden Befehle setzen ein gewöhnliches Verzeichnis unter `/var/lib` voraus. Bei einem separaten Einhängepunkt die Umschaltung mit dem Speicherverwalter planen.
3. In der Kopie die Integrität und Fremdschlüssel prüfen. Das Beispiel löscht ausschließlich die wiederhergestellten Sitzungen in der Arbeitskopie. Damit können vor dem Ausfall abgemeldete Geräte keine alte Sitzung weiterverwenden. Alle Personen müssen sich wieder anmelden.

```bash
set -euo pipefail
umask 077
read -r -p 'Pfad der geprüften Sicherung eingeben ' backup
test "$(systemctl show -p ActiveState --value rescue27.service)" = inactive
(cd "$backup" && sha256sum --check SHA256SUMS)
test -s "$backup/state/accounts.sqlite"
test -s "$backup/state/village.sqlite"
restore=$(mktemp -d /var/lib/rescue27-restore.XXXXXXXX)
cp -a "$backup/state/." "$restore/"
/usr/local/bin/node - "$restore" <<'NODE'
const { DatabaseSync } = require('node:sqlite')
const { join } = require('node:path')
for (const file of ['accounts.sqlite', 'village.sqlite']) {
  const db = new DatabaseSync(join(process.argv[2], file))
  try {
    const rows = db.prepare('PRAGMA integrity_check').all()
    if (rows.length !== 1 || rows[0].integrity_check !== 'ok' ||
        db.prepare('PRAGMA foreign_key_check').get()) throw Error(file)
    if (file === 'accounts.sqlite') db.exec('DELETE FROM sessions')
    else db.prepare('SELECT 1 FROM r27_docs LIMIT 1').get()
  } finally { db.close() }
}
NODE
chown -R rescue27:rescue27 "$restore"
chmod 0700 "$restore"
```

Eine ältere Kopie kann inzwischen gelöschte Konten, frühere Passwörter und widerrufene Freigaben enthalten. Vor der Freigabe mit dem letzten bekannten Stand abgleichen und Löschungen sowie Widerrufe erneut berücksichtigen. Bei ungeklärten Änderungen den öffentlichen Zugriff gesperrt lassen.

Nach erfolgreicher Prüfung in derselben administrativen Bash das bisherige Verzeichnis beiseitelegen und die geprüfte Kopie einsetzen.

```bash
test "$(systemctl show -p ActiveState --value rescue27.service)" = inactive
previous=$(mktemp -d /var/lib/rescue27-previous.XXXXXXXX)
mv /var/lib/rescue27 "$previous/state"
mv "$restore" /var/lib/rescue27
systemctl start rescue27.service
curl --ipv4 --fail --silent --show-error --retry 5 --retry-connrefused --retry-delay 1 http://localhost:18427/api/health
```

Bei einem Fehler den Dienst wieder stoppen, die problematische Kopie getrennt aufbewahren und `$previous/state` als vollständiges Verzeichnis an den ursprünglichen Ort zurückverschieben. Keine einzelnen SQLite-Dateien oder Begleitdateien mischen. Die bisherige Kopie bis zur bestätigten Abnahme behalten und danach gemäß der Aufbewahrungsregel schützen oder entfernen.

## Abnahme auf einem ausdrücklich gewählten Ziel

Die beiden folgenden Befehle laufen vom Testrechner aus dem Verzeichnis `backend/standalone` des Quellbaums. Sie erzeugen **je zwei echte, zufällige Konten** auf dem angegebenen Dienst und versuchen in jedem Fall, sie anschließend zu löschen. Erst bei gewollter Prüfung des angegebenen Systems ausführen. Bei fehlender Löschbestätigung den Vorgang untersuchen, bevor weitere Konten angelegt werden.

```bash
RESCUE27_SMOKE_URL=https://rescue.dorfspy.de node smoke.js
RESCUE27_SMOKE_URL=https://rescue.dorfspy.de node call-smoke.js
```

Der erste Test prüft Freundschaft, Gerätezugriff, Freigabe und Rückgabe. Der zweite testet eine Videoeinladung mit reiner Audioannahme und einen beidseitig angenommenen Videoanruf. Er überträgt Zufallsdaten und prüft die Abmeldung. Für Mikrofon, Kamera, Tonqualität und die Ende-zu-Ende-Verschlüsselung ist zusätzlich eine Prüfung mit zwei Android-Geräten erforderlich.
