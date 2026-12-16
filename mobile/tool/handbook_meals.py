#!/usr/bin/env python3
"""Build the offline pantry cards. No network, external dependencies or random choices.

Each base lists the additions that work with that particular dish. Every letter
is a different main ingredient, not a portion size or a different seasoning.
The third step names what was prepared in step two. A small finishing ingredient
is allocated only after the actual recipe pairs have been chosen.
"""
import argparse
import hashlib
import json
import re
from collections import Counter
from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / "assets/handbook/kueche.json"
SOURCES = {
    "bbk": ("BBK · Essen und Trinken bevorraten",
            "https://www.bbk.bund.de/DE/Warnung-Vorsorge/Vorsorge/So-koennen-Sie-sich-vorbereiten/Bevorraten/bevorraten.html"),
    "bohnen": ("BZfE · Hülsenfrüchte zubereiten",
               "https://www.bzfe.de/kueche-und-alltag/kochen/how-to-obst-und-gemuese/how-to-huelsenfruechte"),
    "bzfe": ("BZfE · Private Ernährungsvorsorge",
             "https://www.bzfe.de/kueche-und-alltag/private-ernaehrungsvorsorge"),
    "hygiene": ("BfR · Lebensmittelinfektionen im Privathaushalt vermeiden",
                "https://www.bfr.bund.de/fragen-und-antworten/thema/lebensmittelinfektionen-im-privathaushalt-quellen-erkennen-risiken-vermeiden/"),
}

