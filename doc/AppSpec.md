# nanoMiddleWare – Anforderungen / Spezifikation

Version: 1.4 · Stand: 2026-12-28

Änderung 1.4: Alerting entfernt. Die Kopie im Ziel erhält den Zeitpunkt der Auslieferung als Änderungsdatum (4.3). Beispielkonfigurationen liegen in `examples\`.

Änderung 1.1: Staging-Verzeichnis für die Zwischenspeicherung beim Schreiben ins Ziel (global und pro Output konfigurierbar, auch außerhalb des Zielverzeichnisses), siehe 3.2 und 4.3.

## 1. Zweck

`nanoMiddleWare.ps1` ist ein PowerShell-Script, das Dateien aus einem oder mehreren Eingangsverzeichnissen (Input) in ein oder mehrere Zielverzeichnisse (Output) transportiert. Nach erfolgreicher Auslieferung an **alle** Ziele wird die Datei ins Archiv verschoben. Jede Aktion wird in einem Tageslog protokolliert.

## 2. Rahmenbedingungen

| Thema | Festlegung |
|---|---|
| Sprache / Laufzeit | PowerShell 5.1 (Windows) – lauffähig auch unter PowerShell 7 |
| Abhängigkeiten | Keine externen Module |
| Betriebsarten | (a) Einzellauf (`-Once`) für Scheduled Task, (b) Dauerlauf mit Intervall für Service |
| Pfadtypen | Lokale Pfade und UNC-Pfade (`\\server\share`), Zugriff mit dem Konto des Service/Tasks |
| Spätere Option | SFTP/SCP als weiterer Zieltyp (Architektur muss das ermöglichen, s. 9) |
| Konfiguration | PSD1-Datei, von Hand editierbar |

## 3. Konfiguration

Datei: `nanoMiddleWare.config.psd1` im Scriptverzeichnis (Vorlagen in `examples\`); Pfad per Parameter `-ConfigPath` überschreibbar. Relative Pfade in der Konfiguration gelten relativ zum Verzeichnis der Konfigurationsdatei. PSD1 wird gewählt, weil es Kommentare erlaubt, ohne Parser über `Import-PowerShellDataFile` lesbar ist und von Hand gut editierbar ist.

Beim Start wird die Konfiguration validiert: Syntax der Datei (Parse-Fehler werden mit Dateiname und Ursache gemeldet), Pflichtfelder, eindeutige und gültige Routennamen, mindestens ein Input und ein Output je Route, Log-Level, Zahlenbereiche, Staging-Einstellungen (s. 3.2). Ob Verzeichnisse existieren, wird erst bei der Verarbeitung geprüft. Bei Fehlern: Meldung auf der Konsole, Exit-Code 2, kein Verarbeitungslauf. Im Loop-Modus wird die Konfiguration bei jedem Zyklus neu eingelesen; ist sie ungültig, wird die zuletzt gültige weiterverwendet und `ERROR` geloggt.

### 3.1 Beispiel

```powershell
@{
    # --- Globale Einstellungen ---
    IntervalSeconds   = 30          # Pause zwischen Zyklen im Loop-Modus
    LogDirectory      = 'D:\nmw\log'
    LogLevel          = 'INFO'      # DEBUG | INFO | WARN | ERROR
    LogKeepFiles      = 10          # Anzahl Tagesdateien, die behalten werden
    StateDirectory    = 'D:\nmw\state'
    ArchiveDirectory  = 'D:\nmw\archive'
    ErrorDirectory    = 'D:\nmw\error'
    ArchiveRetentionDays = 30       # Default, pro Route überschreibbar
    InputMaxAgeDays  = 30           # Default 30; 0 = nie löschen (4.9)
    OutputMaxAgeDays = 30           # Default 30
    ErrorMaxAgeDays  = 90           # Default 90
    MinFileAgeSeconds = 5           # Default, pro Route überschreibbar
    MaxAttempts       = 5           # Default, pro Route überschreibbar
    TargetStagingDirectory = '.nmw_tmp'  # Zwischenordner in jedem Ziel

    # --- Routen ---
    Routes = @(
        @{
            Name    = 'Rechnungen'
            Enabled = $true
            Inputs  = @('D:\in\rechnungen', '\\srv1\export\rechnungen')
            Outputs = @(
                @{ Path = '\\erp\inbox'; Staging = '\\erp\staging' }   # Staging außerhalb des Ziels
                'E:\backup\rechnungen'                               # globales Staging
            )
            Include = @('*.xml', '*.pdf')   # optional, Default '*'
            Exclude = @('*.tmp', '~*')      # optional
            ArchiveRetentionDays = 90       # optional
        }
    )
}
```

### 3.2 Staging-Verzeichnis

Beim Schreiben ins Ziel wird die Datei zuerst in einem Staging-Bereich abgelegt und erst nach vollständigem Kopieren in das Zielverzeichnis umbenannt (siehe 4.3). Konfiguration:

| Ebene | Feld | Werte | Wirkung |
|---|---|---|---|
| Global | `TargetStagingDirectory` | Ordnername (Default `.nmw_tmp`) oder `''` | Unterordner in jedem Ziel; `''` = Temp-Datei direkt im Ziel. Pfadzeichen (`\ / :`) sind nicht erlaubt. |
| Pro Output | `Staging` (im Output als `@{ Path = ...; Staging = ... }`) | nicht angegeben | globaler Wert |
| | | Ordnername | Unterordner im Ziel |
| | | `''` | Temp-Datei direkt im Ziel |
| | | vollständiger Pfad | Staging außerhalb des Ziels |

Regeln:
- Ein Output ist entweder ein Pfad (Text) oder eine Tabelle mit `Path` (Pflicht) und optional `Staging`.
- Ein Staging-Pfad muss auf demselben Volume bzw. derselben Freigabe wie das Ziel liegen, da nur dort der Rename atomar ist. Beim Laden der Konfiguration werden die Pfad-Roots verglichen; bei Abweichung gilt die Konfiguration als ungültig (Exit-Code 2). Verschiedene Schreibweisen desselben Ziels (Laufwerksbuchstabe gegen UNC) werden als verschieden gewertet.
- Das Staging-Verzeichnis wird bei Bedarf angelegt (Schreibrecht nötig); ein automatisch angelegter Unterordner im Ziel wird als versteckt markiert.
- Eine Einstellung pro Route gibt es nicht.

## 4. Funktionale Anforderungen

### 4.1 Routen
- Eine Route besteht aus: `Name` (eindeutig), `Enabled`, 1..n `Inputs`, 1..n `Outputs` (je Pfad oder `@{ Path; Staging }`, s. 3.2), optional `Include`/`Exclude` (Wildcards), optionale Überschreibung von `MinFileAgeSeconds`, `MaxAttempts`, `ArchiveRetentionDays`, `InputMaxAgeDays`, `OutputMaxAgeDays`, `ErrorMaxAgeDays`. Inputs und Outputs dürfen auch als `@{ Path; MaxAgeDays }` angegeben werden (Outputs zusätzlich `Staging`).
- Routen sind voneinander unabhängig; ein Fehler in einer Route stoppt die anderen nicht.
- Jede Datei eines Inputs wird an **alle** Outputs der Route geliefert.

### 4.2 Datei-Erkennung
- Nur Dateien der obersten Ebene (keine Rekursion, Unterverzeichnisse werden ignoriert).
- Eine Datei ist „bereit“, wenn sie (a) dem Include-Filter entspricht und nicht dem Exclude-Filter, (b) seit mindestens `MinFileAgeSeconds` nicht verändert wurde (LastWriteTime) und (c) sich exklusiv zum Lesen und Schreiben öffnen lässt (schreibgeschützte Dateien werden daher nie bereit). Sonst wird sie übersprungen und im nächsten Zyklus erneut geprüft (kein Fehlerzähler).
- Verarbeitung in Reihenfolge der LastWriteTime (älteste zuerst).

### 4.3 Auslieferung
Pro Datei und Ziel:
1. Kopie in eine temporäre Datei `<guid>.nmwtmp` im Staging-Bereich des Ziels (Unterordner im Ziel, eigener Pfad oder – bei `''` – das Zielverzeichnis selbst; s. 3.2).
2. Nach vollständigem Kopieren Rename auf den endgültigen Namen im Zielverzeichnis (gleiches Volume, atomar). So sieht ein Empfänger, der das Zielverzeichnis liest, nie eine halbe Datei; liegt das Staging außerhalb des Ziels, sieht er auch die Zwischendatei nie.
3. Das Zielverzeichnis wird nicht angelegt; fehlt es, gilt das Ziel als nicht erreichbar (Fehler, Retry).
4. Vor dem Rename wird das Änderungsdatum der Kopie auf den aktuellen Zeitpunkt gesetzt, damit `OutputMaxAgeDays` ab der Auslieferung zählt.
5. Existiert der Zielname bereits, wird **nicht überschrieben**: Fehler für dieses Ziel (Log `ERROR`, zählt als Versuch). Ausnahme: Das Ziel ist laut State bereits als erledigt markiert (s. 4.4).
6. Die Temp-Datei wird bei jedem Fehler aufgeräumt. Verwaiste `.nmwtmp`-Dateien (z. B. nach hartem Abbruch) im Staging-Bereich werden nicht angefasst und liegen in der Verantwortung des Betreibers – das Script löscht nur eigene Temp-Dateien des aktuellen Vorgangs.

### 4.4 Keine Doppel-Auslieferung (Idempotenz)
- Pro Eingangsdatei wird eine State-Datei (JSON) in `StateDirectory\<Route>\` geführt. Schlüssel der Datei: SHA-256 aus vollständigem Quellpfad (inkl. Dateiname) + Größe + LastWriteTime (UTC).
- Inhalt: Route, Quelle, Größe, LastWriteTime, Liste der bereits belieferten Ziele (`Delivered`), Fehlerzähler (`Attempts`), letzter Fehler (`LastError`).
- Nach **jeder** erfolgreichen Auslieferung an ein Ziel wird die State-Datei sofort atomar geschrieben (Temp + Rename).
- Nach Abbruch/Neustart/Fehler werden nur Ziele beliefert, die noch nicht `Delivered` sind. Ein Ziel erhält dieselbe Datei (gleiche Identität) nie ein zweites Mal.
- Ändert sich eine Datei mit gleichem Namen (andere Größe/LastWriteTime), gilt sie als neue Datei.
- Die State-Datei wird gelöscht, sobald die Datei archiviert ist (oder nach `Error`-Verschiebung, dort bleibt sie neben der Datei als `.state.json`).

### 4.5 Archivierung
- Sind alle Ziele `Delivered`, wird die Quelldatei nach `ArchiveDirectory\<Route>\yyyy-MM-dd\<Dateiname>` **verschoben**.
- Existiert der Name im Archiv bereits, wird `<yyyyMMdd-HHmmss>_` vorangestellt (kein Überschreiben).
- Schlägt nur das Archivieren fehl, bleibt die Datei im Input, der State merkt „alle Ziele geliefert“ – im nächsten Zyklus wird **nur** das Archivieren wiederholt, nicht erneut ausgeliefert.
- Archiv-Aufräumen: Datums-Unterordner, die älter als `ArchiveRetentionDays` sind, werden gelöscht (Prüfung einmal pro Tag/Start). Wert pro Route überschreibbar; `0` = nie löschen.

### 4.6 Fehlerbehandlung
- Fehler (Ziel nicht erreichbar, Zugriff verweigert, Namenskonflikt, IO-Fehler) → `ERROR` ins Log, Fehlerzähler der Datei im State +1, Datei bleibt im Input, Retry im nächsten Zyklus.
- Erreicht der Zähler `MaxAttempts`, wird die Datei nach `ErrorDirectory\<Route>\` verschoben (inkl. State-Datei als `<name>.state.json`, damit bereits gelieferte Ziele nachvollziehbar sind) und `ERROR` geloggt. Ein manuelles Wiedereinstellen ist Sache des Betreibers.
- Nicht erreichbare Ziele verhindern die Lieferung an erreichbare Ziele nicht.

### 4.7 Parameter des Scripts

| Parameter | Bedeutung |
|---|---|
| `-ConfigPath <pfad>` | Alternative Konfigurationsdatei |
| `-Once` | Genau ein Zyklus, dann Ende (Scheduled Task). Ohne: Dauerlauf |
| `-WhatIf` | Dry-Run: Es wird nichts kopiert, verschoben, gelöscht; geplante Aktionen werden mit Präfix `[DRY-RUN]` geloggt |
| `-Install` / `-Uninstall` | Registriert/entfernt Scheduled Task bzw. Service (s. 6) |
| `-Mode Task\|Service` | Art der Installation (Default `Task`) |
| `-IntervalMinutes <n>` | Task-Wiederholung (Default 1) |
| `-NssmPath <pfad>` | Pfad zu `nssm.exe` (Default `nssm.exe`) |
| `-Name <name>` | Name von Task/Service (Default `nanoMiddleWare`) |
| `-Help` / `--help` / `-h` | Gibt alle Kommandozeilenoptionen mit Beschreibung, Exit-Codes und Beispielen aus und beendet sich mit Exit-Code 0, ohne Konfiguration zu lesen |

Exit-Codes (`-Once`): `0` OK, `1` mindestens ein Dateifehler im Lauf, `2` Konfigurationsfehler, `3` anderer Instanz läuft bereits.

### 4.8 Single-Instance-Schutz
- Benannter, systemweiter Mutex (`Global\nanoMiddleWare_<Hash des ConfigPath>`). Läuft bereits eine Instanz mit derselben Konfiguration, beendet sich die neue sofort mit einer `WARN`-Meldung auf der Konsole (die Konfiguration und damit das Log sind zu diesem Zeitpunkt noch nicht geladen) und Exit-Code 3.

### 4.9 MaxAge (Löschen alter Dateien)

- Sicherheitsnetz: Dateien, deren letzte Änderung älter als `MaxAgeDays` ist, werden gelöscht und im Log vermerkt (`INFO`, bei Inputs `WARN`; im Dry-Run nur Hinweis).
- Gelöscht wird jede ausreichend alte Datei, unabhängig von `Include`/`Exclude` und Herkunft.
- Gilt für Inputs und Outputs (nur Dateien direkt im Verzeichnis, nicht Unterordner/Staging-Ordner) und für `ErrorDirectory\<Route>` (rekursiv; Alter zählt ab Verschiebung). Das Archiv wird über `ArchiveRetentionDays` begrenzt.
- Defaults: Input 30, Output 30, Error 90 Tage; `0` = nie. Auflösung: Verzeichnis → Route → global.
- Prüfung am Ende jedes Zyklus, im Dauerlauf höchstens einmal pro Stunde. Nicht erreichbare Verzeichnisse werden übersprungen.

## 5. Logging

- Ein Logfile pro Tag: `nanoMiddleWare_yyyy-MM-dd.log` in `LogDirectory`, UTF-8 (mit BOM für PS 5.1-Kompatibilität), anhängend.
- Format pro Zeile: `yyyy-MM-dd HH:mm:ss.fff [LEVEL] [Route] Nachricht` (Route entfällt bei globalen Meldungen).
- Level: `DEBUG`, `INFO`, `WARN`, `ERROR`; Mindest-Level konfigurierbar (Default `INFO`).
- Es werden die `LogKeepFiles` (Default 10) neuesten Tagesdateien behalten, ältere werden beim Start und beim Tageswechsel gelöscht. Ein Tagesdatei-Wechsel erfolgt im Dauerlauf automatisch um Mitternacht.
- Mindestens zu loggen (INFO): Start/Stop mit Version, geladene Konfiguration (Zusammenfassung), jede erkannte Datei, jede erfolgreiche Auslieferung (Datei → Ziel, Größe, Dauer), Archivierung, Aufräumaktionen, Zyklus-Zusammenfassung (Anzahl verarbeitet/Fehler). Zyklen ohne Dateien erzeugen kein INFO (nur DEBUG), damit das Log nicht zugemüllt wird.
- Ein Fehler beim Schreiben des Logs darf die Verarbeitung nicht abbrechen (Fallback: `Write-Warning`/stderr).

## 6. Betrieb

### 6.1 Scheduled Task
- `-Once`-Aufruf, z. B. jede Minute: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File nanoMiddleWare.ps1 -Once`.
- `-Install -Mode Task [-IntervalMinutes n]` legt den Task an (Konto `SYSTEM`, Mehrfachstart wird ignoriert). Ein anderes Konto (z. B. für UNC-Zugriff) wird anschließend in der Aufgabenplanung bzw. per `Set-ScheduledTask` gesetzt; der Installer hat keinen Benutzer-Parameter.

