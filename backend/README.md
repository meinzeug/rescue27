**Standard für RESCUE27 ist der [Standalone-Dienst mit Node.js und SQLite](standalone/README.md).** Diese Seite beschreibt die optionale Firebase-Variante.

# RESCUE27 – Firebase-Backend

Das Backend läuft in der lokalen Firebase Emulator Suite. Es wurde weder ein Live-Projekt noch Abrechnung aktiviert. Die Abnahmedaten kommen aus dem isolierten Projekt `demo-rescue27`. Die Tests öffnen nur lokale Verbindungen.

## Lokaler Start

Erforderlich sind Node.js 22 mit npm, ein JDK ab 21 und für die Erstinstallation ein Internetzugang. Wenn das System eine ältere Java-Version verwendet, vor dem Start `JAVA_HOME` auf das neuere JDK setzen. Beide npm-Lockdateien sind mitgeliefert.

```bash
cd backend
npm run setup
npm test
npm run emulators
```

Der erste Testlauf lädt die offiziellen Emulatoren. `npm test` startet und beendet eigene Instanzen. `npm run emulators` lässt sie für die mobile Testvariante laufen. Nicht gleichzeitig ausführen. Auth läuft auf 9099, Functions auf 5001, Firestore auf 8080, Storage auf 9199, Hosting auf 5000. Alle Dienste binden an 127.0.0.1. Die Android-Emulatoradresse des Entwicklungsrechners ist üblicherweise 10.0.2.2. Die lokale Flutter-Variante verwendet `--dart-define=LOCAL_BACKEND=true`. Der Modus `DEMO` verwendet kein Firebase.

## Datengrenzen

Die Callable Function `rescue` in `europe-west3` nimmt eine Map mit `action` und den jeweils nötigen Feldern an. Nur `ping` ist öffentlich und verrät keine Nutzerdaten. Alle privaten Aufrufe prüfen das vom Firebase-SDK verifizierte Auth-Token und den aktuellen Kontostatus. Die Regeln verweigern jeden direkten Clientzugriff auf Firestore und Storage. Eigene Fotos gehen als Base64 durch die Function, werden dekodiert, gedreht, auf maximal 1280 Bildpunkte verkleinert und als JPEG ohne Metadaten in einem privaten Objekt gespeichert. Eingangsgrenzen sind 2 MiB und 16 Megapixel. Der autorisierte Abruf liefert Bytes und keine URL.

| Aktionen | Eingabe und Wirkung |
| --- | --- |
| profile, friends | Beim ersten Aufruf legt profile ein Profil an. Optionale Werte sind name, depth, share und relay. Nur unmittelbare Kontakte und eigene Blockierungen sind sichtbar. |
| invite, preview, accept | invite erzeugt zehn zufällige Zeichen für 24 Stunden. Nur der SHA-256-Wert identifiziert den serverseitigen Eintrag. preview prüft den code, accept verbraucht ihn atomar. |
| removeFriend, block, unblock, village | uid bezeichnet die andere Person. village setzt mit enabled die eigene Zustimmung. Nur beidseitige Zustimmung öffnet das Postfach. |
| search, detail, photo, scan | search akzeptiert query, mine und cursor. detail und photo nehmen eine id, scan eine zufällige code-Referenz ohne QR-Präfix. |
| save, remove, replaceCode | Für neue Geräte genügt name. Mit id kann der Eigentümer bearbeiten. Eine leere Zeichenfolge in photo löscht das Foto. Die Entfernung eines verliehenen Geräts behält einen eingeschränkten Rückgabeeintrag. |
| loans, request, withdraw, approve, decline, assign, report, return, resolve | Die Geräte-ID steht in id. Bei Auswahl einer anderen Person steht deren ID in uid. message ist optional. Bei Änderungen opId und version mitschicken. Offlineoperationen erfordern zusätzlich offline=true. |
| registerKey, removeKey, keys | keyId und selbstsignierte öffentliche card stammen vom Endgerät. keys gibt nur die Schlüssel eines beidseitig freigegebenen Dorfkontakts uid zurück. |
| mailSend, mailPull, mailDelete | Nachricht mit uid, id, verschlüsseltem envelope und expires in Unix-Millisekunden. mailPull nimmt die eigene keyId. mailDelete benötigt Absender-uid und id. Keine Serverantwort ersetzt eine signierte Empfangsbestätigung. |
| deleteAccount | Innerhalb von fünf Minuten nach erneuter Anmeldung. Entfernt Verbindungen, Fotos, eigene Geräte, Postfach, Profildaten und das Auth-Konto. Beim früheren Eigentümer bleibt eine mögliche Rückgabe ohne die gelöschte Benutzerkennung sichtbar. |

Die Suche expandiert nur bestätigte, zulässige Wege per Breitensuche. Ein Aufruf betrachtet höchstens 240 erreichbare Profile, bis zu 125 abgefragte Gerätedokumente je Suchseite und liefert bis zu 20 Treffer. Eine begrenzte Suche meldet `incomplete`. Ein vorhandener `cursor` lädt die nächste Seite. Ein Haushalt kann bis zu 150 direkte Kontakte und 12 registrierte Geräte pro Konto verwenden. Die Leihübersicht umfasst höchstens 100 beteiligte Geräteeinträge und meldet eine Überschreitung. Diese Grenzen sind vor einem Rollout in größeren Netzen neu zu prüfen. Bei jedem Aufruf werden die Berechtigungen neu ermittelt.

