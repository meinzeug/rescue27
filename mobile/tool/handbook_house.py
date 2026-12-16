"""Rebuild the German household practice cards offline with Python 3.

Each chapter has a closed set of case studies and its own exercises. Fields such
as the alternate entrance of a school or the care instructions for a pet have
meaning only in that chapter. Keep row order stable for readers' bookmarks.
Sources provide background. Exercises and fictional examples are our own.
"""
import json
import re
from pathlib import Path
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'assets/handbook/vorsorge.json'
ORIGINS = json.loads(OUT.with_name('haus.json').read_text('utf-8'))['sources']
ICONS = set(re.findall(r"'([a-z]+)'", (ROOT / 'lib/preparedness/knowledge.dart').read_text('utf-8')
                       .split('const illustrations = [')[1].split('];')[0]))
BBK = 'https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/'
ORIGINS.update({
    'essen': {'name': 'BBK · Essen und Trinken bevorraten',
              'url': BBK + 'So-koennen-Sie-sich-vorbereiten/Bevorraten/bevorraten.html'},
    'hilfe': {'name': 'BBK · Persönliche Vorsorge und gegenseitige Hilfe, S. 8–9',
              'url': ORIGINS['rat']['url'] + '&v=44#page=10'},
    'sommer': {'name': 'BBK · Vorsorge und Handeln bei Hitze und Dürre',
               'url': BBK + 'Mit-Naturgefahren-umgehen/Hitze-Duerre/hitze-duerre_node.html'},
    'sauber': {'name': 'BBK · Hygiene in Notsituationen',
               'url': BBK + 'Gesundheit-und-Hygiene/Hygiene-in-Notsituationen/hygiene-in-notsituationen.html'},
})
cards = []
sources = {}


def rows(block):
    return [line.split('|') for line in block.strip().splitlines() if line.strip()]


def chapter(key, topic, origin, fields, situations, exercises):
    ref = ORIGINS[origin]
    source = 'praxis_' + origin
    sources[source] = dict(name='Eigene Übung · Hintergrund ' + ref['name'], url=ref['url'])
    assert len(rows(situations)) == len(rows(exercises)) == 10, key
    for i, (subject, icon, intro, *parts) in enumerate(rows(situations), 1):
        assert len(parts) == len(fields.split()), (key, subject)
        values = dict(zip(fields.split(), parts))
        for j, (task, images, hint, *steps) in enumerate(rows(exercises), 1):
            cards.append(dict(
                id=f'praxis-{key}-{i:02d}-{j:02d}', topic=topic,
                title=f'{subject} · {task}', tip=intro + ' ' + hint.format(**values),
                steps=[text.format(**values) for text in steps], source=source,
                art=[icon if image == '*' else image for image in images.split()], urgent=False))


chapter('meldung', 'Meldungen verstehen', 'warn', 'stelle wo was frage', """
Trübes Leitungswasser|water|Übungsfall für den Küchentisch. Ein fiktiver Versorger kündigt eine Störung an.|Wasserwerk|im Westviertel|eine Störung der Wasserversorgung|Welche Straßenzüge betrifft der Hinweis?
Hagel am Nachmittag|rain|Ein fiktiver Wetterbericht erreicht euch vor dem Sportfest.|Wetterdienst|im südlichen Kreisgebiet|eine Hagelwarnung|Wann beginnt der Warnzeitraum?
Buslinie unterbrochen|car|Übt mit einem erfundenen Aushang zur Fahrt in die Stadt.|Verkehrsbetrieb|am Nordtor|eine gesperrte Bushaltestelle|Wo hält der Ersatzbus?
Schulbetrieb geändert|book|Im Beispiel hat ein Sturm einen Schulweg blockiert.|Schulsekretariat|an der Parkschule|einen späteren Unterrichtsbeginn|Ab wann ist die Betreuung gesichert?
Hitze in der Stadt|sun|Der erfundene Hinweis betrifft einen geplanten Besuch.|Gesundheitsamt|in der Innenstadt|eine längere Hitzeperiode|Für welche Tage gilt der Hinweis?
Strom im Wohnblock|light|Im Planspiel fällt das Licht in einem Teil des Viertels aus.|Netzbetreiber|am Mühlenweg|einen örtlichen Stromausfall|Wann ist die nächste Auskunft angekündigt?
Gesperrter Uferweg|flood|Eine fiktive Nachricht nennt einen steigenden Pegel.|Ordnungsamt|am alten Hafen|die Sperrung des Uferwegs|Welche Wegabschnitte bleiben gesperrt?
Starker Wind im Park|wind|Im Übungsbeispiel steht ein Parkbesuch an.|Grünflächenamt|im Stadtpark|eine vorübergehende Parksperre|Für welche Eingänge gilt die Sperre?
Ausfall der Festnetzleitung|phone|Ein erfundener Hinweis kündigt Telefonprobleme an.|Telekommunikationsanbieter|im Ortsteil Süd|einen Festnetzausfall|Welche Dienste sind noch erreichbar?
Glätte auf Nebenwegen|snow|Übt mit einer fiktiven Wintermeldung vor dem Arbeitsweg.|Winterdienst|im Höhenviertel|vereiste Nebenstraßen|Wann wurde der Zustand zuletzt geprüft?
""", """
Absender zuordnen|document * check|Markiere alle Übungsblätter gut sichtbar als Probe.|Schreibe „Übung“ und die Quelle „{stelle}“ auf einen Zettel.|Ergänze den Anlass „{was}“ und die Ortsangabe „{wo}“.|Suche den offiziellen Informationskanal dieser Stelle getrennt vom Zettel.
Eine Lücke finden|* eye book|Eine offene Frage darf auf dem Blatt stehen bleiben.|Skizziere einen Probehinweis über {was} {wo}.|Lies ihn mit dieser Frage im Kopf. {frage}|Unterstreiche die Antwort oder notiere, wo du sie nachsehen würdest.
Am Radio mitschreiben|radio book check|Nehmt eine gesprochene Probemeldung statt eines echten Alarms.|Eine Person liest den Übungstext über {was} {wo} einmal vor.|Die andere schreibt Herausgeber, Ort und Thema aus dem Gedächtnis auf.|Vergleicht mit der Vorlage. Wurde „{stelle}“ richtig verstanden?
Kartengrenze prüfen|map * stop|Die Übungskarte bleibt zu Hause.|Zeichne den fiktiven Bereich {wo} auf ein Blatt.|Markiere daneben einen Ort außerhalb der beschriebenen Fläche.|Erkläre, wieso die Nachricht über {was} dort keine Entwarnung bedeutet.
Zwei Fassungen ordnen|clock document eye|Die Empfangszeit kann von der Ausgabezeit abweichen.|Schreibt zwei Übungshinweise über {was} {wo} mit unterschiedlichem Ausgabedatum.|Legt den älteren Hinweis obenauf, als wäre er zuletzt eingetroffen.|Findet anhand der Ausgabezeit die neuere Fassung und benennt die Änderung.
Kurze Textfassung|phone * people|Lasst den Entwurf auf dem Gerät, ohne ihn zu versenden.|Tippe „Übung · {stelle}“ in eine lokale Notiz.|Fasse die Information über {was} {wo} in einem Satz zusammen.|Lass jemanden Anlass und Ort wiedergeben und korrigiere Mehrdeutiges.
Fremde Behauptung prüfen|people document stop|Gerüchte bleiben Teil des Rollenspiels.|Schreibt auf ein Blatt „Übung · {stelle}“ und einen Hinweis auf {was}.|Ergänzt separat eine frei erfundene Antwort auf die Frage „{frage}“|Streicht die unbelegte Ergänzung wieder und nennt eine Stelle zur Bestätigung.
Hinweis sichtbar machen|* eye document|Gute Lesbarkeit hilft auch bei schwachem Licht.|Gestalte eine große Übungskarte zur Nachricht über {was} {wo}.|Trenne Quelle, Gebiet und Zeitpunkt durch eigene Zeilen.|Lass eine zweite Person ohne Farbhilfe auf den Herausgeber „{stelle}“ zeigen.
Rückfrage vorbereiten|phone book check|Führt das Gespräch untereinander, ohne eine Behörde anzurufen.|Spielt eine telefonische Auskunft der Stelle „{stelle}“ nach.|Beschreibe kurz das Problem {wo} und frage nach. {frage}|Lass dein Gegenüber ausdrücklich zwischen Bekanntem und Ungeklärtem unterscheiden.
Ende der Meldung erkennen|clock * check|Eine alte Meldung allein beweist keine Entwarnung.|Legt eine Übungsnotiz über {was} {wo} neben eine spätere Aktualisierung.|Schaut, ob die neue Fassung nur einen Zeitpunkt ändert oder ausdrücklich aufhebt.|Ordnet die Blätter nach Herausgeber und Gebiet, bevor ihr eines als erledigt markiert.
""")

chapter('kontakt', 'Absprachen im Haus', 'hilfe', 'wen zweck detail ersatz', """
Begleitung zum Einkauf|bag|Eine Person kann volle Taschen nicht allein tragen.|eine Einkaufshilfe|den Heimweg vom Laden|den Treffpunkt am Ausgang|einen Lieferservice
Briefkasten leeren|document|Während einer Abwesenheit soll Post geschützt bleiben.|eine Vertrauensperson|die Übergabe ungeöffneter Briefe|den vereinbarten Rückgabetag|eine Postlagerung
Nachmittagsbesuch|neighbor|Ein allein wohnender Mensch wünscht sich regelmäßigen Kontakt.|eine Besuchsperson|einen kurzen Besuch|das gewünschte Zeitfenster|ein verabredetes Telefonat
Hilfe beim Vorlesen|book|Eine Mitteilung ist für eine Person zu klein gedruckt.|eine Lesehilfe|das Vorlesen eines Hinweises|den vertraulichen Rahmen|eine Großdruckfassung
Gemeinsamer Schulweg|people|Zwei Familien begleiten Kinder abwechselnd.|eine bekannte Begleitperson|den Weg zur Schule|die bestätigte Übergabe an Erwachsene|eine Begleitung durch die Eltern
Hundespaziergang|pet|Der Tierhalter braucht vorübergehend Unterstützung.|eine vertraute Hundebetreuung|die vereinbarte Gassirunde|die Rückkehrzeit|eine bekannte Tierpension
Fahrt zur Beratung|car|Jemand benötigt eine barrierefreie Mitfahrt.|einen passenden Fahrdienst|die Fahrt zur Beratungsstelle|den Platz für die Gehhilfe|eine telefonische Beratung
Trinkwasser abholen|bottle|Eine Nachbarin bittet um Hilfe bei der Abholung.|eine freiwillige Tragehilfe|die Abholung verschlossener Flaschen|die gut tragbare Menge|eine Hauslieferung
Nachricht übersetzen|phone|Ein Haushaltsmitglied möchte eine Mitteilung in seiner Sprache verstehen.|eine Sprachmittlung|das Übersetzen einer öffentlichen Meldung|die gewünschte Sprache|eine offizielle mehrsprachige Fassung
Besorgung aus der Bücherei|book|Lektüre soll auch ohne Internet verfügbar sein.|eine abholberechtigte Person|die Abholung reservierter Bücher|die Abholfrist|den mobilen Bücherdienst
""", """
Einwilligung einholen|people * check|Ein Nein beendet die Anfrage.|Formuliere eine unverbindliche Bitte an {wen}.|Beschreibe {zweck} und kläre {detail}.|Haltet fest, welche Angaben ihr mit Zustimmung austauschen dürft.
Ausfall auffangen|calendar * phone|Erst eine bestätigte Zusage gehört in den Plan.|Trage {zweck} probeweise in einen Kalender ein.|Streiche die erste Zusage und prüfe als Alternative {ersatz}.|Notiere, wer die Änderung bestätigt und alle Beteiligten informiert.
Ohne Adressbuch|book phone check|Nutze Übungsnamen und erfundene Kontaktdaten.|Zeichne eine kleine Papierkarte für {zweck}.|Trage einen Kontakt für {wen} und die beste Erreichbarkeit ein.|Verdecke das Telefon und lass die Ansprechstelle von der Karte ablesen.
Missverständnis bemerken|people * eye|Eine kurze Wiederholung deckt falsche Annahmen auf.|Bitte im Rollenspiel um Unterstützung für {zweck}.|Lass die andere Person absichtlich ein Detail auslassen.|Frage gezielt nach. Konntet ihr {detail} eindeutig klären?
Spätere Übergabe|clock phone calendar|Eine Verschiebung braucht eine neue Zusage.|Wählt einen Termin für {zweck} und simuliert eine Verspätung.|Entwerft eine kurze Rückfrage an {wen}.|Bestätigt den neuen Termin gegenseitig und streicht dann den alten Eintrag.
Wunschzettel für den Hauskreis|document eye stop|Hänge keine privaten Daten im Hausflur aus.|Schreibe einen fiktiven Aushang für {zweck}.|Entferne Namen, genaue Wohnungsnummern und Zeiten der Abwesenheit.|Lass als Antwortweg nur einen vorher vereinbarten privaten Kontakt zu.
Zusage eingrenzen|* clock check|Eine einmalige Hilfe muss kein Dauerauftrag werden.|Schreibt die vereinbarte Hilfe für {zweck} auf einen Zettel.|Kennzeichnet, wann sie endet und wer bei Änderungen Bescheid gibt.|Kläre zusätzlich {detail} und lass beide Seiten den Umfang bestätigen.
Kein Rückruf|phone clock help|Schweigen gilt hier als offene Anfrage.|Spielt eine unbeantwortete Bitte an {wen} durch.|Legt für {zweck} einen sinnvollen Zeitpunkt zum Nachfragen fest.|Prüft eine Alternative. Könnt ihr zum Beispiel {ersatz} organisieren?
Weniger private Angaben|document * hands|Nenne für die Hilfe nur wirklich benötigte Informationen.|Entwirf eine Nachricht für {zweck} mit frei erfundenen Einzelheiten.|Markiere {detail} als wichtigen Gesprächspunkt.|Streiche private Begründungen und lies die gekürzte Anfrage laut vor.
Abschluss vereinbaren|* people check|Eine knappe Rückmeldung verhindert doppelte Wege.|Vereinbart ein eindeutiges Signal für den Abschluss der Hilfe rund um {zweck}.|Spielt den Fall, dass eine zweite Person noch losgehen möchte.|Klärt, wer die Reservelösung absagt und die erledigte Bitte aus der Liste nimmt.
""")

