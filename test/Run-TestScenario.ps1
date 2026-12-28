<#
.SYNOPSIS
    Lokales Testszenario fuer nanoMiddleWare. Legt test\work neu an, fuehrt mehrere
    Einzellaeufe aus und prueft das Ergebnis.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\test\Run-TestScenario.ps1
#>
$ErrorActionPreference = 'Stop'
$nmw  = Join-Path $PSScriptRoot '..\nanoMiddleWare.ps1'
$cfg  = Join-Path $PSScriptRoot 'test.config.psd1'
$work = Join-Path $PSScriptRoot 'work'
$today = Get-Date -Format 'yyyy-MM-dd'
$script:fail = 0

function Check($Text, [bool]$Cond) {
    if ($Cond) { Write-Host "  [OK]   $Text" -ForegroundColor Green }
    else { Write-Host "  [FAIL] $Text" -ForegroundColor Red; $script:fail++ }
}
function Cnt($rel, $filter = '*') {
    $p = Join-Path $work $rel
    if (-not (Test-Path $p)) { return 0 }
    @(Get-ChildItem $p -Recurse -File -Filter $filter | Where-Object { $_.Name -notlike '*.state.json' }).Count
}
function Run($Title, [string[]]$Extra = @(), [string]$ConfigFile = $cfg) {
    Write-Host "`n=== $Title ===" -ForegroundColor Cyan
    Start-Sleep -Seconds 2    # MinFileAgeSeconds = 1
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $nmw -ConfigPath $ConfigFile -Once @Extra
    Write-Host "Exit-Code: $LASTEXITCODE"
}

# --- Setup -------------------------------------------------------------------
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
foreach ($d in 'in_a', 'in_b', 'in_c', 'out_1', 'out_2', 'out_c') { New-Item -ItemType Directory (Join-Path $work $d) | Out-Null }
Set-Content (Join-Path $work 'in_a\rechnung1.xml') '<r>1</r>'
Set-Content (Join-Path $work 'in_a\rechnung2.pdf') 'pdf2'
Set-Content (Join-Path $work 'in_a\notiz.txt')     'wird nicht beachtet (Include)'
Set-Content (Join-Path $work 'in_a\~temp.xml')     'wird nicht beachtet (Exclude)'
Set-Content (Join-Path $work 'in_b\rechnung3.xml') '<r>3</r>'
Set-Content (Join-Path $work 'in_c\c.xml')         'neu'
Set-Content (Join-Path $work 'out_c\c.xml')        'schon da (anderer Inhalt)'
# gesperrte Datei: bleibt waehrend Lauf 2 exklusiv geoeffnet
$lockedPath = Join-Path $work 'in_b\gesperrt.xml'
Set-Content $lockedPath 'locked'

# --- Lauf 1: Dry-Run -----------------------------------------------------------
Run 'Lauf 1: Dry-Run (-WhatIf)' @('-WhatIf')
Check 'Dry-Run: nichts in out_1'            ((Cnt 'out_1') -eq 0)
Check 'Dry-Run: Inputs unveraendert'        ((Cnt 'in_a') -eq 4)

# --- Lauf 2: out_offline fehlt, eine Datei gesperrt ------------------------------
$lock = [IO.File]::Open($lockedPath, 'Open', 'ReadWrite', 'None')
try { Run 'Lauf 2: out_offline fehlt, gesperrt.xml ist gesperrt' }
finally { $lock.Close() }
Check 'out_1 hat 3 Dateien'                  ((Cnt 'out_1') -eq 3)
Check 'out_2 hat 3 Dateien'                  ((Cnt 'out_2') -eq 3)
Check 'Dateien bleiben im Input (Retry)'     ((Cnt 'in_a' '*.xml') -ge 2)
Check 'Nichts archiviert'                    ((Cnt 'archive\Demo') -eq 0)
Check 'gesperrt.xml nicht ausgeliefert'      (-not (Test-Path (Join-Path $work 'out_1\gesperrt.xml')))
Check 'notiz.txt / ~temp.xml ignoriert'      ((Cnt 'out_1' 'notiz.txt') -eq 0 -and (Cnt 'out_1' '~temp.xml') -eq 0)
Check 'Staging ausserhalb: stage_1 existiert und ist leer' ((Test-Path (Join-Path $work 'stage_1')) -and (Cnt 'stage_1') -eq 0)
Check 'Staging ausserhalb: kein .nmw_tmp in out_1' (-not (Test-Path (Join-Path $work 'out_1\.nmw_tmp')))
Check 'Globales Staging: out_2\.nmw_tmp existiert und ist leer' ((Test-Path (Join-Path $work 'out_2\.nmw_tmp')) -and (Cnt 'out_2\.nmw_tmp') -eq 0)
$stamp1 = (Get-Item (Join-Path $work 'out_1\rechnung1.xml')).LastWriteTimeUtc.Ticks