Die erneute serverseitige Ausführung derselben Ausleihe wird über eine kontogebundene Vorgangsnummer verhindert. Die Transaktion prüft den Versionsstand und das aktuelle Recht auf die Aktion. Bei konkurrierenden Online-Zusagen gewinnt nur eine. Abweichende Offline-Zusagen zum selben Ausgangsstand halten das Gerät gesperrt, bis der Eigentümer entscheidet. Bei Geräten, deren Freigabe erloschen ist, bleibt nur die Rückgabeansicht.

Das Postfach prüft Ed25519-Signaturen und Zielschlüssel. Die verschlüsselten Nutzdaten werden nicht geöffnet. Das Zielgerät prüft und entschlüsselt erneut. Eine widerrufene Mitgliedschaft sperrt auch alte Umschläge bei Wiedereintritt. Anfragen mit abgelaufener Frist werden nicht ausgeliefert. Die Indexkonfiguration enthält zusätzlich TTL-Vorgaben für Ablaufdaten von Umschlägen, Einladungen und Operationen. Die physische Löschung per TTL erfolgt in einem Live-Projekt asynchron und kann Kosten verursachen.

## Hosting und Freigabe

Die mobile Einladungsseite funktioniert ohne Weiterleitung und ohne automatische Annahme. Bis zur Prüfung bleiben die beiden Zuordnungsdateien unter `public/.well-known/` wirkungslos. Das Skript `npm run links` übernimmt geprüfte Werte aus `ANDROID_CERT_SHA256` und/oder `APPLE_TEAM_ID`, optional aus `APP_ID` und `INVITE_DOMAIN`. Es schreibt nur lokale Zuordnungsdateien. Voreinstellungen sind org.rescue27.app und friendshare.org. Nach einer Änderung des Signierzertifikats muss die Zuordnung für die tatsächlich verteilte Variante erneuert werden. Bis zu bestätigtem Domainzugriff und erfolgreicher Plattformprüfung muss `INVITE_DOMAIN_VERIFIED` ausgeschaltet bleiben.

Vor einem künftigen Deployment das autorisierte Projekt und die registrierten App-IDs verifizieren. E-Mail/Passwort für Authentication aktivieren. Einen EU-Standort für Firestore und den Storage-Bucket wählen. Cloud Functions und Cloud Storage erfordern Blaze. Erst nach ausdrücklicher Kostenfreigabe Budgetwarnungen festlegen und die Regeln, Indizes und Functions für das einzeln geprüfte Projekt bereitstellen. Die wichtigsten Kostenfaktoren sind Funktionsaufrufe und Rechenzeit, Datenbanklesevorgänge und Schreibvorgänge einschließlich TTL-Löschungen, Objektablage und Datenübertragung. Budgetwarnungen begrenzen die Ausgaben nicht automatisch. Vor produktiver Nutzung App Check, Missbrauchsgrenzen und Abrufintervalle mit echten Clients prüfen. Kein Skript in diesem Verzeichnis aktiviert Abrechnung, erstellt ein Projekt oder veröffentlicht Inhalte.