# Letter | title after 'mit' | result in the accusative | illustration | preparation.
# Use canned, fully cooked produce and explicitly ready-to-eat packages.
SAVOURY = """
A|Röstpaprika|die Paprikastreifen|can|60 g geröstete Paprika aus dem Glas abtropfen lassen und quer in schmale Streifen schneiden.
B|Zuckermais|den Mais|can|70 g Mais aus der Dose abgießen. Einen Löffel Körner mit der Gabel leicht andrücken.
C|Möhrentalern|die Möhrentaler|can|70 g gegarte Möhren aus dem Glas abtropfen lassen. Dickere Stücke in Taler teilen.
D|Kapern|die Kapernpaste|bowl|2 TL abgetropfte Kapern zerdrücken und mit 1 TL Olivenöl zu einer groben Paste verrühren.
E|Oliven|die Olivenringe|food|6 entsteinte Oliven aus dem Glas auf Steinreste prüfen und in dünne Ringe schneiden.
F|Roter Bete|die Rübenwürfel|can|60 g gegarte Rote Bete aus dem Glas abtropfen lassen und klein würfeln. Den roten Saft abgießen.
G|Gewürzgurke|die Gurkenwürfel|food|1 kleine Gewürzgurke längs vierteln und quer in Würfel schneiden. Mit 1 TL Gurkensud benetzen.
H|milden Peperoni|die Peperoniringe|can|2 milde eingelegte Peperoni abtropfen lassen. Stielansätze abschneiden und die Schoten in feine Ringe teilen.
I|Artischocken|die Artischockenspalten|can|2 gegarte Artischockenherzen aus dem Glas abtropfen lassen. Feste Blätter abziehen und die Herzen achteln.
J|Spargelspitzen|die Spargelstücke|can|70 g gegarten Spargel aus dem Glas abgießen. Die Stangen in kurze Stücke teilen, die zarten Spitzen ganz lassen.
K|getrockneten Tomaten|die Tomatenstreifen|food|3 in Öl eingelegte, verzehrfertige Tomaten abtropfen lassen und mit einer sauberen Küchenschere in Streifen schneiden.
L|Champignons|die Pilzscheiben|can|70 g gegarte Champignons aus der Dose abtropfen lassen. Große Pilze in Scheiben schneiden und mit etwas Pfeffer würzen.
M|mildem Sauerkraut|das Kraut|can|60 g verzehrfertiges Sauerkraut aus der Dose leicht ausdrücken und die langen Fäden quer durchschneiden.
N|Ananas|die Ananasstücke|can|1 Ananasring aus der Dose abtropfen lassen, in kleine Stücke schneiden und mit 1 Prise mildem Curry würzen.
O|Kürbis|die Kürbiswürfel|can|60 g süßsauren Kürbis aus dem Glas abgießen. Größere Würfel halbieren und mit etwas Pfeffer bestreuen.
P|Silberzwiebeln|die Zwiebelspalten|can|5 eingelegte Silberzwiebeln abtropfen lassen, vierteln und die einzelnen Schichten mit der Gabel trennen.
Q|Selleriestreifen|die Selleriestreifen|can|50 g Selleriesalat aus dem Glas gut abtropfen lassen. Lange Streifen mit der Schere kürzen.
R|Gartenerbsen|die Erbsen|can|70 g gegarte Erbsen aus der Dose abgießen. Eine Hälfte grob zerdrücken, die andere ganz lassen.
S|Brechbohnen|die Bohnenstücke|can|70 g fertig gegarte grüne Bohnen aus der Dose abtropfen lassen und in kurze Stücke teilen.
T|Mango|die Mangowürfel|can|60 g Mango aus der Dose ohne Sirup in kleine Würfel teilen. Mit einer Messerspitze Ingwerpulver würzen.
U|Bambussprossen|die Bambusstreifen|can|50 g ausdrücklich verzehrfertige, gekochte Bambussprossen aus der Dose abgießen und in feine Streifen schneiden.
V|Wasserkastanien|die Kastanienstifte|can|4 verzehrfertige Wasserkastanien aus der Dose abtropfen lassen und für einen knackigen Biss in Stifte schneiden.
W|Thunfisch|die Fischflocken|can|65 g Thunfisch aus der frisch geöffneten Dose abtropfen lassen und mit zwei Gabeln in kleine Flocken zupfen.
X|Sardinen|die Sardinenstücke|can|2 Sardinenfilets aus der Öldose auf Gräten prüfen, Gräten entfernen und die Filets in Stücke teilen.
Y|Räuchertofu|die Tofuwürfel|food|60 g ungekühlt haltbaren, verzehrfertigen Räuchertofu frisch auspacken, trocken tupfen und sehr klein würfeln.
Z|Paprikacreme|die Paprikacreme|bowl|2 EL milden Ajvar mit 1 TL Tomatenmark aus der Tube glatt streichen. Ein paar Tropfen Trinkwasser lösen Klümpchen.
a|Rettichsalat|die Rettichraspel|can|40 g mild eingelegten Rettichsalat aus dem Glas abgießen. Die Raspel kurz abtropfen lassen und mit einer Gabel trennen.
b|Birne|die Birnenstifte|can|1 kleine Birnenhälfte aus der Dose vom Saft befreien, in Stifte schneiden und mit etwas schwarzem Pfeffer würzen.
c|Datteln|die Dattelstücke|food|2 weiche Datteln öffnen, Kerne entfernen und das Fruchtfleisch mit einer sauberen Schere in kleine Stücke schneiden.
d|Cashewbruch|den Cashewbruch|bag|20 g geröstete Cashewkerne in einen sauberen Lebensmittelbeutel geben und mit einem Becherboden grob zerdrücken.
e|Mandelcreme|die Mandelcreme|bowl|1 EL helles Mandelmus mit 2 TL Trinkwasser erst dick, dann glatt rühren. Mit etwas Muskat abschmecken.
f|Sesamsauce|die Sesamsauce|bowl|1 EL verzehrfertiges Tahin mit 1 EL Trinkwasser kräftig verrühren, bis eine helle Sauce entsteht.
g|Zucchini|die Zucchinistreifen|can|60 g eingelegte Grillzucchini aus dem Glas gut abtropfen lassen. Lange Scheiben quer in kurze Streifen teilen.
h|Apfel und Meerrettich|den Apfelmeerrettich|bowl|2 EL ungesüßtes Apfelmark und ½ TL Meerrettich aus dem Glas verrühren. Erst probieren, dann bei Bedarf nachschärfen.
i|Cranberrys|die Cranberrys|food|15 g getrocknete Cranberrys mit einer sauberen Schere halbieren und mit 1 TL Apfelsaft benetzen.
j|Aubergine|die Auberginenwürfel|can|60 g gegrillte Aubergine aus dem Glas abtropfen lassen. Die weichen Scheiben mit einem Löffel in kleine Stücke teilen.
k|Mixed Pickles|die Gemüsewürfel|can|60 g Mixed Pickles abgießen. Blumenkohl, Gurken und Möhren gleichmäßig klein schneiden.
l|Rotkohl|die Rotkohlstreifen|can|60 g verzehrfertigen Rotkohlsalat aus dem Glas abtropfen lassen. Mit zwei Gabeln auflockern und lange Streifen kürzen.
"""
SWEET = """
A|Pfirsich|die Pfirsichspalten|can|1 Pfirsichhälfte aus der Dose abtropfen lassen. Mit der Schnittfläche nach unten in schmale Spalten schneiden.
B|Sauerkirschen|die Kirschen|can|60 g entsteinte Sauerkirschen aus dem Glas auf Steinreste prüfen. Die Hälfte mit dem Löffel andrücken.
C|Birne|die Birnenwürfel|can|1 Birnenhälfte aus der Dose quer einschneiden und dann in kleine Würfel teilen.
D|Aprikosen|die Aprikosenstreifen|can|3 Aprikosenhälften aus der Dose abtropfen lassen und vom Rand zur Mitte in Streifen schneiden.
E|Mango|das Mangomus|bowl|60 g abgetropfte Dosenmango mit einer Gabel fein zerdrücken. Bei Bedarf 1 TL Mangosaft einrühren.
F|Mandarinen|die Mandarinenstücke|can|60 g Mandarinen aus der Dose vorsichtig abgießen. Große Segmente halbieren, kleine ganz lassen.
G|Heidelbeeren|die Beeren|can|50 g Heidelbeeren aus dem Glas abgießen. Einige mit einer Gabel zerdrücken und mit den ganzen Beeren mischen.
H|Ananas|die Ananaswürfel|can|1 Ananasring aus der Dose gut abtropfen lassen, halbieren und in kleine Würfel schneiden.
I|Feigen|die Feigenstücke|food|2 weiche Trockenfeigen von den harten Stielansätzen befreien und in kleine Stücke schneiden.
J|Trockenpflaumen|die Pflaumenpaste|bowl|3 weiche Trockenpflaumen auf Kerne prüfen und mit 1 EL Trinkwasser zu einer groben Paste zerdrücken.
K|Cranberrys|die Cranberrys|food|20 g getrocknete Cranberrys grob hacken und mit 1 TL Orangensaft benetzen.
L|Datteln|die Dattelstreifen|food|2 weiche Datteln längs öffnen und entsteinen. Das Fruchtfleisch mit einer sauberen Schere in Streifen schneiden.
M|Sultaninen|die Sultaninen|clock|20 g Sultaninen in 1 EL Apfelsaft fünf Minuten quellen lassen und überschüssigen Saft abgießen.
N|Bananenchips|den Bananenbruch|bag|20 g Bananenchips in einen sauberen Lebensmittelbeutel geben und mit dem Boden eines Bechers grob zerdrücken.
O|Apfelringen|die Apfelstückchen|food|2 weiche getrocknete Apfelringe mit einer Küchenschere zerkleinern und mit 1 TL Trinkwasser anfeuchten.
P|Erdbeeren|die Erdbeerflocken|bag|10 g gefriergetrocknete, verzehrfertige Erdbeeren im Beutel zu groben Flocken zerdrücken.
Q|Himbeermark|das Himbeermark|bowl|2 EL pasteurisiertes Himbeermark aus dem Fruchtbeutel mit einer Gabel auflockern. Dickes Mark mit 1 TL Apfelsaft lösen.
R|Zwetschgen|die Zwetschgenhälften|can|3 Zwetschgenhälften aus dem Glas auf Steinreste prüfen, abtropfen lassen und leicht flach drücken.
S|Stachelbeeren|die Stachelbeeren|can|50 g Stachelbeeren aus dem Glas abgießen. Die Früchte mit der Rückseite eines Löffels leicht aufbrechen.
T|Quittengelee|das Quittengelee|bowl|1 EL Quittengelee mit 1 TL Trinkwasser glatt rühren, bis sich das Gelee streichen lässt.
U|Rhabarber|das Kompott|bowl|3 EL fertig gegartes Rhabarberkompott aus dem Glas abtropfen lassen. Lange Fasern mit dem Löffel zerteilen.
V|Orangenmarmelade|die Orangencreme|bowl|1 EL Orangenmarmelade mit 1 TL Orangensaft glatt rühren. Lange Schalenstreifen fein teilen.
W|Haselnüssen|die Haselnüsse|bag|20 g geröstete Haselnüsse im sauberen Lebensmittelbeutel mit einem Becherboden zu grobem Bruch zerdrücken.
X|Cashewkernen|die Cashewstücke|food|20 g ungesalzene geröstete Cashewkerne auf einem sauberen Brett fein hacken.
Y|Kokoschips|die Kokosspäne|hands|15 g geröstete Kokoschips mit sauberen Händen in kleinere Späne brechen. Dicke Stücke fein zerkrümeln.
Z|Erdnusscreme|die Erdnusscreme|bowl|1 EL Erdnussmus mit 1 EL Trinkwasser nach und nach glatt rühren. Erst weiter verdünnen, wenn es sich nicht verstreichen lässt.
a|Maronen|den Maronenbruch|food|40 g geschälte und fertig gegarte Maronen aus dem frisch geöffneten Vakuumpack mit der Gabel zerkrümeln.
b|Pflaumenmus|das Pflaumenmus|bowl|2 EL Pflaumenmus mit 1 TL Apfelsaft verrühren und mit einer Prise Zimt abschmecken.
c|Preiselbeeren|die Preiselbeeren|can|2 EL eingemachte Preiselbeeren aus dem Glas abnehmen. In der Schale mit dem Löffel leicht zerdrücken.
d|Johannisbeergelee|das Johannisbeergelee|bowl|1 EL rotes Johannisbeergelee mit 1 TL Trinkwasser durchrühren und die festen Stückchen am Schalenrand zerreiben.
e|Kakaocreme|die Kakaocreme|bowl|1 EL Schokoaufstrich mit 1 TL haltbarem Haferdrink glatt streichen. Die Creme soll zäh vom Löffel laufen.
f|Papaya|die Papayastücke|food|20 g weiche getrocknete Papaya mit einer sauberen Schere sehr fein schneiden und in 1 TL Orangensaft wenden.
g|Ingwer|die Ingwerwürfel|food|10 g kandierten Ingwer fein würfeln. Die Würfel in 1 TL Orangensaft wenden und mit einer Gabel voneinander lösen.
h|Walnüssen|den Walnussbruch|bag|20 g Walnusskerne auf Schalenreste prüfen. In einem sauberen Lebensmittelbeutel mit einem Becherboden zerkleinern.
"""
# Ingredient-specific handling, substitutions and shopping pointers. A
# pairing should still be useful when the precise package is unavailable.
SAVOURY_HINTS = """
A|Paprika in Öl braucht weniger zusätzliches Öl als Ware in Essig.
B|Bei Wassermangel genügt es, Dosenmais abtropfen zu lassen.
C|Für die Taler eignen sich auch ganze, weich gegarte Fingermöhren aus der Dose.
D|Kapern in Salzlake bringen schon Würze mit. Erst danach abschmecken.
E|Grüne Oliven schmecken kräftiger, reife schwarze meist milder.
F|Ein kleines Glas Rote Bete lässt sich leichter auf einmal aufbrauchen.
G|Für weniger Säure den Gurkensud nur tropfenweise zugeben.
H|Milde Peperoni lassen sich durch abgetropfte Paprikastreifen ersetzen.
I|Artischocken in Öl nur kurz abtupfen, wenn das Öl mitwürzen soll.
J|Spargelbruch aus dem Glas spart das Zerteilen der Stangen.
K|Tomaten in Streifen aus dem Glas ersparen das Schneiden.
L|Pilze in Scheiben lassen sich direkt aus einer kleinen Dose portionieren.
M|Fein geschnittenes Kraut lässt sich besonders gut mit dem Löffel essen.
N|Ananas im eigenen Saft schmeckt weniger süß als Ware in Sirup.
O|Je saurer der Kürbissud, desto gründlicher die Würfel abtropfen lassen.
P|Silberzwiebeln erst nach dem Abgießen zerteilen, damit sie nicht wegrutschen.
Q|Bei Sellerieallergie den Selleriesalat weglassen und auch Fertigprodukte prüfen.
R|Für eine feinere Bindung mehr Erbsen mit der Gabel zerdrücken.
S|Bohnen aus dem Glas sind eine gleichwertige Alternative zur Dose.
T|Mango im eigenen Saft passt besonders gut zu herzhaften Speisen.
U|Nur fertig gegarte Bambusstreifen verwenden, keine rohen Sprossen.
V|Für feinen Biss die Wasserkastanien quer zur Rundung schneiden.
W|Eine Mini-Dose Thunfisch genügt. Den Fisch erst unmittelbar vor dem Essen öffnen.
X|Sardinenfilets ohne Haut und Gräten sparen Arbeit am Tisch.
Y|Die Packung muss ausdrücklich die Aufbewahrung ohne Kühlschrank erlauben.
Z|Bei scharfem Ajvar erst einen halben Löffel probieren und schrittweise würzen.
a|Bei sehr saurem Rettich den Sud möglichst vollständig abgießen.
b|Eine feste Dosenbirne lässt sich besser in Stifte schneiden als eine sehr weiche.
c|Die süßen Dattelstückchen gleichmäßig verteilen, damit sie nicht zusammenkleben.
d|Geröstete Cashewstücke sparen das Hacken und sind oft günstiger als ganze Kerne.
e|Abgesetztes Öl im Mandelmus vor dem Abmessen wieder unterrühren.
f|Sesampaste wird beim ersten Schuss Wasser oft fester. Kräftig weiterrühren.
g|Die Zucchini kurz mit einem Löffel an den Glasrand drücken, um Öl abzustreifen.
h|Mit mildem Meerrettich anfangen. Die Schärfe lässt sich leichter erhöhen als mildern.
i|Sehr süße Cranberrys nur sparsam einsetzen und fein verteilen.
j|Bei sehr weicher Aubergine reicht ein Löffel zum Zerteilen.
k|Eine bunte Gemüsemischung aus dem Glas erspart mehrere offene Packungen.
l|Rotkohl gibt Farbe ab. Erst beim Anrichten mit den übrigen Zutaten mischen.
"""
SWEET_HINTS = """
A|Pfirsichspalten aus dem Glas sparen das Schneiden.
B|Kirschen im eigenen Saft bringen Säure mit, ohne zusätzlichen Sirup.
C|Sehr weiche Dosenbirnen lassen sich auch mit der Gabel zerdrücken.
D|Aprikosen vor dem Teilen gut abtropfen lassen, damit sie nicht wegrutschen.
E|Ungesüßtes, haltbares Mangomark ersetzt die gleiche Menge Dosenmango.
F|Mandarinen am besten nur mit dem Löffel bewegen. So bleiben die Segmente ganz.
G|Für die kalte Küche gegarte Beeren aus dem Glas wählen.
H|Kleine Ananasstücke aus der Dose ersparen das Würfeln.
I|Schnittflächen weicher Feigen mit wenig Trinkwasser benetzen, falls sie kleben.
J|Für eine glatte Paste die Pflaumen am Schalenrand mit der Gabel ausstreichen.
K|Getrocknete Cranberrys sind oft bereits gesüßt. Erst am Tisch abschmecken.
L|Weiche Datteln lassen sich ohne Einweichen direkt verarbeiten.
M|Apfelsaft kann zum Quellen durch dieselbe Menge Trinkwasser ersetzt werden.
N|Dicke Bananenchips erst im Beutel zerstoßen, damit keine großen Stücke wegspringen.
O|Die weichen Apfelringe ersparen langes Einweichen.
P|Gefriergetrocknete Früchte erst zum Schluss öffnen, damit sie knackig bleiben.
Q|Ein kleiner Fruchtmusbeutel erspart das Öffnen eines großen Glases.
R|Für mehr Säure Zwetschgen ohne gezuckerten Aufguss auswählen.
S|Stachelbeeren im eigenen Saft passen besonders gut zu süßen Zutaten.
T|Quittengelee mit dem Löffel an der Schalenwand zerreiben, dann verteilt es sich besser.
U|Hier eignet sich nur bereits gegartes Rhabarberkompott.
V|Für eine mildere Variante eine Orangenmarmelade ohne grobe Schalenstücke nehmen.
W|Gehackte Haselnüsse ersparen das Zerkleinern unterwegs.
X|Ungesalzene Cashewstücke lassen sich direkt aus einer kleinen Packung verwenden.
Y|Bei Kokoschips genügt eine kleine Menge für ein kräftiges Aroma.
Z|Das Öl im Erdnussmus vor dem Abmessen wieder einrühren.
a|Weiche Maronen lassen sich besser zerkrümeln, wenn du sie vorher halbierst.
b|Bei sehr festem Pflaumenmus den Saft tropfenweise unterziehen.
c|Preiselbeeren aus dem Glas sind oft schon gesüßt. Zuerst eine kleine Menge probieren.
d|Helles Johannisbeergelee ist meist milder als schwarzes.
e|Ein Portionspäckchen Schokocreme reicht meist für einen Esslöffel.
f|Weiche Papayastücke in kleinen Päckchen eignen sich besser als harte Trockenfrüchte.
g|Kandierter Ingwer schmeckt intensiv. Die Würfel gleichmäßig verteilen.
h|Walnussbruch erspart das Knacken ganzer Nüsse. Auch Bruch auf Schalen prüfen.
"""