# --- Lauf 3: out_offline erscheint -----------------------------------------------
New-Item -ItemType Directory (Join-Path $work 'out_offline') | Out-Null
Run 'Lauf 3: out_offline ist jetzt erreichbar'
Check 'out_offline hat 4 Dateien (inkl. gesperrt.xml)' ((Cnt 'out_offline') -eq 4)
Check 'Demo-Inputs leer (bis auf Ignorierte)' ((Cnt 'in_a') -eq 2 -and (Cnt 'in_b') -eq 0)
Check 'Demo-Archiv hat 4 Dateien'            ((Cnt "archive\Demo\$today") -eq 4)
Check 'out_1 wurde NICHT erneut beschrieben' ((Get-Item (Join-Path $work 'out_1\rechnung1.xml')).LastWriteTimeUtc.Ticks -eq $stamp1)
Check 'out_1 hat keine Duplikate (4 Dateien)' ((Cnt 'out_1') -eq 4)
Check 'Konflikt c.xml noch im Input (Versuch 2)' ((Cnt 'in_c') -eq 1)

# --- Lauf 4: Konflikt erreicht MaxAttempts --------------------------------------
Run 'Lauf 4: Konflikt -> Error-Ordner'
Check 'c.xml im Error-Ordner'                ((Cnt 'error\Konflikt' 'c.xml') -eq 1)
Check 'c.xml.state.json vorhanden'           (Test-Path (Join-Path $work 'error\Konflikt\c.xml.state.json'))
Check 'out_c/c.xml unveraendert'             ((Get-Content (Join-Path $work 'out_c\c.xml')) -eq 'schon da (anderer Inhalt)')
Check 'State-Ordner enthaelt keine Reste'    ((Cnt 'state') -eq 0)

# --- Lauf 5: ungueltige Konfiguration (Staging auf anderem Volume) ---------------
$bad = Join-Path $work 'bad.config.psd1'
Set-Content $bad @'
@{
    LogDirectory = '.\log_bad'; StateDirectory = '.\state_bad'
    ArchiveDirectory = '.\archive_bad'; ErrorDirectory = '.\error_bad'
    Routes = @( @{ Name = 'Bad'; Inputs = @('.\in_c'); Outputs = @( @{ Path = '.\out_c'; Staging = 'Z:\nope\stage' } ) } )
}
'@
Run 'Lauf 5: Staging auf anderem Volume wird abgelehnt' @() $bad
Check 'Exit-Code 2 (Konfigurationsfehler)' ($LASTEXITCODE -eq 2)

# --- Lauf 6: Hilfe ---------------------------------------------------------------
Write-Host "`n=== Lauf 6: --help ===" -ForegroundColor Cyan
foreach ($h in '-Help', '--help', '-h') {
    $txt = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $nmw $h | Out-String)
    Check "$h : Exit-Code 0 und alle Optionen gelistet" ($LASTEXITCODE -eq 0 -and $txt -match '-ConfigPath' -and $txt -match '-Once' -and $txt -match '-WhatIf' -and $txt -match '-Install' -and $txt -match '-Uninstall' -and $txt -match '-IntervalMinutes' -and $txt -match '-NssmPath')
}

# --- Lauf 7: MaxAge (alte Dateien in Input/Output/Error werden geloescht) ----------
$age = Join-Path $work 'age.config.psd1'
Set-Content $age @'
@{
    LogDirectory = '.\log_age'; StateDirectory = '.\state_age'
    ArchiveDirectory = '.\archive_age'; ErrorDirectory = '.\error_age'
    MinFileAgeSeconds = 1
    Routes = @( @{ Name = 'Alt'
        Inputs = @( @{ Path = '.\age_in'; MaxAgeDays = 1 } )
        Outputs = @( @{ Path = '.\age_out'; MaxAgeDays = 1 } )
        Include = @('*.xml'); ErrorMaxAgeDays = 1 } )
}
'@
foreach ($d in 'age_in', 'age_out', 'error_age\Alt') { New-Item -ItemType Directory (Join-Path $work $d) -Force | Out-Null }
$old = (Get-Date).AddDays(-3)
foreach ($f in 'age_in\alt.dat', 'age_out\alt.dat', 'error_age\Alt\alt.dat') { Set-Content (Join-Path $work $f) 'alt'; (Get-Item (Join-Path $work $f)).LastWriteTime = $old }
foreach ($f in 'age_in\neu.dat', 'age_out\neu.dat', 'error_age\Alt\neu.dat') { Set-Content (Join-Path $work $f) 'neu' }
Run 'Lauf 7: MaxAge loescht alte Dateien' @() $age
Check 'Input: alte Datei geloescht, neue bleibt'  (-not (Test-Path (Join-Path $work 'age_in\alt.dat'))  -and (Test-Path (Join-Path $work 'age_in\neu.dat')))
Check 'Output: alte Datei geloescht, neue bleibt' (-not (Test-Path (Join-Path $work 'age_out\alt.dat')) -and (Test-Path (Join-Path $work 'age_out\neu.dat')))
Check 'Error: alte Datei geloescht, neue bleibt'  (-not (Test-Path (Join-Path $work 'error_age\Alt\alt.dat')) -and (Test-Path (Join-Path $work 'error_age\Alt\neu.dat')))

# --- Ergebnis -------------------------------------------------------------------
Write-Host "`nLog: $(Join-Path $work "log\nanoMiddleWare_$today.log")"
if ($script:fail -eq 0) { Write-Host "`nALLE PRUEFUNGEN BESTANDEN" -ForegroundColor Green; exit 0 }
Write-Host "`n$($script:fail) PRUEFUNG(EN) FEHLGESCHLAGEN" -ForegroundColor Red; exit 1