### 6.2 Service
- Dauerlauf ohne `-Once`; Intervall `IntervalSeconds`.
- PowerShell-Scripts sind keine nativen Services; `-Install -Mode Service` registriert das Script über **NSSM** (muss vorhanden sein, Pfad per Parameter `-NssmPath`). Alternativ ist der Scheduled Task mit „Beim Systemstart“-Trigger und Neustart-Einstellungen möglich.
- Beenden: Ein sauberes Herunterfahren zwischen zwei Dateien ist in Version 1.0 nicht implementiert; NSSM beendet den Prozess. Das ist unkritisch, weil State und Zieldateien atomar geschrieben werden: Eine unterbrochene Datei bleibt im Input und wird nach dem Neustart ohne Doppel-Auslieferung fortgesetzt. Im Staging-Bereich kann eine verwaiste `.nmwtmp`-Datei zurückbleiben (s. 4.3).

### 6.3 Berechtigungen
- Das ausführende Konto benötigt Lese-/Schreib-/Löschrechte auf Inputs, Schreibrechte auf Outputs (inkl. Staging-Verzeichnis, falls angelegt werden muss) sowie Schreibrechte auf Log-, State-, Archiv- und Error-Verzeichnis.

## 7. Nicht-funktionale Anforderungen

- **Robustheit:** Kein Datenverlust – eine Quelldatei wird erst nach Auslieferung an alle Ziele verschoben. Gelöscht wird nur im Archiv-Retention-Lauf, nach MaxAge (4.9) und bei eigenen Temp-Dateien; MaxAge kann nicht ausgelieferte Dateien entfernen.
- **Atomarität:** State und Zieldateien werden über Temp (Staging) + Rename geschrieben.
- **Performance:** Dateien werden sequenziell verarbeitet; große Dateien werden gestreamt kopiert (kein vollständiges Laden in den Speicher).
- **Wartbarkeit:** Ein einzelnes Script-File; Funktionen klar getrennt (Config, Log, State, Transport, Archiv, Aufräumen, Install). Das Schreiben ins Ziel ist in einer Funktion (`Send-ToTarget`) gekapselt.
- **Dateinamen:** Alle Windows-gültigen Namen, auch mit Leerzeichen/Umlauten; kein Zusammenfügen von Pfaden per String-Konkatenation (`Join-Path`/`-LiteralPath` verwenden, Wildcard-Zeichen wie `[` `]` im Namen dürfen nicht stören).

