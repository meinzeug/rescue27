# Wie eine Nachricht durch RESCUE27 reist

Die Vorlage ist [FidoNet Policy 4](https://www.fidonet.ch/f_policy4.htm). Damals konnten getrennte Rechner Post in vereinbarten Zeitfenstern abholen, speichern und an andere Knoten weitergeben. [RFC 9171](https://www.rfc-editor.org/rfc/rfc9171.html) beschreibt heutige Verfahren für unterbrochene Verbindungen. RESCUE27 verwendet ein eigenes App-Protokoll. Es spricht weder die historischen FidoNet-Protokolle noch den Bluetooth-SIG-Mesh-Standard oder das Bundle Protocol.

## Ein Beispiel mit vier Handys

Alex und Carla bestätigen ihre Schlüssel persönlich. Bea und David haben sich freiwillig als Zwischenstationen zur Verfügung gestellt. Sie müssen Alex und Carla nicht kennen. Am Morgen trifft Alex auf Bea. Später trifft Bea auf David und David auf Carla. Carla kann nun lesen, was Alex am Morgen geschrieben hat. Für die signierte Empfangsbestätigung braucht es wieder einen Weg, gegebenenfalls über andere Teilnehmer.

| Anzeige | Was nachgewiesen ist |
| --- | --- |
| Netz ausgeschaltet | Keine lokale Suche aktiviert |
| Offline – suche Verbindung | Die App sucht im Nahbereich. Daraus folgt keine amtliche Gefahrenlage. |
| Netz verbunden | Ein zweites Gerät hat mit dem App-Protokoll geantwortet. Es kann ein unbekanntes Zwischenhandy sein. |
| Wartet auf Verbindung | Lokale Kopie verschlüsselt gespeichert |
| Unterwegs | Ein Transport hat die Übernahme bestätigt. Das Ziel hat noch keine geprüfte Quittung geschickt. |
| Zugestellt | Das Ziel hat den Empfang dieser konkreten Kopie kryptografisch bestätigt. Eine Zusage zur Hilfe ist ein eigener Vorgang. |
| Nicht versendet / Zustellung unklar | Die Frist ist abgelaufen. Bei „unklar“ könnte der Hinweg funktioniert haben. |

Bei einer Übernahme durch ein fremdes Gerät ist dessen Angabe zum Speichern nicht unabhängig beweisbar. Fremde können Nachrichten verlieren, zurückhalten oder löschen. Das Original bleibt beim Sender bis zur Zielquittung, zum Ablauf oder zur Ersetzung. Eine zweite verschlüsselte Kopie auf einem Zwischenhandy ist kein wiederherstellbares Vollbackup. Ein verlorener Geräteschlüssel lässt sich aus diesen Kopien nicht rekonstruieren.

## Wege und Grenzen

1. Ist das bestätigte Ziel direkt erreichbar, geht seine Kopie bevorzugt über lokales WLAN, bei unterstützten Android-Handys über Wi-Fi Aware oder über Bluetooth LE. Für einen direkten Weg über einen Router müssen die Geräte voneinander erreichbar sein. Betriebssystem, Störungen, Wände und Akkuzustand bestimmen die Reichweite. [Android beschreibt die Geräteabhängigkeit von Wi-Fi Aware](https://developer.android.com/develop/connectivity/wifi/wifi-aware).
2. Im autonomen Netz handeln benachbarte Geräte flüchtige Sitzungsschlüssel aus. Bei bekannten Kontakten wird die Identität über einen paarweisen Nachweis bestätigt. Ein fremdes Gerät erhält keine Freundschaft und keine Leserechte. Es kann nach eigener Zustimmung zusätzliche verschlossene Umschläge annehmen. Die App fragt zunächst anhand zufälliger Referenzen und paarweiser Prüfdaten ab, welche Kopien fehlen. Direkte Zielkontakte haben Vorrang. Beim Anbieten von Kopien sind am Anfang bis zu zwei Übergaben, ab der zweiten Zwischenstrecke eine weitere Übergabe vorgesehen. Angebote an ein passendes Ziel bleiben möglich.
3. Im autonomen Netz gelten höchstens zwölf Strecken, maximal 128 fremde Umschläge im separaten Zwischenspeicher und höchstens 24 Stunden Aufbewahrung pro Kurier. Pro Minute werden maximal 24 neue fremde Umschläge angenommen. Das ältere, nur unter bestätigten Nachbarn zugelassene Verfahren hat vier Strecken. Die Gerätesuche über vier Freundschaftsgrade ist davon unabhängig. Die Höchstwerte im offenen Netz sind lokale Regeln. Fremde Software kann Regeln verletzen und Verbindungen stören.
4. Eine freiwillige Internetbrücke in der konfigurierten Onlineversion kann verschlossene Kopien in ein zeitlich begrenztes Postfach übertragen. Eine andere Brücke kann passende Kopien für ein gerade verbundenes Ziel abholen. Das Handy nutzt die vorhandene IP-Verbindung, etwa ein mit [Starlink](https://starlink.com/public-files/installation_guide_router_mini_de-DE.pdf) versorgtes WLAN. RESCUE27 stellt selbst keinen Satellitendienst bereit. Der Brückenserver erfordert separat eingerichtete Firebase-Dienste. Die lokale Demo führt keine Cloudzugriffe aus. „Offline testen“ und die zugehörigen Quittungen sind auch in der Onlineversion vom Internettransport ausgeschlossen.
5. Mit frischer Freigabe und Netzstrom kann ein Standort als stärkerer Kurier arbeiten. „Häufiger weiterleiten“ reduziert das Intervall beim Laden auf fünf Sekunden. Normal sind 15, beim Energiesparen 45 Sekunden. Unter der eigenen Akkureserve pausiert der Funk ohne externe Versorgung. Bei einem Stromausfall gibt es weder eine garantierte Laufzeit noch einen gesicherten Hintergrundbetrieb.

## Schutz und Restrisiken

Die Endgeräte kombinieren signierte Identitätskarten und Pakete mit Ed25519, paarweisen X25519-Schlüsseln und authentifizierten NaCl-Boxen über PineNaCl. Das offene Kurierformat verpackt auch die sichtbaren Adressfelder und die Signatur ein zweites Mal. Eingehende Daten gelten erst nach Prüfung des Zielschlüssels, der Signatur, der Zeitgrenzen und des Versionsstandes. Weder die Übernahme durch einen Server noch ein Zwischenhandy kann eine gültige Endquittung ersetzen. Für Konten mit mehreren Geräten gibt es getrennte öffentliche Karten und einzeln verschlüsselte Kopien.

Zufällige Referenzen verhindern keine Verkehrsanalyse. Funkteilnehmer können Begegnungen, Zeit, Umfang und eine erneut auftauchende Kopie erkennen. Eine Brücke sieht kurzlebige, richtungsabhängige Tageskennungen und kann damit weitere verschlossene Kopien desselben Zeitraums abrufen. Der Onlinedienst kennt die anfragenden Konten und kann Verbindungsmetadaten sehen. Ohne Kontrolle aller Geräte ist keine globale Löschung bereits verteilter Kopien möglich. Eine erneute Freigabe ersetzt die frühere Fassung auf den Endgeräten, sobald sie dort eintrifft. Empfänger können gelesene Informationen behalten.

Das Protokoll wurde in Software geprüft. Eine unabhängige kryptografische Prüfung, eine Überlastungsprüfung im Feld und der Betrieb als weltumspannendes Netz stehen aus. Die Reichweite endet dort, wo innerhalb der Gültigkeitsdauer kein weiterer Weg entsteht. Die App ist kein Ersatz für amtliche Kommunikation und Notrufe.