chapter('leihe', 'Absprachen im Haus', 'hilfe', 'ding teil test mangel', """
Handkurbelradio|radio|Das Haus möchte lokale Ansagen gemeinsam hören.|das Radio|die Senderliste|einen Ortssender einzustellen|ein schwergängiger Drehknopf
LED-Laterne|light|Am Tisch wird vorübergehend eine eigene Lichtquelle gebraucht.|die Laterne|der Tragebügel|die Lichtstufe zu wechseln|ein gerissenes Gehäuse
Kühltasche|bag|Beim Einkauf wird eine zusätzliche saubere Tasche benötigt.|die Kühltasche|der Schultergurt|den Reißverschluss ganz zu schließen|eine beschädigte Innenfolie
Einkaufstrolley|bag|Der Transport auf ebenem Weg soll leichter werden.|den Trolley|die abnehmbare Tasche|den leeren Wagen gerade zu rollen|ein lockeres Rad
Großdruckatlas|map|Eine Papierkarte ersetzt die fehlende Onlineansicht.|den Stadtatlas|das Straßenregister|eine Adresse im Plan zu finden|eine fehlende Kartenseite
Leselupe|eye|Ein kleiner Aushang lässt sich schlecht entziffern.|die Lupe|das Schutzetui|eine Textzeile zu vergrößern|ein Sprung im Glas
Isomatte|bed|Für einen Besuch wird eine Unterlage ausgeliehen.|die Isomatte|das Halteband|die Matte auf sauberem Boden auszulegen|ein tiefer Riss
Regencape|rain|Für einen üblichen Weg fehlt ein Wetterschutz.|das Regencape|der Packbeutel|die Druckknöpfe zu schließen|eine offene Naht
Brettspiel|people|Eine Wartezeit soll ohne Bildschirm überbrückt werden.|das Brettspiel|die Spielanleitung|eine Proberunde aufzubauen|ein fehlender Spielstein
Klappbare Lesestütze|book|Beim Lesen sollen beide Hände frei bleiben.|die Lesestütze|die Halteleiste|ein Buch im Sitzen abzulegen|eine scharfe Bruchkante
""", """
Übergabe zu zweit|* people check|Bei sichtbaren Schäden bleibt die Leihgabe außer Gebrauch.|Zeige {ding} in intaktem Zustand bei Tageslicht.|Erkläre die Handhabung und lass die andere Person versuchen, {test}.|Prüft gemeinsam, ob auch {teil} dabei ist.
Verwechslung vermeiden|eye document *|Ein ablösbares Schild am Beutel schont das Leihstück.|Vergleiche {ding} mit einem ähnlichen Gegenstand auf einem Foto.|Notiere ein auffälliges Merkmal und ein vereinbartes Kürzel.|Ordne das Bild ohne Adressangabe der richtigen Rückgabe zu.
Zeitfenster aushandeln|calendar people clock|Ein Puffer zwischen zwei Ausleihen lässt Zeit zur Kontrolle.|Tragt zwei überlappende Wünsche für {ding} in einen Probeplan ein.|Besprecht, wer den Gegenstand wann tatsächlich benötigt.|Einigt euch auf Rückgabe und Übergabe mit einer Prüfpause dazwischen.
Fehler melden|* stop phone|Spielt den Defekt lediglich auf Papier durch.|Schreibe als fiktiven Befund auf eine Karte „{mangel}“.|Stoppe im Planspiel die Weitergabe und benachrichtige die verleihende Person.|Streiche {ding} bis zur Klärung aus dem verfügbaren Bestand.
Verpackung wiederfinden|bag * eye|Ein Packfoto darf keine Wohnungsdetails zeigen.|Lege {ding} vor einen einfarbigen Hintergrund.|Zeige auf dem Bild, wo {teil} hingehört.|Vergleiche beim Einpacken das Bild mit der tatsächlichen Übergabe.
Leihzettel ohne App|book calendar hands|Die Liste bleibt bei den Beteiligten.|Schreibe ein Kürzel für {ding} und das Ausleihdatum auf Papier.|Ergänze die vereinbarte Rückgabe und eine Zeile für Zubehör.|Spielt die Rücknahme nach und markiert die Leihe als beendet.
Hilfe bei der Bedienung|people * help|Ein gelungener Versuch zählt mehr als ein schnelles Ja.|Frage vorab, ob eine Anleitung für {ding} gewünscht ist.|Zeige langsam, wie es gelingt, {test}.|Lass die andere Person den Vorgang in eigenen Worten erklären.
Zubehör vermisst|eye * phone|Unvollständige Leihgaben brauchen eine Rückfrage.|Lege für {ding} eine Liste der Bestandteile an.|Verdecke die Zeile „{teil}“ und lass die Lücke suchen.|Formuliert eine freundliche Rückfrage, bevor ihr die Rückgabe abschließt.
Vertretung informieren|neighbor document check|Eine Ersatzperson braucht das Einverständnis beider Seiten.|Bestimmt, wer {ding} im Vertretungsfall zurücknehmen darf.|Bittet die Vertretung als Funktionsprobe, {test}.|Ergänzt die Rückmeldung an die verleihende Person und prüft das Zubehör.
Abholfrist setzen|clock * calendar|Auch eine Reservierung kann verfallen.|Setzt für {ding} eine Abholfrist und eine Rückmeldezeit fest.|Spielt eine verpasste Abholung durch, ohne etwas vor die Tür zu legen.|Prüft vor der nächsten Zusage, ob die bisherige Reservierung wirklich beendet ist.
""")

chapter('gepaeck', 'Packproben', 'sack', 'ding schutz griff punkt', """
Ersatzbrille|eye|Eine intakte Brille braucht Schutz vor Druck.|die Ersatzbrille|ein passendes Hartetui|das Etui am Verschluss|die aktuelle Sehstärke
Papierkarte|map|Eine Karte bleibt auch ohne Mobilfunk lesbar.|den Stadtplanausschnitt|eine durchsichtige Hülle|die markierte Faltkante|das Druckdatum
Taschenleuchte|light|Eine kleine Leuchte sollte zügig greifbar sein.|die Taschenlampe|eine gepolsterte Seitentasche|den geriffelten Griff|die Funktion des Schalters
Hygieneartikel|hygiene|Pflegemittel sollen das übrige Gepäck sauber lassen.|den Waschbeutel|eine dichte Umverpackung|die breite Zuglasche|den festen Sitz der Verschlüsse
Wechselsocken|shoe|Ein trockenes Paar lässt sich getrennt mitnehmen.|die Wechselsocken|einen trockenen Stoffbeutel|das weiche Sockenbündel|die passende Größe
Regenschutz|rain|Der Wetterschutz soll ohne komplettes Auspacken erreichbar sein.|die Regenjacke|ein geräumiges Außenfach|die Kapuze|die freie Beweglichkeit
Kontaktliste|phone|Kontaktdaten gehören geschützt ins persönliche Gepäck.|die gefaltete Kontaktliste|einen blickdichten Umschlag|die obere Umschlagkante|die Aktualität der Rufnummern
Trinkflasche|bottle|Übe mit einer leichten, fest verschlossenen Flasche.|die Trinkflasche|ein aufrechtes Flaschenfach|den Flaschenhals|die Dichtheit des Deckels
Persönlicher Snack|food|Wähle geeignete, einzeln verpackte Wegzehrung.|den verpackten Riegel|eine bruchfeste Brotdose|den Dosendeckel|die Verträglichkeit der Zutaten
Wärmende Mütze|coat|Eine Mütze braucht nur wenig Platz im Rucksack.|die Mütze|ein trockenes Innenfach|den breiten Umschlag|den Sitz über den Ohren
""", """
Schutz vor Druck|* bag eye|Für die Probe genügt leichtes Gepäck.|Lege {ding} neben die gepackte Tasche.|Probiere als Aufbewahrung {schutz} aus und halte harte Kanten fern.|Öffne die Tasche wieder und prüfe auf Quetschspuren.
Im Sitzen erreichen|bed bag hands|Teste bequem am Tisch, ohne eine Tasche vom Boden zu heben.|Stelle den leichten Rucksack in bequeme Reichweite.|Öffne das vorgesehene Fach und suche {griff}.|Nimm {ding} heraus, ohne andere Dinge auf den Boden zu legen.
Kleine Packskizze|book * bag|Eine Skizze macht unübersichtliche Innenfächer verständlich.|Zeichne den Rucksack mit Vorderseite und Hauptfach.|Trage {ding} mit einem eindeutigen Zeichen ein.|Vergleiche beim Packen den Plan mit dem tatsächlichen Fach.
Schonender Regencheck|rain document *|Alle Gegenstände bleiben trocken.|Lege {ding} für die Probe beiseite und nutze Papier als Platzhalter.|Probiere als Aufbewahrung {schutz} aus und suche nach offenen Stellen.|Ergänze bei Bedarf eine trockene Innenhülle und packe den echten Gegenstand wieder ein.
Routine vor dem Aufbruch|calendar * check|Ein Wechsel der Jahreszeit ist ein guter Prüfanlass.|Notiere einen Termin zur Sichtung des Notgepäcks.|Nimm {ding} einzeln heraus und prüfe {punkt}.|Halte offenen Ersatzbedarf getrennt vom vorhandenen Bestand fest.
Rucksack gewechselt|bag * eye|Fächer an einer anderen Tasche können ähnlich aussehen.|Nimm {ding} aus dem bisherigen Rucksack.|Prüfe, ob du auch dort {schutz} nutzen kannst.|Kontrolliere die leere Alttasche und aktualisiere die Packliste.
Mit Handschuhen greifen|hands * bag|Kein Zeitdruck bei eingeschränkter Fingerbeweglichkeit.|Ziehe im Sitzen deine Alltagshandschuhe an.|Versuche, erst den Fachverschluss und dann {griff} zu fassen.|Wenn das schwerfällt, verstaue {ding} in einem besser zugänglichen Fach.
Gegen Verlust sichern|bag * check|Teste nur über einer freien Tischfläche.|Lege {ding} ins vorgesehene Fach und schließe die Tasche.|Richte den leichten Rucksack langsam auf und stelle ihn wieder ab.|Prüfe, ob etwas verrutscht ist oder der Verschluss nachgibt.
Erinnerung an Alltagsgebrauch|* document door|Auch kurz entnommene Dinge können beim Aufbruch fehlen.|Nimm {ding} probeweise aus dem Notgepäck.|Lege eine gut sichtbare Erinnerung ins leere Fach.|Prüfe vor dem Zurücklegen {punkt} und entferne erst dann den Hinweis.
Diskrete Suchhilfe|people bag *|Gib die Suche nur mit Zustimmung an eine vertraute Person ab.|Beschreibe mündlich das Fach für {ding}.|Nenne zum Wiedererkennen einen fühlbaren Anhaltspunkt, etwa {griff}.|Lass die Person auf das geschlossene Fach zeigen und korrigiere die Beschreibung.
""")