# Finishes are additions to step three, never the sole difference between recipes.
# Each row names one possible amount per portion. Exclusions avoid doubles.
CRUNCH = """
1 EL geröstete Kürbiskerne|
1 EL geröstete Sonnenblumenkerne|
2 TL gerösteten Sesam|f
1 EL zerbröselte Salzbrezeln|
1 EL fein gehackte Walnusskerne|
1 EL goldbraune Röstzwiebeln|P
1 EL gehackte ungesalzene Erdnüsse|gIWX
1 EL geröstete Mandelblättchen|e
1 EL geröstete Vollkornbrotbrösel|
1 EL zerstoßene Tortillachips|
1 EL kleine Kräutercroûtons|
1 EL klein gebrochene Grissini|
2 TL geröstete Pinienkerne|
1 EL knusprige Kichererbsen aus der Snacktüte|
1 EL fein gehackte Pistazien|
1 EL geröstete Haselnüsse in Stückchen|
1 EL zerdrückte ungesüßte Cornflakes|
1 EL grob zerstoßene Reiscracker|
2 TL gehackte Pekannüsse|
1 EL grob zerdrückte Linsencracker|
1 EL zerbröselte Maiswaffel|
1 EL zerbröckelte Brotchips|
1 EL fein gebrochene Salzcracker|
1 EL grob gehackte Macadamianüsse|
1 EL zerbröseltes Roggenknäckebrot|
1 EL salzige Sojakerne aus der Snackpackung|Y
1 EL gerösteten Buchweizen aus der Snackpackung|
2 TL zerstoßene Wasabi-Erbsen|NbcehiORT
1 EL zerdrückte Paprikachips|AZ
1 EL grob zerstoßene Gemüsechips|
1 EL zerkleinerte Käsecracker|WXN
1 EL zerbröselte Mini-Zwiebackstücke|
"""
SWEET_FINISH = """
1 EL gehackte Mandeln|
1 EL Zartbitterraspel|e
1 TL gerösteten Sesam|
1 EL weiße Schokospäne|e
2 TL geröstete Pistazienstücke|
1 EL geröstete Kokosraspel|Y
1 EL zerbröselte Butterkekse|
1 EL klein gebrochene Salzbrezeln|
1 EL zerdrückte Karamellkekse|
1 EL gehackte Pekannüsse|
1 EL zerbröselte Vanillewaffeln|
1 EL knusprigen Puffreis|
1 EL gesalzene Erdnussstückchen|Z
1 EL geröstete Kürbiskerne|
1 EL geröstete Sonnenblumenkerne|
1 EL zerdrückte Flakes aus Dinkel|
1 EL knuspriges Hafermüsli|
1 EL gehackte Macadamianüsse|
1 EL gebrochene Mandelkekse|
2 TL zerkleinerte Kakaonibs aus dem Müsliregal|e
1 EL gepufften Amaranth|
1 EL gepuffte Quinoa|
1 EL zerkrümelten Spekulatius|
1 EL zerbröselten Zwieback|
1 EL feine Knusperbrösel vom Knäckebrot|
1 EL klein gebrochene Schokowaffeln|e
1 EL grobe Brösel vom Löffelbiskuit|
1 EL zerbröselte ungesüßte Maiswaffel|
1 EL zerkrümelten Nussriegel|WXh
1 EL zerdrückte Baisertupfen|
1 EL Haferkeksbrösel|
1 EL geröstete Kerne aus einer ungesüßten Müslimischung|
"""