## 8. Verzeichnislayout

```
nanoMiddleWare.ps1                  (Script; liegt beliebig, auch z. B. in bin\)
nanoMiddleWare.config.psd1          (eigene Konfiguration, nicht im Repository)
examples\nanoMiddleWare.simple.config.psd1   (Beispiel: ein Input, zwei Outputs)
examples\nanoMiddleWare.full.config.psd1     (Beispiel: alle Felder kommentiert)
test\Run-TestScenario.ps1, test\test.config.psd1   (lokales Testszenario)
doc\AppSpec.md
LICENSE, README.md, README.en.md
<LogDirectory>\nanoMiddleWare_yyyy-MM-dd.log
<StateDirectory>\<Route>\<key>.json
<ArchiveDirectory>\<Route>\yyyy-MM-dd\<Datei>
<ErrorDirectory>\<Route>\<Datei> (+ <Datei>.state.json)
<Ziel>\<TargetStagingDirectory>\<guid>.nmwtmp   (nur während des Kopierens; oder eigener Staging-Pfad)
```

## 9. Erweiterbarkeit (SFTP/SCP, später)

- Das Schreiben ins Ziel ist in `Send-ToTarget` gekapselt (derzeit nur Dateisystem/UNC). Für weitere Protokolle ist eine kleine Transport-Schnittstelle (`Test`, `Send(Quelle, Zielname)`, `Exists`) vorgesehen, die noch nicht umgesetzt ist.
- Konfigurationsseitig sind Outputs heute Pfade (Text) oder Tabellen `@{ Path; Staging }`; später zusätzlich Tabellen mit `Type = 'sftp'`, Host, Benutzer, Schlüsseldatei etc. Das Format ist dafür abwärtskompatibel erweiterbar.
- Nicht Teil von Version 1.0.