chapter('wege', 'Zugängliche Wege', 'hilfe', 'ziel haupt alternative frage', """
Bücherei im Altbau|book|Eine Familie sucht einen gut erreichbaren Leseort.|zur Bibliothek|den Eingang am Markt|den Zugang über den Lesegarten|Ist die Rückgabe auch ebenerdig möglich?
Lebensmittelladen|food|Der Einkauf soll mit einem Rollator gelingen.|zum Lebensmittelmarkt|die Drehtür an der Straße|die seitliche Schiebetür|Wo gibt es Platz zum Ausruhen?
Bürgerbüro|document|Für einen Termin wird ein stufenloser Zugang gesucht.|zum Bürgerbüro|die Freitreppe am Rathaus|den ausgeschilderten Hofzugang|Welcher Schalter ist im Erdgeschoss erreichbar?
Bahnhofsvorplatz|car|Ein Treffen mit Gepäck braucht einen eindeutigen Ort.|zum Bahnhof|den Eingang beim Taxistand|die Passage am Busplatz|Welche Zugänge sind derzeit wegen Bauarbeiten eingeschränkt?
Familienzentrum|baby|Der Weg soll mit Kinderwagen nutzbar sein.|zum Familienzentrum|das Gartentor|den Zugang über den Hauptflur|Wo darf der Wagen stehen, ohne Wege zu blockieren?
Gemeindehaus|neighbor|Für ein Treffen wird ein zugänglicher Saal benötigt.|zum Gemeindehaus|die Tür am Kirchplatz|den Seiteneingang zum Saal|Ist der Saal ohne Aufzug erreichbar?
Sporthalle|shoe|Eine Zuschauerin möchte den Weg vor einem Besuch klären.|zur Sporthalle|das Foyer an der Schulstraße|den Eingang am Sportplatz|Wie erreicht man die barrierefreien Sitzplätze?
Öffentliche Toilette|toilet|Vor einem längeren Weg ist die Toilettenfrage offen.|zur öffentlichen Toilette|die Treppe im Park|den Zugang vom unteren Weg|Braucht man einen besonderen Schlüssel?
Beratungsstelle|help|Die Anreise soll ohne Gedränge möglich sein.|zur Beratungsstelle|die Tür an der Haltestelle|den Eingang am Innenhof|Gibt es ein ruhiges Zeitfenster für den Termin?
Postfiliale|document|Der geplante Weg führt mit einem Paket durch das Viertel.|zur Postfiliale|die Stufen an der Ladenzeile|den Zugang durch die Passage|Wann ist die Passage geöffnet?
""", """
Zugänge bestätigen|map * phone|Die Beispielzugänge sind erfunden. Ersetze sie durch örtlich bestätigte Angaben.|Skizziere einen Weg {ziel} und markiere {haupt}.|Zeichne als zweite Möglichkeit {alternative} ein.|Prüfe beide Wege bei der Einrichtung und streiche unbestätigte Varianten.
Aufzug nicht verfügbar|stairs phone check|Die Übung bleibt auf Papier. Plant keine improvisierten Tragelösungen.|Markiere auf der Strecke {ziel} alle Stellen mit Aufzug.|Erkundige dich, ob es über die zweite Möglichkeit ohne Stufen geht. Prüfe dafür {alternative}.|Ist kein geeigneter Weg bestätigt, vereinbare eine andere Lösung mit der Einrichtung.
Termin mit Pause|clock map bed|Eine Sitzpause braucht einen tatsächlich nutzbaren Platz.|Teile den Weg {ziel} in bequeme Abschnitte.|Suche eine bestätigte Sitzgelegenheit vor dem letzten Abschnitt und markiere {haupt}.|Rechne die gewünschte Pause in die Verabredung ein.
Fragen vorab klären|* book phone|Bereite eine Anfrage an die zuständige Stelle vor.|Schreibe dein Anliegen für den Weg {ziel} in einem Satz auf.|Ergänze die passende Frage. {frage}|Bitte um eine genaue Beschreibung für {alternative} und notiere den Auskunftsstand.
Treffpunkt beschreiben|people door map|Vermeide Richtungen wie „da hinten“.|Wähle für den Weg {ziel} einen bestätigten Treffpunkt in Eingangsnähe.|Beschreibe {haupt} mit einem festen Merkmal und der Straßenseite.|Lass die Begleitung auf der Skizze zeigen, wo sie warten würde.
Rückfahrt sichern|car clock phone|Der Rückweg kann andere Öffnungszeiten haben.|Schreibe für den Besuch {ziel} die voraussichtliche Endzeit auf.|Kläre, ob man dann noch über die zweite Route hinauskommt. Prüfe {alternative}.|Vereinbare einen erreichbaren Abholpunkt und einen Kontakt bei Verspätung.
Engstelle auf dem Plan|map tools check|Für eine verlässliche Aussage zählt die tatsächlich freie Breite.|Zeichne alle Türen auf dem Weg {ziel} ein.|Frage nach der lichten Durchgangsbreite für {haupt}.|Vergleiche sie mit dem Platzbedarf der eigenen Hilfe und berücksichtige Wendeflächen.
Weg ohne Mobilfunk|document door eye|Halte die Wegkarte frei von privaten Gesundheitsangaben.|Skizziere den Weg {ziel} ab der letzten Haltestelle.|Kennzeichne {haupt} mit einem Symbol und {alternative} mit einem anderen.|Lass beide Punkte auf der Papierfassung ohne Telefon wiederfinden.
Begleitung abstimmen|people * hands|Die Person, die Unterstützung möchte, entscheidet über die Hilfe.|Frage, welche Abschnitte auf dem Weg {ziel} gemeinsam gegangen werden sollen.|Besprecht, ob ihr für die Ankunft {haupt} oder {alternative} prüfen wollt.|Vereinbart ein Zeichen für eine Pause und wie ihr die Verabredung abbrecht.
Baustelle eintragen|stop map check|Ein gesperrter Weg scheidet in der Planung aus.|Streiche in der Übungsskizze für den Weg {ziel} probeweise {haupt}.|Prüfe für die Umplanung {alternative} auf Stufen und Öffnungszeiten.|Lasse die Ausweichroute vor der Fahrt von der Einrichtung bestätigen.
""")

chapter('zeigen', 'Verständigung', 'hilfe', 'bitte symbol antwort', """
Schlecht verstandene Ansage|radio|Eine Person kann längeren Durchsagen schwer folgen.|Bitte schreiben Sie die Hauptaussage auf.|einen Stift|eine kurze Notiz
Ruhe im Wartebereich|people|Mehrere Stimmen gleichzeitig erschweren ein Gespräch.|Bitte sprechen wir an einem ruhigeren Ort.|ein durchgestrichenes Lautsprechersymbol|einen ruhigen Gesprächsplatz
Platz für eine Gehhilfe|stairs|Auf der Fläche vor einem Sitz wird mehr Platz benötigt.|Bitte lassen Sie Platz für meinen Rollator.|einen Rollator|eine freie Stellfläche neben dem Sitz
Sitzgelegenheit erfragen|bed|Längeres Stehen fällt gerade schwer.|Wo kann ich mich hinsetzen?|einen Stuhl|einen erreichbaren Sitzplatz
Weg zur Toilette|toilet|Der Weg zur nächsten zugänglichen Toilette ist unklar.|Bitte zeigen Sie mir den Weg zur barrierefreien Toilette.|ein WC-Zeichen|eine Wegskizze zum passenden WC
Lesbare Nummer|eye|Die kleine Anzeige im Wartezimmer lässt sich schwer erkennen.|Bitte zeigen Sie mir die Nummer in großer Schrift.|eine große Ziffer|eine gut lesbare Nummer
Langsamer sprechen|people|Eine mündliche Auskunft enthält viele Einzelheiten.|Bitte sprechen Sie langsam und machen Sie Pausen.|ein Pausezeichen|eine Erklärung in kurzen Abschnitten
Eigene Kommunikationshilfe|phone|Das Schreiben auf dem Gerät braucht etwas Zeit.|Bitte warten Sie, bis ich fertig getippt habe.|eine Tastatur|genug Zeit für die Eingabe
Begleitperson finden|neighbor|Eine bekannte Person wartet an einem vereinbarten Ort.|Bitte helfen Sie mir, meine Begleitung zu erreichen.|zwei Personen|Unterstützung bei der Kontaktaufnahme
Stufenlosen Eingang finden|door|Ein Pfeil an der Treppe fehlt.|Wo ist der Eingang ohne Stufen?|eine Rampe|eine Wegangabe zum geeigneten Eingang
""", """
Zeigekarte entwerfen|document * eye|Die Karte gehört der Person, die sie benutzt.|Schreibe gut lesbar „{bitte}“ auf ein Blatt.|Zeichne daneben {symbol}.|Lass die nutzende Person Textgröße und Zeichen auswählen.
Antwort prüfen|people * check|Spielt beide Gesprächsrollen in Ruhe durch.|Zeige die Karte „{bitte}“ einer vertrauten Person.|Lass sie die Bitte in eigenen Worten wiedergeben.|Kläre, ob die Antwort wirklich hilft. Das Ziel ist {antwort}.
Schwarz-Weiß-Druck|* document eye|Farbe allein darf keine Bedeutung tragen.|Setze den Satz „{bitte}“ in dunkler Schrift auf hellen Grund.|Ergänze {symbol} mit kräftigem Umriss und drucke ohne Farbe.|Prüfe bei üblichem Leseabstand, ob alles unterscheidbar bleibt.
Bitte als lokale Notiz|phone * bag|Der private Geräteschutz bleibt eingeschaltet.|Speichere „{bitte}“ als lokale Notiz auf dem eigenen Gerät.|Übe, nur diese Notiz zu zeigen, ohne das Telefon weiterzureichen.|Stecke zusätzlich eine Papierkarte zur persönlichen Ausrüstung.
Kurze Sprachaufnahme|phone people check|Nimm ausschließlich die eigene Stimme auf.|Sprich „{bitte}“ langsam ins Aufnahmegerät.|Höre die Aufnahme bei angenehmer Lautstärke mit einer Vertrauensperson an.|Lässt sich daraus die gewünschte Hilfe erkennen? Erwartet wird {antwort}.
Auswahl mit dem Finger|hands * eye|Große Abstände helfen beim gezielten Zeigen.|Schreibe „{bitte}“ neben eine deutlich getrennte zweite Bitte.|Ergänze für die erste Auswahl {symbol}.|Lass beide Möglichkeiten im Sitzen ausprobieren und passe die Abstände an.
Bestätigung ohne Worte|* hands people|Ein Ja oder Nein muss für beide eindeutig sein.|Spielt eine Begegnung mit der Bitte „{bitte}“ nach.|Vereinbart je ein bequemes Signal für Zustimmung und Ablehnung.|Probiert eine unpassende Antwort aus und korrigiert sie nach dem Signal.
Übersetzung gegenlesen|book people check|Lasst einen vertrauten sprachkundigen Menschen helfen.|Übertrage „{bitte}“ in die gewünschte Alltagssprache.|Bitte eine zweite Person um eine unabhängige Rückübersetzung.|Vergleicht das Ergebnis mit dem Ziel der Bitte. Gemeint ist {antwort}.
Schnell im Kartenring|bag * clock|Ordne die Karten nach persönlicher Nutzung.|Gib der Karte „{bitte}“ einen fühlbaren Rand am oberen Ende.|Kennzeichne die Vorderseite durch ein Bild. Zeichne {symbol}.|Teste ohne Eile, ob die Karte zwischen anderen leicht zu finden ist.
Eigene Worte wählen|people document *|Der Wortlaut darf zum persönlichen Sprachgebrauch passen.|Lies „{bitte}“ mit der Person, die Unterstützung wünscht.|Ersetzt unpassende Wörter und entfernt überflüssige Erklärungen.|Lasst die gekürzte Version vorlesen und prüft, ob die gewünschte Hilfe klar bleibt.
""")

