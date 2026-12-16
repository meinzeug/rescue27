# Telefonieren mit RESCUE27

Auf beiden Android-Handys die App öffnen und im Vordergrund lassen. Das Telefonhörersymbol oben öffnet die Kontakte für Anrufe. In einer akuten Notlage den regulären Notruf verwenden. Die App verbindet keine Telefonnummern oder Leitstellen.

## Mit Internet

1. Zwei verschiedene Konten in der Variante **dorf** anmelden. Wer noch keinen Zugang hat, kann ihn in der App oder auf [rescue.dorfspy.de](https://rescue.dorfspy.de) erstellen. Das Dashboard verwaltet den Freundeskreis. Die Telefonie selbst läuft in der Android-App.
2. Unter **Freunde** die Einladung einer Person annehmen. Ausschließlich direkt bestätigte Freunde dürfen ein Gespräch aufbauen. Eine Verleihfreigabe über Freunde zweiten Grades reicht dafür nicht.
3. Über den Hörer die Person wählen. **Anrufen** überträgt Sprache. **Videoanruf** bietet zusätzlich die Frontkamera an. Der Empfänger kann auch bei einem Videoanruf **Nur Ton** wählen. Dann werden auf beiden Seiten keine Bilder übertragen.
4. Bei Annahme fragt Android bei Bedarf nach der Mikrofonfreigabe. Die Kamera wird nur für einen beidseitig gewählten Videoanruf angefragt. Verweigerter Kamerazugriff lässt die Sprache weiterlaufen. Die Freigabe lässt sich später in den Android-Einstellungen ändern.
5. Über die Bedienelemente Mikrofon stummschalten, Lautsprecher wählen, Kamera ausschalten oder auflegen. Der Prüfcode beider Handys muss übereinstimmen. Für sensible Gespräche diesen auf einem unabhängigen, vertrauenswürdigen Weg vergleichen. Bei Abweichung sofort auflegen.

Die zuletzt verbundene Android-App eines Kontos empfängt eingehende Anrufe. Ein anderes Gerät kann sich mit „Neu verbinden“ wieder anmelden. Der Browser besetzt keinen Telefonieplatz. Bei einem Wechsel des Netzes kann das Gespräch abbrechen. Für einen anderen Verbindungsweg erneut wählen.

## Ohne Internet

1. Im Dorfmodus vor Ort die persönlichen QR-Codes austauschen und den Prüfcode abgleichen. Konto-Freundschaft und lokale Gerätebestätigung sind getrennte Freigaben.
2. Auf beiden Handys die lokale Vernetzung aktivieren und die angeforderten Android-Funkberechtigungen prüfen. Für WLAN beide Geräte ins gleiche lokale Netz bringen. Das kann auch ein erreichbarer Hotspot ohne Internet sein, sofern er Verbindungen der Teilnehmer untereinander erlaubt.
3. Im Bereich **Direkt in der Nähe** den angezeigten Funkweg beachten. Direktes WLAN mit TCP unterstützt Sprache und Video. Bluetooth Low Energy und Wi-Fi Aware übertragen nur Sprache, soweit der Durchsatz genügt. Die aktuelle Wi-Fi-Aware-Implementierung verwendet den kleinen Entdeckungskanal.
4. Fehlt der direkte Weg, eine verschlüsselte Nachricht an den bestätigten Kontakt schreiben. Empfangsquittung und tatsächliche Bereitschaft zur Hilfe getrennt prüfen.

Es gibt keine garantierte Reichweite oder Verbindungsqualität. Für ein Live-Gespräch müssen beide Endgeräte gleichzeitig erreichbar bleiben. Bildschirm sperren, App wechseln oder eine Android-Unterbrechung kann das Gespräch beenden. Video braucht deutlich mehr Daten und Strom als Sprache.

## Übertragung und Vertrauensgrenzen

Im Internet öffnet die App eine TLS-gesicherte WebSocket-Verbindung zum eigenen Dienst unter `/api/calls`. Der Server prüft Sitzung und Freundschaft vor dem Klingeln und erneut im Gespräch. Er kann die beteiligten Konten, Zeit und Volumen erkennen. Der lokale Kanal authentifiziert die Geräte mit den zuvor bestätigten Schlüsseln. Kein Anruf gelangt in die Warteschlange für zeitversetzte Nachrichten.

Pro Gespräch erzeugt jedes Handy ein neues X25519-Schlüsselpaar. Der ausgetauschte Schlüssel, die Gesprächs-ID, die Richtung und der ausgehandelte Videomodus binden die abgeleiteten Schlüssel an dieses Gespräch. Für Medienpakete wird XSalsa20-Poly1305 mit separaten Richtungsschlüsseln und monotonen Zählern verwendet. Veränderte, wiederholte oder verspätete Pakete desselben Medientyps werden verworfen. Die Schlüsselvermittlung im Internet beruht auf dem angemeldeten Server. Ein unabhängiger Vergleich des achtstelligen Codes hilft, einen Austausch der Schlüssel zu erkennen. Das Verfahren ist bislang nicht unabhängig sicherheitsgeprüft.

Sprache wird in eigenständig dekodierbaren 40-ms-Blöcken mit IMA ADPCM bei 8 kHz mono übertragen. Ein verschlüsselter Block hat 205 Byte vor dem Transportprotokoll. Die Kamera sendet kleine einzelne JPEG-Bilder bis 32 KiB. Langsame Verbindungen können Bilder verlieren. Es gibt keine Aufzeichnungsfunktion, kein Anrufarchiv, keine automatische Gesprächsübergabe und keine Hintergrundzustellung per Push. Das Gegenüber könnte außerhalb der App aufzeichnen.

## Vor einer Übung auf echten Handys

- Zwei getrennte Konten verbinden. Annehmen, Ablehnen, Nur Ton, Stummschalten und Abbruch auf beiden Seiten prüfen. Keine echten personenbezogenen Einsatzdaten verwenden.
- Mikrofon und Kamera einzeln verweigern. Die Android-Anzeigen für Mikrofon und Kamera müssen nach Auflegen und Hintergrundwechsel erlöschen.
- Den Vergleich ohne SIM und ohne Internet im gemeinsamen WLAN wiederholen. Danach WLAN abschalten und die Verständlichkeit über Bluetooth in beiden Richtungen prüfen.
- Vier Punkte protokollieren – Telefontyp und Android-Version, tatsächlicher Funkweg, Verständlichkeit beider Richtungen und Abbruchverhalten. Erst nach dieser Prüfung das Gerät für eine Übung einplanen.
