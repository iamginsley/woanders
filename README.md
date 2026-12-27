# Woanders

Mac-App, die den Standort eines iPhones ändert: per Adresse, Klick auf die Karte oder als simulierte Fahrt. Für das eigene iPhone gedacht.

Download und Anleitung: https://iamginsley.github.io/woanders/

## Stand

Kartenfenster mit Apple Karten, Adresssuche, Klick auf die Karte, Favoriten und Verlauf. Verbindung über USB oder WLAN, simulierte Fahrten auf echten Straßen.

Am 27.12.2026 mit einem iPhone 17 Pro (iOS 27.2.1) und Xcode 27.3 geprüft: Setzen, Zurücksetzen, An- und Abstecken des Kabels, kurze Fahrt mit Pause (USB) sowie Setzen und Zurücksetzen über WLAN.

## Starten

```bash
xcodegen generate
open Woanders.xcodeproj
```

Mit Beispieldaten, ohne echtes iPhone (nur Debug): Startargument `-WoandersDemo`, dazu wahlweise `-WoandersActive`, `-WoandersDisconnected`, `-WoandersNoLocation`, `-WoandersTrip`, `-WoandersDrive` oder `-WoandersQuery "Text"`. Im Menü „Standort“ lässt sich dann ein Kabel simulieren.

Kommandozeile:

```bash
swift run woanders geraete
swift run woanders setzen 47.4461,12.3918
swift run woanders zuruecksetzen
```

## Tests

```bash
swift test
xcodebuild test -project Woanders.xcodeproj -scheme Woanders -destination 'platform=macOS'
```

## Voraussetzungen

- macOS 26 oder neuer, Xcode 27 (enthält `devicectl` mit `simulate location`)
- iPhone per USB verbunden, gekoppelt und entsperrt, Entwicklermodus an

## Technik

Der Standort wird über Apples `xcrun devicectl device simulate location` gesetzt, ohne Fremdbibliotheken und ohne Admin-Rechte. `devicectl` spielt auch Routen mit Tempo ab (`route`), die App rechnet Fahrten aber selbst, damit Pause und Tempo sofort wirken.

Ob ein iPhone verbunden ist, prüft die App über das USB-Register des Systems (sofort) und alle zwei Sekunden über `devicectl`. Das iPhone lässt sich nicht fragen, ob es noch simuliert. Nach einer Unterbrechung oder einem Neustart der App gilt die Simulation deshalb als „nicht bestätigt“.

## Verbindung

USB oder WLAN, umschaltbar über die Anzeige oben rechts oder im Menü „Standort“. Für WLAN müssen Mac und iPhone im selben Netz sein und einmal per Kabel verbunden gewesen sein. Steckt das Kabel, nutzt der Mac immer USB.

## Zurücksetzen

`clear` beendet die Simulation, iOS meldet den letzten simulierten Ort aber manchmal weiter, bis es sich selbst neu ortet. Deshalb schickt die App vorher den echten Standort des Macs (falls freigegeben). Hängt das iPhone trotzdem, hilft ein Neustart.

## Fahrten

Strecken kommen von Apple Karten (Auto, Rad, zu Fuß), Zwischenstopps haben eine einstellbare Aufenthaltsdauer. Die App schickt jede Sekunde eine Position (`Drive` in `WoandersCore` rechnet, `MapViewModel+Trip` sendet), deshalb wirken Pause und Tempo sofort. Der Mac muss dafür laufen und bleibt während der Fahrt wach. Reißt die Verbindung ab, hält die Fahrt an und geht danach weiter.

## Automatik und Menüleiste

- Das Symbol in der Menüleiste ist ausgefüllt, solange simuliert wird. Schließt man das Fenster, läuft die App dort weiter.
- Der Timer setzt nach einer Zeit oder um eine Uhrzeit zurück. Er übersteht einen Neustart der App und wird nachgeholt, wenn das iPhone gerade nicht erreichbar ist. Der Mac bleibt bis dahin wach.
- Beim Beenden fragt die App nach, wenn das iPhone noch woanders steht (nicht beim Abmelden oder Neustarten).
- Nach einer Unterbrechung bis zu 10 Minuten geht eine Fahrt von selbst weiter.
- Mitteilungen: Ankunft, Verbindung länger als 20 Sekunden weg, automatisch zurückgesetzt.

## Design

Eigener Stil statt Apples Kartenoptik: fast graue Karte, deckende Flächen in Weiß und Graphit, große gerundete Ortsnamen. Orange heißt immer und nur „simuliert“. Kern ist das Bedienfeld mit „Setzen“ und dem roten „Zurücksetzen“, ein gepunkteter Bogen zeigt den Abstand zum echten Ort. Das App-Icon (`Woanders/Resources/AppIcon.icon`, bearbeitbar mit Icon Composer) zeigt denselben Bogen. Farben liegen im Asset-Katalog, Bausteine in `Woanders/Design/Theme.swift`.

## Aufbau

- `Woanders`: Mac-App (SwiftUI, MVVM), ohne Sandbox, weil sie `xcrun` startet
- `Sources/WoandersCore`: Gerätezugriff und Logik, mit Unit-Tests
- `Sources/woanders`: Kommandozeile
- `site`: Website (GitHub Pages), `docs/changelog`: Versionshinweise, `scripts`: DMG und Veröffentlichung

## Release

1. `MARKETING_VERSION` und `CURRENT_PROJECT_VERSION` in `project.yml` hochzählen, `docs/changelog/<Version>.md` schreiben, per PR nach `main`.
2. `scripts/make-dmg.sh` baut `build/release/Woanders.dmg`: signiert mit Developer ID (Team 2567P974L9), von Apple notarisiert. Der Zugang liegt im Schlüsselbund-Profil `DockPeek`, das sich meine Mac-Apps teilen (`NOTARY_PROFILE` ändert das).
3. `gh release create v<Version> build/release/Woanders.dmg --title "Woanders <Version>" --notes-file docs/changelog/<Version>.md`. Der Dateiname muss `Woanders.dmg` bleiben, die Downloadseite verlinkt ihn.

`scripts/publish-site.sh` veröffentlicht `site/` von `main` auf dem Branch `gh-pages`. Vorschau: `python3 -m http.server --directory site`.