chapter('akte', 'Unterlagen ordnen', 'doku', 'papier feld stelle anlass', """
Geburtsnachweis|document|Für die Übung reicht ein beschriftetes leeres Blatt.|die Geburtsurkunde|den Geburtsort|das zuständige Standesamt|einer Änderung des Namens
Wohnraumnachweis|home|Legt für die Probe einen Mustervertrag an.|den Mietvertrag|den Mietbeginn|die Hausverwaltung|einem Vertragsnachtrag
Hausratschutz|home|Übt mit erfundener Vertragsnummer.|den Versicherungsschein|die Vertragsnummer|die Versicherung|einem Tarifwechsel
Abschlussnachweis|book|Eine Übungskopie kann nur aus Überschriften bestehen.|das Abschlusszeugnis|das Abschlussjahr|die ausstellende Schule|einem weiteren Abschluss
Fahrzeugunterlagen|car|Nutzt eine fiktive Fahrzeugbezeichnung.|die Zulassungsbescheinigung|die Fahrzeugkennung|die Zulassungsstelle|einem Fahrzeugwechsel
Familienstand|people|Ein neutraler Umschlag steht für die geschützte Urkunde.|die Eheurkunde|den Ort der Eheschließung|das beurkundende Standesamt|einer amtlichen Berichtigung
Arbeitsverhältnis|calendar|Ein Musterblatt ersetzt vertrauliche Vertragsdetails.|den Arbeitsvertrag|das Eintrittsdatum|die Personalstelle|einer neuen Vereinbarung
Rentenauskunft|document|Probiert die Ablage mit einer ausgedachten Nummer aus.|die Rentenauskunft|das Ausstellungsdatum|den Rentenversicherungsträger|einer neueren Auskunft
Eigentumsunterlagen|home|Ersetzt das Original im Planspiel durch einen leeren Umschlag.|den Grundbuchauszug|die Grundstücksbezeichnung|das Grundbuchamt|einem Eigentumswechsel
Handwerkerrechnung|tools|Eine Musterrechnung genügt für den Ablagetest.|die Reparaturrechnung|die Rechnungsnummer|den ausführenden Betrieb|einer Rechnungskorrektur
""", """
Register einrichten|* document book|Finde die Unterlage mit einem neutralen Stichwort.|Ordne {papier} einem beschrifteten Register zu.|Vermerke im geschützten Index die Mappe und das Fach.|Prüfe die Zuordnung mit einer leeren Stellvertreterseite.
Ersatzweg klären|document phone check|Die ausstellende Stelle kann die Voraussetzungen erklären.|Stelle dir vor, du findest {papier} nicht mehr.|Notiere für eine erste Auskunft {stelle}.|Prüfe dort vorab den offiziellen Weg für eine erneute Ausfertigung.
Kopie lesbar halten|* eye document|Eine Kopie ersetzt ein vorgeschriebenes Original nicht automatisch.|Lege {papier} als Muster mit frei erfundenen Daten an.|Erstelle eine Probekopie und suche darauf {feld}.|Kontrolliere Ränder, Rückseiten und alle Seitenzahlen auf Vollständigkeit.
Alte Version erkennen|calendar * check|Bestehende Originale bleiben unangetastet.|Lege für {papier} zwei unterschiedlich datierte Muster an.|Spiele die Ablage nach {anlass} durch.|Markiere im Register die aktuelle Fassung und trenne ältere Unterlagen davon.
Schutz vor Nässe|rain document eye|Nutze ausschließlich trockenes Testmaterial.|Wähle für {papier} eine passende Schutzhülle.|Lege leere Blätter im gleichen Format ein und schließe die Hülle.|Prüfe, ob Ecken herausstehen oder die Naht unter Spannung steht.
Vertretung einweisen|neighbor book check|Nur ausdrücklich berechtigte Personen erhalten Zugang.|Wählt für {papier} einen neutralen Eintrag im Musterregister.|Lasst die Vertrauensperson die richtige Mappe anhand der Ablagehilfe finden.|Prüft anschließend gemeinsam, wer das echte Dokument einsehen darf.
Privaten Scan prüfen|phone eye stop|Übe ohne Cloud-Upload mit einem erfundenen Beispiel.|Fotografiere {papier} als Muster vor neutralem Hintergrund.|Vergrößere {feld} und kontrolliere alle Blattränder.|Lösche die Testaufnahme und entscheide, wo echte Kopien geschützt liegen könnten.
Suchhilfe für Rückfragen|book * phone|Vertrags- oder Personendaten gehören nicht auf öffentliche Listen.|Vermerke für {papier} die zuständige Stelle in einem privaten Verzeichnis.|Vermerke für Rückfragen, wo du {feld} findest.|Prüfe die Kontaktdaten unabhängig über die offizielle Seite.
Mappe für unterwegs|bag * eye|Leere Hüllen sind für den Probelauf ausreichend.|Plane für {papier} ein geschütztes Fach im Notgepäck.|Prüfe an einem Muster, ob das Format ohne Knicke hineinpasst.|Trenne die Transportliste von der Liste der sicher zu Hause verwahrten Originale.
Rückgabe nach Benutzung|document clock check|Ein Platzhalter erinnert an eine Entnahme.|Entnimm {papier} als Muster aus der Mappe.|Stecke einen Rückgabezettel mit Zweck und Datum ins Fach.|Lege das Muster zurück und gleiche den Platz mit dem Register ab.
""")

chapter('wasserstand', 'Wetterschutz planen', 'vorflut', 'lager sache neu schaden', """
Fotoalben unten im Schrank|book|Trockenübung bei normaler Wetterlage. Nimm eine leere Hülle.|im untersten Schrankfach|die Fotoalben|ein höheres Wohnregal|verklebte Bildseiten
Papiere im Kellerbüro|document|Für das Planspiel bleibt das Kellerbüro unbetreten.|im Kellerbüro|die Aktenordner|einen verschließbaren Schrank im Wohngeschoss|unlesbare Nachweise
Kinderbücher in Bodenkisten|baby|Übe an einem leeren Bücherkarton bei trockenem Wetter.|in der niedrigen Spielecke|die Kinderbücher|ein gut erreichbares Bücherfach weiter oben|aufgeweichte Pappe
Bettzeug im Untergeschoss|bed|Plant die Lagerung am Tisch und ohne schwere Lasten.|im Abstellraum unter dem Hof|das Gästebettzeug|eine trockene Truhe im Obergeschoss|durchnässte Textilien
Trockenfutter am Boden|pet|Das Planspiel nutzt einen leeren Futterbeutel.|am Boden der Vorratskammer|das Tierfutter|ein trockenes Fach im Wohngeschoss|unbrauchbare Futtervorräte
Wanderschuhe unter der Treppe|shoe|Übt ausschließlich bei trockenen und sicheren Verhältnissen.|im niedrigen Schuhfach|die Wanderschuhe|einen geschlossenen Schuhschrank weiter oben|beschädigtes Leder
Erinnerungen aus Stoff|coat|Eine leere Schachtel steht für empfindliche Andenken.|in der bodennahen Kommode|die handgenähten Stücke|eine Wohnzimmerschublade in sicherer Höhe|verfärbte Stoffe
Ersatzhygiene im Souterrain|hygiene|Hier reicht eine Bestandsliste auf Papier.|im tief gelegenen Bad|die Hygienevorräte|ein trockenes Fach im oberen Bad|beschädigte Hygieneverpackungen
Spiele im Hobbyraum|people|Nur den Grundriss verwenden, keine Räume bei Wassergefahr betreten.|im tiefen Hobbyraum|die Gesellschaftsspiele|ein Regal im Familienzimmer|verzogene Spielbretter
Schulhefte auf niedriger Ablage|book|Plant vorab mit einem leeren Heft als Muster.|auf dem bodennahen Brett|die Schulunterlagen|ein Fach am oberen Schreibtisch|verlorene Mitschriften
""", """
Lagerhöhe hinterfragen|flood * home|Hochwasser kann höher steigen als erwartet.|Markiere die bisherige Lagerung {lager} im Wohnungsplan.|Prüfe anhand örtlicher Gefahrenkarten, ob dort Wasser eindringen könnte.|Suche für {sache} vorsorglich einen Platz außerhalb gefährdeter Bereiche.
Platzbedarf abschätzen|* tools check|Für diese Probe muss niemand etwas tragen.|Schätze auf Papier den Platzbedarf für {sache}.|Miss bei trockenen Verhältnissen einen ungefährlichen Alternativplatz aus, etwa {neu}.|Prüfe Erreichbarkeit und sichere Belastbarkeit, bevor du den Platz nutzt.
Verlust einschätzen|* book check|Personenschutz geht jeder Sachrettung vor.|Beschreibe für {sache} die mögliche Folge eines Wassereintritts.|Trage als Beispiel „{schaden}“ in eine Verlustliste ein.|Entscheide, welche Vorsorge bereits vor einer Warnung sinnvoll ist.
Kein Weg nach unten|stop flood people|Bei Hochwasser bleiben Keller und andere gefährdete Bereiche tabu.|Markiere im Planspiel {sache} als zurückgeblieben.|Streiche alle Wege in bedrohte Räume zur Bergung.|Erkläre im Haushalt, warum der Platz {lager} vorab überprüft werden sollte.
Regalfach reservieren|home * eye|Schwere Gegenstände gehören nicht über Kopfhöhe.|Betrachte für {sache} einen möglichen neuen Platz, etwa {neu}.|Prüfe auf dem Plan, ob Fluchtwege oder Türen frei bleiben.|Reserviere nur sicher erreichbare, stabile und trockene Ablageflächen.
Inventarbild planen|phone * document|Aufnahmen bleiben geschützt und frei von fremden Personendaten.|Zeichne den bisherigen Platz {lager} als Ausschnitt einer Inventarliste.|Ergänze ein Beispielfoto mit einer leeren Hülle für {sache}.|Speichere den Inventarhinweis getrennt vom gefährdeten Lagerort.
Ersatz bei Sperrung|stop * phone|Nimm für die Übung an, dass das Haus vorübergehend gesperrt ist.|Streiche {sache} vorübergehend aus der verfügbaren Ausstattung.|Kläre, ob ihr Ersatz, eine Kopie oder vorerst gar nichts benötigt.|Notiere einen sicheren Beschaffungsweg ohne Rückkehr ins Gebäude.
Unauffälliges Etikett|document * eye|Private Inhalte brauchen keine ausführliche Außenbeschriftung.|Entwirf ein knappes Kürzel für {sache}.|Trage es zusammen mit dem bisherigen Platz {lager} ins private Verzeichnis ein.|Lass eine berechtigte Person das Kürzel zuordnen und den neuen Platz benennen.
Einräumen nach dem Umzug|bag home check|Prüft schon beim Einrichten die Gefährdung der Lagerräume.|Zeichne die geplante Lagerung {lager} auf einen Grundriss.|Spiele als mögliche Folge „{schaden}“ durch.|Plane für {sache} von Anfang an eine besser geschützte Ablage ein.
Vor der Regenzeit|calendar * check|Die Kontrolle erfolgt im Alltag ohne Unwetterwarnung.|Lege einen Prüftermin für die Lagerung {lager} fest.|Vergleiche bei diesem Termin die Liste für {sache} mit dem vorgesehenen Lagerort.|Halte fest, ob neuer Platz gebraucht wird und wer ihn vorbereiten kann.
""")

