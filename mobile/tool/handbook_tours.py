"""Generate offline field exercises with locally verified source metadata.

Run python3 mobile/tool/handbook_tours.py from any directory. Each workshop has
its own exercise set and compatible cases. None describes a specific real-world
route, a current condition or an official instruction from the background source.
"""
import json
import re
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets/handbook/touren.json'
BACKGROUND = json.loads(OUT.with_name('wildnis.json').read_text('utf-8'))['sources']
ART = set(re.findall(r"'([a-z]+)'", (ROOT / 'lib/preparedness/knowledge.dart').read_text('utf-8')
                     .split('const illustrations = [')[1].split('];')[0]))
BACKGROUND['gewitter'] = {
    'name': 'DAV · Unwetter im Gebirge',
    'url': 'https://www.alpenverein.de/artikel/unwetter-im-gebirge_abf33f74-f927-48ab-975d-d297b38332cd',
}
WEATHER = {
    'Nebel im Passbereich': ('nebel', 'eye'),
    'Hitze auf der Hochfläche': ('hitze', 'heat'),
    'Wind an der Küste': ('dav', 'wind'),
    'Regen im Lehmgebiet': ('tritt', 'rain'),
    'Früher Schneefall': ('herbst', 'snow'),
    'Morgenfrost': ('herbst', 'snow'),
    'Hitzetag am See': ('hitze', 'sun'),
    'Wolken an der Aussichtskante': ('nebel', 'eye'),
    'Sturm im Waldgebiet': ('dav', 'wind'),
    'Temperatursturz im Herbst': ('herbst', 'coat'),
    'Starkregen im Bachtal': ('dav', 'flood'),
    'Gewitter am Nachmittag': ('gewitter', 'rain'),
}
SOURCES, CARDS = {}, []


def rows(block):
    return [line.strip().split('|') for line in block.strip().splitlines() if line.strip()]


def lesson(key, topic, source, scenarios, exercises, *, derive=None):
    """Cases use local fields with grammar chosen for that topic, never cross-topic."""
    situations = rows(scenarios)
    drills = rows(exercises)
    assert len(situations) == 12 and len(drills) == 13, (key, len(situations), len(drills))
    for n, case in enumerate(situations, 1):
        label, situation, *values = case
        args = dict(zip('abcdefghij', values))
        if derive:
            args.update(derive(values))
        for i, drill in enumerate(drills, 1):
            title, point, icons, step1, step2, step3, *override = drill
            src = override[0] if override else source
            art = icons.split()
            if key == 'wetter':
                src, illustration = WEATHER[label]
                for pos, step in enumerate((step1, step2, step3)):
                    if '{d}' in step:
                        art[pos] = illustration
            ref = BACKGROUND[src]
            source_id = f'tour_{src}'
            SOURCES[source_id] = {'name': 'Eigene Übung · Hintergrund ' + ref['name'], 'url': ref['url']}
            CARDS.append({
                'id': f'tour-{key}-{n:02d}-{i:02d}', 'topic': topic,
                'title': f'{label} · {title}',
                'tip': (situation + ' ' + point).format(**args),
                'steps': [s.format(**args) for s in (step1, step2, step3)],
                'source': source_id, 'art': art, 'urgent': False,
            })


# a = decision point, b = identifiable feature, c = likely mistake, d = way back
lesson('karte', 'Wegweiser lesen', 'weg', """
Bachgabel|Zwei Fußwege laufen auf verschiedenen Bachseiten.|an der Brücke|das Wehr oberhalb|den Pfad am Gegenufer|zum Mühlenplatz
Waldstern|Vom Platz führen fünf Wege fast im gleichen Winkel weg.|am Waldstern|die markierte Forsthütte|die breite Holzrückegasse|zum Waldparkplatz
Bahndamm|Die Karte zeigt einen Weg parallel zu den Gleisen und eine Unterführung.|vor der Unterführung|den beschilderten Tunnel|den Pfad am Bahndamm|zum Bahnhofsvorplatz
Doppelkehre|Im Hang folgen zwei Kehren kurz aufeinander.|vor der ersten Kehre|die Bank an der zweiten Kehre|den unmarkierten Hangpfad|zum Wanderportal
Mühlenteich|Ein schmaler Damm trennt Teich und Seitenarm.|am Teichzugang|den Aussichtssteg am Nordende|den Betriebsweg auf dem Damm|zum Dorfbrunnen
Panoramahügel|Aussichtsweg und Rundweg tragen dieselbe Farbe.|am Ortsrand|den Turm auf der Kuppe|die Sportplatzrunde|zur Bushaltestelle
Uferpromenade|Unten führt ein Fußweg am Wasser entlang, oben verläuft ein Radweg.|am Uferzugang|die Treppe zum Fährhaus|den oberen Radweg|zum Markt
Streuobstwiese|Wiesenwege laufen zwischen langen Baumreihen parallel.|am Lehrpfadtor|die Infotafel an der Hecke|die Zufahrt zum Privatgarten|zum Hofladen
Steinbruchrand|Ein alter Wirtschaftsweg ist im Kartenbild noch zu sehen.|am Wegweiser vor dem Gelände|die öffentliche Aussichtsplattform|die gesperrte Werkszufahrt|zur Wegekreuzung im Ort
Ortsdurchgang|Die Beschilderung wechselt auf dem Dorfplatz die Straßenseite.|vor dem Rathaus|die Kirche hinter dem Platz|die gleichnamige Seitenstraße|zur Dorfschule
Kanalbogen|Ein Schleusenkanal und der alte Flussarm knicken in verschiedene Richtungen ab.|an der Wegegabel|die öffentliche Fußgängerbrücke|den gesperrten Betriebssteg|zum Hafenplatz
Heiderunde|Mehrere trockene Sandwege bilden ein enges Wegenetz.|am Eingang zur Heide|den Aussichtshügel am Rundweg|die unmarkierte Spur durch die Heide|zum Besucherhaus
""", """
Erste Orientierung|Beginne mit zwei festen Punkten.|map eye compass|Bestimme {a} auf dem Kartenausschnitt die eigene Position.|Suche {b} auf Papier und im Gelände.|Drehe die Karte so, dass die Richtung zurück {d} stimmt.
Falsche Spur erkennen|Ein breiterer Weg kann der falsche sein.|eye map stop|Vergleiche {a} die Zahl der Wege mit der Karte.|Zeige {c} nur auf dem Plan.|Streiche diese Variante und prüfe die Beschilderung in Richtung auf {b}.
Rückweg skizzieren|Die Gegenrichtung sieht oft anders aus.|book map eye|Zeichne {a} eine kleine Wegespinne mit allen Abzweigen.|Kennzeichne die Richtung {d} mit einem Pfeil.|Trage {b} als zweite Orientierungshilfe ein.
Wegzeichen prüfen|Eine einzelne Farbe genügt selten.|eye document check|Lies {a} Zeichen, Ziel und gegebenenfalls Wegnummer ab.|Prüfe, ob die Legende {b} eindeutig bezeichnet.|Erkläre, woran du {c} vom markierten Weg unterscheidest.
Ohne Telefon|Bereite eine kleine Papierkarte vor.|map document check|Falte das Blatt so, dass der Rückweg {d} sichtbar bleibt.|Kreise {b} ein und notiere die passende Kartenlegende.|Zeige {a} ohne Bildschirm, wo der markierte Weg weitergeht.
Standort beschreiben|Übt eine kurze Ortsangabe mit einem Gegenüber.|people phone map|Lass jemanden {a} die Gemeinde und den nächsten Wegweiser nennen.|Ergänze die Richtung {d} und eine grobe Entfernung.|Prüft am Blatt, ob die andere Person auch {b} findet.
Gleiche Karte|Zwei Personen prüfen die Route zunächst unabhängig.|people map check|Bestimmt {a} getrennt den gerade zurückgelegten Weg.|Vergleicht eure Markierung für {b}.|Bei Widerspruch bleibt stehen und prüft den Weg zurück {d}.
Abkürzung ausschließen|Ein kürzerer Kartenstrich kann unpassierbar sein.|map stop leave|Vergleiche {a} markierte Wege und Nebenlinien.|Schließe {c} bei der Planung aus.|Reserviere Zeit für die Rückkehr auf bekanntem Weg {d}.
Abstand schätzen|Diese Übung prüft die Größenordnung einer Distanz.|map tools eye|Zeichne {a} in die Karte eine gerade Linie zurück {d} ein.|Miss an der Maßstabsleiste erst die Luftlinie, dann den Wegverlauf.|Suche nun {b} und schätze auch dafür die Luftlinie.
Ausschnitt wählen|Der Kartenrand darf wichtige Entscheidungen nicht abschneiden.|phone map check|Zoome so weit heraus, dass der Weg {d} noch ins Bild passt.|Prüfe in der Detailansicht die Wegzeichen {a}.|Suche anschließend {b} und speichere auch diesen Bereich offline.|app
Wegverlauf vorhersagen|Sagt vor dem Losgehen voraus, was als Nächstes zu sehen sein sollte.|map eye stop|Zeichne {a} den Verlauf des nächsten markierten Abschnitts nach.|Bestimme, auf welcher Seite du {b} erwartest.|Fehlt der erwartete Abzweig, bleib stehen und prüfe die Richtung {d}.
Karte gegen App|Auch eine gespeicherte Route kann veraltet sein.|phone document stop|Vergleiche den digitalen Verlauf {a} mit dem örtlichen Aushang.|Achte darauf, ob der Vorschlag über {c} führt.|Bei Sperrung verwirf den Vorschlag und prüfe den bekannten Weg {d}.|app
Weg zurück erklären|Eine gute Beschreibung funktioniert auch ohne links und rechts.|people eye map|Erkläre {a} in zwei Sätzen, wie es {d} zurückgeht.|Nenne als zusätzliche Landmarke {b}.|Lass dein Gegenüber auf der Karte zeigen, wie es {c} vermeidet.
""")

