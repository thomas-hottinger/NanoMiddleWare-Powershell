# Testkonfiguration - alle Pfade relativ zu diesem Verzeichnis (test\work\...)
@{
    IntervalSeconds      = 5
    LogDirectory         = '.\work\log'
    LogLevel             = 'DEBUG'
    LogKeepFiles         = 10
    StateDirectory       = '.\work\state'
    ArchiveDirectory     = '.\work\archive'
    ErrorDirectory       = '.\work\error'
    ArchiveRetentionDays = 30
    MinFileAgeSeconds    = 1
    MaxAttempts          = 3
    TargetStagingDirectory = '.nmw_tmp'

    Routes = @(
        @{
            # 2 Inputs, 3 Outputs; out_offline existiert anfangs nicht
            # out_1: Staging AUSSERHALB des Ziels (work\stage_1); out_2/out_offline: globales Staging (.nmw_tmp)
            Name    = 'Demo'
            Inputs  = @('.\work\in_a', '.\work\in_b')
            Outputs = @(
                @{ Path = '.\work\out_1'; Staging = '.\work\stage_1' }
                '.\work\out_2'
                '.\work\out_offline'
            )
            Include = @('*.xml', '*.pdf')
            Exclude = @('~*')
        }
        @{
            # Namenskonflikt: out_c enthaelt schon c.xml -> nach 3 Versuchen im Error-Ordner
            Name    = 'Konflikt'
            Inputs  = @('.\work\in_c')
            Outputs = @(
                @{ Path = '.\work\out_c'; Staging = '' }   # Temp-Datei direkt im Ziel
            )
        }
    )
}