chapter('hitze', 'Wetterschutz planen', 'sommer', 'termin pause ausweich', """
Besuch auf dem Wochenmarkt|bag|Im Sommer kann sich die gepflasterte Marktfläche stark erwärmen.|den Markteinkauf|ein Geschäft am Platzrand|eine Bestellung zur Abholung
Spaziergang mit Großeltern|neighbor|Für gemeinsame Wege zählt das Tempo aller Beteiligten.|den Familienausflug|eine schattige Parkbank|ein Treffen in der kühleren Wohnung
Warten am Bus|car|Ein gläsernes Wartehäuschen bietet nicht immer wirksamen Schatten.|die Busfahrt|eine überdachte Passage|eine spätere Verbindung
Bücherrückgabe|book|Eine schwere Tasche macht den Hinweg anstrengend.|die Bücherrückgabe|das Foyer der Bibliothek|eine Verlängerung der Leihfrist
Behördentermin|document|Auf dem Vorplatz des Amts gibt es wenig Schatten.|den Behördengang|ein kühler Wartebereich im Gebäude|eine digitale Auskunft
Weg zur Musikschule|people|Der Unterricht endet in der warmen Tageszeit.|die Abholung vom Unterricht|ein schattiger Innenhof|eine Abholvereinbarung im Gebäude
Freibühne im Stadtpark|sun|Der geplante Zuschauerbereich liegt in der Sonne.|den Veranstaltungsbesuch|ein schattiger Platz hinter den Sitzreihen|ein späterer Veranstaltungstag
Fahrt zum Familienfest|car|Bei mehreren Umstiegen können lange Pausen entstehen.|die Anreise zur Feier|die kühle Bahnhofshalle|eine direkte Verbindung am Abend
Sportzuschauer am Spielfeld|shoe|Am Spielfeldrand fehlen oft schattige Plätze.|den Besuch beim Turnier|das geöffnete Vereinsheim|ein Treffen nach dem Spiel
Besuch im Stadtgarten|tree|Die Schattenflächen im Garten wandern über den Tag.|den Gartenbesuch|ein schattiger Laubengang|ein Besuch am frühen Morgen
""", """
Schatten einzeichnen|map sun *|Alle Prüfungen erfolgen vorab ohne Aufenthalt in der Hitze.|Skizziere für {termin} die längsten ungeschützten Abschnitte.|Suche eine schattigere Strecke und prüfe eine Pausenmöglichkeit. Denkbar wäre {pause}.|Streiche einen Abschnitt ganz, wenn kein geeigneter Schutz verfügbar ist.
Kühlere Zeit finden|clock heat calendar|Auch am Abend kann es noch heiß sein.|Vergleiche für {termin} die stündliche örtliche Vorhersage.|Prüfe, welche Öffnungszeit in eine weniger belastende Phase fällt.|Plane bei anhaltender Hitze um. Eine Möglichkeit wäre {ausweich}.
Trinkpause vorbereiten|bottle * check|Persönliche ärztliche Vorgaben haben Vorrang.|Lege für {termin} ein geeignetes Getränk bereit.|Zeichne den Weg zu einer Pause ein. Dafür käme etwa {pause} infrage.|Kläre, wo du bei Bedarf verlässlich Trinkwasser bekommst.
Wartezeit wächst|clock people sun|Spielt eine Verzögerung am Tisch durch.|Verlängert im Probeplan für {termin} die Zeit im Freien.|Prüft, ob ihr währenddessen an einen kühlen Ort wechseln könnt. Als Beispiel dient {pause}.|Vereinbart, wann ihr stattdessen verschiebt oder absagt.
Kontakt halten|phone * clock|Absprachen funktionieren ohne Standortfreigabe.|Besprecht für {termin}, wer eine kurze Ankunftsnachricht wünscht.|Legt einen sinnvollen Zeitpunkt für eine Nachfrage bei Verzögerung fest.|Formuliert eine knappe Nachricht für den Fall einer Planänderung.
Kleidung und Sonnenschutz|coat sun bag|Schatten und zeitliche Verlegung bleiben wichtig.|Lege für {termin} leichte, bedeckende Kleidung und Sonnenschutz bereit.|Prüfe im Zimmer, ob die Kopfbedeckung das Sichtfeld frei lässt.|Packe die Ausrüstung so ein, dass sie vor dem sonnigen Abschnitt erreichbar ist.
Mit Begleitung entscheiden|people heat check|Jede beteiligte Person darf die Verabredung absagen.|Frage vorab, ob alle {termin} auch bei Hitze wahrnehmen möchten.|Besprecht eine Alternative. Infrage käme {ausweich}.|Legt fest, wie eine Absage alle erreicht, bevor jemand aufbricht.
Rückweg mitdenken|map clock home|Der schönste Schattenplatz kann später geschlossen sein.|Notiere für {termin} auch die erwartete Rückkehrzeit.|Suche eine noch geöffnete Abkühlmöglichkeit für den Rückweg. Möglicherweise eignet sich {pause}.|Fehlt ein geeigneter Rückweg, verlege das Vorhaben.
Kurze Wege bevorzugen|* map shoe|Weniger Gepäck kann die Belastung verringern.|Liste für {termin} alle zusätzlichen Besorgungen auf.|Streiche Umwege und sortiere entbehrliche Lasten aus.|Überprüfe, ob stattdessen eine andere Lösung passt. Denkbar wäre {ausweich}.
Hitzewarnung einplanen|phone sun stop|Diese Probe findet am Tisch bei normaler Temperatur statt.|Suche vorab den örtlichen Zugang zu amtlichen Hitzewarnungen für {termin}.|Markiere den Zeitpunkt, an dem ihr die aktuelle Lage vor der Abfahrt prüft.|Plant bei zu großer Belastung um. Eine Möglichkeit wäre {ausweich}.
""")

chapter('abholen', 'Familienalltag', 'hilfe', 'wer ort anker verwechslung', """
Ende der Kita-Zeit|baby|Übung nur unter Erwachsenen und mit fiktiven Namen.|die Kita-Leitung|am Haupteingang der Kita|das blaue Gartentor|den Lieferzugang
Grundschule am Mittag|book|Die Regeln der Schule bestimmen die echte Übergabe.|das Schulsekretariat|an der betreuten Schulausgabe|die Uhr über der Tür|den Seiteneingang zum Schulhof
Ferienangebot im Park|tree|Die Gruppe bleibt bei der zuständigen Aufsicht.|die Ferienbetreuung|am vereinbarten Gruppenplatz|das beschriftete Gruppenzelt|den allgemeinen Parkeingang
Musikkurs|people|Besprecht die Abholung, ohne Kinder unter Zeitdruck zu setzen.|die Kursleitung|im Foyer der Musikschule|die Garderobe am Klavier|den Bühneneingang
Training in der Halle|shoe|Übt an einer Skizze mit der vereinbarten Aufsicht.|das Trainerteam|beim Hallendienst|den Empfangstresen|den Zugang zu den Umkleiden
Geburtstagsbesuch|home|Erwachsene sprechen die Übergabe direkt miteinander ab.|die einladende Familie|an der Wohnungstür|das verabredete Klingelschild|die benachbarte Haustür
Rückkehr vom Ausflug|car|Auch bei später Ankunft gilt die vereinbarte Aufsicht.|die Ausflugsleitung|am betreuten Ankunftsort|die Haltestellennummer|den Abfahrtsplatz gegenüber
Vorlesestunde|book|Eine vertraute Person holt das Kind am vereinbarten Ort ab.|die Veranstaltungsleitung|an der Kindertheke|das Bücherbild an der Theke|den Rückgabeschalter
Schulfest mit mehreren Toren|door|Ein großes Gelände macht genaue Absprachen wichtig.|die Klassenleitung|beim Stand der Klasse|das Klassenschild|den Informationsstand am Tor
Werkstatt für Kinder|tools|Alle Absprachen erfolgen mit den verantwortlichen Erwachsenen.|die Werkstattleitung|im betreuten Vorraum|die orange Sitzbank|den Werkstattausgang zum Hof
""", """
Orte auseinanderhalten|map * people|Alle genannten Merkmale sind Übungsbeispiele.|Zeichnet die vereinbarte Übergabe {ort} auf einen fiktiven Plan.|Markiert als Erkennungsmerkmal {anker} und streicht {verwechslung}.|Lasst eine berechtigte Abholperson den Treffpunkt auf dem Plan finden.
Berechtigung fehlt|document stop phone|Eine mündliche Behauptung genügt für die Probe nicht.|Stellt euch vor, eine unbekannte Person wartet {ort} auf das Kind.|Stoppt die Übergabe und bezieht die zuständige Stelle ein, hier {wer}.|Prüft den vorgesehenen Berechtigungsnachweis und klärt offene Fragen vorab.
Abholung verspätet|clock phone people|Das Kind wartet beaufsichtigt nach der örtlichen Absprache.|Plant eine verspätete Ankunft {ort} ein.|Formuliert für die Übung eine Nachricht an {wer}.|Vereinbart eine bestätigte Lösung für die Wartezeit und eine Rückmeldung.
Mobiltelefon vergessen|book * check|Verwahrt private Kontakte geschützt.|Notiert als Anlaufstelle für die Übergabe {ort} den Kontakt für {wer}.|Ergänzt eine zuvor autorisierte Ersatzperson auf Papier.|Findet ohne Telefonadressbuch die bestätigte Kontaktmöglichkeit.
Übergabe nachfragen|people * check|Für diese Übung spielt ihr beide Rollen selbst.|Vereinbart eine persönliche Übergabe {ort}.|Lasst eine Person den Treffpunkt beschreiben und dabei {anker} nennen.|Bestätigt einander ausdrücklich, wer ab jetzt die Aufsicht hat.
Zwei Abholpläne|calendar people stop|Nur eine bestätigte Fassung gilt.|Schreibt zwei widersprüchliche Absprachen zur Abholung {ort}.|Fragt im Rollenspiel über den bekannten Kontakt bei der zuständigen Seite nach. Das ist hier {wer}.|Streicht die ungültige Fassung und informiert beide Abholpersonen.
Eingang verlegt|door phone map|Ein neues Ziel braucht die Bestätigung der zuständigen Betreuung.|Kennzeichnet auf dem Plan die bisherige Abholung {ort} als verlegt.|Prüft die Nachricht über einen bekannten Kontakt für {wer}.|Legt erst nach Bestätigung einen anderen betreuten Übergabepunkt fest.
Schlecht sichtbares Merkmal|eye * map|Ein Schild kann im Gedränge verdeckt sein.|Skizziert für die Abholung {ort} zunächst {anker}.|Deckt dieses Merkmal auf dem Papier ab und ergänzt einen zweiten festen Hinweis.|Prüft, ob sich damit {verwechslung} sicher ausschließen lässt.
Vertretung einarbeiten|people document phone|Die Vertretung braucht eine gültige Abholberechtigung.|Beschreibt einer zugelassenen Ersatzperson den Ablauf {ort}.|Kläre vorab, welchen Nachweis {wer} für die Abholung verlangt.|Lasst die Vertretung das Verfahren und die Ansprechstelle wiederholen.
Plan nach Wechsel prüfen|calendar document check|Eine neue Gruppe kann andere Abholregeln haben.|Nehmt den bisherigen Plan für die Übergabe {ort} zur Hand.|Klärt Regeln und Erreichbarkeit direkt über {wer}.|Ersetzt veraltete Zettel und entfernt abgelaufene Berechtigungen.
""")

