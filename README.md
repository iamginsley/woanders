# Woanders

Mac-App, die den Standort eines iPhones ändert: per Adresse, Klick auf die Karte oder als simulierte Fahrt. Nur für den privaten Gebrauch.

## Stand

Kartenfenster mit Apple Karten, Adresssuche, Klick auf die Karte, Favoriten und Verlauf. Verbindung bisher nur über USB. WLAN und Fahrten fehlen noch.

Am 27.12.2026 mit einem iPhone 17 Pro (iOS 27.2.1) und Xcode 27.3 geprüft: Setzen, Zurücksetzen, An- und Abstecken des Kabels.

## Starten

```bash
xcodegen generate
open Woanders.xcodeproj
```

Mit Beispieldaten, ohne echtes iPhone (nur Debug): Startargument `-WoandersDemo`, dazu wahlweise `-WoandersActive`, `-WoandersDisconnected`, `-WoandersNoLocation` oder `-WoandersQuery "Text"`. Im Menü „Standort“ lässt sich dann ein Kabel simulieren.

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

Der Standort wird über Apples `xcrun devicectl device simulate location` gesetzt, ohne Fremdbibliotheken und ohne Admin-Rechte. `devicectl` spielt auch Routen mit Tempo ab (`route`), das ist die Grundlage für die späteren Fahrten.

Ob ein iPhone verbunden ist, prüft die App über das USB-Register des Systems (sofort) und alle zwei Sekunden über `devicectl`. Das iPhone lässt sich nicht fragen, ob es noch simuliert. Nach einer Unterbrechung oder einem Neustart der App gilt die Simulation deshalb als „nicht bestätigt“.

## Design

Eigener Stil statt Apples Kartenoptik: fast graue Karte, deckende Flächen in Weiß und Graphit, große gerundete Ortsnamen. Orange heißt immer und nur „simuliert“. Kern ist das Bedienfeld mit dem Schalter „Hier | Woanders“, ein gepunkteter Bogen zeigt den Abstand zum echten Ort. Farben liegen im Asset-Katalog, Bausteine in `Woanders/Design/Theme.swift`.

## Aufbau

- `Woanders`: Mac-App (SwiftUI, MVVM), ohne Sandbox, weil sie `xcrun` startet
- `Sources/WoandersCore`: Gerätezugriff und Logik, mit Unit-Tests
- `Sources/woanders`: Kommandozeile