# Work backwards from a fictional fixed appointment. All input durations are
# minutes. They include measured walking time, a planned pause and a separate
# safety margin. Don't silently count that margin as available leisure time.
def timing(values):
    _, end, outward, back, pause, reserve = values
    h, m = map(int, end.split(':'))
    out, ret, rest, buf = map(int, [outward, back, pause, reserve])
    deadline = 60 * h + m
    assert 0 < out + ret + rest + buf + 45 < deadline < 1440
    assert min(out, ret, rest, buf) > 0 and buf >= 15
    def at(delta):
        return f'{(deadline-delta)//60:02d}:{(deadline-delta)%60:02d}'
    return dict(start=at(out+ret+rest+buf), turn=at(ret+buf), stop=at(ret+buf+rest),
                safe=at(buf), delay=at(ret+buf+20), slow=at(out+ret+rest+buf+30),
                break2=at(out+ret+rest+buf+15), late=at(out+ret+rest+buf-25),
                changed=at(out+ret+rest+buf+45), meet=at(out+ret+rest+buf+10),
                photo=at(ret+buf+rest+10), short=at(ret+buf+rest+25), total=out+ret+rest+buf,
                arrived=at(buf-15))


lesson('zeit', 'Umkehrzeit rechnen', 'dav', """
Hütte und Talbus|Übung für den Rückweg von der Hütte. Der Bus fährt um {b} Uhr.|an der Hütte|17:20|115|95|30|45
Spaziergang zur Fähre|Die vereinbarte Fähre legt um {b} Uhr ab.|am Leuchtturm|16:40|65|80|20|35
Bergwiese vor der Abholung|Ein Fahrdienst erwartet euch um {b} Uhr im Ort.|auf der Bergwiese|15:15|100|75|25|40
Waldschleife am Nachmittag|Für die Übung sollt ihr um {b} Uhr wieder im Ort sein.|am Waldsee|17:00|70|55|15|35
Turm vor dem Treffpunkt|Die zweite Gruppe wartet um {b} Uhr am Markt.|am Aussichtsturm|14:35|95|80|25|30
Weinberge zur Regionalbahn|Die geplante Bahn fährt um {b} Uhr im Tal ab.|an der Kelter|18:05|130|110|35|55
Früher Herbstabend|Die Gruppe setzt sich für die Rückkehr eine Grenze von {b} Uhr.|am Waldrand|15:40|80|65|30|50
Museum am Rundweg|Ein gebuchter Einlass beginnt um {b} Uhr beim Ausgangspunkt.|am Römerstein|13:50|55|60|20|30
Abstecher vom Zeltplatz|Die Gruppe hat die Rückmeldung am Platz für {b} Uhr vereinbart.|am Stausee|16:25|90|115|30|40
Wiesenweg mit Kindern|Die Eltern wollen um {b} Uhr wieder am Spielplatz sein.|am Tiergehege|14:10|50|70|45|35
Morgenrunde mit Bahn|Die Rückfahrt ist für {b} Uhr geplant.|am Wasserfall|12:45|85|80|15|45
Besucherzentrum am Moor|Das Zentrum schließt für dieses Rechenbeispiel um {b} Uhr.|am Moorsteg|16:30|75|90|20|50
""", """
Spätester Start|Alle Zeitwerte sind fiktiv.|clock people check|Plane {c} Minuten bis zur Pause {a} und {d} Minuten zurück.|Addiere {e} Minuten Pause und {f} Minuten Reserve.|Rechne von {b} Uhr rückwärts. Spätester Start ist {start} Uhr.
Umkehralarm einstellen|Die Pause muss beim Alarm beendet sein.|clock phone leave|Ziehe von {b} Uhr die Reserve von {f} Minuten ab.|Ziehe für den Rückweg nach der Pause {a} weitere {d} Minuten ab.|Setze die späteste Abmarschzeit im Übungsplan auf {turn} Uhr.
Pausenbeginn finden|Ein späterer Start der Pause verschiebt die Grenze nicht.|clock food check|Ziehe {d} Minuten Rückweg und {f} Minuten Puffer von {b} Uhr ab.|Plane {a} eine Pause von {e} Minuten ein.|Kontrolliere dein Ergebnis. Die Pause beginnt spätestens um {stop} Uhr.
Nasser Rückweg|Angenommen, der sichere Rückweg dauert heute 20 Minuten länger.|rain clock leave|Addiere 20 Minuten zu den üblichen {d} Minuten Rückweg.|Ziehe diese Zeit und {f} Minuten Reserve von {b} Uhr ab.|Brecht {a} spätestens um {delay} Uhr zum Rückweg auf. Bei unsicherem Weg entfällt die Tour.
Langsameres Tempo|Die Gruppe braucht auf jedem Wegteil 15 Minuten mehr.|people clock calendar|Rechne mit {c} plus 15 Minuten hin und {d} plus 15 zurück.|Erhalte die {e} Minuten Pause {a} und {f} Minuten Reserve.|Verschiebe den Start von {start} auf spätestens {slow} Uhr.
Zusätzlicher Halt|Eine zweite Rast soll vor dem Ziel Platz finden.|food clock check|Notiere den bereits vollständig kalkulierten Start um {start} Uhr.|Plane zusätzlich 15 Minuten für eine Trinkpause vor dem Halt {a} ein.|Der neue Start liegt bei {break2} Uhr. Behalte {f} Minuten Reserve.
Anreise verspätet|Der Hinweg dauert {c} Minuten.|clock map stop|Statt um {start} Uhr startet ihr erst um {late} Uhr.|Rechne aus, ob der geplante Pausenbeginn {a} um {stop} Uhr noch passt.|Es fehlen 25 Minuten. Wählt ein näheres Ziel, ohne den Puffer anzutasten.
Frühere Rückkehr|Der vereinbarte Endtermin rückt um 45 Minuten vor.|calendar clock people|Notiere die alte Startgrenze {start} Uhr und die Pause {a}.|Verlege den gesamten Ablauf bei gleichem Zeitbedarf 45 Minuten vor.|Meldet der Gruppe die neue Startgrenze {changed} Uhr oder kürzt die Tour.
Treffen vor dem Start|Eine Abfahrtszeit ist noch keine Treffzeit.|bag people clock|Plant für den Ausrüstungscheck vor dem Start um {start} Uhr zehn Minuten ein.|Vereinbart {meet} Uhr zum Treffen und prüft die Rückfahrt um {b} Uhr.|Gebt für den Aufbruch {a} die späteste Zeit {turn} Uhr weiter.
Fotostopp am Ziel|Auch zehn Minuten Fotografieren müssen in die Rechnung.|eye clock check|Notiere die Umkehrzeit {a} um {turn} Uhr.|Rechne {e} Minuten Pause und zehn Minuten Fotografieren zurück.|Kommt dafür bis {photo} Uhr an oder streicht den Fotostopp.
Pausenzeit verlängern|Die Gruppe wünscht sich 25 Minuten länger am Ziel.|people clock food|Übernimm die feste Umkehrzeit von {turn} Uhr.|Addiere zur Pause {a} von {e} Minuten weitere 25 Minuten.|Zielankunft spätestens {short} Uhr. Ohne Zeitgewinn bleibt die Pause wie geplant.
Reserve nachrechnen|Es geht um eine Nachbesprechung, kein schnelleres Gehen.|clock book check|Plane die Rückkehr mit {f} Minuten Reserve vor {b} Uhr, also für {safe} Uhr.|Die Gruppe brauchte nach der Pause {a} 15 Minuten länger und kam um {arrived} Uhr an.|Ziehe 15 von {f} ab. Übernimm die längere Gehzeit in den nächsten Plan.
Zeitbedarf ohne Uhr|Ermittle die gesamte benötigte Zeit in Minuten.|book clock check|Addiere die Wegezeiten von {c} und {d} Minuten.|Ergänze {e} Minuten Pause {a} und {f} Minuten Puffer.|Prüfe die Summe von {total} Minuten am Zeitfenster {start} bis {b} Uhr.
""", derive=timing)