chapter('spielen', 'Familienalltag', 'rat', 'figur ort ding laut', """
Bär in der Regenpause|rain|Ein kleiner Bär wartet im Trockenen, bis der Regen vorbei ist.|der Bär|in der Leseecke|einen bunten Schirm|das Tropfen am Fenster
Ente im Wartezimmer|clock|Eine Ente sucht Beschäftigung beim Warten.|die Ente|im Wartebereich|ein Bilderbuch|das Ticken der Uhr
Fuchs bei Oma|home|Der Fuchs verbringt einen Nachmittag in einer anderen Wohnung.|der Fuchs|bei Oma|ein vertrautes Kissen|das Klappern der Teetassen
Kaninchen beim Umzug|bag|Das Kaninchen wünscht sich einen vertrauten Tagesablauf.|das Kaninchen|im neuen Zimmer|eine Kuscheldecke|das Rascheln von Papier
Dachs im Ferienhaus|bed|Der Dachs möchte vor dem Einschlafen zur Ruhe kommen.|der Dachs|im Gästezimmer|ein Nachtlicht|das leise Umblättern
Katze in der Bücherei|book|Die Katze entdeckt eine ruhige Ecke für eine Pause.|die Katze|zwischen den Bücherregalen|ein rotes Sitzkissen|das Schieben eines Buchwagens
Igel beim Familienbesuch|people|Dem Igel reden zu viele Erwachsene gleichzeitig.|der Igel|im Wohnzimmer|eine Stoffpuppe|das Summen einer Melodie
Otter auf Zugreise|car|Der Otter hätte gern eine Geschichte für die lange Fahrt.|der Otter|im Zugabteil|ein Suchbild|das Rollen der Räder
Eule in der Turnhalle|shoe|Die Eule möchte sich an einen großen fremden Raum gewöhnen.|die Eule|in der Sporthalle|eine weiche Matte|das Quietschen der Schuhe
Hase beim Stromausfall|light|Der Hase möchte wissen, was die Familie ohne Bildschirm spielt.|der Hase|am Küchentisch|ein Malbuch|das Streichen eines Buntstifts
""", """
Gemeinsames Erzählspiel|* people book|Eine erwachsene Bezugsperson bleibt dabei. Das Kind bestimmt das Tempo.|Beginnt mit dem Satz „Heute wartet {figur} {ort}.“|Baut gemeinsam {ding} in die Geschichte ein.|Lasst das Kind entscheiden, wie die Geschichte freundlich endet.
Wunsch ausdrücken|people * hands|Das Kind darf auch ohne Worte antworten.|Erzählt, dass {figur} {ort} eine Pause braucht.|Probiert einen kurzen Wunsch oder ein Handzeichen für eine Pause aus.|Die erwachsene Figur reagiert darauf und beendet das Spiel auf Wunsch.
Geräusch zuordnen|* people eye|Bleibt bei leisen, vertrauten Klängen und verzichtet auf Schreckeffekte.|Überlegt, was {figur} {ort} wohl hören kann.|Beschreibt zum Beispiel {laut}, ohne es laut nachzumachen.|Sucht zusammen eine harmlose Quelle für das Geräusch.
Vertrautes malen|book * people|Verwendet altersgerechtes Material unter Aufsicht.|Malt gemeinsam den Platz, an dem {figur} wartet.|Ergänzt auf dem Bild {ding}.|Lasst das Kind zeigen, wo auf dem Bild eine vertraute Person sitzen könnte.
Ein Spiel ohne Bildschirm|hands * people|Der Raum bleibt gut beleuchtet.|Stellt euch vor, {figur} sucht {ort} ein Spiel.|Beschreibt {ding} mit Hinweisen auf Form oder Farbe.|Wechselt die Rollen und hört auf, sobald die Lust nachlässt.
Erst dann später|clock document *|Eine kleine Reihenfolge macht Wartezeit verständlicher.|Zeichnet drei Bildfelder für die Geschichte {ort}.|Malt zuerst die Ankunft, dann als Beschäftigung {ding}.|Lasst das Kind zeigen, was {figur} als Nächstes machen könnte.
Nähe oder Abstand|people hands *|Das Kind wählt selbst, wie viel Nähe angenehm ist.|Überlegt, wie {figur} {ort} um Gesellschaft bitten könnte.|Spielt mit Worten durch, wie eine vertraute Person erst nachfragt.|Probiert als zweite Antwort den Wunsch nach etwas mehr Platz aus.
Gefühle benennen|* eye people|Alle Antworten sind freiwillig.|Frage, wie sich {figur} {ort} vielleicht fühlt.|Zeichnet zwei unterschiedliche Gesichtsausdrücke zu der Szene.|Frage, welche Hilfe die Figur sich wünschen könnte, und höre zu.
Kleine Erinnerung|bag * home|Ein Bild kann eine vertraute Routine unterwegs in Erinnerung rufen.|Zeichnet für die Geschichte {ort} als Merkzeichen {ding}.|Überlegt, woran {figur} dadurch erinnert wird.|Vereinbart, welche Zeichnung beim nächsten Ausflug mitgenommen werden darf.
Ruhiger Abschluss|book * bed|Vermeidet belastende Details und beendet das Spiel rechtzeitig.|Erzählt, dass {figur} {ort} eine vertraute Stimme hört.|Erzählt, wie {laut} allmählich leiser wird.|Schließt mit einem vertrauten Satz und fragt, ob noch etwas offen ist.
""")

ORIGINS['tierhilfe'] = {'name': 'ASB Kreisverband Mettmann · Vorsorge für Haustiere und Assistenzhunde',
                        'url': 'https://www.asb-me.de/vorsorge/haustiere-und-assistenzhunde/'}
chapter('tier', 'Tierbetreuung', 'tierhilfe', 'bedarf merkmal ort', """
Gewohntes Tierfutter|food|Das gewohnte Futter lässt sich vorab anhand der Packung bestimmen.|das Tierfutter|die vertraute Sorte|im geschlossenen Vorratsbehälter
Trinknapf für unterwegs|bowl|Ein sauberer Napf erleichtert die gewohnte Wasserversorgung.|den Wassernapf|den standsicheren Boden|in der sauberen Napftasche
Transportbox für die Katze|pet|Nur die leere Box prüfen. Das Tier bleibt ungestört.|die Transportbox|die passende Größe|am gewohnten Ruheplatz
Unterwegs mit dem Hund|pet|Die Probe erfolgt ohne Anlegen am Tier.|das Hundegeschirr|die zum Tier passende Größeneinstellung|beim Leinenhaken
Saubere Einstreu|hygiene|Geeignete Einstreu gehört auch in einen Betreuungsplan.|die Einstreu|die für die Tierart geeignete Ausführung|im trockenen Vorratsfach
Gewohnte Liegeunterlage|bed|Ein vertrauter Liegeplatz kann auch unterwegs hilfreich sein.|die Liegedecke|den unbeschädigten Stoff|im sauberen Wäschebeutel
Beutel für Tierabfälle|hygiene|Entsorgungsmaterial bleibt vom Tierfutter getrennt.|die Abfallbeutel|die passende Beutelgröße|in der separaten Hygienetasche
Leine für den Spaziergang|pet|Für die Sichtprüfung genügt die abgelegte Leine.|die Führleine|den unbeschädigten Verschluss|an der Garderobe
Futter für den Pflanzenfresser|food|Berücksichtige den tierartspezifischen Bedarf der eigenen Tiere.|das Futterheu|die trockene und saubere Beschaffenheit|im geeigneten Heulager
Futternapf der Katze|bowl|Die Katze soll einen eigenen sauberen Fressplatz haben.|den Futternapf|die gut zu reinigende Oberfläche|im Fach für Tiergeschirr
""", """
Platz zeigen|pet * people|Übe ohne das Tier umzusetzen oder zu wecken.|Vereinbare mit einer vertrauten Betreuung eine kurze Einweisung für {bedarf}.|Zeige den tatsächlichen Aufbewahrungsort, beispielsweise {ort}.|Lass die Betreuung den Ort selbst beschreiben.
Sichtprobe notieren|* eye check|Ungeeignetes Zubehör oder Futter bleibt außer Gebrauch.|Nimm {bedarf} in die persönliche Tierliste auf.|Prüfe als wichtigen Punkt {merkmal}.|Vermerke offene Fragen für die Tierarztpraxis oder den Fachhandel.
Ersatz vorab klären|* phone calendar|Bleibe bei der gewohnten, geeigneten Ausstattung.|Suche für {bedarf} eine bestätigte Bezugsquelle.|Notiere in der privaten Einkaufsliste {merkmal} als Auswahlkriterium.|Prüfe Lieferzeit und Erreichbarkeit einer zweiten Bezugsstelle.
Mehrere Tiere unterscheiden|pet document eye|Betrachte jedes Tier mit seinem eigenen Bedarf.|Ordne {bedarf} dem betreffenden Tier in der Betreuungsliste zu.|Vermerke {merkmal} als Kontrollpunkt.|Lass die Betreuung die Zuordnung vor einer Verwendung prüfen.
Aufbruch als Planspiel|bag * check|Das Tier bleibt während der Probe am gewohnten Platz.|Schreibe für {bedarf} eine Karte und lege sie neben das Notgepäck.|Entscheide, wer diesen Teil der Ausstattung im Bedarfsfall mitnimmt.|Kläre, ob er am geplanten Ziel nutzbar ist und wo Ersatz verfügbar wäre.
Ohne Einkaufsmöglichkeit|calendar * phone|Ungewohnte Ersatzprodukte können ungeeignet sein.|Nimm im Planspiel an, dass der übliche Laden geschlossen ist.|Prüfe für {bedarf}, ob eine brauchbare Reserve bereitsteht.|Kläre fehlenden Ersatz vorab mit einer sachkundigen Stelle.
Betreuung wechselt|people * book|Nur mit Zustimmung der verantwortlichen Person weitergeben.|Zeige der Vertretung den vereinbarten Platz für {bedarf}, etwa {ort}.|Gib als wichtigen Prüfpunkt {merkmal} weiter.|Lass die Vertretung offene Fragen vor der Übernahme festhalten.
Foto für den Tierplan|phone * eye|Fotografiere nur den Gegenstand und keine privaten Wohnbereiche.|Fertige für {bedarf} ein neutrales Bild oder eine Skizze an.|Beschrifte die Abbildung mit einem kurzen Hinweis auf den Lagerort, etwa {ort}.|Prüfe, ob eine vertraute Betreuung das richtige Teil daran erkennt.
Fremde Unterkunft|home pet phone|Eine Tieraufnahme muss vorab ausdrücklich bestätigt werden.|Erkundige dich bei der vorgesehenen Unterkunft nach den Bedingungen für dein Tier.|Kläre, ob du {bedarf} selbst mitbringen musst.|Ergänze die Mitnahmeliste und plane bei fehlender Eignung einen anderen Ort.
Nach der Betreuung|* home check|Ein kurzer Abschluss hilft beim nächsten Einsatz.|Gleiche die Packliste für {bedarf} mit dem zurückgebrachten Bestand ab.|Prüfe vor der weiteren Verwendung nochmals {merkmal}.|Vermerke Ersatzbedarf und stelle die vertraute Ordnung wieder her.
""")