# Stable slug | dish | first illustration | preparation | assembly | practical tip |
# handpicked main additions for this base. % = the prepared ingredient, @ = crisp finish.
# Plain shelf-stable ingredients must be ready to eat as sold, even in the hot dishes.
BASES = """
[Kaltes aus der Dose|bohnen|bowl]
linsen|Linsensalat|can|150 g braune Dosenlinsen abtropfen lassen. 1 TL Senf und 2 TL Öl in einer Schale verrühren.|% mit dem Senfdressing mischen, die Linsen unterheben und @ darübergeben.|Ein Teller ohne Herd. Die Linsen erst zum Schluss bewegen, damit sie ganz bleiben.|ABCDE FGIKL MOPQR SWYgh
weiss|Weiße Bohnen|can|150 g gegarte weiße Bohnen aus der Dose abgießen. 2 EL davon mit 1 EL Trinkwasser cremig zerdrücken.|% mit den ganzen Bohnen unter die Creme heben. @ für mehr Biss darüberstreuen.|Ohne Strom lässt sich das Dressing mit der Gabel direkt in der Essschale anrühren.|ABCDE GHIJK LMPQS WXYgj
kicher|Kichererbsenteller|can|150 g Kichererbsen aus der Dose abgießen und in 1 TL Olivenöl mit einer Prise Kreuzkümmel wenden.|% mitten auf die Kichererbsen setzen. @ als knusprigen Rand verteilen.|Für die Mittagspause ohne Herd. Die Kichererbsen sind schon gegart und brauchen kein Einweichwasser.|ABCDE FGIKO RTUYc defgj
kidney|Kidneybohnen-Salat|bowl|1 TL Tomatenmark mit 1 EL Trinkwasser verrühren. 150 g abgetropfte Kidneybohnen aus der Dose darin wenden.|% unter die roten Bohnen mischen und @ auf der Oberfläche verteilen.|Für wenig Geschirr. Eine breite Schale reicht zum Anrühren und Essen.|ABCEG HIKLM NOPRY Zdgkl
schwarz|Schwarze Bohnen|can|150 g schwarze Bohnen aus der Dose abtropfen lassen. Mit 1 TL Limettensaft und 1 TL Rapsöl mischen.|% auf einer Tellerhälfte anrichten, die Bohnen daneben geben und @ über beide streuen.|Bei Stromausfall mit einem Spritzer Saft aus einer kleinen Flasche abschmecken.|ABCEG HIKLN OPRTY Zdfgk
butter|Dicke Butterbohnen|can|140 g gegarte Riesenbohnen aus dem Glas abgießen. Mit 1 EL passierten, verzehrfertigen Tomaten benetzen.|% zwischen den Bohnen verteilen. @ erst beim Essen darüberstreuen.|Eine kleine Dose reicht für einen kalten Teller. Große Bohnen lassen sich mit der Gabel halbieren.|ABCDE GHIJK LOPQS WXYgj
berg|Berglinsensalat|bowl|2 TL Rapsöl und 1 TL Apfelessig verrühren. 140 g fertig gegarte Berglinsen aus dem Beutel darin auflockern.|% behutsam mit den Berglinsen vermengen. @ separat zum Bestreuen reichen.|Praktisch bei knappem Wasser. Nur ausdrücklich kalt verzehrfertige Linsen verwenden.|ABCFG IKLMO PQRST Ybdhl
mix|Dreierlei Bohnen|can|160 g bunten, gegarten Bohnenmix aus der Dose abgießen. Mit 1 TL mildem Senf und 1 TL Öl überziehen.|% auf die Bohnen geben und mit zwei Löffeln locker mischen. @ darauf verteilen.|Die gemischte Dose spart das Öffnen mehrerer Sorten, wenn die Kühlung fehlt.|ABCDE GHKLM OPRSW YZgkl
lupine|Lupinensalat|can|120 g ausdrücklich verzehrfertige geschälte Süßlupinen aus dem Glas abgießen und mit 1 TL Zitronensaft mischen.|% und die Lupinen löffelweise in eine Schüssel schichten. @ obenauf geben.|Ohne Herd. Lupinen können bei Erdnussallergie ebenfalls Reaktionen auslösen. Im Zweifel etwas anderes wählen.|ABCDE FGIKL OPQRT Ydefg
edamame|Edamame-Schale|can|130 g fertig gegarte, geschälte Edamame aus der Dose abgießen und mit 1 TL Reisessig mischen.|% unter die grünen Sojabohnen ziehen. @ darüberstreuen und sofort servieren.|Für eine kalte Schale ohne Kochtopf eignen sich nur verzehrfertige Sojabohnen aus der Konserve.|ABCFG HKLNO RTUVW Ybdfk
[Brotzeit ohne Herd|bbk|food]
brot|Vollkornstullen|food|2 Scheiben Vollkornbrot mit 2 EL haltbarem Linsenaufstrich bis an den Rand bestreichen.|% auf die Stullen verteilen, @ leicht andrücken und die Brote halbieren.|Beim Stromausfall erst kurz vor dem Essen belegen, damit das Brot nicht aufweicht.|ABCDE FGIKL MOPQR SWYgh
mais|Maiswaffeln|food|4 Maiswaffeln nebeneinanderlegen. Auf jeder 1 TL streichfähiges Bohnenmus aus der Dose verteilen.|% auf die vier Waffeln aufteilen und @ darübergeben. Gleich aus der Hand essen.|Für eine kurze Pause. Den Belag gut abtropfen lassen, damit die Waffeln stabil bleiben.|ACEFG HIKLN OPRTY Zdfgk
wrap|Weizenwrap|hands|1 große, kalt essbare Tortilla flach auslegen. 2 EL Kichererbsenaufstrich mittig verstreichen und den Rand frei lassen.|% und @ in einem schmalen Streifen auflegen. Seiten einschlagen und den Fladen straff rollen.|Ohne Teller essen. Die untere Hälfte mit einem Stück sauberem Brotpapier umfassen.|ABCFG HIKLM NORTU WYfgk
pita|Pita-Taschen|food|1 verzehrfertiges Pitabrot halbieren, die Taschen öffnen und innen mit je 1 EL würzigem Gemüseaufstrich ausstreichen.|% auf beide Taschen verteilen. Zuletzt @ in die Öffnungen streuen.|Ohne Backofen nur Brot wählen, das laut Packung bereits fertig gebacken ist.|ABCDE GHIKL MOPRS WXYgj
roggen|Roggenknäcke|food|3 Scheiben Roggenknäckebrot dünn mit insgesamt 2 EL ungekühlt haltbarem Kräuteraufstrich bestreichen.|% in kleinen Häufchen aufs Knäcke setzen. @ in die weichen Stellen drücken.|Für die kalte Küche. Knäckebrot vor dem Belegen in handliche Stücke brechen.|ABCDE FGJKL MOPQR SWXah
bagel|Sesambagel|food|1 fertig gebackenen Sesambagel quer halbieren. Die Schnittflächen mit 2 EL Tomatenaufstrich bestreichen.|% flach auf einer Hälfte verteilen, @ darübergeben und die obere Hälfte auflegen.|Ein schnelles Mittagessen ohne Toaster. Bei kleinen Stücken das Loch mit etwas Aufstrich überbrücken.|ABCDE GHIKL MOPRY WXZgj
pumper|Pumpernickel-Happen|food|2 Scheiben Pumpernickel in Viertel schneiden. 2 EL Aufstrich aus weißen Bohnen auf den acht Stücken verstreichen.|% auf die acht Häppchen verteilen. @ in den Aufstrich drücken.|Zum Teilen ohne Herd. Erst schneiden, dann belegen, damit die Kanten sauber bleiben.|ACDEF GJKLM OPQRW XYabh
zwieback|Herzhafter Zwieback|bowl|3 Scheiben ungesüßten Zwieback auf einen Teller legen. Mit insgesamt 2 EL dickem Gemüsemark benetzen.|% auf die drei Scheiben verteilen. Eine Minute anziehen lassen und @ darübergeben.|Ein Teller für wenig Kochwasser. Bei sehr trockenem Zwieback mit dem Löffel essen.|ABCDE FGJKL OPQRS WYgkh
fladen|Fladenbrot-Ecken|hands|100 g fertig gebackenes Fladenbrot in 4 Ecken teilen. Jede Ecke mit 1 TL verzehrfertigem Pesto bestreichen.|% obenauf verteilen und @ darüberstreuen. Die Ecken am trockenen Rand greifen.|Für den Imbiss am Tisch. Ein kleiner Portionsbeutel Pesto vermeidet ein offenes Glas.|ABCDE GHIKL OPQRS WXYgj
cracker|Bohnencreme-Cracker|bowl|60 g weiße Dosenbohnen mit 1 TL Öl zerdrücken. 6 große Salzcracker in einem Kreis auslegen.|% in die Creme einarbeiten. Auf die Cracker löffeln und @ darüberstreuen.|Für eine gemeinsame Pause ohne Küche die Creme erst direkt vor dem Essen verteilen.|ABCDE FGIKL OPQRT WYdef
[Cremes und Dips|bzfe|bowl]
karotte|Möhrenaufstrich|bowl|120 g gegarte Möhren aus dem Glas abgießen, mit 1 EL Haferkleie für den Direktverzehr zerdrücken und kurz quellen lassen.|% löffelweise in den Möhrenstampf rühren. @ darübergeben und 4 Cracker zum Dippen reichen.|Eine Gabel ersetzt bei Stromausfall den Pürierstab. Für eine glatte Creme sehr weiche Möhren wählen.|ABEFG KLMNO PRTYb cdefh
auberg|Auberginendip|can|90 g verzehrfertiges Auberginenmus aus dem Glas mit 1 TL Olivenöl auf einem flachen Teller ausstreichen.|% in der Mitte des Dips verteilen. @ darübergeben und mit einem Fladenbrot in kleinen Stücken aufnehmen.|Kalt servieren. Den Tellerrand als Griff frei lassen, wenn ihr euch den Dip teilt.|ABCDE GHIKL OPRTY Zdefg
erbs|Erbsencreme|bowl|130 g gegarte Dosenerbsen abgießen und mit 1 EL Trinkwasser sowie 1 TL Öl am Schalenrand zerreiben.|% unter die Creme ziehen und @ darübergeben. Mit 2 Scheiben Vollkornbrot essen.|Für wenig Geschirr direkt in einer flachen Schale anrühren. Einige ganze Erbsen geben Struktur.|ABCDE FGKLM OPQST WYdfh
paprikadip|Paprikadip|can|100 g weiche Grillpaprika aus dem Glas abtropfen lassen, fein hacken und mit 2 EL zerbröseltem Zwieback binden.|% in den Dip einarbeiten. @ darüberstreuen und 3 große Knäckebrotstücke dazu servieren.|Ohne Mixer zuerst längs und dann quer durch die Paprika schneiden. Trockenes Brot bindet den Saft.|BCDEG HIKLM OPRSY Wdfgj
kartoffel|Kartoffelstampf|can|160 g verzehrfertige Kartoffeln aus dem Glas abgießen und mit 1 EL Rapsöl und 1 EL Trinkwasser zerdrücken.|% vorsichtig in den kühlen Stampf einarbeiten. @ darauf verteilen und direkt aus der Schüssel essen.|Bei ausgefallenem Herd hilft eine Gabel mit breiten Zinken. Den Stampf nur kurz mischen, sonst wird er klebrig.|ABCDE FGJKL MOPQR SWYhk
marone|Maronencreme|bowl|100 g fertig gegarte Maronen aus dem Beutel mit 3 EL haltbarem Haferdrink fein zerdrücken.|% mit der Gabel in die Maronencreme einarbeiten. @ darüberstreuen und mit 2 Scheiben Knäcke reichen.|Im Winter auch ohne Herd zuzubereiten. Die Maronen vor dem Zerdrücken in dünne Scheiben schneiden.|ABCFG KLMNO PQRTY bcdei
kuerbis|Kürbisaufstrich|bowl|100 g verzehrfertiges Kürbispüree aus der Dose mit 1 EL feinen, verzehrfertigen Haferflocken verrühren.|% unter das Püree ziehen. Auf 2 Scheiben Roggenbrot streichen und @ darübergeben.|Wenn kein Herd frei ist, bindet der Aufstrich in fünf Minuten durch die feinen Flocken.|ABCFG HIKLM PRTYb cdefi
artischocke|Artischockencreme|can|4 fertig gegarte Artischockenherzen aus dem Glas abtropfen lassen, grobe Blätter entfernen und mit 1 TL Öl zerdrücken.|% mit dem Löffel unter das Artischockenmus ziehen. @ darüberstreuen und mit 5 Grissini aufstippen.|Für die Pause ohne Besteck am Tisch die Creme vorab mit einer Gabel fein ausarbeiten.|ABCDE GHJKL OPQRS WXYgj
maiscreme|Maiscreme|can|120 g Dosenmais abtropfen lassen. Die Körner mit einer Gabel auf einem flachen Teller gründlich zerquetschen und mit 1 EL Bohnenmus binden.|% in die Maiscreme rühren. @ darauf verteilen und mit einer kalt essbaren, in Streifen geschnittenen Tortilla aufnehmen.|Für eine schnelle kalte Mahlzeit. Eine flache Unterlage hilft gegen wegspringende Körner.|ACEFG HIKLN OPRTY Zdfgk
rotecreme|Rote-Bete-Aufstrich|can|100 g weich gegarte Rote Bete aus dem Glas abgießen, fein zerschneiden und mit 60 g weichen, verzehrfertigen Kartoffeln aus dem Glas zerdrücken.|% unter den roten Aufstrich heben. Auf 2 Scheiben Schwarzbrot streichen und @ darübergeben.|Ohne Herd zubereiten. Die Rote Bete direkt im Schälchen schneiden, damit das Brett sauber bleibt.|ABCDE GJKLM OPQRW Ybdfh
"""
BASES += """
[Suppen und Eintöpfe|hygiene|heat]
tomate|Tomatensuppe|can|300 ml fertige Tomatensuppe aus der Packung in einen kleinen Topf füllen. 1 TL Olivenöl einrühren.|% einlegen und die Suppe nach Packungsangabe unter Rühren durcherhitzen. Im Teller @ darüberstreuen.|Für einen Herd mit nur einer Platte. Eine fertige Suppe braucht anders als Konzentrat kein zusätzliches Wasser.|ABCDE GHIJK LOPRS WXYgj
kartoffelsuppe|Kartoffelsuppe|bowl|300 ml verzehrfertige Kartoffelsuppe in einen Topf mit dickem Boden geben. Bei sehr fester Konsistenz 2 EL Trinkwasser einrühren.|% untermischen und alles nach Packung durcherhitzen. Am Topfboden entlangrühren und auf dem Teller @ zugeben.|Für ein warmes Mittagessen mit wenig Abwasch. Dicke Kartoffelsuppe setzt am Topfboden schnell an.|ABCFG HJKLM OPQRS WYghk
kuerbissuppe|Kürbissuppe|can|280 ml fertige Kürbissuppe in einen kleinen Topf gießen und mit 2 EL haltbarer Kokosmilch verrühren.|% in die Suppe setzen und alles nach Packung gut durcherhitzen. Erst im Teller @ auf die heiße Suppe geben.|Wenn der Herd kurz verfügbar ist, die Einlage zuerst vorbereiten. Kokosmilch vor dem Öffnen schütteln.|ABCFK LNOTU VRYbc defgi
linsensuppe|Linseneintopf|can|300 g verzehrfertigen Linseneintopf aus der Dose in einen Topf geben. 3 EL Trinkwasser am Rand zugießen.|% unter die Linsen heben. Nach Packungsangabe vollständig erhitzen, dabei mehrmals wenden. @ obenauf streuen.|Ein Topf für eine warme Mahlzeit. Die gegarten Linsen brauchen keine lange Kochzeit mehr.|ABCFG HIKLM OPQRS YZghk
gemuese|Gemüsebouillon|bottle|300 ml fertige, trinkfähige Gemüsebrühe in einen kleinen Topf gießen. 2 EL abgetropftes, gegartes Suppengemüse aus der Dose zugeben.|% zur Brühe geben und alles nach Packung durcherhitzen. @ erst in der Suppenschale zufügen.|Zum Aufwärmen an einem kalten Abend. Fertige Brühe ist schon gewürzt, daher erst am Tisch nachsalzen.|ABCDE GIJKL OPQRS UVWYg
erbse|Erbsensuppe|can|300 g verzehrfertige Erbsensuppe in einen Topf geben. Mit dem Löffelrücken feste Stücke aufteilen und 2 EL Trinkwasser einarbeiten.|% unterrühren und alles nach Packung gut durcherhitzen. In einen tiefen Teller füllen und @ darüberstreuen.|Bei knappem Herdplatz langsam und mit locker aufgelegtem Deckel erhitzen, damit die dicke Suppe weniger spritzt.|ABCFG HJKLO MPQSY WZghk
bohneneintopf|Bohneneintopf|can|300 g fertigen Bohneneintopf aus der Dose in den Topf gleiten lassen. Große Bohnen am Rand leicht andrücken.|% einrühren und den Eintopf nach Packung durcherhitzen. @ als knusprigen Abschluss darübergeben.|Bei wenig Trinkwasser den vorhandenen Sud zum Binden nutzen und den Eintopf behutsam rühren.|ABCDE GHIKL MOPRY WZgjk
sauerkrautsuppe|Krautsuppe|bowl|100 g verzehrfertiges Sauerkraut aus der Dose klein schneiden. Mit 200 ml fertiger Gemüsebrühe und 1 TL Tomatenmark in den Topf geben.|% zufügen und die Krautsuppe unter Rühren einmal vollständig aufkochen. @ auf die dampfende Suppe streuen.|Für eine kleine warme Mahlzeit. Wer weniger Säure möchte, drückt das Kraut vor dem Erhitzen aus.|ABCFG HJKLO PQRWY Zbghk
kokos|Kokosbrühe|bottle|100 ml haltbare Kokosmilch, 150 ml fertige Gemüsebrühe und 1 Prise mildes Curry kalt in einem Topf verrühren.|% zugeben und die Brühe unter Rühren einmal aufkochen. In der Schale @ darüberstreuen.|Eine kleine Packung Kokosmilch lässt sich auf einmal verbrauchen, wenn der Kühlschrank fehlt.|ABCIK LNORT UVWYb cdefg
pilz|Pilzcremesuppe|can|300 ml verzehrfertige Pilzcremesuppe in einen kleinen Topf geben. Mit einem Schneebesen kalte Klümpchen auflösen.|% in die glatte Suppe geben und nach Packung gründlich erhitzen. In einem tiefen Teller anrichten und @ darübergeben.|Für eine kurze Kochpause. Bei Cremesuppe hilft ständiges Rühren gegen Hautbildung und Ansetzen.|ABCEG IJKOP QRSTU VYdeg
[Pfanne und Topf|bzfe|heat]
reis|Reispfanne|food|150 g vollständig gegarten, verzehrfertigen Langkornreis aus dem frisch geöffneten Beutel auflockern. In 1 TL Öl in die Pfanne geben.|% zwischen den Reiskörnern verteilen. Nach Packung durcherhitzen, auf einem Teller anrichten und @ darüberstreuen.|Für eine schnelle warme Portion. Nur frisch geöffnete haltbare Reispackungen verwenden und direkt essen.|ABCEG HIKLN OPRTU VWYdg
kartoffeltaler|Bratkartoffeln|can|200 g verzehrfertige Kartoffeln aus dem Glas abgießen, trocken tupfen und in Scheiben schneiden. In 1 EL Öl von beiden Seiten bräunen.|% neben den Kartoffeln mit erhitzen. Die Taler erst auf dem Teller mit der Einlage und @ zusammenbringen.|Wenn nur eine Pfanne frei ist, die Kartoffeln in einer Lage braten. So bekommen sie eine Kruste.|ABCDE FGJKL MOPRS WXYgh
bulgur|Bulgurpfanne|food|150 g fertig gegarten, verzehrfertigen Bulgur aus dem Beutel in 1 TL Rapsöl auflockern und in der Pfanne verteilen.|% unter den Bulgur heben. Nach Packung durcherhitzen, dabei die Körner mit dem Pfannenwender lösen. @ darübergeben.|Ein Gericht für wenig Kochwasser. Trockener Bulgur benötigt einen eigenen Garvorgang.|ABCDE GHIJK LOPRT YZdfg
quinoa|Warme Quinoa|bowl|150 g verzehrfertige gegarte Quinoa mit 2 EL Trinkwasser und 1 TL Olivenöl in einem kleinen Topf auflockern.|% zwischen die Körner mischen und alles nach Packung durcherhitzen. In eine Schale füllen und @ auf die Quinoa geben.|Gut für eine kleine Herdplatte. Vom Topfrand zur Mitte rühren, damit die feinen Körner locker bleiben.|ABCEF GIKLN ORSTU VWYdg
graupen|Graupentopf|food|150 g verzehrfertige, gegarte Gerstengraupen aus dem Beutel mit 80 ml fertiger Gemüsebrühe in einen Topf geben.|% unter die Graupen rühren und nach Packung vollständig erhitzen. @ auf die noch saftigen Körner streuen.|Mit gegarten Graupen entfällt das lange Quellen. Die Brühe hält das Gericht bei kurzer Kochzeit saftig.|ABCFG IJKLM OPQRS WYdgh
couscous|Warmer Couscous|bowl|150 g bereits gegarten, verzehrfertigen Couscous aus dem Beutel mit 1 TL Olivenöl und 2 EL Trinkwasser in eine Pfanne geben.|% gleichmäßig unterziehen, alles nach Packung durcherhitzen und mit einer Gabel auflockern. @ darüberstreuen.|Bei kurzem Zugang zum Herd mit fertigem Couscous beginnen. Die trockene Variante muss erst aufquellen.|ABCDE HIKLN OPRTY cdfgj
chili|Chili aus dem Topf|can|300 g verzehrfertiges Chili sin Carne aus der Dose in einen kleinen Topf geben. Für eine dicke Sauce einige Bohnen am Rand zerdrücken.|% einarbeiten, das Chili nach Packung durcherhitzen und im Teller @ darauf verteilen.|Für einen gemeinsamen Herd. Wenn ihr milder essen möchtet, schon beim Einkauf auf die Schärfeangabe achten.|ABCEG HIKLN OPRTY Zdfgk
nudel|Raviolitopf|can|300 g verzehrfertige Ravioli in Tomatensauce aus der Dose in einen weiten Topf geben. Mit einem Löffel vorsichtig voneinander lösen.|% um die Teigtaschen verteilen. Alles nach Packung durcherhitzen und @ über die angerichteten Ravioli streuen.|Bei knappem Wasser bleibt die Sauce mit im Topf. Die gefüllten Nudeln beim Rühren nur anheben.|ABCDE GHIJK LOPRS WXYgj
brotpfanne|Geröstete Brotwürfel|food|100 g festes Vollkornbrot ohne Schimmel in Würfel schneiden. Mit 1 EL Öl in der Pfanne rundherum knusprig rösten und herausnehmen.|% in der noch warmen Pfanne durchwärmen. Brotwürfel erst auf dem Teller darübergeben und @ darüberstreuen.|Wenn das Brot trocken geworden ist, werden kleine Würfel schneller kross. Schimmeliges Brot vollständig entsorgen.|ABCDE FGIKL MOPQR SWYgj
polenta|Gebratene Polenta|food|180 g verzehrfertige feste Polenta aus der haltbaren Packung nehmen. In 1 cm dicke Scheiben teilen und in 1 EL Öl goldbraun braten.|% am Pfannenrand mit erwärmen. Auf den gebräunten Scheiben verteilen und @ darüberstreuen.|Nur ungekühlt haltbare Fertigpolenta einplanen, wenn kein Kühlschrank verfügbar ist. Erst bei fester Kruste wenden.|ABCDE GHIKL OPRSY WZgjk
[Frühstück aus dem Vorrat|bzfe|bowl]
hafer|Haferflocken|bowl|50 g zarte verzehrfertige Haferflocken mit 120 ml H-Milch verrühren und fünf Minuten quellen lassen.|% unter die weichen Flocken rühren. @ erst direkt vor dem Essen aufstreuen.|Ein kaltes Frühstück ohne Herd. Kleine Milchpäckchen lassen sich bei fehlender Kühlung auf einmal aufbrauchen.|ABCDE GIJKM NOPQR TWXah
dinkel|Dinkelfrühstück|bottle|50 g verzehrfertige Dinkelflocken mit 100 ml Apfelsaft und 2 EL Trinkwasser in einem Becher mischen.|% auf den Dinkel geben. Nach fünf Minuten alles auflockern und @ darüberstreuen.|Für das Frühstück ohne Strom eignet sich ein großer Becher. Die Flocken brauchen beim Quellen Platz.|ABCDF GHKLO PQRST WXcfg
corn|Cornflakes|food|50 g ungesüßte Cornflakes in eine Schale füllen. 120 ml ungekühlt haltbaren Haferdrink frisch öffnen und abmessen.|% zwischen die Flakes geben, den Drink erst bei Tisch angießen und @ hinzufügen.|Für ein Frühstück in Eile. Die trockenen Flakes bleiben knackig, wenn der Drink zuletzt dazukommt.|ABCEF GHILN PQWXY Zdefh
knusper|Knuspermüsli|bowl|50 g verzehrfertiges Knuspermüsli in eine Schale geben. 80 g ungesüßtes Apfelmark an einer Seite einfüllen.|% auf das Apfelmark geben. Erst beim Essen mit dem Müsli und @ mischen.|Ein Frühstück ohne Frischmilch und ohne zusätzliches Wasser. Kleine Obstmusbecher reichen für eine Portion.|ABCDE FGIKL NPQRS WXbcg
weizen|Weizenkissen|food|45 g ungesüßte Weizen-Frühstückskissen in einen tiefen Teller geben und mit 100 ml haltbarem Mandeldrink benetzen.|% obenauf verteilen und @ dazugeben. Für mehr Biss die Kissen nur kurz einweichen.|Ein weiter Teller erleichtert das Portionieren, wenn die Schüsseln gerade anderweitig gebraucht werden.|ABCEF HIJKM NQRTY Zafgh
hirse|Hirsefrühstück|bowl|40 g ausdrücklich kalt verzehrfertige Hirse-Instantflocken in 120 ml haltbaren Sojadrink einrieseln lassen und glatt rühren.|% auf den Brei löffeln. Mit der Gabel ein Muster ziehen und @ darüberstreuen.|Mit Instantflocken reicht bei Stromausfall ein Löffel. Trockene Hirsekörner brauchen eine eigene Garzeit.|ABCDE GHIJL MOPQR TUbdh
frucht|Früchtemüsli|bottle|50 g fertiges Früchtemüsli ohne Zuckerzusatz mit 100 ml ungekühlt haltbarem Reisdrink verrühren. Drei Minuten stehen lassen.|% unterziehen. @ direkt vor dem Servieren auf die Oberfläche geben.|Eine kleine Schale für den frühen Morgen. Das Müsli bringt durch Trockenfrüchte bereits Süße mit.|ABCEG HNPQR STWXZ acegh
buchweizen|Buchweizenpops|food|40 g verzehrfertige Buchweizenpops auf 100 g haltbaren Sojajoghurt aus einer frisch geöffneten Portionspackung streuen.|% in kleinen Portionen dazwischenlegen und @ als letzte Schicht verteilen.|Für die Küche ohne Herd. Nur ein ausdrücklich ohne Kühlung lagerfähiges Dessert aus dem Vorrat nehmen.|ABCDF GIKLM NOQXY bfghc
mueslitrunk|Mehrkornbrei|bottle|40 g verzehrfertige Mehrkorn-Schmelzflocken mit 150 ml H-Milch in einem großen Becher klümpchenfrei rühren.|% in die Flocken rühren. @ darübergeben und die Mischung auslöffeln.|Für einen Morgen mit wenig Geschirr. Eine breite Tasse bietet genug Platz für den Löffel.|ABCDG IJKLM OPQRS TUbdg
puffreis|Puffreisfrühstück|bowl|35 g verzehrfertigen Puffreis mit 1 EL Erdnussmus vermengen. Nach und nach 80 ml haltbaren Haferdrink zugießen.|% portionsweise mit dem Puffreis mischen und @ zuletzt über den Schalenrand einstreuen.|Ohne Herd zubereiten. Das Mus löst sich leichter, wenn du zuerst nur einen Schluck Drink zugibst.|ABCEF GHILN OPQWX Ycefg
[Süße Brotzeit|bbk|food]
suessebrote|Mandelmusbrote|food|2 Scheiben weiches Vollkornbrot dünn mit insgesamt 2 EL Mandelmus bestreichen.|% auf dem Mandelmus verteilen und @ leicht andrücken. Beide Scheiben diagonal teilen.|Für eine Brotzeit ohne Kühlschrank. Der dünne Musfilm hält feuchten Belag vom Brot fern.|ACDEF GHIKL MOPQT UXcfg
reiswaffel|Reiswaffeln|food|3 Reiswaffeln mit insgesamt 2 EL ungesüßtem Apfelmark bestreichen. Auf jeder einen trockenen Rand lassen.|% gleichmäßig auf die Waffeln verteilen. @ aufstreuen und die Waffeln gleich essen.|Ohne Herd und ohne Teller. Die Waffeln erst kurz vor dem Essen bestreichen, sonst brechen sie leicht.|ABCDF HIKNL PQRSX Yaceg
brioche|Brioche-Hälften|hands|1 fertig gebackenes Briochebrötchen halbieren. Die weiche Krume in der Mitte flach drücken und mit je 1 TL Mandelmus bestreichen.|% in die beiden Mulden füllen und @ als Abschluss auflegen.|Für eine kleine Pause. Die Brötchenhälften fangen auch saftigen Belag auf.|ABCDE FGILO QRTUV Wbcdh
waffel|Waffelherzen|food|2 haltbare, fertig gebackene Waffeln auf einen Teller legen. Je 1 EL haltbaren Vanillepudding in die Vertiefungen streichen.|% auf den Waffeln anrichten. @ darüberstreuen und ohne Aufbacken servieren.|Eine süße Zwischenmahlzeit bei Stromausfall. Bei weichen Waffeln die Füllung mit einem Löffel verteilen.|ABCDF GHIKP QRSUW bcdfh
rollen|Süße Wrapröllchen|hands|1 kalt essbare Weizentortilla flach hinlegen. Mittig 1 EL Nussmus dünn verstreichen und den Rand frei lassen.|% als schmalen Streifen in der Mitte verteilen und @ daraufstreuen. Den Fladen aufrollen und in vier Stücke schneiden.|Für einen Imbiss zum Teilen die Rolle mit der Naht nach unten auf ein sauberes Brett legen.|ABCEF HIKLN OPQWX YZcfg
knusperbrot|Apfelknäcke|food|3 Scheiben Dinkelknäcke mit 2 EL glattem Apfelmark bestreichen und nebeneinanderlegen.|% in einer dünnen Schicht auf dem Knäcke verteilen. @ darüberstreuen und sofort servieren.|Ohne frisches Brot. Sehr trockenes Knäcke nach dem Bestreichen eine Minute anziehen lassen.|ABCDG IJKLP QRSTX abcgh
suessecracker|Doppelkekse|food|6 große, flache Vollkornkekse bereitlegen. 3 davon mit je 1 TL streichfähigem Sonnenblumenkernmus bestreichen.|% sparsam auf die bestrichenen Kekse setzen und @ leicht andrücken. Die übrigen Kekse daraufsetzen und leicht andrücken.|Für eine kurze Pause ohne Herd. Nur dünn füllen, damit beim Abbeißen nichts herausquillt.|BCDEG IKLOP QTVWY bcdeh
rosinenbrot|Rosinenbrot|food|2 Scheiben haltbares Rosinenbrot mit insgesamt 1 EL ungesüßtem Cashewmus bestreichen.|% in die weiche Krume geben und @ darauf verteilen. In breite Streifen schneiden.|Ein schnelles Frühstück ohne Toaster. Die Rosinen machen zusätzliches Süßen meist überflüssig.|ABDFG HIJNO PRSUW Ybcfg
baguette|Kleine Schokobrote|food|4 kleine Scheiben fertig gebackenes Baguette mit insgesamt 1 EL Schokoaufstrich dünn bestreichen.|% auf die Scheiben aufteilen. @ auf die Schokoschicht drücken und die Brote direkt reichen.|Bei ausgefallenem Herd hilft fertig gebackenes Brot. Aufbackware erst nach der Zubereitung laut Packung essen.|ABCEF GHIKL NOPQX YZcfh
stangen|Vanilledip für Brotstangen|bowl|80 g haltbaren Vanillepudding in einen kleinen Becher füllen. 5 ungesalzene Brotstangen zum Eintauchen bereitlegen.|% im Pudding verteilen. @ daneben auf einen Teller streuen und die eingetauchten Stangen darin wenden.|Für eine kleine Pause ohne Herd. Bei mehreren Personen für jede einen eigenen Stippbecher verwenden.|ABCDG HIJKP QRSTU Vbcde
[Frucht und Dessert|hygiene|bowl]
milchreis|Milchreis|can|180 g fertig gegarten, kalt verzehrfertigen Milchreis aus einer frisch geöffneten Dose in eine flache Schale streichen.|% in einer Mulde in der Mitte anrichten. @ ringsum auf dem Milchreis verteilen.|Bei Stromausfall gelingt der Nachtisch auch kalt. Die Dose vor dem Öffnen auf Beschädigungen prüfen.|ABCDE FGIKL MPQRS UYbcf
griess|Grießdessert|bowl|150 g ungekühlt haltbaren, fertigen Grießpudding mit einem Löffel glatt rühren und in zwei kleine Portionen teilen.|% abwechselnd mit dem Grießpudding in einen Becher schichten. @ als oberste Lage zugeben.|Eine Süßspeise ohne Herd. Ein durchsichtiger Trinkbecher macht die Schichten sichtbar.|ABCDF GIJLM OPQRS TUbdh
schoko|Schokoladenpudding|bowl|125 g ungekühlt haltbaren Schokoladenpudding aus einem frisch geöffneten Becher in der Mitte eines Tellers anrichten.|% als Ring um den Pudding legen und @ über die Mitte streuen.|Ohne Kochwasser. Mit der Löffelrückseite eine breite Mulde für die knusprige Schicht ziehen.|ABCEF GHIJN PQWXY Zacfh
apfel|Apfelmarkschale|can|150 g ungesüßtes Apfelmark aus dem Glas in eine Schüssel füllen und mit einer Prise Zimt verrühren.|% zur Hälfte im Apfelmark versenken. @ kurz vor dem Servieren daraufsetzen.|Ein kalter Nachtisch für wenig Geschirr. Das Obstmus dient gleichzeitig als Sauce.|ABCDG IJLMN PQRUX Ybceh
karamell|Karamellbecher|bowl|125 g ungekühlt haltbaren Karamellpudding in einen Becher geben. Mit dem Löffel drei Rillen in die Oberfläche ziehen.|% in die Rillen geben. @ für eine knusprige Oberfläche darauf verteilen.|Ohne zusätzliche Süße servieren. Eine kleine Einzelpackung vermeidet bei fehlender Kühlung Reste.|ABCEF HIJLM NOQWX YZafh
kokosbecher|Kokosdessert|bowl|150 g ungekühlt haltbares, verzehrfertiges Kokosdessert mit 1 TL Limettensaft in einer Schale verrühren.|% mit einem Löffel unter das Dessert ziehen. @ nur auf eine Hälfte streuen, damit es knusprig bleibt.|Für eine kalte Pause. Erst wenig Saft zugeben, damit die Creme ihre Festigkeit behält.|ABDEF GHIKL MNPQW XZcfg
loeffel|Biskuitbecher|bottle|4 Löffelbiskuits halbieren und nebeneinander in eine Schale legen. Mit insgesamt 3 EL Apfelsaft beträufeln.|% über den Biskuits verteilen. Zwei Minuten durchziehen lassen und @ erst beim Essen darübergeben.|Ein Dessert ohne Herd und Frischmilch. Den Saft sparsam verteilen, damit die Biskuits ihre Form behalten.|ABCDF GHJOP QRSUT VWbcd
sand|Sandkuchendessert|food|60 g fertig gebackenen Sandkuchen in kleine Würfel teilen und die Hälfte in ein sauberes Glas füllen.|% auf den Kuchenwürfeln verteilen, die restlichen Würfel auflegen und @ darübergeben.|Für eine süße Pause. Locker einfüllen, damit der Fruchtsaft zwischen die Würfel laufen kann.|ABCDF GIKLP QRSUT Vbcdg
pudding|Vanillecreme|bowl|150 g ungekühlt haltbaren Vanillepudding mit 1 TL pasteurisiertem Zitronensaft glatt rühren.|% auf die Creme geben und mit dem Löffel einen Bogen durch beide Schichten ziehen. @ darüberstreuen.|Bei ausgefallenem Kühlschrank den Becher erst unmittelbar vor dem Essen öffnen.|ABCDF GHIJM OPQRS TUbdg
brotbecher|Süßer Schwarzbrotbecher|hands|1 Scheibe Pumpernickel fein zerkrümeln. Die Hälfte der Krümel mit 80 g Apfelmark in ein Glas geben.|% als mittlere Schicht einfüllen. Die übrigen Brotkrümel darauf verteilen und @ hinzufügen.|Für eine Mahlzeit ohne Herd. Sehr festes Brot vor dem Zerkrümeln mit 1 EL Apfelsaft benetzen.|ABCDG IJLMN PQURW Xabch
"""