# a = local search target, b = orientation point, c = point outside the centre
lesson('offline', 'Offline-Navigation', 'app', """
Karte am Tunnel|Nach dem Tunnel ist ein Funkloch zu erwarten.|den Tunnelausgang|an der Infotafel vor dem Tunnel|den öffentlichen Talweg
Ausflug zur Ruine|Der Wanderparkplatz hat weder WLAN noch Mobilfunk.|den Zugang zur Burgruine|am Kassenhaus|die Bushaltestelle im Dorf
Zwei Täler|Der Rückweg liegt zum Teil außerhalb der ersten Kartenkachel.|den Übergang zwischen den Tälern|am Wanderportal|den zweiten Talort
Anfahrt per Schiff|Am Anleger führen Wegweiser in mehrere Orte mit ähnlichen Namen.|den richtigen Anleger|am Ticketbüro|den Ersatzhalt an Land
Schutzgebiet am See|Die App zeigt ältere Wege durch inzwischen gesperrtes Gelände.|den offiziellen Uferweg|am Besucherzentrum|die Grenze des Schutzgebiets
Höhenweg ohne Empfang|Die Strecke wechselt mehrfach die Hangseite.|den markierten Abstieg|an der Passhöhe|die Talstation
Großer Stadtwald|Vier Waldzugänge heißen auf dem Handy nur Parkplatz.|den südlichen Eingang|am Wildgehege|die nächste bewohnte Straße
Runde über die Landesgrenze|Die App trennt Regionen in verschiedene Downloads.|den Grenzweg|am öffentlichen Rastplatz|das Wegenetz jenseits der Grenze
Dorf mit zwei Haltestellen|Die spätere Rückfahrt beginnt am anderen Ende des Orts.|den Haltepunkt für die Rückfahrt|am Dorfplatz|den Fußweg zum Bahnhof
Küstenspaziergang|Der Weg an Land knickt vor dem Hafengelände ab.|die erlaubte Promenade|am Hafenmuseum|den öffentlichen Weg ins Ortszentrum
Naturlehrpfad|Die Wegbeschreibung steckt hinter einem QR-Link.|den Anfang der ausgeschilderten Runde|an der Station mit dem QR-Schild|die kurze Rückwegschleife
Hochfläche mit wenigen Wegen|Die Anreise endet auf einer dünn besiedelten Hochfläche.|den ausgeschilderten Rundweg|am alten Zollhaus|den nächstgelegenen Ort
""", """
Download begrenzen|Ein gespeicherter Punkt ersetzt keine Karte.|phone map check|Suche {a}, solange du Internet hast.|Ziehe das Downloadfenster bis über {c} hinaus.|Kontrolliere, ob auch die kleinen Wege {b} erkennbar bleiben.
Flugmodusprobe|Teste nur zu Hause und stelle den Telefonempfang danach wieder her.|phone map check|Schalte für die Probe kurz den Flugmodus ein und öffne {a}.|Zoome auf die Nebenwege {b} und danach auf {c}.|Beende den Flugmodus und lade fehlende Ausschnitte nach.
Nach einem Neustart|Die Startansicht kann einen funktionierenden Download vortäuschen.|phone eye check|Schließe die Karten-App zu Hause vollständig und öffne sie ohne Datenverbindung.|Rufe {a} aus den gespeicherten Inhalten auf.|Prüfe, ob du {c} findest, ohne Ortsnamen im Internet zu suchen.
Zweite Person einweisen|Eine Kopie hilft nur, wenn sie sich öffnen lässt.|people phone map|Lass die zweite Person {a} im eigenen Kartenbestand finden.|Vergleicht den gespeicherten Ausschnitt {b}.|Zeigt unabhängig voneinander {c} und die anschließenden öffentlichen Wege.
Papierreserve|Eine Übersichtsseite und eine Detailseite ergänzen sich.|map document bag|Drucke die Übersicht so, dass sie {c} einschließt.|Ergänze einen größeren Ausschnitt rund um {a}.|Notiere den Standort {b} am Rand und schütze die Blätter vor Nässe.
Standort verweigert|Ein Offlineplan sollte auch ohne Ortungsfreigabe lesbar sein.|eye map compass|Lass die blaue Positionsmarke bei der Übung außer Acht.|Bestimme den Standort {b} über Wege und markante Bauwerke.|Zeige von dort aus {a} und vergleiche die Richtung mit der Papierkarte.|weg
Ortsnamen verwechseln|Ein Suchtreffer kann im falschen Landkreis liegen.|phone document map|Suche {a} zusammen mit dem Namen der Gemeinde.|Vergleiche das Umfeld mit dem Aushang {b}.|Speichere erst nach dem Abgleich auch {c} als Orientierungspunkt.
Sichtbare Kartenebenen|Nicht jede Hintergrundkarte zeigt Fußwege.|phone map eye|Öffne {a} in der für Fußwege geeigneten Kartenansicht.|Blende die geplante Linie kurz aus und suche den Wegverlauf {b}.|Kannst du auch ohne die Linie {c} und die umliegenden Wege erkennen?
Akku sparen|Das Display muss auf vertrauten Abschnitten nicht dauernd leuchten.|battery phone map|Halte die nächsten Entscheidungspunkte bis zum Halt {b} auf Papier fest.|Sperre am Übungsplatz den Bildschirm und beschreibe den Weg bis dorthin.|Öffne zur Kontrolle {a} und prüfe den verbleibenden Akkustand.
Routenänderung notieren|Übt an einem fiktiv gesperrten Abschnitt.|stop map people|Nehmt an, der erste Abzweig {b} sei gesperrt.|Sucht im geladenen Kartenteil nach einem erlaubten Weg rund um {a}.|Besprecht eine sichere Rückkehr und markiert dafür auch {c}.
Alter der Karte|Eine sichtbare Karte kann trotzdem veraltet sein.|calendar document stop|Prüfe, von wann die heruntergeladenen Daten für {a} stammen.|Suche vor Abfahrt nach örtlichen Sperrhinweisen für {c}.|Gib aktuellen Sperrschildern {b} Vorrang vor jeder Route.
Notiz für Außenstehende|Ein App-Link funktioniert beim Gegenüber vielleicht nicht.|document people phone|Beschreibe {a} in Worten, einschließlich Gemeinde und Wegname.|Ergänze den geplanten Halt {b} mit Uhrzeit.|Lass die Vertrauensperson {c} in einer unabhängigen Karte finden.|plan
Zu wenig Speicher|Probe zu Hause, nicht erst beim Aufbruch.|phone check map|Prüfe vor dem Download für {a} die angezeigte Dateigröße.|Teile große Regionen in kleinere Abschnitte mit Überlappung {b}.|Teste, ob auch {c} samt Anschlusswegen ohne Netz verfügbar ist.
""")

# Each check ties a distinct fault mode, use case, inspection and remedy to a
# piece of equipment. Exercises are run at home or at a safe practice site.
lesson('material', 'Materialprobe', 'ruck', """
Regenjacke|Die Jacke soll sich auch bei den ersten Tropfen schnell anziehen lassen.|die Regenjacke|Schließe den Reißverschluss mit aufgesetzter Kapuze.|die klemmende Schließe|eine intakte Ersatzjacke
Kopflampe|Zum Lesen einer Karte in der Dämmerung werden beide Hände gebraucht.|die Stirnlampe|Schalte die Lampe ein und prüfe Licht und Sitz des Bands.|das flackernde Licht|eine funktionierende Ersatzlampe
Trinkflasche|Die volle Flasche wird im Seitenfach getragen.|die Trinkflasche|Drehe die geschlossene Flasche über dem Spülbecken um.|den undichten Deckel|eine dichte Ersatzflasche
Trockenbeutel|Eine trockene Garnitur soll auch nach dem Schauer verfügbar sein.|den Kleiderbeutel|Lege trockenes Papier hinein und besprühe die geschlossene Hülle von außen.|die offene Naht|einen dichten Ersatzbeutel
Kartenhülle|Der Papierplan muss unterwegs lesbar bleiben.|die Kartenhülle|Falte eine Probekarte ein und lies die kleinste Beschriftung ab.|das trübe Sichtfenster|eine durchsichtige Schutzhülle
Ladeakku|Ein mobiler Akku soll zum verwendeten Telefon passen.|die Powerbank|Schließe dein Handy an und kontrolliere das Ladesymbol.|den fehlenden Ladekontakt|eine geprüfte Stromreserve mit passendem Kabel
Warmhalteschicht|Die Pausenkleidung soll auch unter die Wetterschicht passen.|die Wärmejacke|Ziehe sie unter der Regenjacke an und hebe beide Arme.|die zu enge Passform|eine passende warme Schicht
Sonnenhut|Der Hut soll beim Blick nach unten nicht verrutschen.|den Sonnenhut|Setze ihn auf und lies im Stand eine tief gehaltene Karte.|die verrutschende Krempe|einen passend sitzenden Sonnenschutz
Rucksackhülle|Der Wetterschutz soll auch um den fertig gepackten Sack passen.|die Regenhülle|Ziehe sie über den beladenen Rucksack und prüfe alle Ecken.|die zu knapp sitzende Hülle|eine passend große Abdeckung
Handschuhe|Die Finger sollen auch bei einer Pause vor Kälte geschützt sein.|das Handschuhpaar|Ziehe beide Handschuhe an und öffne damit eine Schnalle.|die eingerissene Fingerkuppe|ein unbeschädigtes Paar
Sitzunterlage|Bei längeren Pausen ist der Boden oft noch feucht.|die Sitzmatte|Breite sie auf sauberem Boden aus und prüfe die Unterseite.|die durchgescheuerte Stelle|eine intakte Unterlage
Brillenetui|Die Ersatzbrille soll beim Transport geschützt bleiben.|das Brillenetui|Lege die Brille ein und schließe das Etui ohne Druck.|das lose Scharnier|ein passendes festes Etui
""", """
Funktionsprobe|Prüfe vor dem Packen jedes tatsächlich mitgenommene Teil.|bag hands check|Lege {a} vor dem Start griffbereit hin.|{b}|Prüfe bei Problemen vor dem Packen auch {d}.
Fehler beschreiben|Übt das Erkennen eines Mangels, ohne etwas zu beschädigen.|eye people check|Betrachte {a} sorgfältig und besprich als Beispielfehler {c}.|{b}|Entscheidet, ob das Ergebnis für den vorgesehenen Einsatz ausreicht.
Griff ins richtige Fach|Andere sollen das Stück mit deiner Erlaubnis finden können.|bag people hands|Verstaue {a} ohne lose Schlaufen an der Außenseite.|Beschreibe das Fach, ohne darauf zu zeigen. Lass jemanden das Teil herausholen.|{b}
Probe mit kalten Händen|Simuliere die eingeschränkte Beweglichkeit mit dünnen Handschuhen.|coat bag check|Ziehe die Handschuhe an und nimm {a} aus dem gepackten Rucksack.|{b}|Wähle bei hakeligen Verschlüssen ein leichter zugängliches Fach.
Packreihenfolge|Für einen kurzen Halt sollte kein vollständiges Ausräumen nötig sein.|bag clock hands|Wähle für {a} ein Fach, das sich schnell öffnen lässt.|Stoppe die Zeit bis zur Entnahme und zähle die dafür bewegten Stücke.|{b}
Ersatz vergleichen|Erprobe Ausweichmaterial zu Hause.|eye check bag|Vergleiche {a} mit einer verfügbaren Alternative. Achte besonders auf {c}.|{b}|Wähle nach derselben Prüfung nur ein zuverlässig funktionierendes Exemplar.
Leihgabe zurückgeben|Ein gefundener Mangel gehört zur Rückmeldung.|people hands document|Kontrolliere {a} gemeinsam mit der verleihenden Person.|{b}|Übe eine sachliche Rückmeldung über {c}. Trenne Beobachtung und Vermutung.
Kontrolle nach Regen|Die Probe beginnt nach dem Trocknen gemäß Herstellerangaben.|rain eye check|Nimm {a} nach dem Auspacken aus dem feuchten Gepäck.|Achte beim Prüfen der trockenen Teile auch auf {c}.|{b}
Ausrüstung verteilen|Die Gruppe soll eine Lücke vor Ort bemerken.|people bag check|Lass die zuständige Person {a} aus dem eigenen Gepäck vorzeigen.|{b}|Kläre, wer bei einem Defekt vor dem Start {d} besorgen kann.
Belastung im Gepäck|Druckschäden lassen sich oft durch anderes Packen vermeiden.|bag eye hands|Lege {a} neben die übrige Ausrüstung und suche harte Kanten.|Packe neu, trage den Rucksack eine kurze Proberunde und nimm das Teil heraus.|{b}
Ausfall vor Abfahrt|Entscheidet vor dem Losgehen über fehlenden Schutz.|stop bag calendar|Nehmt für die Übung {c} als bestätigten Defekt an.|Prüft, ob ihr rechtzeitig {d} beschaffen könnt.|Ist der Schutz nötig, startet erst nach einem erfolgreichen Test. {b}
Persönliche Packliste|Ein Häkchen steht für eine erledigte Prüfung.|document hands check|Ergänze die persönliche Packliste um einen Prüfpunkt für {a}.|{b}|Notiere Datum und tatsächliches Ergebnis statt nur „dabei“.
Einweisung zu zweit|Eine Vorführung ist erst mit einer eigenen Probe abgeschlossen.|people eye hands|Erkläre die richtige Handhabung und zeige {a} dabei von allen Seiten.|{b}|Tauscht die Rollen. Fragt nach, wie dein Gegenüber {c} erkennen würde.
""")