chapter('essen', 'Vorräte im Alltag', 'essen', 'ware packung kombi', """
Knäckebrot im Schrank|food|Bevorzuge eine Sorte, die der Haushalt gerne isst.|das Knäckebrot|die trockene Innenhülle|einem verträglichen Brotaufstrich
Bohnen aus der Dose|can|Wähle ausdrücklich verzehrfertige Bohnen.|die Bohnen|die unbeschädigte Dosennaht|einem fertigen Gemüsesalat
Apfelmus im Becher|bowl|Kleine geschlossene Portionen lassen sich gut mitnehmen.|das Apfelmus|die fest verschlossene Folie|verzehrfertigen Getreideflocken
Gemüseaufstrich im Glas|food|Prüfe, ob das ungeöffnete Produkt ungekühlt haltbar ist.|den Gemüseaufstrich|den einwandfreien Originalverschluss|einer Scheibe Vollkornbrot
Fruchtpüree im Beutel|food|Berücksichtige die vorgesehene Altersgruppe.|das Fruchtpüree|die dichte Beutelnaht|einer passenden Getreidemahlzeit
Fischkonserve|can|Verwende nur Dosen in einwandfreiem Zustand.|die Fischkonserve|den unversehrten Deckel|Brot und Gemüse
Haltbare Milchalternative|bottle|Auch bei Pflanzendrinks zählt der Hinweis zur Lagerung.|den Pflanzendrink|den dichten Karton|einem geeigneten Frühstücksmüsli
Vollkornbrot in Scheiben|food|Wähle ungekühlt haltbares, fertig geschnittenes Brot.|das Vollkornbrot|die lückenlos verschlossene Verpackung|einer verzehrfertigen Gemüsepaste
Obst aus der Konserve|can|Beachte die abgetropfte Menge auf dem Etikett.|das Dosenobst|die intakte Dosenwand|einer passenden Müslimischung
Fertige Linsen im Beutel|bowl|Nur laut Packung direkt verzehrfertige Ware einplanen.|die vorgegarten Linsen|die unbeschädigte Schweißnaht|etwas verzehrfertigem Gemüse
""", """
Ohne Herd kombinieren|* bowl check|Für diese Übung bleiben alle Packungen zu.|Lies für {ware} nach, ob eine Erhitzung vorgeschrieben ist.|Plane nur bei direkter Verzehrbarkeit eine Kombination mit {kombi}.|Prüfe auch bei der Beilage Lagerung, Verträglichkeit und Verzehrhinweis.
Verpackung aussortieren|eye * stop|Verdächtige Packungen weder öffnen noch probieren.|Suche {ware} im Vorratsfach und prüfe das Äußere.|Achte besonders auf {packung} und weitere Schäden.|Nimm auffällige Ware aus der Planung und kläre die sichere Entsorgung.
Älteste Packung nutzen|calendar * food|Beachte den Unterschied zwischen Mindesthaltbarkeit und Verbrauchsdatum.|Vergleiche bei mehreren Packungen für {ware} Datumsart und Datum.|Ordne einwandfreie Ware mit dem näheren Datum nach vorn.|Plane die rechtzeitige Verwendung ein und beachte die Lagerangaben.
Keine Kühlung nach dem Öffnen|* eye bowl|Herstellerangaben gelten auch bei Stromausfall.|Suche für {ware} den Aufbewahrungshinweis nach dem Öffnen.|Vergleiche den Inhalt mit dem, was ihr direkt essen könnt.|Wähle kleinere Packungen, wenn sonst kühlpflichtige Reste entstehen.
Allergene abgleichen|document * check|Unklare Produkte bleiben für Betroffene außen vor.|Lies für {ware} die aktuelle Zutatenliste samt Allergenangaben.|Vergleiche auch die geplante Kombination mit {kombi} mit eurem persönlichen Bedarf.|Kennzeichne im eigenen Plan, für wen die Auswahl sicher geeignet ist.
Öffnen mit wenig Handkraft|hands * tools|Keine improvisierten Schneidwerkzeuge einsetzen.|Betrachte den Verschluss für {ware} bei gutem Licht.|Kläre, ob ein geeigneter Öffner oder Hilfe nötig ist.|Teste die Handhabung erst beim normalen Verbrauch oder wähle leichter zugängliche Verpackungen.
Unterwegs essen|bag * hygiene|Eine trockene Packprobe spart Lebensmittel.|Prüfe für {ware}, ob die ungeöffnete Packung unterwegs richtig gelagert werden kann.|Lege benötigtes Besteck, Serviette und Abfallbeutel dazu.|Wähle bei Druckgefahr oder zu hohem Gewicht eine passendere Alternative.
Einkauf von Bestand trennen|* book bag|Ein vorgemerkter Kauf ist noch keine verfügbare Mahlzeit.|Zähle für {ware} die tatsächlich vorhandenen brauchbaren Packungen.|Schreibe fehlende Ware getrennt auf den Einkaufszettel.|Erhöhe den Bestand erst nach dem Einräumen der geprüften Einkäufe.
Einen Ersatz vergleichen|* document eye|Eine ähnliche Packung kann andere Zutaten enthalten.|Suche im Laden für {ware} ein alternatives Produkt.|Vergleiche die Angaben zu Inhalt, nötiger Zubereitung und Aufbewahrung.|Nimm es nur in die Vorratsliste auf, wenn es zum Haushalt passt.
Spontanen Gast berücksichtigen|people * bowl|Frage nach Vorlieben und Unverträglichkeiten, bevor du etwas anbietest.|Stelle als Möglichkeit für den Gast eine Mahlzeit zusammen.|Besprich {ware} in Verbindung mit {kombi} und zeige die Zutatenlisten.|Plane bei Unsicherheit eine getrennte, sicher geeignete Auswahl.
""")

chapter('pflege', 'Hygiene organisieren', 'sauber', 'sache sauber gebraucht', """
Persönliche Zahnpflege|hygiene|Jede Person hat eigene Zahnpflegeartikel.|die Zahnbürste|einen sauberen, belüfteten Halter|die getrennte Aufbewahrung nach Gebrauch
Handtücher im Gästebad|hands|Persönlich zugeordnete Handtücher verhindern Verwechslungen.|das Handtuch|ein trockenes Wäschefach|die Ablage für benutzte Wäsche
Wickelbedarf|baby|Alle Dinge vorab bereitlegen. Ein Kind bleibt nie unbeaufsichtigt.|die frische Windel|ein sauberes Wickelfach|die sichere Entsorgung der benutzten Windel
Monatshygiene|hygiene|Plane nach den persönlichen Wünschen der nutzenden Person.|die verpackte Binde|einen blickdichten Beutel|die diskrete Entsorgung im Restmüll
Waschen am Becken|hands|Nutze einen eigenen Waschlappen pro Person.|den Waschlappen|den Schrank für frische Wäsche|die getrennte Sammlung gebrauchter Waschlappen
Taschentücher für unterwegs|hygiene|Einwegmaterial gehört nach der Benutzung in den Abfall.|das Papiertaschentuch|eine saubere Spenderpackung|die geschützte Sammlung der benutzten Tücher
Unterwäsche zum Wechseln|coat|Die passende Größe gehört auf die persönliche Packliste.|die Wechselwäsche|ein trockenes Wäschefach|den Platz für den Schmutzwäschebeutel
Persönlicher Inkontinenzbedarf|hygiene|Wünsche zu Privatsphäre und Unterstützung gehen vor.|die verpackte Einlage|eine geschlossene Kulturtasche|die vertrauliche Abfallentsorgung
Küchentextilien|bowl|Trenne Geschirrtücher von den Tüchern zur Körperpflege.|das saubere Geschirrtuch|eine Schublade für Küchentextilien|den Wechsel nach Verschmutzung
Einmalhandtücher|hands|Verwende Papierhandtücher nur einmal.|das Papierhandtuch|einen trockenen Spender|den Abwurf in einen Abfallbehälter
""", """
Saubere Ablage finden|* home eye|Prüft die Aufbewahrung ohne benutztes Material.|Lege {sache} auf eine saubere Fläche.|Suche einen geschützten Platz, etwa {sauber}.|Prüfe den Abstand zu Abfall, Schmutzwäsche und Reinigungsmitteln.
Zwei Wege zeichnen|document * check|Auf dem Papier darf die gebrauchte Seite die saubere nicht kreuzen.|Zeichne den Weg für {sache} vom Vorrat bis zur Nutzung.|Markiere daneben {gebraucht}.|Verschiebe die Ablagen im Plan so, dass sich beide Bereiche trennen lassen.
Handgriff im Sitzen|bed hands *|Probiere im Trockenen mit sauberem Material.|Setze dich bequem an einen stabilen Tisch.|Platziere {sache} in Reichweite und prüfe die Entnahme ohne Vorbeugen.|Passe den Aufbewahrungsplatz an, falls die Handhabung schwerfällt.
Wasser fällt aus|water * document|Dies ist ein Planspiel. Vorgaben des Wasserversorgers beachten.|Notiere für {sache}, welche Hygieneschritte sauberes Wasser erfordern.|Berücksichtige auch die Handhygiene und {gebraucht}.|Plane benötigtes Trinkwasser getrennt von Vorräten für andere Zwecke ein.
Auswärts übernachten|bag * hygiene|Nicht jedes Waschzimmer bietet eigene Ablageflächen.|Packe {sache} geschützt in die persönliche Tasche.|Plane für die Ankunft eine geeignete Ablage, etwa {sauber}.|Kläre vorab {gebraucht} und trenne alles Unbenutzte davon.
Ersatz im Haushalt|calendar * bag|Schätze den Bedarf anhand des normalen Alltags.|Notiere für {sache} die übliche Wechselhäufigkeit.|Zähle nur sauberen und tatsächlich verfügbaren Ersatz.|Übertrage fehlenden Nachschub auf eine private Einkaufsliste.
Aushilfe einweisen|people * check|Die betroffene Person entscheidet, wer helfen darf.|Kläre, ob Hilfe beim Bereitlegen für {sache} gewünscht ist.|Zeige die saubere Ablage und besprecht getrennt davon {gebraucht}.|Frage, welche Schritte die Person lieber allein übernimmt.
Schutz vor Spritzwasser|water eye *|Ein trockenes Blatt Papier vertritt den Gegenstand.|Markiere mit dem Blatt den geplanten Platz für {sache}.|Überlege, ob dort beim Waschen Spritzer oder Schmutz ankommen.|Suche gegebenenfalls eine geschütztere Lösung, etwa {sauber}.
Ordnung im geteilten Bad|people * eye|Kennzeichnungen dürfen keine persönlichen Bedürfnisse verraten.|Vereinbart ein neutrales Symbol für {sache} im persönlichen Fach.|Prüft, ob die Zuordnung auch ohne Namen eindeutig bleibt.|Vereinbart getrennt davon {gebraucht}.
Vor dem Nachfüllen|* hands check|Frische Artikel gehören auf eine saubere und trockene Ablage.|Nimm den leeren Platz für {sache} in Augenschein.|Prüfe, ob sich frische und gebrauchte Dinge dort vermischen könnten.|Sorge vor dem Einräumen für Handhygiene und eine getrennte Ablage.
""")

