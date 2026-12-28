# nanoMiddleWare

**Deutsch** | [English](README.en.md)

Ein einzelnes PowerShell-Script, das Dateien aus Eingangsverzeichnissen in ein oder mehrere Zielverzeichnisse transportiert (lokal oder UNC). Erst wenn **alle** Ziele eine Datei erhalten haben, wird sie ins Archiv verschoben. Läuft als Scheduled Task oder als Service.

- Keine Installation von Modulen, keine Datenbank
- Konfiguration in einer lesbaren PSD1-Datei
- Voraussetzung: Windows mit PowerShell 5.1 oder neuer (für den Service-Betrieb zusätzlich [NSSM](https://nssm.cc/))

> **Achtung, das Script löscht Dateien.** In der Standardeinstellung werden Dateien in Input- und Output-Verzeichnissen nach 30 Tagen gelöscht, und zwar **alle**, auch solche, die nanoMiddleWare nie angefasst hat. Vor dem ersten Lauf den Abschnitt [Löschen alter Dateien](#löschen-alter-dateien-maxage) lesen.

## Features

- Routen: 1..n Inputs → 1..n Outputs, mit Include-/Exclude-Filter
- Keine Doppel-Auslieferung: State pro Datei, nach Teilfehlern werden nur die fehlenden Ziele beliefert
- Empfänger sehen nie halbe Dateien: Kopie in einen Staging-Bereich, dann atomares Umbenennen
- Vorhandene Zieldateien werden nie überschrieben
- Erkennung fertig geschriebener Dateien (Mindestalter und exklusiv öffenbar)
- Retry im nächsten Zyklus, nach `MaxAttempts` Versuchen Ablage im Error-Ordner
- Archiv pro Route und Tag, mit Aufbewahrungsdauer
- Tageslog mit begrenzter Anzahl Dateien
- Single-Instance-Schutz, Dry-Run (`-WhatIf`), Installer für Task und Service

Nicht enthalten: Benachrichtigung bei Fehlern (E-Mail o. Ä.), Unterverzeichnisse, SFTP, Verändern oder Prüfen von Dateiinhalten.

## Schnellstart

1. Repository herunterladen. Aus dem Internet geladene Scripts blockiert Windows unter Umständen, dann einmalig:
   ```powershell
   Unblock-File .\nanoMiddleWare.ps1
   ```
2. Beispielkonfiguration neben das Script kopieren und die Pfade anpassen:
   ```powershell
   Copy-Item .\examples\nanoMiddleWare.simple.config.psd1 .\nanoMiddleWare.config.psd1
   ```
3. Input- und Output-Verzeichnisse anlegen. Das Script legt sie nicht selbst an (Log, State, Archiv und Error dagegen schon).
4. Probelauf, bei dem nichts kopiert, verschoben oder gelöscht wird (ein Log wird geschrieben):
   ```powershell
   .\nanoMiddleWare.ps1 -Once -WhatIf
   ```
5. Einzellauf oder Dauerlauf:
   ```powershell
   .\nanoMiddleWare.ps1 -Once    # ein Zyklus
   .\nanoMiddleWare.ps1          # Dauerlauf alle IntervalSeconds, Ende mit Ctrl+C
   ```

Verbietet die Execution Policy das Ausführen von Scripts: `powershell -ExecutionPolicy Bypass -File .\nanoMiddleWare.ps1 -Once -WhatIf`

## Funktionsweise

Pro Zyklus wird jede aktive Route abgearbeitet:

1. **Erkennen:** Dateien direkt in jedem Input (keine Unterordner), gefiltert mit `Include`/`Exclude`, älteste zuerst. Eine Datei ist bereit, wenn sie seit `MinFileAgeSeconds` unverändert ist und sich exklusiv öffnen lässt. Sonst wird sie im nächsten Zyklus erneut geprüft.
2. **Ausliefern:** an alle Outputs der Route. Existiert der Dateiname im Ziel schon, ist das ein Fehler, es wird nichts überschrieben. Nach jedem erfolgreichen Ziel wird der State gespeichert.
3. **Archivieren:** Haben alle Ziele die Datei, wird sie nach `<Archiv>\<Route>\yyyy-MM-dd\` verschoben.
4. **Fehler:** Die Datei bleibt im Input, Retry im nächsten Zyklus. Nach `MaxAttempts` Versuchen wird sie nach `<Error>\<Route>\` verschoben, zusammen mit `<Datei>.state.json`. Ein nicht erreichbares Ziel hält die anderen nicht auf.
5. **Aufräumen:** Alte Archivordner und alte Dateien werden gelöscht (siehe unten).

Die Kopie im Ziel erhält als Änderungsdatum den **Zeitpunkt der Auslieferung**. Das ursprüngliche Datum bleibt an der archivierten Datei erhalten.

### Löschen alter Dateien (MaxAge)

Als Schutz gegen volllaufende Verzeichnisse löscht das Script Dateien nach Alter (letzte Änderung):

| Feld | Default | Betrifft |
|---|---|---|
| `InputMaxAgeDays` | 30 | Dateien direkt in den Inputs |
| `OutputMaxAgeDays` | 30 | Dateien direkt in den Outputs |
| `ErrorMaxAgeDays` | 90 | `<Error>\<Route>`, Alter ab Verschiebung |
| `ArchiveRetentionDays` | 30 | Tagesordner im Archiv |

`0` = nie löschen. Das sollte man wissen, bevor man die Defaults übernimmt:

- Gelöscht wird **jede** ausreichend alte Datei im Verzeichnis, unabhängig von `Include`/`Exclude` und davon, wer sie dort abgelegt hat.
- **Inputs:** Massgebend ist das Änderungsdatum der Datei, nicht die Zeit im Input. Eine Datei, die schon beim Eintreffen älter als `InputMaxAgeDays` ist und im ersten Versuch nicht ausgeliefert werden kann (Ziel offline, Datei gesperrt), wird **am Ende desselben Zyklus gelöscht**. Wenn solche Dateien vorkommen können: `InputMaxAgeDays = 0`.
- Jedes Löschen steht im Log, bei Inputs als `WARN`. Die Prüfung läuft am Zyklusende, im Dauerlauf höchstens stündlich.

### Logging

Eine Datei pro Tag, `nanoMiddleWare_yyyy-MM-dd.log` (UTF-8), die letzten `LogKeepFiles` (Default 10) bleiben erhalten. Zeilenformat:

```
2026-11-19 17:48:29.411 [INFO] [Route] Nachricht
```

Level: `DEBUG`, `INFO` (Default), `WARN`, `ERROR`. Zyklen ohne Dateien erscheinen nur bei `DEBUG`. Konfigurationsfehler und "andere Instanz läuft" stehen nur auf der Konsole, weil das Log dann noch nicht verfügbar ist.

nanoMiddleWare meldet Fehler nicht aktiv. **Das Log und den Error-Ordner muss man selbst überwachen.**

## Konfiguration

Das Script liest `nanoMiddleWare.config.psd1` in seinem eigenen Ordner oder die mit `-ConfigPath` angegebene Datei. Relative Pfade gelten relativ zum Ordner der Konfigurationsdatei. Im Dauerlauf wird die Datei vor jedem Zyklus neu eingelesen.

| Beispiel | Inhalt |
|---|---|
| [examples/nanoMiddleWare.simple.config.psd1](examples/nanoMiddleWare.simple.config.psd1) | Ein Input, zwei Outputs, Standardwerte |
| [examples/nanoMiddleWare.full.config.psd1](examples/nanoMiddleWare.full.config.psd1) | Alle Felder mit Kommentaren, mehrere Routen |

Minimale Konfiguration:

```powershell
@{
    LogDirectory     = 'C:\nmw\log'
    StateDirectory   = 'C:\nmw\state'
    ArchiveDirectory = 'C:\nmw\archive'
    ErrorDirectory   = 'C:\nmw\error'

    Routes = @(
        @{
            Name    = 'Verteilung'
            Inputs  = @('C:\nmw\in')
            Outputs = @('C:\nmw\out1', '\\server\share\in')
        }
    )
}
```

### Globale Felder

| Feld | Default | Bedeutung |
|---|---|---|
| `LogDirectory`, `StateDirectory`, `ArchiveDirectory`, `ErrorDirectory` | Pflicht | Arbeitsverzeichnisse |
| `IntervalSeconds` | 30 | Pause zwischen zwei Zyklen im Dauerlauf |
| `LogLevel` | `INFO` | Mindest-Level im Log |
| `LogKeepFiles` | 10 | Anzahl Tageslogs |
| `MinFileAgeSeconds` | 5 | So lange muss eine Datei unverändert sein (*) |
| `MaxAttempts` | 5 | Versuche bis zum Error-Ordner (*) |
| `TargetStagingDirectory` | `.nmw_tmp` | Staging-Unterordner im Ziel |
| `InputMaxAgeDays`, `OutputMaxAgeDays`, `ErrorMaxAgeDays`, `ArchiveRetentionDays` | siehe oben | (*) |

(*) pro Route überschreibbar.

### Felder einer Route

| Feld | Default | Bedeutung |
|---|---|---|
| `Name` | Pflicht | Eindeutig, ohne `\ / : * ? " < > \|` |
| `Enabled` | `$true` | `$false` überspringt die Route |
| `Inputs` | Pflicht | Pfade, oder `@{ Path = '…'; MaxAgeDays = 7 }` |
| `Outputs` | Pflicht | Pfade, oder `@{ Path = '…'; Staging = '…'; MaxAgeDays = 7 }` |
| `Include` | `@('*')` | Nur passende Dateinamen (Wildcards) |
| `Exclude` | keine | Diese Dateinamen nie |

Unbekannte Feldnamen werden **ohne Meldung ignoriert**, auf die Schreibweise achten.

### Staging

Damit ein Empfänger nie eine halbe Datei sieht, wird zuerst in einen Staging-Bereich geschrieben und dann in das Zielverzeichnis umbenannt.

| Einstellung | Wirkung |
|---|---|
| `TargetStagingDirectory = '.nmw_tmp'` (Default) | Unterordner in jedem Ziel |
| `TargetStagingDirectory = ''` | Temp-Datei direkt im Ziel |
| `@{ Path = '\\erp\inbox'; Staging = '\\erp\staging' }` | Staging pro Output, auch ausserhalb des Ziels |

Ein Staging-Pfad muss auf demselben Volume bzw. derselben Freigabe wie das Ziel liegen, sonst ist das Umbenennen nicht atomar. Das Script lehnt die Konfiguration dann ab. Überwacht ein Empfänger das Ziel rekursiv, das Staging ausserhalb ablegen oder `''` verwenden.

## Parameter

| Parameter | Bedeutung |
|---|---|
| `-ConfigPath` | Konfigurationsdatei |
| `-Once` | Genau ein Zyklus |
| `-WhatIf` | Dry-Run, nur loggen |
| `-Install` / `-Uninstall` | Task bzw. Service registrieren oder entfernen |
| `-Mode Task\|Service` | Art der Installation (Default `Task`) |
| `-IntervalMinutes` | Task-Wiederholung in Minuten (Default 1) |
| `-NssmPath` | Pfad zu `nssm.exe` |
| `-Name` | Name von Task bzw. Service (Default `nanoMiddleWare`) |
| `-Help`, `--help`, `-h` | Hilfe anzeigen |

Exit-Codes bei `-Once`: `0` OK, `1` Dateifehler, `2` Konfigurationsfehler, `3` andere Instanz läuft.

## Betrieb als Task oder Service

Beides braucht eine PowerShell **als Administrator**. Vorher mit `-Once -WhatIf` Konfiguration und Pfade prüfen. Der Scheduled Task ist die einfachere Wahl: jeder Lauf ist ein frischer Prozess, und es braucht kein Zusatzprogramm. Ein Service lohnt sich für Intervalle unter einer Minute.

### Variante A: Scheduled Task (empfohlen)

```powershell
.\nanoMiddleWare.ps1 -Install -Mode Task -IntervalMinutes 1 -ConfigPath D:\nmw\config.psd1
```

Der Task läuft als `SYSTEM`, das reicht für lokale Pfade. Für UNC-Shares ein Dienstkonto setzen (mit dem Recht "Als Batchauftrag anmelden"), in der Aufgabenplanung oder per PowerShell:

```powershell
Set-ScheduledTask -TaskName nanoMiddleWare -User 'DOMAENE\svc-nmw' -Password '<Passwort>'
```

Testen mit `Start-ScheduledTask nanoMiddleWare`, danach `Get-ScheduledTaskInfo nanoMiddleWare` und das Log prüfen. Entfernen: `.\nanoMiddleWare.ps1 -Uninstall -Mode Task`

### Variante B: Service über NSSM

```powershell
.\nanoMiddleWare.ps1 -Install -Mode Service -NssmPath C:\tools\nssm.exe -ConfigPath D:\nmw\config.psd1

# Parameter prüfen (Anführungszeichen!), ggf. mit "nssm edit nanoMiddleWare" korrigieren
C:\tools\nssm.exe get nanoMiddleWare AppParameters

# Dienstkonto (für UNC nötig) und Neustart bei Absturz
C:\tools\nssm.exe set nanoMiddleWare ObjectName 'DOMAENE\svc-nmw' '<Passwort>'
C:\tools\nssm.exe set nanoMiddleWare AppExit Default Restart
C:\tools\nssm.exe set nanoMiddleWare AppRestartDelay 10000

Start-Service nanoMiddleWare
```

Beim Stoppen wird das Script ohne geordnetes Herunterfahren beendet. Die Datei in Bearbeitung bleibt im Input und wird beim nächsten Start nicht doppelt ausgeliefert. Im Staging-Bereich kann eine verwaiste `.nmwtmp`-Datei zurückbleiben. Entfernen: `.\nanoMiddleWare.ps1 -Uninstall -Mode Service -NssmPath C:\tools\nssm.exe`

### Berechtigungen des ausführenden Kontos

| Verzeichnis | Rechte |
|---|---|
| Input | Lesen, Schreiben (exklusives Öffnen), Löschen und Verschieben |
| Output | Auflisten, Anlegen (auch Staging-Ordner), Attribute schreiben, Umbenennen, Löschen |
| Log, State, Archiv, Error | Lesen, Schreiben, Anlegen, Löschen |

nanoMiddleWare speichert keine Zugangsdaten.

## Zusicherungen und Grenzen

Ziel des Scripts:

- Eine Quelldatei wird erst archiviert, wenn alle Ziele sie erhalten haben.
- Ein Ziel bekommt dieselbe Datei (gleicher Pfad, Grösse, Änderungszeit) nur einmal, auch nach einem Neustart.
- Zieldateien werden nie überschrieben und erscheinen erst vollständig.

Nicht zugesichert:

- Keine Prüfsummenvergleiche nach dem Kopieren.
- Schreibgeschützte Dateien im Input werden **nicht** ausgeliefert (sie gelten nie als bereit und fallen nur unter `InputMaxAgeDays`). Im Log steht das nur bei `DEBUG`.
- Keine garantierte Reihenfolge, keine Echtzeit-Zustellung.
- Wird eine Datei unverändert erneut eingestellt, während ihr State noch existiert, gilt sie als bereits geliefert.
- Kein Ersatz für Backups, kein Hochverfügbarkeitsbetrieb.
- Ein Ziel darf nicht gleichzeitig Input derselben Route sein (Endlosschleife), das Script prüft das nicht.

## Test

Lokales Testszenario unter Windows, arbeitet nur in `test\work`:

```powershell
powershell -ExecutionPolicy Bypass -File .\test\Run-TestScenario.ps1
```

## Sprache

Meldungen, Log, Hilfetext und Kommentare in den Konfigurationen sind deutsch.

## Lizenz und Haftung

[MIT-Lizenz](LICENSE), Copyright (c) 2026 Thomas Hottinger. Jeder darf den Code frei verwenden, ändern und weitergeben, auch kommerziell. Einzige Pflicht: Copyright- und Lizenzhinweis beibehalten. Die Software wird **ohne jede Gewährleistung und Haftung** bereitgestellt. Der Einsatz erfolgt auf eigenes Risiko.

Teile des Codes wurden mit Unterstützung eines KI-Assistenten (Claude) erstellt.

## Spezifikation

[doc/AppSpec.md](doc/AppSpec.md)
