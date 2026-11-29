# Texts of the Field areas (scripts/data/FOFieldAreas.lua, scripts/views/FOViewAreas.lua: the Map tab "Areas").
# key: (English, German)
TEXTS = {
    "tab_map_areas": ("Areas", "Flächen"),

    # short texts other modules may show (info.areaNote)
    "area_noteMerged": ("merged: %s", "zusammengelegt: %s"),
    "area_noteExcludedOne": ("1 excluded area, %s", "1 ausgenommene Fläche, %s"),
    "area_noteExcluded": ("%d excluded areas, %s", "%d ausgenommene Flächen, %s"),
    "area_noteCustom": ("drawn on the map", "auf der Karte gezeichnet"),

    # tools
    "area_toolMerge": ("+ Merge fields", "+ Felder zusammenlegen"),
    "area_toolExclude": ("+ Exclude an area", "+ Fläche ausnehmen"),
    "area_toolOwn": ("+ Draw your own field", "+ Eigenes Feld zeichnen"),
    "area_tool_merge": ("Merge fields", "Felder zusammenlegen"),
    "area_tool_exclude": ("Exclude an area", "Fläche ausnehmen"),
    "area_tool_own": ("Draw your own field", "Eigenes Feld zeichnen"),
    "area_finish": ("Finish", "Fertig"),
    "area_undo": ("Undo corner", "Ecke zurück"),
    "area_doMerge": ("Merge", "Zusammenlegen"),
    "area_saveMerge": ("Save merge", "Zusammenlegung speichern"),
    "area_unmerge": ("Unmerge", "Trennen"),
    "area_drawSub": ("Click the corners on the map", "Klicke die Ecken auf der Karte an"),
    "area_mergeSub": ("Click your fields on the map", "Klicke deine Felder auf der Karte an"),
    "area_helpDrawExclude": ("Click the corners of the area to leave out (a building, a pond, a strip) one after the other. "
                             "The first corner picks the field. Corners outside the field are fine: only the part inside "
                             "the field counts. Drag to move the map, the wheel zooms.",
                             "Klicke die Ecken der Fläche, die nicht zählen soll (Gebäude, Teich, Streifen), nacheinander an. "
                             "Die erste Ecke wählt das Feld. Ecken außerhalb des Felds sind kein Problem: Es zählt nur der Teil "
                             "im Feld. Ziehen verschiebt die Karte, das Mausrad zoomt."),
    "area_helpDrawOwn": ("Click the corners of the new field one after the other, all on your own land (e.g. a meadow the "
                         "game doesn't count as a field). It shows up in the field list, the crop plan and field work.",
                         "Klicke die Ecken des neuen Felds nacheinander an, alle auf deinem eigenen Land (z. B. eine Wiese, "
                         "die das Spiel nicht als Feld kennt). Es erscheint in der Feldliste, im Anbauplan und in der Feldarbeit."),
    "area_helpMerge": ("Click your fields to add them, click one again to take it out. The first one leads: the merged field "
                       "keeps its number, crop plan and work list. Every member counts with its area.",
                       "Klicke deine Felder an, um sie aufzunehmen, ein zweiter Klick nimmt eines wieder heraus. Das erste "
                       "führt: Das zusammengelegte Feld behält seine Nummer, seinen Anbauplan und seine Arbeitsliste. Jedes "
                       "Feld zählt mit seiner Fläche."),
    "area_defaultExclusion": ("Area %d", "Fläche %d"),
    "area_defaultOwn": ("Own field %d", "Eigenes Feld %d"),
    "area_askExclusionName": ("Name of the excluded area", "Name der ausgenommenen Fläche"),
    "area_askOwnName": ("Name of your field", "Name deines Felds"),
    "area_askNote": ("Note for %s", "Notiz zu %s"),
    "area_askLabel": ("Label for %s on the map (empty = none)", "Beschriftung von %s auf der Karte (leer = keine)"),
    "area_pickFieldFirst": ("click inside one of your fields", "klicke in eines deiner Felder"),
    "area_ownLandOnly": ("your own farmland only", "nur dein eigenes Land"),
    "area_ownLand": ("Your land", "Dein Land"),
    "area_clickOwnField": ("Start inside one of your own fields.", "Beginne in einem deiner eigenen Felder."),
    "area_clickField": ("There is no field here.", "Hier ist kein Feld."),
    "area_clickFields": ("click your fields on the map", "klicke deine Felder auf der Karte an"),
    "area_lead": ("lead", "führt"),
    "area_noCrop": ("empty", "leer"),

    # legend
    "area_legendTitle": ("Areas (click to select)", "Flächen (Klick wählt aus)"),
    "area_legMerged": ("Merged %s", "Zusammengelegt %s"),
    "area_legOwn": ("%s (%s)", "%s (%s)"),
    "area_legExclusion": ("%s in %s", "%s in %s"),
    "area_legMore": ("More (%d/%d)", "Weitere (%d/%d)"),
    "area_legClickCorner": ("Click: next corner", "Klick: nächste Ecke"),
    "area_legClickMerge": ("Click a field: add / remove", "Klick auf ein Feld: dazu / weg"),
    "area_legDrag": ("Drag: move  ·  wheel: zoom", "Ziehen: bewegen  ·  Mausrad: Zoom"),
    "area_legField": ("The field", "Das Feld"),
    "area_legExisting": ("Areas already excluded", "Schon ausgenommene Flächen"),
    "area_legOwnLand": ("Farmland colours show who owns it", "Die Grundstücksfarben zeigen den Besitzer"),
    "area_legOtherMerges": ("Fields in other merges", "Felder in anderen Zusammenlegungen"),

    # kpis
    "area_kpiMerged": ("Merged", "Zusammengelegt"),
    "area_kpiMergedSub": ("%d fields in them", "%d Felder darin"),
    "area_kpiExcluded": ("Excluded", "Ausgenommen"),
    "area_kpiExcludedSub": ("%d areas off your fields", "%d Flächen von deinen Feldern"),
    "area_kpiOwn": ("Own fields", "Eigene Felder"),
    "area_kpiNotes": ("Notes", "Notizen"),
    "area_kpiNotesSub": ("fields with a note or label", "Felder mit Notiz oder Beschriftung"),
    "area_kpiUsed": ("Field area", "Feldfläche"),
    "area_kpiUsedSub": ("that counts, all own fields", "die zählt, alle eigenen Felder"),
    "area_kpiTool": ("Tool", "Werkzeug"),
    "area_kpiToolSub": ("on the map", "auf der Karte"),
    "area_kpiTarget": ("Where", "Wo"),
    "area_kpiLead": ("Lead field", "Führendes Feld"),
    "area_kpiTargetSub": ("set by the first click", "legt der erste Klick fest"),
    "area_kpiKeys": ("Buttons", "Tasten"),
    "area_kpiKeysValue": ("Enter = done", "Enter = fertig"),
    "area_kpiKeysSub": ("Space = undo  ·  X = cancel", "Leertaste = zurück  ·  X = abbrechen"),

    # list and cards
    "area_colName": ("Name", "Name"),
    "area_colKind": ("Kind", "Art"),
    "area_colArea": ("Area", "Fläche"),
    "area_colNote": ("Note", "Notiz"),
    "area_kindField": ("Field", "Feld"),
    "area_kindMerged": ("Merged", "Zusammengelegt"),
    "area_kindCut": ("With cut-outs", "Mit Aussparungen"),
    "area_kindOwn": ("Own field", "Eigenes Feld"),
    "area_kindExclusion": ("Excluded", "Ausgenommen"),
    "area_inactive": ("Not applied", "Nicht aktiv"),
    "area_active": ("applied", "aktiv"),
    "area_empty": ("No own fields yet.", "Noch keine eigenen Felder."),
    "area_noneTitle": ("Field areas", "Feldflächen"),
    "area_help": ("Merge fields you farm as one, cut buildings, ponds or strips out of a field's area, or draw a field of "
                  "your own on your land. Everything here is shared with your farm's players.",
                  "Lege Felder zusammen, die du als eines bewirtschaftest, nimm Gebäude, Teiche oder Streifen aus der "
                  "Fläche eines Felds heraus oder zeichne ein eigenes Feld auf deinem Land. Alles hier teilen sich die "
                  "Spieler deines Hofs."),
    "area_status": ("Merged fields, excluded areas and own fields: shared with your farm, saved by the server",
                    "Zusammengelegte Felder, ausgenommene Flächen und eigene Felder: für deinen Hof, vom Server gespeichert"),
    "area_statusTool": ("Drawing on the map: click to set, drag to move", "Zeichnen auf der Karte: Klick setzt, ziehen verschiebt"),
    "area_subPlain": ("as the game measures it", "so wie das Spiel es misst"),
    "area_exclusionSub": ("does not count as field area", "zählt nicht als Feldfläche"),
    "area_inactiveSub": ("kept, but not applied now", "bleibt gespeichert, gilt aber gerade nicht"),
    "area_lineGameArea": ("Area (game)", "Fläche (Spiel)"),
    "area_lineExcluded": ("Excluded", "Ausgenommen"),
    "area_lineUsedArea": ("Area that counts", "Fläche, die zählt"),
    "area_lineMembers": ("Fields", "Felder"),
    "area_lineFields": ("Fields", "Felder"),
    "area_lineLead": ("Lead", "Führt"),
    "area_lineCrops": ("Crops", "Früchte"),
    "area_cropsDiffer": ("not the same on every field", "nicht auf allen Feldern gleich"),
    "area_lineCrop": ("Crop", "Frucht"),
    "area_lineLabel": ("Label", "Beschriftung"),
    "area_lineCorners": ("Corners", "Ecken"),
    "area_lineCut": ("Out: %s", "Raus: %s"),
    "area_lineMore": ("More", "Weitere"),
    "area_moreN": ("%d more areas", "%d weitere Flächen"),
    "area_lineField": ("Field", "Feld"),
    "area_lineLand": ("Land", "Land"),
    "area_lineDrawnArea": ("Drawn area", "Gezeichnete Fläche"),
    "area_lineTakesOff": ("Taken off the field", "Geht vom Feld ab"),
    "area_lineFieldAfter": ("Field after it, about", "Feld danach, etwa"),
    "area_lineWarning": ("Careful", "Achtung"),
    "area_lineTotal": ("Together", "Zusammen"),
    "area_lineState": ("State", "Zustand"),
    "area_lineMergedInto": ("Merged into", "Zusammengelegt in"),
    "area_noteText": ("Note: %s", "Notiz: %s"),
    "area_helpField": ("Exclude an area: cut a building, pond or strip out of this field's area. Merge with: farm it "
                       "together with other own fields as one. Note & label: a note for your farm and a name and colour "
                       "for the map.",
                       "Fläche ausnehmen: Gebäude, Teich oder Streifen aus der Fläche dieses Felds herausnehmen. "
                       "Zusammenlegen: mit anderen eigenen Feldern als eines bewirtschaften. Notiz & Beschriftung: eine "
                       "Notiz für deinen Hof und ein Name samt Farbe für die Karte."),
    "area_helpMerged": ("These fields count as one in every module: the lead's crop plan, work list and number are used, "
                        "the areas add up. Change merge adds or removes fields or unmerges them.",
                        "Diese Felder zählen in jedem Modul als eines: Anbauplan, Arbeitsliste und Nummer des führenden "
                        "Felds gelten, die Flächen werden addiert. Ändern nimmt Felder dazu oder heraus oder trennt sie."),
    "area_helpOwnField": ("A field you drew: it is in the field list, crop plan and field work like the game's fields. Its "
                          "state is read in its middle.",
                          "Ein Feld, das du gezeichnet hast: Es steht wie die Felder des Spiels in der Feldliste, im "
                          "Anbauplan und in der Feldarbeit. Sein Zustand wird in seiner Mitte gelesen."),
    "area_helpExclusion": ("The part of the field inside this outline does not count: the field's area, yields and amounts "
                           "are worked out without it.",
                           "Der Teil des Felds in diesem Umriss zählt nicht: Fläche, Ertrag und Mengen des Felds werden "
                           "ohne ihn berechnet."),
    "area_helpInactive": ("This entry does not apply at the moment (see State). It comes back by itself when the reason is "
                          "gone, e.g. when you buy the land again.",
                          "Dieser Eintrag gilt gerade nicht (siehe Zustand). Er gilt von selbst wieder, sobald der Grund "
                          "weg ist, z. B. wenn du das Land wieder kaufst."),

    # actions
    "area_excludeHere": ("Exclude an area", "Fläche ausnehmen"),
    "area_mergeWith": ("Merge with ...", "Zusammenlegen mit ..."),
    "area_changeMerge": ("Change merge", "Zusammenlegung ändern"),
    "area_noteAndLabel": ("Note & label", "Notiz & Beschriftung"),
    "area_editNote": ("Edit note", "Notiz bearbeiten"),
    "area_editLabel": ("Edit label", "Beschriftung bearbeiten"),
    "area_colorButton": ("Colour: %s", "Farbe: %s"),
    "area_back": ("Back", "Zurück"),
    "area_rename": ("Rename", "Umbenennen"),
    "area_delete": ("Delete", "Löschen"),
    "area_showField": ("Show the field", "Feld zeigen"),
    "area_confirmUnmerge": ("Unmerge %s? The fields count on their own again.",
                            "%s trennen? Die Felder zählen wieder einzeln."),
    "area_confirmDeleteOwn": ("Delete your field %s and its note?", "Dein Feld %s und seine Notiz löschen?"),
    "area_confirmDeleteExclusion": ("Delete the excluded area %s? Its part counts as field again.",
                                    "Die ausgenommene Fläche %s löschen? Ihr Teil zählt wieder als Feld."),
    "area_confirmDeleteEntry": ("Delete %s?", "%s löschen?"),
    "area_addedExclusion": ("Area excluded", "Fläche ausgenommen"),
    "area_addedOwn": ("Field added", "Feld hinzugefügt"),
    "area_addedMerge": ("Fields merged", "Felder zusammengelegt"),
    "area_saved": ("Saved", "Gespeichert"),
    "area_removed": ("Removed", "Entfernt"),

    # label colours
    "area_color_accent": ("theme", "Design"),
    "area_color_good": ("green", "grün"),
    "area_color_info": ("blue", "blau"),
    "area_color_warn": ("yellow", "gelb"),
    "area_color_bad": ("red", "rot"),
    "area_color_violet": ("violet", "violett"),
    "area_color_rose": ("rose", "rosa"),
    "area_color_lime": ("lime", "hellgrün"),

    # why an entry does not apply
    "area_reasonBroken": ("the saved outline is broken", "der gespeicherte Umriss ist beschädigt"),
    "area_reasonNoField": ("the field is not on this map", "das Feld gibt es auf dieser Karte nicht"),
    "area_reasonNotOwn": ("the field is not yours any more", "das Feld gehört dir nicht mehr"),
    "area_reasonLeadNotOwn": ("the lead field is not yours any more", "das führende Feld gehört dir nicht mehr"),
    "area_reasonFewOwn": ("fewer than two of the fields are yours", "weniger als zwei der Felder gehören dir"),
    "area_reasonTwice": ("the lead field is in another merge", "das führende Feld ist schon zusammengelegt"),
    "area_reasonOutside": ("it lies outside the field", "sie liegt außerhalb des Felds"),
    "area_reasonLandNotOwn": ("part of its land is not yours any more", "ein Teil seines Lands gehört dir nicht mehr"),

    # refused (local check and server)
    "area_errFewPoints": ("Set at least 3 corners.", "Setze mindestens 3 Ecken."),
    "area_errManyPoints": ("That is the most corners an outline can have.", "Mehr Ecken kann ein Umriss nicht haben."),
    "area_errPoint": ("A corner lies outside the map.", "Eine Ecke liegt außerhalb der Karte."),
    "area_errCrossing": ("The lines must not cross: undo the last corner.", "Die Linien dürfen sich nicht kreuzen: nimm die letzte Ecke zurück."),
    "area_errSmall": ("That area is too small.", "Diese Fläche ist zu klein."),
    "area_errLarge": ("That area is too large for a field.", "Diese Fläche ist zu groß für ein Feld."),
    "area_errFewFields": ("Pick at least two of your fields.", "Wähle mindestens zwei deiner Felder."),
    "area_errManyFields": ("A merge has at most 8 fields.", "Eine Zusammenlegung hat höchstens 8 Felder."),
    "area_errNotOwnField": ("That is not one of your fields.", "Das ist keines deiner Felder."),
    "area_errAlreadyMerged": ("That field is already in another merge.", "Dieses Feld ist schon in einer anderen Zusammenlegung."),
    "area_errOutside": ("The area does not cover any of the field.", "Die Fläche liegt nicht im Feld."),
    "area_errName": ("That name or text is too long.", "Dieser Name oder Text ist zu lang."),
    "area_errNotOwnLand": ("Only on your own land.", "Nur auf deinem eigenen Land."),
    "area_errOverlapsOwn": ("That overlaps one of your own drawn fields.", "Das überschneidet eines deiner gezeichneten Felder."),
    "area_errIsField": ("That is already one of the game's fields: exclude an area or merge instead.",
                        "Das ist schon ein Feld des Spiels: nimm dort eine Fläche aus oder lege zusammen."),
}