chapter('licht', 'Licht ohne Netz', 'strom', 'stelle ziel risiko', """
Schlüssel im Eingangsbereich|door|Der Ausgang muss ungehindert benutzbar bleiben.|am Wohnungseingang|das Schlüsselfach|abgestellte Schuhe
Tagesplan in der Küche|bowl|Ein Papierplan hilft auch ohne Bildschirm.|am Küchentisch|die Einkaufsliste|überstehende Tischkanten
Lesen am Bett|bed|Für den Abend zählt eine bequeme Reichweite.|am Nachttisch|den Schalter der Leseleuchte|lose Gegenstände am Bettrand
Vorräte im Schrank|food|Kleine Etiketten brauchen eine gute Ausleuchtung.|vor dem Vorratsschrank|das Haltbarkeitsdatum|offene Schranktüren
Garderobe im Flur|coat|Ein Griff ins richtige Fach erleichtert das Anziehen.|an der Garderobe|das Fach für Mützen|herabhängende Schals
Kontaktliste im Wohnzimmer|phone|Kontaktdaten sollen auch auf Papier lesbar sein.|am Wohnzimmerregal|die Zeile mit der Rückrufnummer|ein hervorstehender Hocker
Notgepäck am Schrank|bag|Der Rucksack bleibt außerhalb des Durchgangs.|beim gepackten Rucksack|den Reißverschluss|lose Trageriemen
Stadtplan auf dem Tisch|map|Ein heller Lichtpunkt kann auf Glanzpapier blenden.|am Esstisch|den Straßennamen|ein verrückter Stuhl
Radio auf dem Sideboard|radio|Die Bedienfelder müssen gut unterscheidbar bleiben.|beim Batterieradio|die Sendermarkierung|Gegenstände vor den Tasten
Brille am Lesesessel|eye|Ein eindeutiger Platz schützt die Brille vor Verwechslung.|neben dem Lesesessel|das Brillenetui|eine gefaltete Fußdecke
""", """
Licht ausrichten|light * eye|Die Raumbeleuchtung bleibt bei der Probe an.|Richte eine intakte Batterieleuchte {stelle} auf {ziel}.|Prüfe aus der üblichen Position, ob die Hand einen Schatten wirft.|Passe die Richtung an, ohne jemandem in die Augen zu leuchten.
Sicheren Platz finden|* light check|Nutze eine dafür vorgesehene standsichere LED-Leuchte.|Suche {stelle} eine trockene, freie Aufstellfläche.|Prüfe am hellen Tag, ob das Licht von dort {ziel} erreicht.|Stelle die Leuchte abseits von Tischkanten, Stoffen und Laufwegen auf.
Laufweg freihalten|shoe * stop|Begehe alle Wege ausschließlich bei guter Beleuchtung.|Betrachte die freie Fläche {stelle} im normalen Tageslicht.|Prüfe, ob etwas im Weg steht. Ein Beispiel wäre „{risiko}“.|Räume lose Dinge weg und halte den Zugang zum Licht frei.
Eine Hand frei|hands light *|Keine Tätigkeit im Dunkeln nachstellen.|Überlege, welche Hand du {stelle} für den normalen Handgriff brauchst.|Probiere eine freistehende Batterieleuchte mit Blick auf {ziel} aus.|Prüfe im Hellen, ob beide Hände für den Handgriff frei bleiben.
Blendung vermeiden|eye light *|Richte den Strahl von Gesichtern weg.|Betrachte {stelle} die glänzenden Flächen in der Umgebung.|Beleuchte {ziel} schräg von der Seite und achte auf Spiegelungen.|Wähle die angenehmste Position und halte den Platz dafür frei.
Platz aus dem Gedächtnis|people * light|Ihr müsst dazu kein Licht ausschalten.|Zeigt einander {stelle} den Aufbewahrungsort der mobilen Leuchte.|Beschreibt von einem anderen Raum aus, wo sie liegt.|Vergleicht die Beschreibung bei Tageslicht mit dem tatsächlich vereinbarten Ort.
Reserve verlässlich planen|battery * book|Leere oder beschädigte Geräte sind keine Reserve.|Wähle eine geeignete LED-Leuchte für den Einsatz {stelle}.|Prüfe bei Tageslicht die normale Funktion und die Herstellerangaben zur Energieversorgung.|Notiere passenden Ersatzbedarf. Bewahre Batterien kindersicher auf.
Zweite Lichtquelle vorsehen|light * check|Simuliere den Ausfall nur mit einer Notiz.|Kennzeichne die erste Leuchte auf dem Papier als nicht verfügbar.|Suche eine unabhängige Ersatzleuchte für den Platz {stelle}.|Prüfe im Hellen, ob sich {ziel} damit gut erkennen lässt.
Hilfe im Haushalt|people * hands|Die nutzende Person wählt die angenehmste Bedienung.|Zeige, welche mobile Lampe {stelle} bereitliegt.|Bitte die Person, bei guter Beleuchtung die normale Lichttaste auszuprobieren.|Wähle bei Bedarf ein besser greifbares Modell und beleuchte damit {ziel}.
Tageslicht nutzen|window * clock|Bei einem Stromausfall bleibt Tageslicht eine zusätzliche Hilfe.|Prüfe tagsüber, wie viel natürliches Licht {stelle} ankommt.|Überlege, ob sich der Blick auf {ziel} ohne Umräumen verbessern lässt.|Plane die Batterieleuchte für Zeiten ein, in denen das Fensterlicht nicht reicht.
""")

chapter('winter', 'Packproben', 'kalt', 'teil passung reserve', """
Warme Handschuhe|hands|Bequeme Fingerbewegung erleichtert einfache Handgriffe.|die Handschuhe|die Beweglichkeit der Finger|ein trockenes Ersatzpaar
Wintermütze|coat|Eine Mütze sollte gut sitzen und den Blick frei lassen.|die Wintermütze|den Sitz über den Ohren|eine passende Ersatzmütze
Wollsocken für unterwegs|shoe|Zu enge Schuhe können mit dicken Socken drücken.|die warmen Socken|den Platz für die Zehen im Schuh|ein zweites passendes Paar
Pullover als Zwischenschicht|coat|Eine lockere Schicht lässt sich je nach Bedarf ablegen.|den Pullover|die Beweglichkeit der Arme|eine leichte Fleecejacke
Winterjacke|snow|Prüfe die Jacke zusammen mit der geplanten Kleidung.|die Winterjacke|den gut schließenden Frontverschluss|eine passende Ersatzjacke
Wärmende Unterwäsche|coat|Das Material sollte angenehm auf der Haut liegen.|die lange Unterwäsche|den bequemen Bund im Sitzen|einen trockenen Wäschesatz
Stirnband für kühle Tage|wind|Der Stoff soll nicht vor die Augen rutschen.|das Stirnband|den freien Blick beim Kopfdrehen|eine leichte Mütze
Warme Hausschuhe|home|Zu Hause ist ein sicherer Stand wichtig.|die Hausschuhe|den festen Halt an der Ferse|ein weiteres gut sitzendes Paar
Gefütterte Weste|coat|Eine Weste kann unter einer ausreichend weiten Jacke Platz finden.|die Weste|den Spielraum an den Schultern|einen warmen Überziehpulli
Bequeme Winterhose|snow|Zusätzliche Schichten brauchen Platz beim Sitzen.|die Winterhose|die Beweglichkeit an den Knien|eine geeignete Wechselhose
""", """
Passform vor der Saison|* eye check|Teste nur kurz in einem angenehm temperierten Raum.|Probiere {teil} mit der üblichen Kleidung an.|Prüfe {passung} und achte auf Druckstellen.|Lege Unpassendes beiseite und plane rechtzeitig geeigneten Ersatz ein.
Wechsel nach Nässe|rain * bag|Die Probe braucht weder Kälte noch nasse Kleidung.|Markiere {teil} auf einem Zettel als durchnässt.|Suche als trockene Alternative {reserve}.|Plane für feuchte Wäsche einen getrennten Beutel und danach eine geeignete Trocknung.
Im Sitzen anziehen|bed * hands|Wähle einen stabilen Sitz ohne Rollen.|Lege {teil} vor dem Anziehen in bequeme Reichweite.|Probiere die Handgriffe im Sitzen aus, soweit das sicher und angenehm ist.|Vereinbare bei Bedarf konkrete Hilfe für einen schwierigen Handgriff.
Größe überprüfen|calendar * eye|Die Größenangabe allein reicht nach einem Wachstumsschub selten aus.|Nimm {teil} vor der kalten Jahreszeit aus dem Schrank.|Prüfe am eigenen Körper besonders {passung}.|Notiere den nächsten Prüftermin und die aktuell passende Größe.
Trockene Packreserve|bag * snow|Für die Probe genügen wenige leichte Dinge.|Nimm für {teil} eine passende Reserve mit, beispielsweise {reserve}.|Lege sie in eine trockene Innenhülle im Gepäck.|Prüfe, ob du das Wechselstück ohne vollständiges Ausräumen findest.
Pflegehinweise lesen|book * check|Unsachgemäße Pflege kann die Passform verändern.|Suche für {teil} das Pflegeetikett.|Kläre die zulässige Wäsche und Trocknung anhand der Symbole.|Prüfe nach der nächsten normalen Reinigung wieder {passung}.
Anziehen bei wenig Handkraft|hands * help|Es geht um bequeme Handhabung ohne Kraftprobe.|Nimm {teil} bei gutem Licht in die Hand.|Suche eine gut greifbare Kante oder einen leichtgängigen Verschluss.|Teste, ob die Handhabung selbstständig gelingt oder Hilfe gewünscht ist.
Gemeinsame Garderobe|people * check|Kennzeichnungen können auch ohne Namen auskommen.|Vereinbart ein persönliches Zeichen für {teil}.|Ordnet die Reserve derselben Person zu und prüft {passung}.|Lasst alle ihre jeweilige Ausstattung anhand der Zeichen zuordnen.
Fehlendes Stück|* bag calendar|Ein geplanter Kauf schützt erst, wenn das Stück verfügbar ist.|Streiche {teil} für das Planspiel aus der Packliste.|Prüfe als kurzfristige Möglichkeit {reserve}.|Fehlt eine geeignete Lösung, ändere die Planung vor einem Weg in die Kälte.
Rückkehr organisieren|home * eye|Feuchtes bleibt getrennt von trockenen Reserven.|Wähle zu Hause einen geeigneten Ablageplatz für {teil}.|Plane einen Bereich zur Trocknung nach Pflegehinweis ein, abseits von Heizgeräten.|Kontrolliere vor dem erneuten Einräumen, ob das Stück vollständig trocken ist.
""")


def validate():
    def normal(text):
        return re.sub('[^a-z0-9]+', ' ', text.lower().replace('ß', 'ss').translate(
            str.maketrans('äöü', 'aou'))).strip()

    for field in [lambda c: c['id'], lambda c: normal(c['title']), lambda c: ''.join(c['steps'])]:
        assert len({field(card) for card in cards}) == len(cards)
    assert len(cards) == 1600
    assert 6 <= len({card['topic'] for card in cards}) <= 14
    for card in cards:
        assert len(card['steps']) == len(set(card['steps'])) == len(card['art']) == 3, card
        assert set(card['art']) <= ICONS, card
        assert all(len(s.strip()) > 8 for s in [*card['steps'], card['tip']]), card
        assert not any('{' in s or '}' in s for s in [*card['steps'], card['tip']])
        url = urlparse(sources[card['source']]['url'])
        assert url.scheme == 'https' and url.hostname in {'www.bbk.bund.de', 'www.asb-me.de'}


if __name__ == '__main__':
    validate()
    data = dict(area='haus', sources=sources, cards=cards)
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(f"{len(cards)} Übungen, {len({x['topic'] for x in cards})} Themen, {len(sources)} Quellen")