- [Firebase Local Emulator Suite](https://firebase.google.com/docs/emulator-suite/install_and_configure)
- [Callable Functions und Token-Verifikation](https://firebase.google.com/docs/functions/callable)
- [Funktionsregionen](https://firebase.google.com/docs/functions/locations)
- [Cloud Storage und Blaze](https://firebase.google.com/docs/storage/faqs-storage-changes-announced-sept-2024)
- [TTL-Löschungen](https://firebase.google.com/docs/firestore/ttl)

## Optionale Internetbrücke

Ein angemeldetes Handy kann mit ausdrücklicher Zustimmung und vorhandener IP-Verbindung verschlüsselte Sendungen anderer Teilnehmer transportieren. Der Zugang kann etwa über einen Starlink-Router laufen. Der Server steuert keine Antenne und stellt keine Internetverbindung her. Er prüft Firebase-Identität, Kontostatus und vorhandenes Profil des anfragenden Handys. Beide Endgeräte prüfen weiterhin Absender, Ziel, Signaturen, Gültigkeit und Empfangsbestätigungen. Ein erfolgreicher Upload belegt keine Zustellung.

- `bridgePut` nimmt `bucket`, `id`, `expires` in Unix-Millisekunden und den JSON-String `parcel` bis 13 KiB entgegen. Im Umschlag stehen ausschließlich `id`, `tag`, `sealed`, `expires`, `bucket` und `hops`. Der Inhalt umfasst maximal 12.288 Zeichen Base64URL ohne Padding. Die ID ist die Base64URL-Kodierung der ersten 16 Bytes des SHA-256 über den UTF-8-Text von `sealed`. Zulässig sind 1 bis 12 Übertragungsschritte und höchstens sieben Tage Restlaufzeit. Pro Tagescode und ID bleibt die erste Kopie unverändert erhalten. Eine andere Route kann keine Felder überschreiben und die Gültigkeit nicht verlängern.
- `bridgePull` fragt 1 bis 25 gezielt angegebene Tagescodes gleichzeitig ab. Pro Seite kommen bis zu 25 gültige Einträge, nach Empfang auf dem Server absteigend geordnet. Der nächste Aufruf mit denselben Codes kann den gelieferten `cursor` übernehmen. Der Server filtert den Ablauf vor der Seitenbegrenzung. Die automatische physische Löschung über [Firestore TTL](https://firebase.google.com/docs/firestore/ttl) kann zeitversetzt erfolgen. Es gibt keine globale Suche, Verteiler- oder Löschfunktion.
- Erfolgreiche Anfragen sind pro angemeldetem Konto auf 90 je Kalenderminute begrenzt. Pro UTC-Tag gelten 2.400 Uploads, 12.000 Abrufe und 64 MiB zurückgegebene Nachrichtendaten. Der Verbrauchszähler enthält weder Tagescodes noch Absender. Die Kontolöschung entfernt den Zähler. Die Transportkopien verfallen unabhängig vom Konto des fremden Relais.

**Vertrauensgrenze** Der abgeleitete 128-Bit-Tagescode ist ein kurzlebiger Abrufschlüssel. Ein beteiligtes Relais kann ihn sehen und mit ihm verschlüsselte Pakete dieser Richtung für diesen Tag erneut laden. Der Server speichert einen Hash des Codes und keine stabilen Absender- oder Empfängerkennungen im Umschlag. Der Dienst verarbeitet die Anmeldung des anfragenden Geräts. Zeitpunkt, IP-Adresse, Größe und wiederkehrende Codes können Rückschlüsse zulassen. Ein böswilliges Relais kann Pakete verzögern oder zurückhalten. Die Inhalts-ID bindet das Chiffrat, authentifiziert aber keine öffentlichen Routingangaben. Diese Prüfungen gehören weiterhin ans Endgerät. Die Kontogrenzen ersetzen keinen Schutz vor massenhaft angelegten Konten oder einen verbindlichen Kostendeckel.

## Private Teams für den Krisenstab

Die Freigabe ist an das angemeldete Konto und die bestätigte Mitgliedschaft gebunden. Ein Konto kann einem Team angehören. Mit `teamCreate` erhält die gründende Person die Leitung ihres eigenen Teams. Es gibt keine globale Verwaltungsrolle. Die Leitung lädt direkte Freunde für 48 Stunden ein und kann Einladungen widerrufen. Nur das adressierte Konto kann mit `teamJoin` eine Einladung annehmen oder per `decline` ablehnen. Bei Entfreundung mit der Leitung oder einer Blockierung zwischen Leitung und Mitglied endet diese Freigabe. Zwischen zwei anderen Mitgliedern gilt die gemeinsam bestätigte Teammitgliedschaft bis zum Austritt oder Ausschluss weiter.

| Rolle | Rechte innerhalb des eigenen Teams |
| --- | --- |
| Leitung | Team verwalten, einladen, Rollen ändern, entfernen, Aufgaben bearbeiten, Journal ergänzen, Team auflösen |
| Koordination | Aufgaben erstellen, zuweisen, bearbeiten und entfernen, Journal ergänzen |
| Lage | Status der eigenen zugeteilten Aufgaben ändern, Journal ergänzen |

`teamGet` liefert die eigene Kennung, das eigene Team oder null, persönliche Einladungen und direkte Freunde. Nur die Leitung erhält die Liste noch ausstehender Einladungen. `teamMember` verwaltet Rollen und entfernt mit `role=remove` Mitglieder oder Einladungen. `teamTask` verlangt bei Änderungen die zuletzt bestätigte Versionsnummer. `teamNote` ergänzt das Journal. Bei `teamLeave` der Leitung oder Löschung ihres Kontos wird das Team mit Aufgaben, Journal und Einladungen aufgelöst. Sonst werden Aufgaben wieder frei und bisherige Journalnamen durch „Ehemaliges Mitglied“ ersetzt. Die letzten 100 Meldungen bleiben mit ihrem Text im Team erhalten. Es gibt bis zu 100 Aufgaben und 30 Teamplätze einschließlich offener Einladungen.

Bei Änderungen sendet die App die zuletzt aufgerufene Teamkennung als `expectedTeam`. Die Function weist verspätete Änderungen nach einem Teamwechsel ab. Eine bereits verarbeitete Vorgangsnummer `opId` führt eine Änderung kein zweites Mal aus.

Teamdaten liegen im zugriffsgeschützten Backend und sind dort lesbar. Keine Standortdaten werden aus dem Mesh übernommen. Freitext wird allen bestätigten Mitgliedern gezeigt und sollte keine vertraulichen Standort- oder Gesundheitsinformationen enthalten. Für die Aktualisierung ist eine Verbindung erforderlich. Das Ende-zu-Ende-verschlüsselte Dorfnetz bleibt hiervon unabhängig.
