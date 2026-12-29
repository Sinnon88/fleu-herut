# Aufgabe: Leute am Straßenrand (nur Entwürfe, kein Code am Spiel)

Spiel „Fleu herut!“ (ostfriesisches Straßenboßeln, Blick schräg von oben). Am Straßenrand stehen Zuschauergruppen.
Bilder: `nah.jpg` (vergrößert) und `handy.jpg` (Handygröße). Oben links ist jeweils der heutige Stand mit Bollerwagen, danach meine Entwürfe 1 bis 9: 1 feiner angezogen, 2 Friesennerz, 3 Vereinsfans, 4 Familie, 5 alte Boßlerrunde, 6 Winter, 7 Dorfjugend, 8 vom Hof mit Hund, 9 Klappstühle.

Wunsch des Auftraggebers: Der Bollerwagen kommt weg, nur die Leute bleiben. Kleine Details sind erwünscht, sie dürfen aber nicht stören oder auffallen. Es soll zum Stil des Spiels passen.

Bitte liefern:
1. Fünf EIGENE Gruppen, die sich von 1 bis 9 klar unterscheiden, ostfriesisch und glaubwürdig, je genau 5 Personen (oder 4 und ein Hund).
2. Kurzes Urteil zu meinen Entwürfen: die zwei schwächsten nennen und warum, und was bei Handygröße stört.

Format für 1: ein JSON-Block, `[{ "name": "...", "idee": "ein Satz", "leute": [ {"l":{...},"p":"...","a":0,"q":0,"w":-50,"s":1} ] }]`
- a = Meter entlang der Straße (-1.6 bis 2.8, Abstand hintereinander etwa 1), q = 0.55 (vorn an der Straße) oder 1.8 (zweite Reihe), w = Blick in Grad (0 = quer zur Straße, -90 = zum Betrachter, üblich -35 bis -75), s = Größe (1 Erwachsener, 0.62 bis 0.75 Kind).
- p (Haltung): tasche, becher, arme (verschränkt), klatsch, wink, rede, huefte, handy, halt, jubel, jubel2, sitz, sitzb (mit Becher).
- l (Aussehen), Farben als #rrggbb: skin, hair (short side wild curly long wavy bob bun ponytail braid pigtails bald), hairColor, beard (full chin), beardColor, mustache ("big"), mustacheColor, glasses (round sun), hat (beanie cap flatcap sunhat souwester), hatColor, elbsegler (Farbe), kapuze (Farbe), stirn (Stirnband, Farbe), shirt (Jackenfarbe), collar (jacket hoodie raincoat cardigan check pea x), zip, knopf, tasche, brust (Streifen), ringel (Fischerhemd-Streifen), weste, latz (1), stepp (1), schal, schal2, handschuh, rucksack, hose, stiefel, schuh, sowie Dinge in der Hand: stock (1, nur bei p=halt), kanne (Farbe), korb (1), tasse (Farbe, nur bei p=becher), handy (1, nur bei p=handy), faehnchen ([Farbe, Farbe], nur bei p=wink), stuhl (Farbe, nur bei sitz/sitzb), decke (Farbe, nur bei sitz), pfeife (1).
- Hund statt Person: `{"hund":{"c":"#Fell","w":"#Abzeichen","band":"#Halsband","steht":0},"a":..,"q":..,"w":..}`

Keine echten Marken, Vereine oder Personen. Bitte nichts am Repository ändern und keinen Branch anlegen, die Antwort als Text.