SWEET_TOPICS = {"Frühstück aus dem Vorrat", "Süße Brotzeit", "Frucht und Dessert"}
# No redundant toppings such as puffed rice on puffed rice.
OMIT = {
    "brot": "brot", "mais": "maiswaffel", "wrap": "tortilla", "pumper": "brot",
    "zwieback": "zwieback", "cracker": "cracker", "karotte": "cracker",
    "paprikadip": "knäcke|zwieback", "kuerbis": "brot", "artischocke": "grissini",
    "maiscreme": "mais|tortilla", "brotpfanne": "brot|croûton|grissini|zwieback|knäcke",
    "hafer": "hafer", "dinkel": "dinkel", "knusper": "müsli", "puffreis": "puffreis|erdnuss",
    "suessebrote": "mandel", "reiswaffel": "puffreis", "knusperbrot": "knäcke",
    "suessecracker": "keks|sonnenblumen", "baguette": "schoko|kakao",
    "stangen": "waffel|salzbrezeln", "schoko": "schoko|kakao", "kokosbecher": "kokos",
    "loeffel": "löffelbiskuit", "sand": "keks", "brotbecher": "knäcke",
}


def additions(text):
    rows = [line.split("|") for line in text.strip().splitlines()]
    result = {key: (name, noun, art, prep) for key, name, noun, art, prep in rows}
    assert len(result) == len(rows)
    return result