# a = agreed safe meeting place, b = proposed extension, c = fallback, d = concern
lesson('gruppe', 'Gruppenentscheidungen', 'reden', """
Zwei Wandertempi|Ein Teil der Gruppe geht deutlich schneller.|am Brunnenplatz|den Umweg über die Kuppe|die kurze Dorfrunde|das Tempo der langsamsten Person
Neue Mitwandernde|Drei Personen kennen den Weg und den Rest der Gruppe noch nicht.|am Bahnhofskiosk|die große Waldschleife|den ausgeschilderten Lehrpfad|die Erfahrung der Neuen
Stiller Widerspruch|Bei der Planung spricht bisher nur eine Person.|am Wanderparkplatz|den Abstecher zum Gipfelkreuz|den Weg zum nahen Aussichtspunkt|die Bedenken der stilleren Mitglieder
Große Fotogruppe|Mehrere Fotostopps haben den Zeitplan verändert.|am Platz vor der Mühle|den Abstecher zum zweiten Fotostandort|den Rückweg durchs Dorf|die verbleibende Zeit für Aufnahmen
Erster Ausflug mit Gepäck|Erstmals tragen alle ihr eigenes Tagesgepäck.|an der ersten Rastbank|die zusätzliche Höhenrunde|den ebenen Uferweg|das Gewicht der Rucksäcke
Weg mit zwei Ausstiegen|Die Tour hat eine kurze und eine lange Variante.|vor dem Besucherhaus|die zweite Tagesetappe|den Rückweg zum ersten Ausstieg|die Kräfte für den Rückweg
Sprachgemisch|Nicht alle verstehen längere Hinweise auf Deutsch.|am Infopavillon|den Weg zum Wasserfall|die kurze beschilderte Schleife|die Verständlichkeit von Wegangaben
Abholung mit Zeitfenster|Die Gruppe muss gemeinsam einen Fahrdienst erreichen.|am Marktbrunnen|den Weg zum Aussichtsturm|die direkte Strecke zur Abholung|die vereinbarte Abholzeit
Ortskundige und Gäste|Einheimische beschreiben die Wege nur mit Spitznamen.|vor dem Gemeindehaus|den nur örtlich bekannten Aussichtspfad|die markierte Ortsrunde|die richtige Bezeichnung der Abzweige
Lange Mittagspause|Nach dem Essen sind sich die Beteiligten über den weiteren Weg uneinig.|am Rastplatz|den Abstecher zum entfernten Tagesziel|den bekannten Rückweg|die Restdauer der Tour
Geteilte Verantwortung|Zwei Erwachsene gehen abwechselnd voraus.|an der ersten Wegtafel|die Schleife zum Stausee|die kurze Uferpromenade|die Zuständigkeit für den Schluss der Gruppe
Verschiedene Ziele|Einige wollen sportlich gehen, andere in Ruhe die Natur beobachten.|am Eingang zum Naturpark|den langen Rundkurs|die kurze Beobachtungsrunde|die Erwartungen an den Tag
""", """
Stimmen einholen|Die erste Antwort soll die weiteren nicht vorgeben.|people book check|Lasst {a} jede Person zuerst für sich entscheiden.|Fragt einzeln, wer sich {b} heute noch zutraut.|Besprecht {d}, bevor ihr gemeinsam entscheidet.
Einfache Alternative|Die kürzere Variante soll vorab genauso gut bekannt sein.|map people leave|Zeigt {a} zuerst {c} auf der Karte.|Vergleicht damit {b} nach Länge und Anforderungen.|Wählt bei Zweifeln die einfachere sichere Variante oder kehrt um.
Letzte Person hören|Die Spitze hat nicht immer den besten Überblick.|eye people check|Wartet {a}, bis wirklich alle angekommen sind.|Fragt die zuletzt Angekommenen nach ihrer Einschätzung für {b}.|Besprecht besonders {d}, ohne ein Weitergehen vorauszusetzen.
Entscheidungszeit|Das Gespräch selbst braucht Zeit.|clock map people|Legt fest, wann ihr {a} spätestens entscheiden müsst.|Rechnet für {b} mit dem langsamsten realistischen Tempo.|Einigt euch auf {c}, falls die längere Variante den Puffer verbraucht.
Rückfrage statt Nicken|Prüft, ob alle dasselbe verstanden haben.|people document check|Beschreibt {a} die Wahl in einem kurzen Satz.|Lasst zwei Personen {b} und {c} mit eigenen Worten vergleichen.|Klärt Unterschiede direkt und nennt den nächsten gemeinsamen Halt.
Ein Nein genügt|Übt eine Umplanung ohne Rechtfertigungsdruck.|people stop map|Eine Person lehnt in der Übung {a} den Zusatzweg ab.|Streicht {b}, ohne nach persönlichen Gründen zu fragen.|Besprecht {c} als Alternative und fragt nach Bedenken.
Unterwegs nachfragen|Eine Zusage am Morgen gilt nicht automatisch für den Nachmittag.|clock people eye|Vereinbart schon beim Start einen erneuten Austausch {a}.|Fragt dort ausdrücklich nach Veränderungen und besprecht {d}.|Lasst vor der Entscheidung über {b} jede Person zu Wort kommen.
Verabredung im Funkloch|Eine mündliche Absprache ersetzt unterwegs den Gruppenchat.|phone people map|Merkt euch den gemeinsamen Halt {a}, bevor der Empfang abreißt.|Vereinbart, dass ihr {b} nur gemeinsam in Angriff nehmt.|Lasst alle auf Papier {c} und den nächsten gemeinsamen Treffpunkt zeigen.
Planwechsel erklären|Eine Änderung soll auch bei der letzten Person ankommen.|people leave check|Spielt {a} den Wechsel auf die kürzere Variante durch.|Gebt die Entscheidung für {c} vom vorderen bis zum hinteren Gruppenende weiter.|Lasst die letzte Person bestätigen, dass ihr {b} auslasst.
Gemeinsam abgehen|Ein eindeutiges Startsignal vermeidet ein unbemerktes Aufbrechen.|bag people check|Prüft {a}, ob alle fertig gepackt haben.|Nennt die gewählte Variante und besprecht noch einmal {d}.|Geht erst nach gemeinsamer Rückmeldung los und wartet an Abzweigen.
Argumente abwägen|Ordnet Wünsche und feste Grenzen getrennt.|book people map|Notiert {a} je einen Vorteil für {b} und für {c}.|Markiert, welche Bedenken die sichere Rückkehr betreffen.|Stimmt nur über Varianten ab, die für alle vertretbar sind.
Neutrale Moderation|Auch unerfahrene Personen können das Gespräch strukturieren.|people clock document|Bestimmt {a} eine Person für eine kurze Gesprächsrunde.|Lasst sie nach Zeit, Kräften und möglichen Problemen für {b} fragen.|Sie fasst zusammen, was ihr über {d} tatsächlich wisst.
Nächste Tour verbessern|Haltet nach dem Ausflug eine konkrete Änderung fest.|document people calendar|Erinnert euch an eure Entscheidung {a}.|Prüft, welche Information über {d} euch bei der Planung fehlte.|Schreibt auf, wann ihr künftig {c} als erste Wahl besprecht.
""")