## 10. Abgrenzung (nicht in Version 1.0)

- Keine Rekursion in Unterverzeichnisse, keine Verzeichnisstruktur-Abbildung.
- Keine Transformation/Umbenennung/Prüfung von Dateiinhalten.
- Kein Überschreiben bestehender Zieldateien.
- Keine Benachrichtigung bei Fehlern (E-Mail, ntfy, Ereignisprotokoll o. Ä.) und kein Heartbeat/Monitoring des Scripts selbst.
- Keine expliziten Credentials pro Pfad (Zugriff über das Konto des Prozesses).
- Kein SFTP/SCP.
- Kein geordnetes Herunterfahren zwischen zwei Dateien (s. 6.2).
- Keine automatische Bereinigung verwaister Temp-Dateien (`.nmwtmp`).

## 11. Abnahmekriterien (Auszug)

1. Datei im Input → nach ≤ 1 Zyklus + `MinFileAgeSeconds` in allen Zielen, danach im Archiv, nicht mehr im Input.
2. Ein Ziel offline → andere Ziele erhalten die Datei, Datei bleibt im Input; nach Rückkehr des Ziels erhält es sie genau einmal, dann Archiv.
3. Prozess wird zwischen Ziel 1 und Ziel 2 hart beendet → nach Neustart erhält Ziel 1 die Datei nicht erneut.
4. Zieldatei gleichen Namens existiert → keine Überschreibung, Fehler geloggt, nach `MaxAttempts` im Error-Ordner.
5. Datei wird noch geschrieben (gesperrt oder jünger als `MinFileAgeSeconds`) → wird nicht aufgegriffen.
6. Nach 11 Tagen Betrieb existieren genau 10 Logdateien.
7. Zweite Instanz mit gleicher Konfiguration startet nicht (Exit 3).
8. `-WhatIf` verändert kein Dateisystem außer dem Log.
9. Archiv-Ordner älter als `ArchiveRetentionDays` werden entfernt.
10. Während des Kopierens liegt die Datei nur im Staging-Bereich; im Zielverzeichnis erscheint der Endname erst, wenn sie vollständig ist (Staging im Unterordner, außerhalb des Ziels und als Temp-Datei im Ziel konfigurierbar).
11. Staging-Pfad auf einem anderen Volume als das Ziel → Konfiguration wird abgelehnt (Exit-Code 2).
12. Dateien in Inputs, Outputs und im Error-Ordner, die älter als das jeweilige `MaxAgeDays` sind, werden gelöscht und im Log vermerkt; jüngere bleiben. Ein globaler Wert gilt für alle Verzeichnisse ohne eigene Angabe; `0` = nie.
