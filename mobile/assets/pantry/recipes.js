// All quantities and approximate energy values refer to one serving.
// Times are for a family-sized batch and do not scale with the portion count.
(() => {
  const ingredient = (name, amount, unit = 'g') => ({ name, amount, unit });
  const step = (title, text, minutes) => (minutes ? { title, text, minutes } : { title, text });
  const warm = 'Zum Aufwärmen überall mindestens 70 °C für 2 Minuten erreichen.';
  const chill =
    'In flache Behälter verteilen und rasch abkühlen. Bei höchstens 5 °C innerhalb von 2 Tagen essen oder gleich portionsweise einfrieren.';

  const recipes = [
    {
      id: 'paprika',
      title: 'Gefüllte Paprika',
      minutes: 60,
      category: 'Ofen',
      kcal: 610,
      intro:
        'Unter der goldenen Käsekruste steckt eine saftige Füllung aus Rinderhack und Reis. Die Tomatensoße gart gleich mit.',
      ingredients: [
        ingredient('Große rote Paprika', 1, 'Stück'),
        ingredient('Rinderhackfleisch', 100),
        ingredient('Langkornreis', 40),
        ingredient('Zwiebeln', 40),
        ingredient('Passierte Tomaten', 180),
        ingredient('Gouda, gerieben', 20),
        ingredient('Rapsöl', 5, 'ml'),
        ingredient('Paprikapulver, edelsüß', 0.5, 'TL'),
        ingredient('Oregano', 0.25, 'TL'),
        ingredient('Salz', 1),
      ],
      steps: [
        step(
          'Reis und Schoten vorbereiten',
          'Reis nach Packungsangabe in Wasser garen. Ofen auf 200 °C Ober- und Unterhitze vorheizen. Paprika waschen, längs halbieren und entkernen. Zwiebeln fein würfeln.'
        ),
        step(
          'Hackfleisch anbraten',
          'Zwiebeln im heißen Öl glasig dünsten. Hack dazugeben und krümelig durchbraten. Große Mengen auf mehrere Pfannen verteilen. Nach dem Kontakt mit rohem Hack Hände und Geräte gründlich reinigen.',
          8
        ),
        step(
          'Die Füllung abschmecken',
          'Gegarten Reis, Paprikapulver, die Hälfte des Salzes und ein Viertel der passierten Tomaten unter das Hack rühren. Die übrigen Tomaten mit Oregano und restlichem Salz in eine Auflaufform geben.'
        ),
        step(
          'Paprika füllen',
          'Hälften mit der Öffnung nach oben nebeneinander in die Soße setzen. Füllung hineingeben, überschüssige Füllung in der Soße verteilen und die Paprika mit Gouda bestreuen.'
        ),
        step(
          'Goldbraun backen',
          'Auf mittlerer Schiene etwa 30 Minuten backen, bis die Schoten weich sind. Die Füllung muss auch in der Mitte für mindestens 2 Minuten 70 °C erreichen. Bei Bedarf länger garen.',
          30
        ),
      ],
      storage:
        'Für den Vorrat die Hälften mit Soße einzeln flach verpacken. Wegen des Reises möglichst innerhalb einer Stunde herunterkühlen. Bei höchstens 5 °C binnen 24 Stunden essen oder sofort nach dem Abkühlen einfrieren. Nur einmal aufwärmen. ' +
        warm +
        ' Ein Wasserbad macht dieses Gericht nicht sicher ungekühlt haltbar.',
    },
    {
      id: 'gulasch',
      title: 'Bauerngulasch',
      minutes: 120,
      category: 'Eintopf',
      kcal: 550,
      intro:
        'Schmorfleisch, Kartoffeln und rote Paprika in einer kräftigen Soße. Die Zwiebeln sorgen beim Schmoren für Bindung.',
      ingredients: [
        ingredient('Rindergulasch', 150),
        ingredient('Kartoffeln, festkochend', 200),
        ingredient('Rote Paprika', 100),
        ingredient('Zwiebeln', 80),
        ingredient('Tomatenmark', 15),
        ingredient('Rinderbrühe, zubereitet', 250, 'ml'),
        ingredient('Rapsöl', 10, 'ml'),
        ingredient('Paprikapulver, edelsüß', 1, 'TL'),
        ingredient('Majoran', 0.25, 'TL'),
      ],
      steps: [
        step(
          'Gemüse schneiden',
          'Zwiebeln schälen und klein würfeln. Paprika waschen, entkernen und in breite Streifen schneiden. Kartoffeln schälen und in etwa 2 cm große Würfel schneiden.'
        ),
        step(
          'Röstaromen entwickeln',
          'Fleisch trocken tupfen und in einem schweren Topf portionsweise in heißem Öl rundherum kräftig anbraten. Herausnehmen. Hände und Arbeitsflächen nach dem Kontakt mit rohem Fleisch reinigen.',
          10
        ),
        step(
          'Soße ansetzen',
          'Zwiebeln im Bratensatz weich dünsten. Tomatenmark kurz mitrösten. Topf vom Herd ziehen, Paprikapulver und Majoran einrühren und direkt mit Brühe ablöschen. Den Bratensatz lösen.',
          5
        ),
        step(
          'Langsam schmoren',
          'Fleisch zurückgeben, aufkochen und zugedeckt bei kleiner Hitze etwa 65 Minuten schmoren. Gelegentlich umrühren und bei Bedarf etwas heißes Wasser nachgießen.',
          65
        ),
        step(
          'Kartoffeln und Paprika garen',
          'Kartoffeln und Paprika dazugeben. Etwa 25 Minuten weiterköcheln, bis die Kartoffeln gar sind und sich das Fleisch mit der Gabel leicht teilen lässt. Bei Bedarf länger schmoren.',
          25
        ),
      ],
      storage:
        'Extraportionen vor dem Servieren abnehmen. ' +
        chill +
        ' ' +
        warm +
        ' Nicht als ungekühlte Wasserbadkonserve lagern.',
    },
    {
      id: 'linsen',
      title: 'Linseneintopf',
      minutes: 50,
      category: 'Eintopf',
      kcal: 480,
      intro:
        'Braune Linsen, Möhren und Lauch aus einem Topf. Ein Schuss Apfelessig rundet den Eintopf am Ende ab.',
      ingredients: [
        ingredient('Berglinsen, trocken', 75),
        ingredient('Kartoffeln, festkochend', 150),
        ingredient('Möhren', 80),
        ingredient('Lauch', 60),
        ingredient('Zwiebeln', 40),
        ingredient('Gemüsebrühe, zubereitet', 400, 'ml'),
        ingredient('Rapsöl', 5, 'ml'),
        ingredient('Apfelessig', 1, 'TL'),
        ingredient('Majoran', 0.25, 'TL'),
      ],
      steps: [
        step(
          'Linsen und Gemüse vorbereiten',
          'Linsen im Sieb waschen und die Garzeit auf der Packung prüfen. Kartoffeln, Möhren und Zwiebeln schälen und klein würfeln. Lauch längs aufschneiden, gründlich waschen und in Ringe schneiden.'
        ),
        step(
          'Gemüse anschwitzen',
          'Öl im Topf erwärmen. Zwiebeln, Möhren und Lauch bei mittlerer Hitze unter Rühren weich dünsten.',
          5
        ),
        step(
          'Linsen garen',
          'Linsen, Majoran und Brühe zugeben. Aufkochen und bei kleiner Hitze köcheln. Bei 30 Minuten Garzeit die Linsen zunächst 10 Minuten allein garen. Die Kartoffeln kommen für die letzten 20 Minuten dazu.',
          10
        ),
        step(
          'Kartoffeln zugeben',
          'Die Würfel unterrühren und mit leicht geöffnetem Deckel garen, bis Linsen und Kartoffeln weich sind. Bei Bedarf Wasser ergänzen und länger kochen. Erst am Schluss mit Apfelessig abschmecken.',
          20
        ),
      ],
      storage:
        chill + ' Die Linsen quellen nach. Vor dem Erhitzen etwas Wasser zugeben und gut umrühren. ' + warm,
    },
    {
      id: 'chili',
      title: 'Chili sin Carne',
      minutes: 30,
      category: 'Eintopf',
      kcal: 450,
      intro:
        'Ein mildes Familienchili mit Kidneybohnen, Mais und geräuchertem Paprikapulver. Wer es schärfer mag, würzt am Tisch nach.',
      ingredients: [
        ingredient('Kidneybohnen, abgetropft', 180),
        ingredient('Mais, abgetropft', 80),
        ingredient('Gehackte Tomaten, Dose', 200),
        ingredient('Rote Paprika', 100),
        ingredient('Zwiebeln', 50),
        ingredient('Tomatenmark', 15),
        ingredient('Rapsöl', 10, 'ml'),
        ingredient('Paprikapulver, geräuchert', 0.5, 'TL'),
        ingredient('Kreuzkümmel, gemahlen', 0.25, 'TL'),
        ingredient('Chiliflocken', 0.25, 'TL'),
        ingredient('Salz', 1),
      ],
      steps: [
        step(
          'Die Dosen öffnen',
          'Vollständig gegarte Bohnen und Mais aus der Dose abgießen. Zwiebeln schälen, Paprika waschen und entkernen. Beides in kleine Würfel schneiden.'
        ),
        step(
          'Gewürze anrösten',
          'Zwiebeln und Paprika im Öl etwa 5 Minuten anbraten. Tomatenmark, Paprikapulver und Kreuzkümmel kurz mitrösten und gleich die Tomaten angießen.',
          5
        ),
        step(
          'Chili köcheln',
          'Bohnen, Mais und Salz unterrühren. Aufkochen und bei mittlerer Hitze etwa 15 Minuten offen köcheln lassen. Ab und zu umrühren, damit am Boden nichts ansetzt.',
          15
        ),
        step(
          'Cremig abbinden',
          'Einige Bohnen mit dem Kochlöffel am Topfrand zerdrücken. Noch einmal umrühren und die Chiliflocken je nach Geschmack auf die Teller geben.'
        ),
      ],
      storage: 'Chili lässt sich gut in einzelnen Portionen einfrieren. ' + chill + ' ' + warm,
    },
    {
      id: 'curry',
      title: 'Kichererbsen-Curry',
      minutes: 30,
      category: 'Pfanne',
      kcal: 560,
      intro:
        'Cremige Kokosmilch und frischer Ingwer treffen auf Kichererbsen und Blattspinat. Eine tiefe Pfanne reicht dafür aus.',
      ingredients: [
        ingredient('Kichererbsen, abgetropft', 180),
        ingredient('Blattspinat, frisch', 100),
        ingredient('Kokosmilch', 100, 'ml'),
        ingredient('Gehackte Tomaten, Dose', 100),
        ingredient('Zwiebeln', 40),
        ingredient('Ingwer', 5),
        ingredient('Rapsöl', 5, 'ml'),
        ingredient('Currypulver, mild', 1, 'TL'),
        ingredient('Salz', 1),
      ],
      steps: [
        step(
          'Zutaten vorbereiten',
          'Kichererbsen aus der Dose abgießen. Spinat gründlich waschen, welke Blätter aussortieren und abtropfen lassen. Zwiebeln und Ingwer schälen und fein hacken.'
        ),
        step(
          'Currybasis anbraten',
          'Zwiebeln und Ingwer im Öl etwa 4 Minuten dünsten. Currypulver kurz einrühren, bis es duftet. Mit Tomaten und Kokosmilch ablöschen.',
          4
        ),
        step(
          'Kichererbsen mitgaren',
          'Kichererbsen einrühren und die Soße zum Kochen bringen. Bei mittlerer Hitze offen köcheln lassen, bis sie leicht andickt.',
          10
        ),
        step(
          'Spinat unterheben',
          'Den Spinat portionsweise in die Pfanne geben und unterrühren. Noch einige Minuten vollständig durchgaren. Mit Salz abschmecken.',
          5
        ),
      ],
      storage:
        'Spinat zügig in kleinen Portionen abkühlen. Bei höchstens 5 °C binnen 24 Stunden essen oder direkt nach dem Abkühlen einfrieren. ' +
        warm,
    },
    {
      id: 'kartoffeln',
      title: 'Kartoffelsuppe mit Lauch',
      minutes: 40,
      category: 'Eintopf',
      kcal: 490,
      intro:
        'Ein Teil der Kartoffeln wird zerdrückt und bindet die Suppe. Dazu gibt es knusprige Brotwürfel aus der Pfanne.',
      ingredients: [
        ingredient('Kartoffeln, mehligkochend', 250),
        ingredient('Lauch', 80),
        ingredient('Zwiebeln', 40),
        ingredient('Gemüsebrühe, zubereitet', 300, 'ml'),
        ingredient('Schlagsahne', 30, 'ml'),
        ingredient('Mischbrot', 40),
        ingredient('Rapsöl', 10, 'ml'),
        ingredient('Majoran', 0.25, 'TL'),
      ],
      steps: [
        step(
          'Gemüse putzen',
          'Kartoffeln und Zwiebeln schälen und würfeln. Lauch längs halbieren, auch zwischen den Blättern waschen und in dünne Streifen schneiden.'
        ),
        step(
          'Suppe ansetzen',
          'Zwiebeln und Lauch in der Hälfte des Öls weich dünsten. Kartoffeln und Majoran zugeben und mit Brühe auffüllen.',
          5
        ),
        step(
          'Kartoffeln weich kochen',
          'Aufkochen und zugedeckt etwa 20 Minuten sanft köcheln lassen. Währenddessen Brot würfeln und mit dem übrigen Öl in einer Pfanne goldbraun rösten.',
          20
        ),
        step(
          'Suppe binden',
          'Kartoffeln im Topf mit dem Stampfer teilweise zerdrücken. Sahne einrühren, die Suppe nochmals aufkochen und die Croûtons erst auf dem Teller darüberstreuen.'
        ),
      ],
      storage:
        'Croûtons separat aufbewahren. ' +
        chill +
        ' Nach dem Auftauen gründlich durchrühren, da die Suppe sich trennen kann. ' +
        warm,
    },
    {
      id: 'nudeln',
      title: 'Tomaten-Nudel-Pfanne',
      minutes: 30,
      category: 'Pfanne',
      kcal: 570,
      intro:
        'Die Penne garen direkt in der Tomatensoße. So bleibt die Stärke in der Pfanne und macht die Soße schön sämig.',
      ingredients: [
        ingredient('Penne, trocken', 100),
        ingredient('Zucchini', 150),
        ingredient('Passierte Tomaten', 180),
        ingredient('Gemüsebrühe, zubereitet', 200, 'ml'),
        ingredient('Zwiebeln', 40),
        ingredient('Gouda, gerieben', 20),
        ingredient('Rapsöl', 5, 'ml'),
        ingredient('Oregano', 0.5, 'TL'),
      ],
      steps: [
        step(
          'Gemüse würfeln',
          'Zucchini waschen, längs vierteln und in fingerdicke Scheiben schneiden. Zwiebeln schälen und fein hacken.'
        ),
        step(
          'Zucchini bräunen',
          'In einer großen tiefen Pfanne das Öl erhitzen. Zucchini portionsweise kräftig anbraten und beiseitestellen. Zwiebeln in derselben Pfanne glasig dünsten.',
          5
        ),
        step(
          'Penne in der Soße garen',
          'Passierte Tomaten, Brühe und Oregano aufkochen. Trockene Penne einrühren und bei mittlerer Hitze zugedeckt nach Packungsangabe garen. Häufig umrühren und bei Bedarf etwas heißes Wasser ergänzen.',
          11
        ),
        step(
          'Alles zusammenführen',
          'Zucchini zurück in die Pfanne geben und 2 Minuten mitgaren. Garprobe machen, dann den Gouda unterheben und schmelzen lassen.',
          2
        ),
      ],
      storage:
        'Reste flach verteilen und rasch kalt stellen. Bei höchstens 5 °C binnen 24 Stunden essen oder gleich nach dem Abkühlen einfrieren. Vor dem Erwärmen etwas Wasser zugeben. ' +
        warm,
    },
    {
      id: 'bohnen',
      title: 'Weiße Bohnen mit Thunfisch',
      minutes: 10,
      category: 'Ohne Kochen',
      kcal: 500,
      intro:
        'Ein sättigender Bohnensalat aus dem Vorrat. Mit Aufreißdosen oder einem Handdosenöffner gelingt er auch bei Stromausfall.',
      ingredients: [
        ingredient('Weiße Bohnen, abgetropft', 150),
        ingredient('Thunfisch im eigenen Saft, abgetropft', 75),
        ingredient('Paprika aus dem Glas, abgetropft', 60),
        ingredient('Knäckebrot', 50),
        ingredient('Olivenöl', 10, 'ml'),
        ingredient('Apfelessig', 2, 'TL'),
        ingredient('Oregano', 0.25, 'TL'),
      ],
      steps: [
        step(
          'Passende Packungen wählen',
          'Für den kalten Salat nur verzehrfertige Konserven verwenden. Aufgeblähte, undichte oder stark beschädigte Dosen ungeöffnet entsorgen. Ohne Kühlung nur so viel öffnen, wie ihr direkt esst.'
        ),
        step(
          'Dressing anrühren',
          'Öl, Apfelessig und Oregano in einer großen Schüssel verrühren. Bohnen, Thunfisch und eingelegte Paprika abtropfen lassen. Paprika in Streifen schneiden.'
        ),
        step(
          'Salat mischen',
          'Bohnen und Paprikastreifen mit dem Dressing mischen. Thunfisch mit der Gabel in Stücke teilen und vorsichtig unterheben. Mit Knäckebrot servieren.'
        ),
      ],
      storage:
        'Für den Vorrat die Zutaten ungeöffnet nach Packungsangabe lagern. Erst kurz vor dem Essen mischen. Ohne Kühlung sofort verzehren und Reste entsorgen. Gekühlt bei höchstens 5 °C noch am selben Tag essen.',
    },
    {
      id: 'graupen',
      title: 'Graupentopf mit Pilzen',
      minutes: 50,
      category: 'Eintopf',
      kcal: 450,
      intro:
        'Goldbraun gebratene Champignons geben den Perlgraupen Würze. Zum Schluss kommt frische Petersilie dazu.',
      ingredients: [
        ingredient('Perlgraupen, mittel', 80),
        ingredient('Champignons', 150),
        ingredient('Möhren', 80),
        ingredient('Zwiebeln', 40),
        ingredient('Gemüsebrühe, zubereitet', 400, 'ml'),
        ingredient('Rapsöl', 10, 'ml'),
        ingredient('Petersilie', 5),
        ingredient('Thymian', 0.25, 'TL'),
      ],
      steps: [
        step(
          'Graupen abspülen',
          'Graupen in einem feinen Sieb abspülen. Pilze putzen und in Scheiben schneiden. Möhren und Zwiebeln schälen und fein würfeln. Petersilie waschen und hacken.'
        ),
        step(
          'Pilze kräftig braten',
          'Eine weite Pfanne mit der Hälfte des Öls erhitzen. Champignons in einer Lage anbraten, bis die Flüssigkeit verdampft ist und die Pilze Farbe annehmen. Bei größeren Mengen in mehreren Durchgängen arbeiten.',
          7
        ),
        step(
          'Graupen garen',
          'Im Topf Zwiebeln und Möhren im restlichen Öl anschwitzen. Graupen, Thymian und Brühe dazugeben. Aufkochen und nach Packungsangabe etwa 25 Minuten leise köcheln lassen. Dabei gelegentlich umrühren.',
          25
        ),
        step(
          'Pilze zugeben',
          'Pilze unterheben und weitere 5 Minuten köcheln, bis die Graupen weich sind. Bei Bedarf Brühe oder Wasser ergänzen. Petersilie darüberstreuen.',
          5
        ),
      ],
      storage:
        chill +
        ' Die Graupen nehmen beim Lagern Flüssigkeit auf. Beim Aufwärmen schluckweise Wasser unterrühren. ' +
        warm,
    },
    {
      id: 'hafer',
      title: 'Apfel-Hafer-Müsli',
      minutes: 10,
      category: 'Ohne Kochen',
      kcal: 520,
      intro:
        'Zarte Haferflocken quellen auch in kalter Milch. Apfelmark, Walnüsse und eine Prise Zimt machen das Frühstück rund.',
      ingredients: [
        ingredient('Haferflocken, zart', 65),
        ingredient('H-Milch, 1,5 % Fett', 200, 'ml'),
        ingredient('Apfelmark', 100),
        ingredient('Walnusskerne', 20),
        ingredient('Zimt', 0.25, 'TL'),
      ],
      steps: [
        step(
          'Flocken mischen',
          'Haferflocken und Zimt in einer Schüssel vermischen. Die H-Milch frisch öffnen, dazugießen und umrühren.'
        ),
        step(
          'Quellen lassen',
          'Die Flocken etwa 5 Minuten in der Milch ziehen lassen. Inzwischen die Walnüsse fein hacken.',
          5
        ),
        step(
          'Apfelmark dazugeben',
          'Apfelmark auf das Müsli löffeln und die gehackten Walnüsse darüberstreuen. Direkt servieren.'
        ),
      ],
      storage:
        'Haferflocken, Zimt und Nüsse trocken vorportionieren. H-Milch und Apfelmark bis zum Essen verschlossen lassen. Ohne Kühlung kleine Packungen wählen, sofort aufbrauchen und keine angerührten Reste aufheben.',
    },
    {
      id: 'blech',
      title: 'Ofengemüse mit Feta',
      minutes: 50,
      category: 'Ofen',
      kcal: 560,
      intro:
        'Kartoffeln und Möhren bekommen einen Vorsprung im Ofen. So bleiben die Paprikastreifen saftig und der Feta wird nur leicht braun.',
      ingredients: [
        ingredient('Kartoffeln, festkochend', 250),
        ingredient('Möhren', 120),
        ingredient('Rote Paprika', 100),
        ingredient('Zwiebeln', 50),
        ingredient('Feta', 75),
        ingredient('Olivenöl', 10, 'ml'),
        ingredient('Thymian', 0.5, 'TL'),
        ingredient('Paprikapulver, edelsüß', 0.5, 'TL'),
      ],
      steps: [
        step(
          'Gemüse vorbereiten',
          'Backofen auf 200 °C Umluft vorheizen. Kartoffeln und Möhren schälen und in etwa 2 cm große Würfel schneiden. Zwiebeln schälen und in Spalten teilen. Paprika waschen, entkernen und in Streifen schneiden.'
        ),
        step(
          'Wurzelgemüse rösten',
          'Kartoffeln und Möhren mit Öl, Thymian und Paprikapulver vermischen. In einer Lage auf einem Blech verteilen. Große Mengen auf mehrere Bleche aufteilen. Zunächst 20 Minuten rösten.',
          20
        ),
        step(
          'Paprika und Feta ergänzen',
          'Gemüse wenden, Paprikastreifen und Zwiebeln untermischen und Feta darüberbröseln. Weitere 15 bis 20 Minuten backen, bis die Kartoffeln gar und die Kanten gebräunt sind.',
          18
        ),
      ],
      storage:
        'Flach ausbreiten und rasch abkühlen. Zugedeckt bei höchstens 5 °C innerhalb von 2 Tagen essen. Eingefrorene Kartoffeln können nach dem Auftauen mehlig werden. ' +
        warm,
    },
    {
      id: 'erbsen',
      title: 'Erbsensuppe mit Würstchen',
      minutes: 75,
      category: 'Eintopf',
      kcal: 640,
      intro:
        'Grüne Schälerbsen zerfallen beim Kochen und machen die Suppe dick und sämig. Die Würstchen ziehen erst zum Schluss darin heiß.',
      ingredients: [
        ingredient('Grüne Schälerbsen, trocken', 80),
        ingredient('Wiener Würstchen, vorgegart', 75),
        ingredient('Kartoffeln, mehligkochend', 100),
        ingredient('Möhren', 70),
        ingredient('Lauch', 50),
        ingredient('Zwiebeln', 40),
        ingredient('Gemüsebrühe, zubereitet', 450, 'ml'),
        ingredient('Rapsöl', 5, 'ml'),
        ingredient('Majoran', 0.5, 'TL'),
      ],
      steps: [
        step(
          'Erbsen und Gemüse vorbereiten',
          'Schälerbsen im Sieb abspülen und Garzeit auf der Packung prüfen. Kartoffeln, Möhren und Zwiebeln schälen und klein würfeln. Lauch längs aufschneiden, gründlich waschen und in Ringe schneiden.'
        ),
        step(
          'Erbsen kochen',
          'Zwiebeln und Lauch im Öl glasig dünsten. Erbsen, Majoran und Brühe dazugeben, aufkochen und zunächst etwa 30 Minuten bei kleiner Hitze köcheln. Dabei regelmäßig umrühren.',
          30
        ),
        step(
          'Gemüse zugeben',
          'Kartoffeln und Möhren einrühren und weitere 25 Minuten weich kochen. Falls die Erbsen noch fest sind, länger garen. Wird die Suppe zu dick, etwas heißes Wasser angießen.',
          25
        ),
        step(
          'Würstchen erhitzen',
          'Vorgegarte Würstchen in Scheiben schneiden, in der Suppe unter Rühren vollständig durcherhitzen und servieren. Auch die Würstchen müssen mindestens 2 Minuten lang 70 °C erreichen.',
          5
        ),
      ],
      storage: 'Die dicke Suppe kühlt im großen Topf langsam aus. ' + chill + ' ' + warm,
    },
  ];
  if (typeof module !== "undefined") module.exports = recipes;
  else window.RECIPES = recipes;
})();