# Children's activities are short, accompanied and confined to a safe stopping
# point. They never delegate route choice or responsibility to the child.
lesson('kinder', 'Familienrunde', 'kind', """
Spurensuche im Park|Ein Kind entdeckt lieber kleine Dinge, als lange zu laufen.|am breiten Parkweg|die Muster in der Baumrinde|zur Parkbank|eine Rindenzeichnung
Vogelstimmen|Das Kind möchte Tiere hören und braucht dafür ruhige Pausen.|am Sitzplatz des Lehrpfads|die Bilder auf der Vogeltafel|zum Eingang|ein Vogelbild
Wegweiser-Rätsel|Das Kind erkennt Symbole besser als geschriebene Ortsnamen.|am Wanderportal|die bunten Wegzeichen|zur Infotafel|ein Wegzeichen
Bank am Obstgarten|Nach dem ersten Abschnitt ist eine längere Rast sinnvoll.|an der Bank vor der Obstwiese|die Formen der Baumkronen|zum Hof|eine Baumform
Brunnenplatz|Die Runde durch den Ort hat mehrere kurze Etappen.|auf dem verkehrsfreien Dorfplatz|die Muster im Pflaster|zum Gemeindehaus|ein Pflastermuster
Aussicht vom Tal|Die Familie betrachtet die Berge von einem ebenen Platz aus.|auf der Talwiese|die Umrisse der Berge|zur Talstation|eine Bergsilhouette
Suchbild am Waldrand|Das Kind sucht Farben auf dem Weg, ohne Pflanzen abzupflücken.|am Waldeingang|die Farben der Blätter|zum Picknickplatz|ein buntes Blatt
Mühle im Dorf|Eine alte Mühle ist das Ziel des kurzen Ausflugs.|am Rastplatz vor der Mühle|die Fenster der Mühle|zum Dorfplatz|ein Fenster
Tierspuren aus Holz|Auf dem Lehrweg erklären Tafeln die Spuren heimischer Tiere.|vor der Spurentafel|die abgebildeten Pfotenabdrücke|zum Besucherhaus|eine Tierspur
Schattenspiele|An einem milden Tag wandern die Schatten über den Spielplatz.|auf dem Spielplatz|die Schatten auf dem Boden|zur schattigen Sitzgruppe|eine Schattenform
Bunte Häuser|Die Runde beginnt und endet in einer Fußgängerzone.|am Rand der Fußgängerzone|die Farben der Fassaden|zur Bücherei|eine bunte Hausfront
Rast an der Waldschule|Ein Kind möchte etwas über Pflanzen lernen.|vor der Waldschule|die Blüten auf der Schautafel|zum Schulhof|eine abgebildete Blüte
""", """
Nächstes kleines Ziel|Kurze Etappen sind für Kinder leichter zu überblicken.|people eye map|Erkläre dem Kind vorab, wo ihr {a} Pause macht.|Betrachtet gemeinsam {b}.|Beschreibe den kurzen Weg zurück {c}, bevor ihr weitergeht.
Pause ohne Leistungsdruck|Erst ausruhen, dann spielen.|food people eye|Bietet {a} eine Pause mit mitgebrachtem Essen und Getränken an.|Fragt, ob das Kind Lust auf ein Suchspiel hat.|Schaut euch nur bei Interesse {b} gemeinsam an.
Eigenes Fundstück malen|Ein Bild kann ein Mitbringsel aus der Natur ersetzen.|bag eye book|Nehmt einen kleinen Zeichenblock zum Halt {a} mit.|Lasst das Kind {b} in Ruhe anschauen.|Zeichnet zusammen {d}, ohne etwas mitzunehmen.
Rückweg wiedererkennen|Erwachsene behalten die Führung.|map eye people|Zeigt {a} gemeinsam in Richtung {c}.|Merkt euch als zusätzlichen Hinweis {b}.|Fragt beim Rückblick, was aus dieser Richtung anders wirkt.
Pausenwunsch vereinbaren|Ein Kind darf die Tour jederzeit kürzer wünschen.|hands people leave|Vereinbart {a} ein einfaches Handzeichen für eine Pause.|Übt das Zeichen, während ihr zusammen {b} betrachtet.|Bei Müdigkeit beendet das Spiel und plant den sicheren Rückweg {c}.
Kleine Beobachtungsrunde|Alle sollen vom selben sicheren Standort aus teilnehmen können.|people eye check|Sucht {a} einen Platz abseits des Durchgangs.|Eine Person beschreibt {d}, ohne darauf zu zeigen.|Betrachtet gemeinsam {b} und sucht die beschriebene Form oder Farbe.
Zwei Geschwister|Verschiedene Interessen brauchen kein Wettrennen.|people eye clock|Ein Kind darf {a} eine Beobachtungsaufgabe vorschlagen.|Das andere beschreibt {d} in eigenen Worten.|Wechselt nach einer kurzen Pause, ohne die Strecke {c} zu verlängern.
Laut und leise|Die Aufmerksamkeit lässt sich im Stand spielerisch bündeln.|tree eye people|Bleibt {a} zusammen stehen und hört für einige Atemzüge zu.|Schaut danach still auf {b}.|Lasst das Kind erzählen, welches Geräusch es mit dem Weg {c} verbindet.
Wetterwechsel durchspielen|Besprecht den Abbruch schon bei gutem Wetter.|rain map coat|Zeigt dem Kind vor dem Halt {a} den geplanten Rückweg.|Übt im Trockenen, die Regenjacke aus dem Gepäck zu holen.|Wenn die Bedingungen kippen, entfällt das Spiel. Prüft den Weg {c} neu.
Rollen der Erwachsenen|Die Aufsicht muss bei Übergaben eindeutig bleiben.|people check eye|Vereinbart, wer das Kind {a} durchgehend begleitet.|Eine zweite Person legt die kurze Strecke {c} auf der Karte fest.|Wechselt nur nach Bestätigung, auch wenn gerade alle {b} ansehen.
Eigene Tourenkarte|Ein Kind kann sich an der Planung beteiligen.|book map people|Zeichnet für den Halt {a} ein kleines Zeichen in den Plan.|Ergänzt {d} als Bild für die Entdeckungspause.|Lasst das Kind den Weg {c} nachzeichnen und prüft ihn als Erwachsene.
Kleine Erinnerung|Ein Rückblick verbindet Sachbeobachtung und Pausenbedarf.|eye clock book|Lasst das Kind {a} zeigen, was ihm besonders gefällt.|Fragt auf dem Rückweg {c}, ob der Halt zu früh oder zu spät war.|Notiert den Pausenwunsch neben einer Skizze für {d}.
Abkürzen ohne Enttäuschung|Ein kleiner Höhepunkt darf das Tagesziel sein.|people eye leave|Erklärt {a}, dass ihr heute eine kurze Runde macht.|Sucht zusammen {d} und erzählt euch, was daran auffällt.|Geht gemeinsam {c} zurück, bevor das Kind erschöpft ist.
""")

