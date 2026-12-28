# Einfache Konfiguration: ein Input, zwei Outputs.
# Pfade bitte anpassen. Relative Pfade gelten relativ zu dieser Datei.
# Input- und Output-Verzeichnisse muessen existieren.
@{
    # --- Verzeichnisse (Pflicht) ---------------------------------------------
    LogDirectory     = 'C:\nmw\log'
    StateDirectory   = 'C:\nmw\state'
    ArchiveDirectory = 'C:\nmw\archive'
    ErrorDirectory   = 'C:\nmw\error'

    # --- Standardwerte (gelten fuer alle Routen/Verzeichnisse, die nichts Eigenes haben) ---
    # Die hier gezeigten Werte sind die eingebauten Defaults. Zeile weglassen = Default.
    ArchiveRetentionDays = 30     # Archiv-Tagesordner nach N Tagen loeschen (0 = nie)

    # Alte Dateien loeschen (Sicherheitsnetz gegen volllaufende Verzeichnisse, 0 = nie).
    # Das Loeschen steht im Log. Achtung Input: nicht ausgelieferte Dateien gehen dabei verloren.
    # ACHTUNG: Geloescht werden ALLE alten Dateien in diesen Verzeichnissen, auch fremde.
    InputMaxAgeDays      = 30     # Dateien in den Input-Verzeichnissen
    OutputMaxAgeDays     = 30     # Dateien in den Output-Verzeichnissen
    ErrorMaxAgeDays      = 90     # Dateien im Error-Verzeichnis (Alter ab Verschiebung)

    # Weitere optionale Defaults:
    # MinFileAgeSeconds  = 5      # Datei muss so lange unveraendert sein
    # MaxAttempts        = 5      # Versuche, danach Error-Verzeichnis

    Routes = @(
        @{
            Name    = 'Verteilung'
            Inputs  = @('C:\nmw\in')
            Outputs = @('C:\nmw\out1', 'C:\nmw\out2')

            # Optional pro Route: die Standardwerte von oben ueberschreiben, z. B.
            # OutputMaxAgeDays = 7
            # Optional pro Verzeichnis: @{ Path = 'C:\nmw\out2'; MaxAgeDays = 3 }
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
