# =============================================================================
# nanoMiddleWare - vollstaendige Beispielkonfiguration (alle Felder)
#
# Hinweise zum Format (PowerShell Data File):
#   - Kommentare beginnen mit '#'.
#   - Texte in einfache Anfuehrungszeichen setzen; Backslashes bleiben dann unveraendert.
#   - Listen: @('a', 'b'). Auch eine Liste mit nur einem Eintrag: @('a').
#   - Wahrheitswerte: $true / $false. Zahlen ohne Anfuehrungszeichen.
#   - Es sind keine Berechnungen oder Variablen erlaubt, nur feste Werte.
#   - Relative Pfade gelten relativ zum Ordner dieser Datei.
#   - Unbekannte Feldnamen werden ohne Fehlermeldung ignoriert: auf Schreibweise achten.
# =============================================================================
@{
    # ------------------------------------------------------------------------
    # Globale Einstellungen
    # ------------------------------------------------------------------------

    # Pause in Sekunden zwischen zwei Zyklen im Dauerlauf (ohne -Once).
    # Bei -Once (Scheduled Task) ohne Bedeutung. Pflicht: >= 1. Default: 30
    IntervalSeconds      = 30

    # Verzeichnis fuer die Tageslogs (nanoMiddleWare_yyyy-MM-dd.log).
    # PFLICHT. Wird bei Bedarf angelegt.
    LogDirectory         = 'D:\nmw\log'

    # Detailgrad des Logs: DEBUG (alles) | INFO | WARN | ERROR (nur Fehler).
    # Default: INFO
    LogLevel             = 'INFO'

    # Anzahl der Tageslog-Dateien, die behalten werden; aeltere werden geloescht.
    # Pflicht: >= 1. Default: 10
    LogKeepFiles         = 10

    # Verzeichnis fuer die State-Dateien (merken, welches Ziel welche Datei schon hat).
    # PFLICHT. Nicht manuell veraendern, solange Dateien in Bearbeitung sind.
    StateDirectory       = 'D:\nmw\state'

    # Archiv fuer erfolgreich ausgelieferte Dateien: <Archiv>\<Route>\yyyy-MM-dd\<Datei>
    # PFLICHT. Nur global einstellbar.
    ArchiveDirectory     = 'D:\nmw\archive'

    # Ordner fuer Dateien, die nach MaxAttempts Versuchen nicht ausgeliefert werden konnten:
    # <Error>\<Route>\<Datei> plus <Datei>.state.json.
    # PFLICHT. Nur global einstellbar.
    ErrorDirectory       = 'D:\nmw\error'

    # Name eines Unterordners, der in JEDEM Zielverzeichnis fuer die Zwischenspeicherung
    # verwendet wird. Dateien werden dort geschrieben und erst nach vollstaendigem Kopieren
    # per Umbenennen (atomar, gleiches Volume) in das Zielverzeichnis verschoben. Ein
    # Fremdprozess, der das Zielverzeichnis liest, sieht so nie eine halbe Datei.
    # Der Ordner wird automatisch angelegt (Schreibrecht im Ziel noetig) und als versteckt
    # markiert. Nur ein Ordnername, kein Pfad. Leer ('') = Temp-Datei (*.nmwtmp) direkt im
    # Zielverzeichnis. Default: '.nmw_tmp'
    # Hinweis: Ueberwacht ein Empfaenger das Ziel rekursiv, den Ordner ausschliessen oder ''.
    TargetStagingDirectory = '.nmw_tmp'

    # --- Standardwerte fuer alle Routen (in jeder Route einzeln ueberschreibbar) ---

    # Nach so vielen Tagen werden Archiv-Tagesordner geloescht. 0 = nie loeschen.
    # Default: 30
    ArchiveRetentionDays = 30

    # Sicherheitsnetz gegen volllaufende Verzeichnisse: Dateien, die AELTER als so viele Tage
    # sind (nach letzter Aenderung), werden geloescht und im Log vermerkt. 0 = nie loeschen.
    # Gilt nur fuer Dateien direkt im Verzeichnis (Input/Output) bzw. rekursiv (Error).
    # ACHTUNG Input: Eine Datei, die nie ausgeliefert werden konnte, geht nach dieser Zeit
    # verloren (Log-Eintrag WARN). Das Archiv wird ueber ArchiveRetentionDays begrenzt (s. o.).
    # Fuer jedes einzelne Verzeichnis ueberschreibbar, siehe Routen unten.
    InputMaxAgeDays      = 30     # Default: 30
    OutputMaxAgeDays     = 30     # Default: 30 (Dateien, die der Empfaenger nicht abholt)
    ErrorMaxAgeDays      = 90     # Default: 90 (Alter zaehlt ab Verschiebung in den Error-Ordner)

    # Eine Datei wird erst bearbeitet, wenn sie so viele Sekunden unveraendert ist
    # (schuetzt vor halb geschriebenen Dateien). 0 = sofort (nur exklusives Oeffnen wird geprueft).
    # Default: 5
    MinFileAgeSeconds    = 5

    # Anzahl Zyklen mit Fehler, nach denen eine Datei in den Error-Ordner verschoben wird.
    # Pflicht: >= 1. Default: 5
    MaxAttempts          = 5

    # ------------------------------------------------------------------------
    # Routen: jede Route verbindet 1..n Inputs mit 1..n Outputs.
    # Jede Datei eines Inputs wird an ALLE Outputs ihrer Route geliefert und danach
    # archiviert. Routen arbeiten unabhaengig voneinander.
    # ------------------------------------------------------------------------
    Routes = @(

        # --- Route 1: mehrere Inputs -> mehrere Outputs, alle Felder gesetzt ---
        @{
            # Eindeutiger Name der Route (PFLICHT). Wird fuer Log, State-, Archiv- und
            # Error-Unterordner verwendet; keine Zeichen \ / : * ? " < > |
            Name    = 'Rechnungen'

            # Route aktiv? $false = wird komplett uebersprungen. Default: $true
            Enabled = $true

            # Eingangsverzeichnisse (PFLICHT, mindestens eines). Lokal oder UNC.
            # Es werden nur Dateien der obersten Ebene beachtet, keine Unterordner.
            Inputs  = @(
                'D:\in\rechnungen'
                '\\fileserver01\export\rechnungen'
                '\\fileserver02\export\rechnungen_eu'
            )

            # Zielverzeichnisse (PFLICHT, mindestens eines). Lokal oder UNC.
            # Die Ordner muessen existieren; sie werden nicht angelegt. Ist ein Ziel nicht
            # erreichbar, erhalten die anderen Ziele die Datei trotzdem; das fehlende Ziel
            # wird im naechsten Zyklus nachgeliefert. Existiert der Dateiname im Ziel schon,
            # wird nicht ueberschrieben (Fehler).
            #
            # Jeder Output ist entweder ein Pfad (Text) oder eine Tabelle @{ Path = ...; Staging = ... }.
            # 'Staging' (optional) bestimmt, wo die Datei vor dem Umbenennen geschrieben wird:
            #   - nicht angegeben : globaler Wert TargetStagingDirectory (Unterordner im Ziel)
            #   - Ordnername      : Unterordner im Ziel, z. B. '.tmp'
            #   - ''              : Temp-Datei direkt im Zielverzeichnis
            #   - voller Pfad     : ausserhalb des Zielverzeichnisses, damit der Empfaenger die
            #                       Zwischendatei nie sieht. MUSS auf demselben Volume bzw. derselben
            #                       Freigabe wie das Ziel liegen (z. B. Nachbarordner), sonst ist
            #                       das Umbenennen nicht atomar; das Script bricht beim Start ab.
            Outputs = @(
                @{ Path = '\\erp01\inbox\rechnungen'; Staging = '\\erp01\staging\rechnungen' }
                '\\erp02\inbox\rechnungen'
                'E:\backup\rechnungen'
            )

            # Nur Dateien, deren Name zu einem dieser Muster passt (Wildcards * und ?).
            # Optional. Default: @('*') = alle Dateien.
            Include = @('*.xml', '*.pdf', 'RE_*.csv')

            # Dateien, die zu einem dieser Muster passen, werden ausgeschlossen (auch wenn sie
            # bei Include passen). Optional. Default: keine.
            Exclude = @('~*', '*.tmp', '*_entwurf.*')

            # Ueberschreibt den globalen Wert nur fuer diese Route. Alle drei optional.
            MinFileAgeSeconds    = 10     # grosse Dateien: etwas laenger warten
            MaxAttempts          = 8      # mehr Geduld bei instabilen Shares
            ArchiveRetentionDays = 365    # Rechnungen ein Jahr aufheben
            ErrorMaxAgeDays      = 180    # Fehlerfaelle laenger aufheben
            # InputMaxAgeDays / OutputMaxAgeDays koennen hier ebenfalls fuer die ganze Route
            # gesetzt werden; pro Verzeichnis geht es mit @{ Path = ...; MaxAgeDays = ... }.
        }

        # --- Route 2: ein Input -> zwei Outputs, mit Filter, sonst globale Werte ---
        @{
            Name    = 'Lieferscheine'
            Inputs  = @('D:\in\lieferscheine')
            # Verzeichnis-Einstellung als Tabelle: eigenes MaxAgeDays nur fuer dieses Ziel
            Outputs = @(
                @{ Path = '\\wms01\inbox'; MaxAgeDays = 7 }    # Empfaenger holt taeglich ab
                '\\wms02\inbox'                              # globaler Default
            )
            Include = @('*.xml')
            ArchiveRetentionDays = 14     # kurzlebige Daten: nur zwei Wochen
        }

        # --- Route 3: mehrere Inputs -> ein Output, alle Dateitypen, ohne Wartezeit ---
        @{
            Name    = 'Sammelbecken'
            Inputs  = @(
                @{ Path = 'D:\in\abteilung_a'; MaxAgeDays = 3 }   # eigener Wert fuer diesen Input
                'D:\in\abteilung_b'
                'D:\in\abteilung_c'
            )
            InputMaxAgeDays      = 14     # Default fuer Inputs dieser Route (ohne eigenen Wert)
            Outputs = @('\\archiv01\sammlung')
            MinFileAgeSeconds    = 0      # nicht warten, nur exklusives Oeffnen pruefen
            ArchiveRetentionDays = 0      # Archiv dieser Route nie automatisch loeschen
        }

        # --- Route 4: deaktiviert (z. B. fuer spaeter oder zum Testen) ---
        @{
            Name    = 'Bestellungen_Neu'
            Enabled = $false
            Inputs  = @('D:\in\bestellungen')
            Outputs = @('\\erp01\inbox\bestellungen')
        }

        # --- Beispiel (auskommentiert): Route mit ALLEN moeglichen Feldern ---------
        # @{
        #     Name    = 'Beispiel_Alles'            # Pflicht, eindeutig, keine Zeichen \ / : * ? " < > |
        #     Enabled = $true                       # $false = Route ueberspringen (Default $true)
        #
        #     # Inputs: Pfad oder @{ Path; MaxAgeDays }. Mindestens einer. Lokal oder UNC.
        #     Inputs  = @(
        #         'D:\in\beispiel'
        #         @{ Path = '\\srv1\export\beispiel'; MaxAgeDays = 7 }
        #     )
        #
        #     # Outputs: Pfad oder @{ Path; Staging; MaxAgeDays }. Mindestens einer. Lokal oder UNC.
        #     # Staging: Ordnername (im Ziel) oder Pfad auf demselben Volume/Share; '' = Temp-Datei im Ziel.
        #     Outputs = @(
        #         'E:\ziel\beispiel'
        #         @{ Path = '\\erp\inbox\beispiel'; Staging = '\\erp\staging\beispiel'; MaxAgeDays = 3 }
        #     )
        #
        #     Include = @('*.xml', '*.pdf')         # nur diese Namen (Default: alles)
        #     Exclude = @('~*', '*.tmp')            # diese Namen nie (Default: nichts)
        #
        #     # Ueberschreiben der Standardwerte (nur fuer diese Route):
        #     MinFileAgeSeconds    = 10             # Wartezeit bis eine Datei als fertig gilt
        #     MaxAttempts          = 8              # Versuche, danach Error-Verzeichnis
        #     ArchiveRetentionDays = 365            # Archiv-Tagesordner nach N Tagen loeschen (0 = nie)
        #     InputMaxAgeDays      = 14             # fuer Inputs ohne eigenes MaxAgeDays (0 = nie)
        #     OutputMaxAgeDays     = 14             # fuer Outputs ohne eigenes MaxAgeDays (0 = nie)
        #     ErrorMaxAgeDays      = 180            # Error-Ordner dieser Route (0 = nie)
        # }
    )
}