# These are table-top decisions. No drill sends a walker onto a suspect surface.
lesson('tritt', 'Wegezustand', 'tritt', """
Laub auf Stufen|Feuchtes Laub verdeckt die Kanten der Waldtreppe.|die bedeckten Stufen|am unteren Treppenplatz|den befestigten Parkweg|die verdeckten Stufenkanten
Schlamm am Hang|Nach Regen ist der schmale Hangweg stark aufgeweicht.|die schlammige Querung|vor dem Hangweg|die Talpromenade|die tiefen Rutschspuren
Glatte Wurzeln|Auf dem kurzen Waldpfad glänzen nasse Wurzeln.|den durchwurzelten Abschnitt|am Abzweig des Waldpfads|den ausgeschilderten Forstweg|die nassen Wurzeln
Feuchter Bohlenweg|Der schmale Lehrsteg hat einen schmierigen Belag.|den glatten Steg|am Eingang des Lehrwegs|die trockene Besucherrunde|die glatte Oberfläche
Splitt in der Kurve|Lose Steinchen bedecken eine abschüssige Wegkurve.|die abschüssige Kurve|am Rastplatz vor der Kurve|die breite Zufahrt für Fußgänger|den losen Splitt
Ausgespülter Rand|Der Wegrand ist nach einem Schauer abgebrochen.|die beschädigte Passage|am letzten sicheren Wegweiser|den markierten Rückweg zum Ort|die fehlende Wegkante
Raureif im Schatten|Auf schattigen Pflastersteinen liegt morgens Reif.|das vereiste Pflaster|auf dem trockenen Vorplatz|den geräumten Ortsweg|den glitzernden Reif
Nasser Wiesenweg|Der Weg über die geneigte Wiese ist noch taunass.|den nassen Wiesenhang|am Wegkreuz vor der Wiese|die kurze Dorfschleife|die nasse Grasfläche
Geröll auf Platten|Kleine Steine liegen lose auf geneigten Steinplatten.|die Geröllstelle|auf dem ebenen Rastplatz|den bekannten Zugang zum Tal|die losen Steinchen
Alte Schneereste|Ein Rest Schneematsch verdeckt den markierten Fußweg.|die verschneite Wegstelle|an der letzten freien Kreuzung|die schneefreie Talrunde|die verdeckte Markierung
Beschädigter Holzweg|Eine Stelle im Holzbelag ist eingebrochen.|den defekten Holzweg|vor der Absperrung|die ausgeschilderte Umleitung|das Loch im Belag
Weiche Lehmschicht|Lehm haftet nach den ersten Schritten am Schuhprofil.|die lehmige Wegstrecke|am befestigten Weganfang|den gepflasterten Rückweg|die zugesetzten Profilrillen
""", """
Warnzeichen erkennen|Besprecht die Lage auf einer Skizze oder von sicherem Boden aus.|eye stop map|Markiert {a} auf dem Plan.|Benennt {d} als konkreten Grund für den Halt {b}.|Prüft {c}, ohne das Hindernis probeweise zu betreten.
Aufmerksamkeit wechseln|Im Gehen bleibt das Telefon verstaut.|phone eye shoe|Plant {b} eine Stelle zum sicheren Stehenbleiben ein.|Zeigt auf einer Skizze, von wo aus ihr {d} erkennen könnt.|Verstaut das Gerät vor dem Aufbruch und meidet {a}.
Sohlencheck|Gute Schuhe sind kein Freibrief für einen unsicheren Weg.|shoe eye stop|Betrachtet {b} von festem Grund aus das Sohlenprofil.|Prüft Verschleiß und anhaftenden Schmutz. Beurteilt getrennt davon {d}.|Lasst {a} bei unsicherer Begehbarkeit aus.
Abstand zum Hindernis|Kein Gruppenmitglied soll bis zur Gefahrenstelle nachrücken.|people stop map|Legt {b} den letzten übersichtlichen Wartepunkt fest.|Die Spitze meldet {d} in deutlichen Worten nach hinten.|Erklärt der ganzen Gruppe den Plan für {c}.
Rückweg mitdenken|Ein Abschnitt kann in der Gegenrichtung schwieriger sein.|map eye leave|Markiere {a} auf Hin- und Rückweg.|Besprich {b}, wie sich die Neigung beim Rückweg verändert.|Plane {c} nur ein, wenn auch der Rückweg sicher bleibt.
Zeitdruck ausschließen|Ein knapper Termin ist kein Grund für einen riskanten Schritt.|clock stop phone|Rechnet {b} die zusätzliche Zeit für {c} aus.|Streicht lieber ein weiteres Ziel, als über {a} abzukürzen.|Meldet der abholenden Person den neuen Treffzeitpunkt, sobald das sicher möglich ist.
Zustand melden|Eine sachliche Meldung hilft der örtlichen Wegepflege.|document map phone|Notiere Wegname und nächsten Wegweiser {b}.|Beschreibe {d} und den Zeitpunkt der Beobachtung.|Gib den Hinweis an die zuständige Wegepflege weiter. Betritt dafür nie {a}.
Unterschiedliche Erfahrung|Die sicherste Person bestimmt nicht das Gruppenniveau.|people eye check|Fragt {b}, wer bei der Wegwahl Bedenken hat.|Benennt {d} und fragt, was weniger Geübten dort Schwierigkeiten bereiten könnte.|Einigt euch gemeinsam auf {c} oder einen anderen sicheren Rückweg.
Falsche Umgehung|Spuren neben dem Weg können in schwierigeres Gelände führen.|stop tree map|Kennzeichne {a} auf der Skizze als gesperrt für die Übung.|Verwirf {b} alle unmarkierten Umgehungsspuren.|Prüfe für {c} die Freigabe und den aktuellen Wegezustand.
Rutschserie auswerten|Stolpern in leichterem Gelände ist ein Anlass für eine Pause.|shoe people leave|Spielt durch, dass jemand bereits vor dem Halt {b} mehrfach gestolpert ist.|Besprecht Müdigkeit, Schuhwerk und zusätzlich {d}.|Verzichtet auf {a} und organisiert einen sicheren kürzeren Rückweg.
Fotohalt verlegen|Ein gutes Bild rechtfertigt keinen zusätzlichen Schritt zum Rand.|eye stop map|Markiere {b} einen festen Platz abseits der Lauflinie.|Streiche alle Fotopunkte, für die du {a} betreten müsstest.|Prüfe {c} auf dem Plan und suche dort einen sicheren Fotohalt.
Bericht von gestern|Eine ältere Bewertung kann die heutigen Bedingungen verfehlen.|calendar rain check|Lies den Zeitstempel im Bericht über {a}.|Vergleiche ihn mit der Wetterentwicklung bis zum Halt {b}.|Behandle {d} als aktuellen Befund und passe die Route an.
Neue Wegwahl bestätigen|Die Umplanung muss auch für das Schlusslicht verständlich sein.|map people leave|Zeigt {b} auf der Karte, warum ihr {a} meidet.|Benennt {c} als zu prüfende Alternative.|Geht erst nach Freigabeprüfung und Rückmeldung aller auf sicherem Weg weiter.
""")

# Weather scenarios are planning exercises indoors, never exposure exercises.
lesson('wetter', 'Wetterfenster', 'dav', """
Nebel im Passbereich|Am Pass soll sich vormittags die Sicht verschlechtern.|den Passweg|am Talbahnhof|die kurze Talrunde|eine sinkende Sichtweite
Hitze auf der Hochfläche|Die lange offene Strecke bietet über Mittag keinen Schatten.|den Weg über die Hochfläche|am Dorfbrunnen|die schattige Parkrunde|die hohe Wärmebelastung
Wind an der Küste|Für die freie Küste werden kräftige Böen vorhergesagt.|den offenen Küstenweg|am Hafenbüro|den Besuch im Küstenmuseum|die angekündigten Böen
Regen im Lehmgebiet|Dauerregen kann den steilen Lehmweg unpassierbar machen.|den Hohlweg|am Wanderparkplatz|den befestigten Ortsrundgang|die aufgeweichte Oberfläche
Früher Schneefall|Die Vorhersage meldet Schnee in höheren Lagen.|den Höhenweg|an der Talstation|den Besuch im Naturparkhaus|die sinkende Schneefallgrenze
Morgenfrost|Die schattige Strecke kann bis mittags vereist bleiben.|den schattigen Treppenaufstieg|vor der Jugendherberge|die trockene Ortsrunde|die mögliche Glätte
Hitzetag am See|Die Promenade liegt nachmittags fast vollständig in der Sonne.|die große Seeumrundung|am Seebahnhof|den Besuch im klimatisierten Infocenter|die fehlenden Schattenplätze
Wolken an der Aussichtskante|Der obere Abschnitt verschwindet häufig in tiefen Wolken.|den oberen Aussichtspfad|an der Ortskirche|den Rundweg durch den Ort|die schlechte Sicht in der Höhe
Sturm im Waldgebiet|Für den Wald ist eine Sturmwarnung angekündigt.|die Wanderung durch den Forst|am Gemeindezentrum|den Besuch der Ortsausstellung|die Gefahr durch herabfallende Äste
Temperatursturz im Herbst|Die Rückkehr wäre erst nach einer deutlichen Abkühlung möglich.|die späte Gipfelrunde|am Gasthaus|die kurze Mittagsrunde|die Kälte am Rückweg
Starkregen im Bachtal|Der lange Weg folgt einem engen Bachbett.|die Tour im Bachtal|am Heimatmuseum|einen Ruhetag in der Unterkunft|das Risiko schnell steigender Wasserstände
Gewitter am Nachmittag|Für die gesamte Region sind Gewitter ab dem Nachmittag möglich.|die lange Gratwanderung|am Startort|einen Tag zu Hause|das angekündigte Gewitterrisiko
""", """
Gebiet vergleichen|Die Prognose am Wohnort reicht für die Planung nicht aus.|map phone stop|Suche in der amtlichen Vorhersage die Region für {a}.|Vergleiche den Geltungsbereich mit dem Treffpunkt {b}.|Berücksichtige {d} bereits bei der Entscheidung zu Hause.
Plan B vorbereiten|Bei aktiver Gefahr gilt die örtliche Warnung auch für Alternativen.|calendar map home|Streiche im Beispiel {a} aus dem Tagesplan.|Besprecht stattdessen {c} und prüft, ob ihr dafür überhaupt unterwegs sein müsst.|Wenn die Warnlage auch diese Variante betrifft, bleib an einem sicheren Ort.
Warnzeitraum lesen|Die Rückkehr zählt zur gesamten Zeit im Freien.|clock map calendar|Trage Hinweg, Aufenthalt und Rückweg für {a} in eine Zeitleiste ein.|Markiere darauf das Zeitfenster für {d}.|Bei Überschneidung oder fehlendem Puffer verschiebe oder streiche die Tour.
Letzte Prüfung|Lege einen festen Zeitpunkt vor der Anreise fest.|phone clock people|Notiere die letzte amtliche Aktualisierung für das Zielgebiet.|Prüfe vor der Abfahrt zum Treffpunkt {b} erneut die Lage.|Sag bei fortbestehendem Risiko {a} ab und informiere die anderen.
Widersprüchliche Apps|Aus unterschiedlichen Anzeigen darf man nicht die angenehmste wählen.|phone eye stop|Vergleiche Region, Höhenlage und Ausgabedatum beider Angaben für {a}.|Suche zusätzlich nach amtlichen Hinweisen auf {d}.|Bleibt die Lage unklar, prüfe {c} oder verschiebe den Ausflug.
Absage formulieren|Ein kurzer Text verhindert unnötige Anfahrten.|document people check|Formuliere als Übung eine Absage für {a}.|Nenne {d} als Grund und erkläre, dass der Treffpunkt {b} entfällt.|Lass dir in der Probe von einer zweiten Person die Entscheidung wiedergeben.
Schutzraum auf der Karte|Ein offener Unterstand ersetzt kein geeignetes festes Gebäude.|map home phone|Suche vorab ein zugängliches festes Gebäude in der Nähe des Treffpunkts {b}.|Prüfe den Zugang, ohne dafür {a} einzuplanen.|Verlass dich bei unsicherer Lage nicht auf den Schutzraum. Erwäge {c} nur bei sicherer Anreise.
Offline-Plan|Eine gespeicherte Vorhersage verliert mit der Zeit an Wert.|document clock stop|Notiere Ausgabedatum und Geltungsdauer der Prognose für {a}.|Lege fest, wann ihr vor dem Treffen {b} aktuelle Daten braucht.|Fehlen sie, vermeidet den gefährdeten Abschnitt. Rechnet weiterhin mit dem genannten Risiko.
Rückfahrt prüfen|Auch die Anreise kann von der Warnlage betroffen sein.|car phone calendar|Prüfe die aktuellen Verkehrshinweise für die Anreise zum Treffpunkt {b}.|Kläre, wie sich die Wetterlage auf die Rückfahrt auswirkt. Berücksichtige dabei {d}.|Bei unsicherer Rückkehr verschiebe {a}, bevor ihr losfahrt.
Entscheidungsregel vereinbaren|Die Gruppe soll eine Absage vor dem Start mittragen.|people book check|Haltet vor dem Treffen {b} einen konkreten Grund für die Absage fest.|Bezieht ausdrücklich {d} ein.|Besprecht, wann ihr auch auf {c} verzichten müsst.
Höhen und Exposition|Kurze offene Abschnitte können ausschlaggebend sein.|map mountain stop|Markiere für {a} freie Flächen, Engstellen und Höhenlage.|Vergleiche diese Abschnitte mit der Lage {b}.|Leite aus besserem Wetter am Start keine Freigabe für den Rest der Strecke ab.
Ausrüstung hat Grenzen|Übt eine Entscheidung ohne Vertrauen auf einzelne Ausrüstungsstücke.|bag eye home|Geht zu Hause die vorgesehene Kleidung für {a} durch.|Benennt, warum sie das Risiko durch die Wetterlage nicht beseitigt.|Plant {c} nur dann, wenn die Bedingungen dafür unabhängig geprüft sind.
Nächsten Versuch planen|Nach einer Warnung kann der Weg noch beeinträchtigt sein.|calendar document phone|Notiere, weshalb ihr {a} verschoben habt.|Erkundige dich vor dem nächsten Treffen {b} nach Sperrungen und Wegschäden.|Prüfe die neue Vorhersage erneut auf Hinweise für {d}.
""")