def normalized(text):
    text = text.lower().translate(str.maketrans("äöü", "aou")).replace("ß", "ss")
    return re.sub("[^a-z0-9]+", " ", text).strip()


def finish_for(dish, code, options, used, local):
    """Balance compatible accents, favouring a fresh pair for each ingredient."""
    def rank(accent):
        stable = hashlib.sha256(f"{dish}-{code}-{accent}".encode()).digest()
        return used[code, accent], local[accent], stable

    valid = [accent for accent, exclude in options if code not in exclude
             and not re.search(OMIT.get(dish, "(?!)"), accent.lower())]
    choice = min(valid, key=rank)
    used[code, choice] += 1
    local[choice] += 1
    return choice


def recipes():
    used = {False: Counter(), True: Counter()}
    basics = set()
    for line in BASES.strip().splitlines():
        if not line:
            continue
        if line.startswith("["):
            topic, source, third = line[1:-1].split("|")
            sweet = topic in SWEET_TOPICS
            pairs = additions(SWEET if sweet else SAVOURY)
            hints = dict(row.split("|") for row in
                         (SWEET_HINTS if sweet else SAVOURY_HINTS).strip().splitlines())
            assert set(pairs) == set(hints)
            finishes = [row.split("|") for row in (SWEET_FINISH if sweet else CRUNCH).strip().splitlines()]
            continue
        slug, name, first, prep, assembly, tip, keys = line.split("|")
        keys = keys.replace(" ", "")
        assert slug not in basics and len(set(keys)) == len(keys) == 20, slug
        assert assembly.count("%") == assembly.count("@") == 1
        basics.add(slug)
        local = Counter()
        for code in keys:
            label, noun, second, method = pairs[code]
            finish = finish_for(slug, code, finishes, used[sweet], local)
            last = assembly.replace("%", noun).replace("@", finish)
            last = last[0].upper() + last[1:]
            # Stable, lowercase-only IDs even though the ingredient shorthand
            # distinguishes upper and lower case.
            suffix = ("x" if code.islower() else "") + code.lower()
            yield {
                "id": f"rezept-{slug}-{suffix}",
                "topic": topic,
                "title": f"{name} mit {label}",
                "tip": "1 Portion · " + tip + " " + hints[code],
                "steps": [prep, method, last],
                "source": source,
                "art": [first, second, third],
                "urgent": False,
                "warn": "Nur verzehrfertige Zutaten aus intakten Packungen verwenden. Ohne Kühlung Angebrochenes gleich verbrauchen.",
            }


