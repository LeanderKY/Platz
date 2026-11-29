# Platz

Native Mac-App (SwiftUI, macOS 14+), die in ~10 Sekunden zeigt, was den Mac füllt, und sicher aufräumt.

**Download und Anleitung: https://leanderky.github.io/Platz/**

![Speicher-Karte](docs/img/karte.jpg)

- **Übersicht**: freier Speicher, Speicher nach Art (Programme, Entwicklung, KI-Modelle …), grösste Ordner
- **Aufräumen**: Funde nach Risiko (ohne Risiko / kurz prüfen / deine Dateien) – Caches, Xcode-Daten, node_modules, .venv, Build-Ordner, Installer, alte App-Versionen, lange nicht geöffnete Programme, KI-Modelle, grosse Videos, versteckte Reste
- **Karte**: Treemap über zwei Ebenen, hineinzoomen, Rechtsklick → Finder / Papierkorb
- **Dateien**: Suche mit Syntax (`video >500mb alt:1j in:downloads`), Mehrfachauswahl, in Ordner verschieben
- **Duplikate**: gleicher Inhalt (SHA-256), schlägt vor, welche Kopie bleibt
- **Ordnen**: Downloads/Schreibtisch nach Art in Unterordner (Bildschirmfotos nach Monat, GPX → Routen), auch automatisch
- **Verlauf**: alles Verschobene und Weggeworfene lässt sich zurückholen
- **Programme**: was jede App wirklich belegt (App + Daten in der Library), „ganz entfernen“ nimmt die Reste mit
- **Was ist gewachsen?**: jeder Scan wird mit dem letzten verglichen, mit Erklärung bekannter Ordner; Prognose, wann der Mac voll ist
- **Ordner oder Laufwerk scannen**: z. B. eine externe SSD
- **Menüleiste**: freier Speicher immer sichtbar, Mitteilung unter 8 GB frei, stilles Nachscannen alle 6 Stunden
- **Vorschau**: Leertaste in der Dateiliste
- **Widget**: freier Speicher als Ring auf dem Schreibtisch
- **Updates**: Platz aktualisiert sich selbst von GitHub (gleiche Signatur geprüft)

Alles geht zuerst in den Papierkorb. Endgültig löschen gibt es nur für Daten, die sich selbst neu erstellen.

## Bauen

    ./build.sh            # dist/Platz.app + dist/Platz.zip
    ./build.sh install    # zusätzlich nach /Applications

Scanner: `fts` parallel über alle Kerne (2,3 Mio. Dateien in ~10 s, ~100 MB RAM). Ohne Festplattenvollzugriff
werden App-Container übersprungen, weil macOS sonst pro Ordner nachfragt und blockiert.

Debug: `PLATZ_SNAPSHOT=/ordner Platz.app/Contents/MacOS/Platz` speichert jede Ansicht als PNG.

## Tests

    xcodebuild -project Platz.xcodeproj -scheme Platz -derivedDataPath build/test test

Suche, Karte (Treemap), Ordnen, Wachstums-Vergleich, Scanner, Schutz der Systemordner, Duplikat-Regeln und Risikostufen der Aufräum-Funde (12 Tests).