# These figures are inventory exercises for a fictional group. They are never
# presented as drinking requirements, safe quantities or medical advice.
def bottles(values):
    vessel, count, small, extras, spare = map(int, values)
    assert 0 < small < vessel and count >= 2 and extras >= 2 and 1 <= spare <= extras
    main, side = vessel * count, small * extras
    total = main + side
    assert side % 2 == 0 and total > spare * small + vessel
    def liters(milliliters):
        return f'{milliliters/1000:.3f}'.rstrip('0').rstrip('.').replace('.', ',')
    return dict(main=main, side=side, total=total, l=liters(total),
                less=liters(total-vessel), lessSmall=liters(total-small),
                extra=liters(total+vessel), packed=liters(total-spare*small),
                reserve=liters(spare*small), pair=liters(small+vessel),
                left=liters(total-small-vessel), half=liters(total-side//2),
                only=liters(main), amount=count+extras,
                empty=liters(total-2*small), split=liters((count//2)*vessel + (extras//2)*small),
                other=liters(total-(count//2)*vessel-(extras//2)*small),
                x=count//2, y=extras//2,
                replace=(vessel+small-1)//small, usable=liters(total-spare*small-vessel))


lesson('flaschen', 'Trinkvorrat zählen', 'ruck', """
Zwei Rucksäcke|Die Gruppe packt für eine Probe verschieden große Flaschen.|1000|3|500|4|2
Picknick im Stadtwald|Die Picknickkiste enthält zwei Flaschengrößen.|750|4|250|6|2
Verpflegung am Zeltplatz|Zum gebuchten Platz bringt die Gruppe Trinkwasser mit.|1500|5|500|6|3
Rast an der Waldschule|Für den Ausflug werden große und kleine Trinkflaschen gezählt.|1000|5|330|6|2
Stützpunkt am Bahnhof|Das Team sortiert am Treffpunkt die mitgebrachten Flaschen.|750|6|500|3|2
Mittagspause am Lehrweg|Die Wandergruppe hat zwei Kisten Trinkwasser vorbereitet.|1500|4|750|4|2
Naturtag der Jugendgruppe|Zwei Flaschengrößen verteilen sich auf mehrere Taschen.|1000|7|250|8|4
Busfahrt zum Aussichtspunkt|Bei einer Packprobe liegt die gesamte Ladung noch vor dem Bus.|1500|6|330|8|3
Tageslager an der Hütte|Ein Team prüft die Getränkekisten für den Aufenthalt.|2000|3|750|6|2
Pause am Fährhaus|Für den Landgang werden die mitgenommenen Flaschen gezählt.|600|5|400|4|2
Gemeinschaftsgepäck|In der Gruppe werden zwei Flaschenmodelle verwendet.|1250|4|500|5|2
Vereinswanderung|Beim Packen werden alle Flaschen vor der Ausgabe erfasst.|1500|8|1000|5|3
""", """
Volumen addieren|Rechenprobe zum Bestand, keine Trinkempfehlung.|bottle water check|Zähle {b} volle Flaschen zu je {a} ml. Das sind {main} ml.|Addiere {d} volle Flaschen zu je {c} ml, also {side} ml.|Kontrolliere die Gesamtsumme von {total} ml oder {l} Litern.
Stückzahl abgleichen|Das Volumen allein zeigt keine fehlende Flasche.|bag bottle document|Erwarte {b} große Flaschen mit {a} ml und {d} kleine mit {c} ml.|Zähle beim Packen jede Flasche genau einmal. Es müssen {amount} sein.|Vergleiche bei voller Füllung mit dem errechneten Bestand von {l} Litern.
Große Flasche undicht|Eine beschädigte Flasche zählt für die Übung als vollständiger Verlust.|bottle stop check|Beginne mit einem erfassten Vorrat von {l} Litern.|Ziehe eine undichte Flasche mit {a} ml vollständig ab.|Es bleiben {less} Liter. Gleiche die Menge vor dem Start mit eurem eigenen Bedarf ab.
Kleine Flasche fehlt|Eine angekündigte Lieferung ist noch kein Bestand.|document bottle water|Plane mit {b} Flaschen zu {a} ml und {d} Flaschen zu {c} ml.|Streiche eine noch nicht eingetroffene kleine Flasche aus dem Plan von {l} Litern.|Notiere {lessSmall} Liter als tatsächlich vorhanden, wenn alle übrigen voll sind.
Getrennte Reserve|Zähle eine zurückgelegte Flasche nicht doppelt.|bag bottle check|Lege vom Bestand von {l} Litern genau {e} kleine Flaschen zu je {c} ml beiseite.|Beschrifte die Reserve mit ihrer Menge von {reserve} l.|Prüfe, dass im normalen Gepäck noch {packed} Liter stehen.
Zwei Personen packen|Verteile nur die Behälter. Wer welche Last tragen kann, prüft ihr separat.|people bag check|Sortiere {b} große Flaschen zu {a} ml und {d} kleine zu {c} ml.|Erste Tasche mit {x} × {a} ml und {y} × {c} ml befüllen. Das sind {split} Liter.|Die zweite Tasche enthält {other} Liter. Vergleiche beide Teilsummen mit {l} Litern.
Paarweise Ausgabe|Unterscheide Gemeinschaftsvorrat und bereits ausgegebene Getränke.|people bottle document|Notiere zu Beginn {l} Liter im Gemeinschaftsgepäck.|Gib für die Übung je eine volle Flasche zu {a} und {c} ml aus.|Buche {pair} Liter um. Im gemeinsamen Gepäck bleiben {left} Liter.
Halbvolle Behälter|Die aufgedruckte Größe ist die Kapazität.|eye bottle check|Lass die {b} großen Flaschen zu je {a} ml in der Rechnung voll.|Setze die {d} kleinen Flaschen mit je {c} ml nur zur Hälfte an.|Prüfe den errechneten Bestand von {half} Litern mit einem Messbecher.
Füllmenge ersetzen|Plane Ersatz in ganzen Flaschen.|bottle book check|Nimm eine fehlende große Flasche mit {a} ml an.|Teile {a} ml durch das Volumen einer kleinen Flasche von {c} ml.|Runde auf ganze Flaschen auf. Du brauchst mindestens {replace} volle kleine Flaschen als Ersatz.
Unklares Wasser aussondern|Die Übung setzt eine nicht bestätigte Herkunft voraus.|eye stop water|Markiere die {d} kleinen Flaschen mit je {c} ml als ungeklärt.|Rechne nur die {b} sicher mit Trinkwasser gefüllten Flaschen zu {a} ml ein.|Es zählen {only} Liter. Ersetze den ungeklärten Inhalt vor der Tour durch sicheres Trinkwasser.|bach
Leere Flaschen mitgezählt|Die Behälterzahl ändert sich durch Verbrauch nicht.|eye bottle check|Notiere die volle Ladung mit {amount} Behältern und {l} Litern.|Nimm für die Übung zwei leere Flaschen zu {c} ml aus dem Wasserbestand.|Es bleiben {empty} Liter Wasser. Erfasse die leeren Flaschen getrennt.
Nachschub bestätigen|Eine zusätzliche Flasche wird erst beim Einpacken verbucht.|document bottle check|Halte die Ausgangsmenge von {l} Litern fest.|Eine weitere große Flasche zu {a} ml kommt hinzu. Prüfe, ob sie tatsächlich voll ist.|Aktualisiere den Bestand erst jetzt auf {extra} Liter.
Reserve trotz Verlust|Prüft, ob ihr die getrennte Reserve unangetastet lassen könnt.|bag stop water|Zieht von {l} Litern zuerst {e} Reserveflaschen zu je {c} ml ab.|Streicht aus dem übrigen Vorrat eine verlorene Flasche mit {a} ml.|Verfügbar bleiben {usable} Liter plus {reserve} Liter Reserve. Plant bei einer Lücke neu.
""", derive=bottles)

# a = designated place feature, b = rule, c = facility to check, d = alternative
lesson('camp', 'Trekkingplatz', 'platz', """
Platz mit Zeitfenster|Für das gebuchte Gelände ist eine Anreisezeit vorgegeben.|am Eingangstor|die späteste Ankunft|den Einlass|die vorab bestätigte Ersatzunterkunft
Kleine Zeltplattform|Die Buchungsbestätigung nennt eine feste Stellfläche.|an der Holzplattform|die erlaubten Zeltmaße|die nutzbare Fläche|einen ausreichend großen gebuchten Stellplatz
Rucksackplatz ohne Zufahrt|Fahrzeuge dürfen nur am offiziellen Parkplatz bleiben.|am Parkplatz|das Zufahrtsverbot|den Zugang zu Fuß|eine Unterkunft mit passendem Zugang
Platz mit Selbstanmeldung|Bei Ankunft ist die Rezeption zeitweise geschlossen.|am Anmeldebrett|die Pflicht zur Anmeldung|die vorgesehene Anmeldung|einen bestätigten Platz mit besetztem Empfang
Naturnaher Zeltbereich|Die Platzordnung beschränkt das Zelten auf markierte Felder.|an der Übersichtstafel|die Grenzen der Zeltfläche|die freigegebene Parzelle|einen anderen offiziell zugewiesenen Platz
Ruhezone|Eine Wandergruppe teilt den Platz mit Familien.|am Gemeinschaftsbereich|die örtliche Ruhezeit|den ruhigen Zugang zum Zelt|eine ruhig erreichbare gebuchte Unterkunft
Platz mit Hund|Das Team hat einen Hund für die Tour eingeplant.|am ausgewiesenen Hundeplatz|die örtliche Leinenregel|den erlaubten Aufenthaltsbereich|eine vorab bestätigte Unterkunft mit Hund
Saisonende|Zum geplanten Termin schließen Teile des Platzes.|am Empfang|die letzte zulässige Übernachtung|die tatsächlich geöffnete Fläche|eine noch geöffnete gebuchte Unterkunft
Zeltwiese für Kleingruppen|Die Platzregeln begrenzen die Gruppengröße.|am Gruppenplatz|die erlaubte Personenzahl|die gebuchte Gruppenkapazität|ein bestätigtes Quartier für die ganze Gruppe
Wiese mit Gepäcktransport|Ein Dienst liefert schwere Taschen nur an den vereinbarten Punkt.|an der Gepäckstation|die Annahmezeit für Gepäck|die erlaubte Übergabestelle|die vereinbarte Rückgabe am Startort
Markierter Zugang|Der Platz liegt hinter einem Gelände mit gesperrten Nebenwegen.|am offiziellen Zugang|das Wegegebot|den freigegebenen Fußweg|den bestätigten Rückweg zum Ausgangsort
Platz mit Buchungsnummer|Das Gelände ist nur nach Bestätigung zugänglich.|am Platzschild|den erforderlichen Buchungsnachweis|die zugewiesene Platznummer|eine bestätigte Übernachtung im Ort
""", """
Vor der Buchung|Ein Kartensymbol ist weder Zusage noch Genehmigung.|phone document check|Prüfe beim Betreiber {b}.|Lass dir für euren Termin auch {c} bestätigen.|Wenn die Bedingungen nicht passen, kläre rechtzeitig {d}.
Unterlagen offline|Ein schlecht erreichbarer Platz braucht einen Papierplan.|document bag map|Speichere die Bestätigung und markiere den Treffpunkt {a}.|Übertrage die Angaben für {b} auf Papier.|Notiere zusätzlich die Kontaktdaten und den Weg für {d}.
Ankunft zu zweit|Eine Person liest, die zweite gleicht mit dem Gelände ab.|people eye check|Trefft euch {a}, ohne Wege oder Zugänge zu versperren.|Vergleicht {c} mit der Buchung.|Klärt abweichende Angaben zu diesem Punkt beim Platzteam, bevor ihr aufbaut.
Verspätung melden|Eine spätere Ankunft kann die Absprachen verändern.|clock phone leave|Berechne die neue Ankunftszeit {a}.|Frage beim Betreiber nach, ob sich dadurch etwas für {b} ändert.|Ist die Nutzung unklar, prüfe rechtzeitig {d}.
Regel in eigenen Worten|Aushänge können aus mehreren Teilen bestehen.|book people check|Sucht im aktuellen Platzplan die Hinweise für {b}.|Erklärt einander {a}, was sie für eure Gruppe bedeuten.|Nennt danach die wichtigste offene Frage für {c}.
Ausweichplan|Übt den Fall, dass die gebuchte Nutzung ausfällt.|stop map phone|Angenommen, die Angaben für {c} stimmen bei der Ankunft nicht mehr.|Prüft schon vorab den sicheren Weg für {d}.|Klärt offene Fragen vor der Abfahrt, falls ihr {a} keinen Empfang habt.
Rücksicht auf andere|Belegte Stellplätze sind keine Durchgänge.|map people tent|Zeigt im Plan den Sammelpunkt {a}.|Klärt {c} mit der zuständigen Person, statt andere Zelte zu betreten.|Nutzt ausgeschilderte Wege und lasst fremde Stellflächen frei.|respekt
Aushang geändert|Örtliche Hinweise können aktueller als der Ausdruck sein.|calendar eye phone|Vergleiche {a} das Datum des Aushangs mit deiner Buchung.|Lies die Angaben für {b} erneut.|Bei Widerspruch kläre {c} direkt mit dem Betreiber, bevor du den Platz nutzt.
Bei Regen ankommen|Schütze Unterlagen, bevor der Rucksack geöffnet werden muss.|rain bag document|Lege einen geschützten Ausdruck mit dem Weg zum Treffpunkt {a} griffbereit.|Markiere darauf die Information für {b}.|Überprüfe bei sicherer Wetterlage vor dem Auspacken zuerst {c}.
Frühe Abreise|Vermeide Störungen beim Packen am Morgen.|clock bag tent|Vereinbart am Vorabend einen leisen Treffpunkt {a}.|Prüft, welche örtlichen Zeiten für den Weg und das Verlassen des Geländes gelten.|Packt lose Teile vorab ein und hinterlasst den Bereich {a} sauber.|respekt
Getrennte Anreise|Spät Eintreffende brauchen die Informationen selbst.|people phone document|Teilt den Anreisenden eine eindeutige Ortsbeschreibung für das Treffen {a} mit.|Gebt die Hinweise für {b} weiter, ohne Zugangsdaten öffentlich zu machen.|Lasst euch die Information über {c} in eigenen Worten bestätigen.
Letzte Rückfrage|Eine gezielte Frage ist hilfreicher als eine allgemeine Zusicherung.|phone document calendar|Formuliere eine Frage zum Reisetag. Beziehe dich ausdrücklich auf {b}.|Halte fest, wer die Auskunft über {c} wann gegeben hat.|Bewahre die Antwort für die Ankunft {a} offline auf.
Abreise auswerten|Eine gute Notiz trennt eigene Beobachtungen von dauerhaften Regeln.|book eye calendar|Notiert nach dem Aufenthalt eine eigene Beobachtung {a}.|Schreibt die damalige Angabe für {b} mit Datum dazu.|Prüft vor dem nächsten Besuch {c} wieder direkt beim Betreiber.
""")


def normalize(text):
    return re.sub('[^a-z0-9]+', ' ', text.lower().translate(str.maketrans(
        {'ä': 'a', 'ü': 'u', 'ö': 'o', 'ß': 'ss'}))).strip()


def build():
    assert len(CARDS) == 1560 and len(set(c['topic'] for c in CARDS)) == 10
    assert len(set(s for c in CARDS for s in c['steps'])) >= 4000
    ids, titles, texts, tips = set(), set(), set(), set()
    for area in ('haus', 'wohnung', 'wildnis'):
        for c in json.loads(OUT.with_name(f'{area}.json').read_text('utf-8'))['cards']:
            ids.add(c['id'])
            titles.add(normalize(c['title']))
            texts.add(normalize(' '.join(c['steps'])))
    for c in CARDS:
        assert len(c['art']) == 3 and set(c['art']) <= ART, c
        assert len(c['steps']) == len(set(c['steps'])) == 3
        assert all(8 < len(s) <= 210 and '{' not in s and ';' not in s for s in c['steps']), c
        assert not c['urgent'] and SOURCES[c['source']]['url'].startswith('https://')
        for seen, value in ((ids, c['id']), (titles, normalize(c['title'])),
                            (texts, normalize(' '.join(c['steps']))), (tips, normalize(c['tip']))):
            assert value and value not in seen, (c['id'], value)
            seen.add(value)
    data = {'area': 'wildnis', 'sources': SOURCES, 'cards': CARDS}
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(f'{len(CARDS)} cards, {len(SOURCES)} references, {len(ART)} available illustrations')
    print(Counter(c['topic'] for c in CARDS))


if __name__ == '__main__':
    build()