def build():
    cards = list(recipes())
    assert len(cards) >= 1560
    assert len({c["id"] for c in cards}) == len(cards)
    assert len({normalized(c["title"]) for c in cards}) == len(cards)
    assert len({tuple(c["steps"][:2]) for c in cards}) == len(cards)
    assert len({c["steps"][2] for c in cards}) == len(cards)
    assert len({c["tip"] for c in cards}) == len(cards)
    for c in cards:
        assert len(set(c["steps"])) == len(c["art"]) == 3
        assert c["source"] in SOURCES and c["urgent"] is False
        assert all(len(s) > 8 and not re.search(r"[%@|]", s) for s in c["steps"])
        assert all(a in {"can", "food", "bowl", "bottle", "hands", "bag", "heat", "clock"} for a in c["art"])
    return {
        "area": "wohnung",
        "sources": {k: {"name": "Eigene Rezeptidee · Hintergrund " + name, "url": url}
                    for k, (name, url) in SOURCES.items()},
        "cards": cards,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare without writing")
    args = parser.parse_args()
    data = build()
    payload = (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode()
    if args.check:
        if payload != OUT.read_bytes():
            raise SystemExit("Das Küchenhandbuch ist nicht auf dem Stand des Generators.")
    else:
        OUT.write_bytes(payload)
    print(len(data["cards"]), "Rezepte ·", len(payload), "Bytes")
    for topic, count in Counter(c["topic"] for c in data["cards"]).items():
        print(f"{count:3} {topic}")


if __name__ == "__main__":
    main()
