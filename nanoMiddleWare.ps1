<#
.SYNOPSIS
    nanoMiddleWare - transportiert Dateien aus Input- in Output-Verzeichnisse.

.DESCRIPTION
    Siehe doc\AppSpec.md. Laeuft als Einzellauf (-Once, Scheduled Task) oder als
    Dauerlauf (Service, z.B. via NSSM). PowerShell 5.1 kompatibel.

.PARAMETER ConfigPath
    Konfigurationsdatei (PSD1). Default: nanoMiddleWare.config.psd1 neben dem Script.
    Beispiele liegen im Ordner examples.
.PARAMETER Once
    Genau ein Zyklus, dann Ende.
.PARAMETER WhatIf
    Dry-Run: nichts kopieren/verschieben/loeschen, nur loggen.
.PARAMETER Install / Uninstall
    Registriert/entfernt Scheduled Task (-Mode Task) bzw. NSSM-Service (-Mode Service).

Exit-Codes (-Once): 0 OK, 1 Dateifehler im Lauf, 2 Konfigurationsfehler, 3 andere Instanz laeuft.
#>
[CmdletBinding()]
param(
    [string]$ConfigPath,
    [switch]$Once,
    [switch]$WhatIf,
    [switch]$Install,
    [switch]$Uninstall,
    [ValidateSet('Task', 'Service')][string]$Mode = 'Task',
    [int]$IntervalMinutes = 1,
    [string]$NssmPath = 'nssm.exe',
    [string]$Name = 'nanoMiddleWare',
    [Alias('h')][switch]$Help
)

# --help / -help / -h / /? : Hilfe anzeigen und beenden (vor allem anderen)
if ($Help -or ($ConfigPath -in @('--help', '-help', '/?', '/h', '/help'))) {
    Write-Host @'
nanoMiddleWare - transportiert Dateien aus Input- in Output-Verzeichnisse.

AUFRUF
  nanoMiddleWare.ps1 [-ConfigPath <Datei>] [-Once] [-WhatIf]
  nanoMiddleWare.ps1 -Install   [-Mode Task|Service] [-IntervalMinutes <n>] [-NssmPath <Pfad>] [-Name <Name>] [-ConfigPath <Datei>]
  nanoMiddleWare.ps1 -Uninstall [-Mode Task|Service] [-NssmPath <Pfad>] [-Name <Name>]
  nanoMiddleWare.ps1 -Help | --help | -h

OPTIONEN
  -ConfigPath <Datei>     Konfigurationsdatei (PSD1).
                          Default: nanoMiddleWare.config.psd1 neben dem Script.
                          Beispiele liegen im Ordner examples.
  -Once                   Genau ein Zyklus, dann Ende (fuer Scheduled Task).
                          Ohne -Once: Dauerlauf im Intervall IntervalSeconds (Service).
  -WhatIf                 Dry-Run: nichts kopieren/verschieben/loeschen, nur loggen.
  -Install                Scheduled Task (-Mode Task) bzw. NSSM-Service (-Mode Service)
                          registrieren. Benoetigt Administratorrechte.
  -Uninstall              Task bzw. Service wieder entfernen.
  -Mode Task|Service      Art der Installation (Default: Task).
  -IntervalMinutes <n>    Task: Wiederholung in Minuten (Default: 1).
  -NssmPath <Pfad>        Service: Pfad zu nssm.exe (Default: nssm.exe aus PATH).
  -Name <Name>            Name von Task/Service (Default: nanoMiddleWare).
  -Help, --help, -h       Diese Hilfe anzeigen.

EXIT-CODES (-Once)
  0  OK
  1  mindestens ein Dateifehler im Lauf
  2  Konfigurationsfehler
  3  eine andere Instanz mit derselben Konfiguration laeuft bereits

BEISPIELE
  .\nanoMiddleWare.ps1 -Once -WhatIf
  .\nanoMiddleWare.ps1 -Once -ConfigPath D:\nmw\config.psd1
  .\nanoMiddleWare.ps1 -Install -Mode Task -IntervalMinutes 1

Dokumentation: README.md (Deutsch), README.en.md (English), doc\AppSpec.md
'@
    exit 0
}

$ErrorActionPreference = 'Stop'
$script:Version = '1.1.0'
$script:ScriptPath = $MyInvocation.MyCommand.Path
if (-not $ScriptPath) { $ScriptPath = $PSCommandPath }
$script:ScriptDir = Split-Path -Parent $script:ScriptPath
if (-not $ConfigPath) { $ConfigPath = Join-Path $script:ScriptDir 'nanoMiddleWare.config.psd1' }
$script:Cfg = $null
$script:CycleErrors = 0
$script:LastLogDate = $null
$script:LastArchiveCleanup = $null
$script:LastAgeCleanup = $null
$script:LevelNum = @{ DEBUG = 0; INFO = 1; WARN = 2; ERROR = 3 }
#region Logging ---------------------------------------------------------------

function Write-Log {
    param([string]$Level, [string]$Message, [string]$Route)
    if ($script:Cfg -and ($script:LevelNum[$Level] -lt $script:LevelNum[$script:Cfg.LogLevel])) { return }
    $ts = Get-Date
    $prefix = if ($Route) { "[$Level] [$Route]" } else { "[$Level]" }
    $line = '{0} {1} {2}' -f $ts.ToString('yyyy-MM-dd HH:mm:ss.fff'), $prefix, $Message
    switch ($Level) {
        'ERROR' { Write-Host $line -ForegroundColor Red }
        'WARN'  { Write-Host $line -ForegroundColor Yellow }
        default { Write-Host $line }
    }
    if (-not $script:Cfg) { return }
    try {
        if ($script:LastLogDate -ne $ts.Date) {
            $script:LastLogDate = $ts.Date
            Remove-OldLogs
        }
        $file = Join-Path $script:Cfg.LogDirectory ('nanoMiddleWare_{0}.log' -f $ts.ToString('yyyy-MM-dd'))
        [void][IO.Directory]::CreateDirectory($script:Cfg.LogDirectory)
        [IO.File]::AppendAllText($file, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($true)))
    }
    catch {
        [Console]::Error.WriteLine("Logfehler: $($_.Exception.Message)")
    }
}

function Remove-OldLogs {
    try {
        if (-not (Test-Path -LiteralPath $script:Cfg.LogDirectory)) { return }
        $files = @(Get-ChildItem -LiteralPath $script:Cfg.LogDirectory -Filter 'nanoMiddleWare_*.log' -File |
                Sort-Object Name -Descending)
        if ($files.Count -gt $script:Cfg.LogKeepFiles) {
            $files | Select-Object -Skip $script:Cfg.LogKeepFiles | ForEach-Object {
                if (-not $WhatIf) { Remove-Item -LiteralPath $_.FullName -Force }
            }
        }
    }
    catch { [Console]::Error.WriteLine("Log-Aufraeumen fehlgeschlagen: $($_.Exception.Message)") }
}

#endregion

#region Konfiguration ---------------------------------------------------------

function Resolve-ConfigPath {
    param([string]$Path, [string]$BaseDir)
    if ([IO.Path]::IsPathRooted($Path)) { return $Path }
    return [IO.Path]::GetFullPath((Join-Path $BaseDir $Path))
}

function Read-Config {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { throw "Konfigurationsdatei nicht gefunden: $Path (Beispiele liegen im Ordner examples)" }
    $full = (Resolve-Path -LiteralPath $Path).Path
    $base = Split-Path -Parent $full
    try { $raw = Import-PowerShellDataFile -LiteralPath $full -ErrorAction Stop }
    catch { throw "Konfigurationsdatei '$full' ist ungueltig (Syntaxfehler?): $($_.Exception.Message)" }
    if ($null -eq $raw -or $raw -isnot [hashtable]) { throw "Konfigurationsdatei '$full' enthaelt keine gueltige Tabelle @{ ... }." }

    $defaults = @{
        IntervalSeconds = 30; LogLevel = 'INFO'; LogKeepFiles = 10
        ArchiveRetentionDays = 30; MinFileAgeSeconds = 5; MaxAttempts = 5
        TargetStagingDirectory = '.nmw_tmp'
        InputMaxAgeDays = 30; OutputMaxAgeDays = 30; ErrorMaxAgeDays = 90
    }
    $c = @{}
    foreach ($k in $defaults.Keys) { $c[$k] = if ($raw.ContainsKey($k)) { $raw[$k] } else { $defaults[$k] } }

    foreach ($k in 'LogDirectory', 'StateDirectory', 'ArchiveDirectory', 'ErrorDirectory') {
        if (-not $raw.ContainsKey($k) -or [string]::IsNullOrWhiteSpace($raw[$k])) { throw "Pflichtfeld '$k' fehlt." }
        $c[$k] = Resolve-ConfigPath $raw[$k] $base
    }
    $c.TargetStagingDirectory = [string]$c.TargetStagingDirectory
    if ($c.TargetStagingDirectory -match '[\\/:*?"<>|]') { throw "TargetStagingDirectory darf nur ein Ordnername sein (keine Pfadzeichen)." }
    $c.LogLevel = ([string]$c.LogLevel).ToUpper()
    if (-not $script:LevelNum.ContainsKey($c.LogLevel)) { throw "Ungueltiger LogLevel '$($c.LogLevel)'." }
    foreach ($k in 'IntervalSeconds', 'LogKeepFiles', 'MaxAttempts') {
        if ([int]$c[$k] -lt 1) { throw "'$k' muss >= 1 sein." }
    }
    foreach ($k in 'ArchiveRetentionDays', 'MinFileAgeSeconds', 'InputMaxAgeDays', 'OutputMaxAgeDays', 'ErrorMaxAgeDays') {
        if ([double]$c[$k] -lt 0) { throw "'$k' muss >= 0 sein." }
    }


    if (-not $raw.ContainsKey('Routes') -or @($raw.Routes).Count -eq 0) { throw 'Keine Routes definiert.' }
    $routes = @()
    $names = @{}
    foreach ($r in @($raw.Routes)) {
        if ([string]::IsNullOrWhiteSpace($r.Name)) { throw 'Route ohne Name.' }
        if ($r.Name -match '[\\/:*?"<>|]') { throw "Routenname '$($r.Name)' enthaelt ungueltige Zeichen." }
        if ($names.ContainsKey($r.Name.ToLower())) { throw "Routenname '$($r.Name)' doppelt." }
        $names[$r.Name.ToLower()] = $true
        if (@($r.Inputs).Count -lt 1) { throw "Route '$($r.Name)': mindestens ein Input noetig." }
        if (@($r.Outputs).Count -lt 1) { throw "Route '$($r.Name)': mindestens ein Output noetig." }
        $rIn  = if ($r.ContainsKey('InputMaxAgeDays'))  { [double]$r.InputMaxAgeDays }  else { [double]$c.InputMaxAgeDays }
        $rOut = if ($r.ContainsKey('OutputMaxAgeDays')) { [double]$r.OutputMaxAgeDays } else { [double]$c.OutputMaxAgeDays }
        $rErr = if ($r.ContainsKey('ErrorMaxAgeDays'))  { [double]$r.ErrorMaxAgeDays }  else { [double]$c.ErrorMaxAgeDays }
        $rArc = if ($r.ContainsKey('ArchiveRetentionDays')) { [double]$r.ArchiveRetentionDays } else { [double]$c.ArchiveRetentionDays }
        foreach ($v in $rIn, $rOut, $rErr, $rArc) { if ($v -lt 0) { throw "Route '$($r.Name)': MaxAge-Werte muessen >= 0 sein." } }
        # Inputs: Text (Pfad) oder @{ Path = ...; MaxAgeDays = ... }
        $inPaths = @()
        $inAge = @{}
        foreach ($i in @($r.Inputs)) {
            if ($i -is [hashtable]) {
                if (-not $i.ContainsKey('Path')) { throw "Route '$($r.Name)': Input ohne 'Path'." }
                $ip = Resolve-ConfigPath $i.Path $base
                $ia = if ($i.ContainsKey('MaxAgeDays')) { [double]$i.MaxAgeDays } else { $rIn }
            }
            else { $ip = Resolve-ConfigPath $i $base; $ia = $rIn }
            if ($ia -lt 0) { throw "Route '$($r.Name)': MaxAgeDays fuer '$ip' muss >= 0 sein." }
            $inPaths += $ip
            $inAge[$ip] = $ia
        }
        # Outputs: Text (Pfad) oder @{ Path = ...; Staging = ...; MaxAgeDays = ... }
        $outAge = @{}
        $outPaths = @()
        $outStaging = @{}
        foreach ($o in @($r.Outputs)) {
            $st = $null
            if ($o -is [hashtable]) {
                if (-not $o.ContainsKey('Path')) { throw "Route '$($r.Name)': Output ohne 'Path'." }
                $op = Resolve-ConfigPath $o.Path $base
                if ($o.ContainsKey('Staging')) { $st = [string]$o.Staging }
                $oa = if ($o.ContainsKey('MaxAgeDays')) { [double]$o.MaxAgeDays } else { $rOut }
            }
            else { $op = Resolve-ConfigPath $o $base; $oa = $rOut }
            if ($oa -lt 0) { throw "Route '$($r.Name)': MaxAgeDays fuer '$op' muss >= 0 sein." }
            $outAge[$op] = $oa
            $outPaths += $op
            if ($null -ne $st) {
                if ($st -match '[\\/:]') {
                    # Staging als eigener Pfad: muss auf demselben Volume/Share liegen (sonst kein atomarer Rename)
                    $st = Resolve-ConfigPath $st $base
                    if ([IO.Path]::GetPathRoot($st) -ine [IO.Path]::GetPathRoot($op)) {
                        throw "Route '$($r.Name)': Staging '$st' liegt nicht auf demselben Volume/Share wie das Ziel '$op' (kein atomarer Rename moeglich)."
                    }
                }
                elseif ($st -match '[*?"<>|]') { throw "Route '$($r.Name)': ungueltiger Staging-Name '$st'." }
                $outStaging[$op] = $st
            }
        }
        $route = @{
            OutputStaging        = $outStaging
            Name                 = [string]$r.Name
            Enabled              = if ($r.ContainsKey('Enabled')) { [bool]$r.Enabled } else { $true }
            Inputs               = $inPaths
            InputMaxAge          = $inAge
            OutputMaxAge         = $outAge
            ErrorMaxAgeDays      = $rErr
            Outputs              = $outPaths
            Include              = if ($r.ContainsKey('Include')) { @($r.Include) } else { @('*') }
            Exclude              = if ($r.ContainsKey('Exclude')) { @($r.Exclude) } else { @() }
            MinFileAgeSeconds    = if ($r.ContainsKey('MinFileAgeSeconds')) { [int]$r.MinFileAgeSeconds } else { [int]$c.MinFileAgeSeconds }
            MaxAttempts          = if ($r.ContainsKey('MaxAttempts')) { [int]$r.MaxAttempts } else { [int]$c.MaxAttempts }
            ArchiveRetentionDays = $rArc
        }
        $routes += $route
    }
    $c.Routes = $routes
    return $c
}

#endregion

#region State -----------------------------------------------------------------

function Get-Sha256Hex {
    param([string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))) -replace '-', '') }
    finally { $sha.Dispose() }
}

function Get-StatePath {
    param([string]$Route, [System.IO.FileInfo]$File)
    $key = Get-Sha256Hex ('{0}|{1}|{2}' -f $File.FullName.ToLower(), $File.Length, $File.LastWriteTimeUtc.Ticks)
    return Join-Path (Join-Path $script:Cfg.StateDirectory $Route) ($key.Substring(0, 32) + '.json')
}

function Read-State {
    param([string]$Path, [string]$Route, [System.IO.FileInfo]$File)
    if (Test-Path -LiteralPath $Path) {
        try {
            $j = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
            return @{
                Route = $Route; Source = $File.FullName; Name = $File.Name; Size = $File.Length
                LastWriteUtc = $File.LastWriteTimeUtc.ToString('o')
                Delivered = @($j.Delivered | Where-Object { $_ })
                Attempts = [int]$j.Attempts; LastError = [string]$j.LastError
            }
        }
        catch { Write-Log 'WARN' "State-Datei unlesbar, wird neu angelegt: $Path ($($_.Exception.Message))" $Route }
    }
    return @{
        Route = $Route; Source = $File.FullName; Name = $File.Name; Size = $File.Length
        LastWriteUtc = $File.LastWriteTimeUtc.ToString('o')
        Delivered = @(); Attempts = 0; LastError = ''
    }
}

function Write-StateFile {
    # atomar: Temp + Rename/Replace
    param([string]$Path, $State)
    if ($WhatIf) { return }
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    $json = $State | ConvertTo-Json -Depth 4
    $tmp = $Path + '.tmp'
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
    # Achtung: [NullString]::Value statt $null, sonst wird daraus '' und Replace wirft.
    if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($tmp, $Path, [NullString]::Value) }
    else { [IO.File]::Move($tmp, $Path) }
}

#endregion

#region Transport -------------------------------------------------------------

function Test-FileReady {
    param([System.IO.FileInfo]$File, [int]$MinAgeSeconds)
    $age = ([DateTime]::UtcNow - $File.LastWriteTimeUtc).TotalSeconds
    if ($age -lt $MinAgeSeconds) {
        Write-Log 'DEBUG' "Datei '$($File.Name)' noch zu jung ($([int]$age)s)."
        return $false
    }
    try {
        $fs = [IO.File]::Open($File.FullName, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        $fs.Close()
        return $true
    }
    catch {
        Write-Log 'DEBUG' "Datei '$($File.Name)' gesperrt: $($_.Exception.Message)"
        return $false
    }
}

function Send-ToTarget {
    # Kopie in ein Staging-Unterverzeichnis des Ziels (oder, wenn $StagingName leer ist,
    # als Temp-Datei im Ziel selbst), danach Rename auf den Endnamen. Ueberschreibt nie.
    # Der Rename erfolgt auf demselben Volume und ist atomar: Der Zielname erscheint erst,
    # wenn die Datei vollstaendig ist.
    param([string]$SourceFile, [string]$TargetDir, [string]$FileName, [string]$StagingName)
    if (-not (Test-Path -LiteralPath $TargetDir -PathType Container)) {
        throw "Zielverzeichnis nicht erreichbar: $TargetDir"
    }
    $final = Join-Path $TargetDir $FileName
    if (Test-Path -LiteralPath $final) { throw "Zieldatei existiert bereits (kein Ueberschreiben): $final" }
    if ($StagingName) {
        if ([IO.Path]::IsPathRooted($StagingName)) { $stageDir = $StagingName }
        else { $stageDir = Join-Path $TargetDir $StagingName }
        if (-not (Test-Path -LiteralPath $stageDir -PathType Container)) {
            $di = [IO.Directory]::CreateDirectory($stageDir)
            try { $di.Attributes = $di.Attributes -bor [IO.FileAttributes]::Hidden } catch { }
        }
    }
    else { $stageDir = $TargetDir }
    $tmp = Join-Path $stageDir ('{0}.nmwtmp' -f [guid]::NewGuid().ToString('N'))
    try {
        [IO.File]::Copy($SourceFile, $tmp, $false)
        # Die Kopie erbt das Aenderungsdatum der Quelle. Auf "jetzt" setzen, damit OutputMaxAgeDays
        # ab der Auslieferung zaehlt und alte Dateien nicht sofort wieder geloescht werden.
        [IO.File]::SetLastWriteTimeUtc($tmp, [DateTime]::UtcNow)
        [IO.File]::Move($tmp, $final)   # wirft, falls Ziel inzwischen existiert
    }
    catch {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
        throw
    }
}

function Get-UniquePath {
    param([string]$Dir, [string]$FileName)
    [void][IO.Directory]::CreateDirectory($Dir)
    $p = Join-Path $Dir $FileName
    if (Test-Path -LiteralPath $p) {
        $p = Join-Path $Dir ('{0}_{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $FileName)
    }
    return $p
}

function Move-ToArchive {
    param([string]$Route, [System.IO.FileInfo]$File)
    $dir = Join-Path (Join-Path $script:Cfg.ArchiveDirectory $Route) (Get-Date -Format 'yyyy-MM-dd')
    $dest = Get-UniquePath $dir $File.Name
    [IO.File]::Move($File.FullName, $dest)
    return $dest
}

function Move-ToError {
    param([string]$Route, [System.IO.FileInfo]$File, $State)
    $dir = Join-Path $script:Cfg.ErrorDirectory $Route
    $dest = Get-UniquePath $dir $File.Name
    [IO.File]::Move($File.FullName, $dest)
    try { [IO.File]::SetLastWriteTime($dest, (Get-Date)) } catch { }   # Alter im Error-Ordner zaehlt ab Verschiebung
    $State | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath ($dest + '.state.json') -Encoding UTF8
    return $dest
}

#endregion

#region Verarbeitung ----------------------------------------------------------

function Invoke-File {
    param($Route, [System.IO.FileInfo]$File)
    $rn = $Route.Name
    $statePath = Get-StatePath $rn $File
    $state = Read-State $statePath $rn $File
    $failed = $false
    $lastErr = ''

    foreach ($out in $Route.Outputs) {
        if ($state.Delivered -contains $out) { continue }
        if ($WhatIf) { Write-Log 'INFO' "[DRY-RUN] wuerde '$($File.Name)' nach '$out' senden." $rn; continue }
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try {
            $stg = if ($Route.OutputStaging.ContainsKey($out)) { $Route.OutputStaging[$out] } else { $script:Cfg.TargetStagingDirectory }
            Send-ToTarget $File.FullName $out $File.Name $stg
            $state.Delivered = @($state.Delivered) + $out
            Write-StateFile $statePath $state      # sofort persistieren
            Write-Log 'INFO' ("'{0}' -> '{1}' ({2} Bytes, {3} ms)" -f $File.Name, $out, $File.Length, $sw.ElapsedMilliseconds) $rn
        }
        catch {
            $failed = $true
            $lastErr = $_.Exception.Message
            Write-Log 'ERROR' "'$($File.Name)' -> '$out' fehlgeschlagen: $lastErr" $rn
        }
    }

    if (-not $failed) {
        if ($WhatIf) { Write-Log 'INFO' "[DRY-RUN] wuerde '$($File.Name)' archivieren." $rn; return }
        try {
            $dest = Move-ToArchive $rn $File
            Write-Log 'INFO' "'$($File.Name)' archiviert nach '$dest'" $rn
            if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force }
            return
        }
        catch {
            $failed = $true
            $lastErr = "Archivieren fehlgeschlagen: $($_.Exception.Message)"
            Write-Log 'ERROR' "'$($File.Name)': $lastErr" $rn
        }
    }

    # Fehlerfall
    $script:CycleErrors++
    if ($WhatIf) { return }
    $state.Attempts = [int]$state.Attempts + 1
    $state.LastError = $lastErr
    if ($state.Attempts -ge $Route.MaxAttempts) {
        try {
            $dest = Move-ToError $rn $File $state
            Write-Log 'ERROR' "'$($File.Name)' nach $($state.Attempts) Versuchen nach '$dest' verschoben." $rn
            if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force }
        }
        catch {
            Write-Log 'ERROR' "Verschieben in Error-Ordner fehlgeschlagen: $($_.Exception.Message)" $rn
            Write-StateFile $statePath $state
        }
    }
    else {
        Write-StateFile $statePath $state
        Write-Log 'WARN' "'$($File.Name)': Versuch $($state.Attempts)/$($Route.MaxAttempts), Retry im naechsten Zyklus." $rn
    }
}

function Invoke-ArchiveCleanup {
    $today = (Get-Date).Date
    if ($script:LastArchiveCleanup -eq $today) { return }
    $script:LastArchiveCleanup = $today
    foreach ($route in $script:Cfg.Routes) {
        if ($route.ArchiveRetentionDays -le 0) { continue }
        $base = Join-Path $script:Cfg.ArchiveDirectory $route.Name
        if (-not (Test-Path -LiteralPath $base)) { continue }
        foreach ($d in @(Get-ChildItem -LiteralPath $base -Directory)) {
            $dt = [DateTime]::MinValue
            if ([DateTime]::TryParseExact($d.Name, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$dt)) {
                if ($dt -lt $today.AddDays(-$route.ArchiveRetentionDays)) {
                    try {
                        if ($WhatIf) { Write-Log 'INFO' "[DRY-RUN] wuerde Archivordner '$($d.FullName)' loeschen." $route.Name }
                        else {
                            Remove-Item -LiteralPath $d.FullName -Recurse -Force
                            Write-Log 'INFO' "Archivordner '$($d.Name)' geloescht (> $($route.ArchiveRetentionDays) Tage)." $route.Name
                        }
                    }
                    catch { Write-Log 'ERROR' "Archiv-Aufraeumen '$($d.FullName)': $($_.Exception.Message)" $route.Name }
                }
            }
        }
    }
}

function Remove-OldFiles {
    # Loescht Dateien (nur Top-Level, oder rekursiv) die aelter als MaxAgeDays sind.
    param([string]$Dir, [double]$MaxAgeDays, [string]$What, [string]$Route, [switch]$Recurse, [string]$Level = 'INFO')
    if ($MaxAgeDays -le 0) { return }
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return }
    $limit = (Get-Date).AddDays(-$MaxAgeDays)
    $files = if ($Recurse) { @(Get-ChildItem -LiteralPath $Dir -File -Force -Recurse) } else { @(Get-ChildItem -LiteralPath $Dir -File -Force) }
    foreach ($f in ($files | Where-Object { $_.LastWriteTime -lt $limit })) {
        try {
            if ($WhatIf) { Write-Log 'INFO' "[DRY-RUN] wuerde $What-Datei '$($f.FullName)' loeschen (aelter als $MaxAgeDays Tage)." $Route; continue }
            Remove-Item -LiteralPath $f.FullName -Force
            Write-Log $Level "$What-Datei '$($f.FullName)' geloescht (Alter $([int]((Get-Date) - $f.LastWriteTime).TotalDays) Tage > MaxAge $MaxAgeDays)." $Route
        }
        catch { Write-Log 'ERROR' "MaxAge-Loeschen '$($f.FullName)': $($_.Exception.Message)" $Route }
    }
}

function Invoke-MaxAgeCleanup {
    # hoechstens einmal pro Stunde (im Dauerlauf), im -Once-Lauf bei jedem Start
    if ($script:LastAgeCleanup -and ((Get-Date) - $script:LastAgeCleanup).TotalMinutes -lt 60) { return }
    $script:LastAgeCleanup = Get-Date
    foreach ($route in $script:Cfg.Routes) {
        $rn = $route.Name
        foreach ($in in $route.Inputs) { Remove-OldFiles $in $route.InputMaxAge[$in] 'Input' $rn -Level 'WARN' }
        foreach ($out in $route.Outputs) { Remove-OldFiles $out $route.OutputMaxAge[$out] 'Output' $rn }
        Remove-OldFiles (Join-Path $script:Cfg.ErrorDirectory $rn) $route.ErrorMaxAgeDays 'Error' $rn -Recurse
    }
}

function Invoke-Cycle {
    $processed = 0
    foreach ($route in $script:Cfg.Routes) {
        if (-not $route.Enabled) { continue }
        foreach ($in in $route.Inputs) {
            try {
                if (-not (Test-Path -LiteralPath $in -PathType Container)) {
                    Write-Log 'WARN' "Input nicht erreichbar: $in" $route.Name
                    continue
                }
                $files = @(Get-ChildItem -LiteralPath $in -File -Force | Where-Object {
                        $n = $_.Name
                        if ($n -like '*.nmwtmp') { return $false }
                        $inc = $false
                        foreach ($p in $route.Include) { if ($n -like $p) { $inc = $true; break } }
                        if (-not $inc) { return $false }
                        foreach ($p in $route.Exclude) { if ($n -like $p) { return $false } }
                        return $true
                    } | Sort-Object LastWriteTimeUtc)
                foreach ($f in $files) {
                    if ($script:StopRequested) { return }
                    if (-not (Test-FileReady $f $route.MinFileAgeSeconds)) { continue }
                    $processed++
                    Write-Log 'INFO' "Datei erkannt: '$($f.FullName)' ($($f.Length) Bytes)" $route.Name
                    try { Invoke-File $route $f }
                    catch {
                        $script:CycleErrors++
                        Write-Log 'ERROR' "Unerwarteter Fehler bei '$($f.Name)': $($_.Exception.Message)" $route.Name
                    }
                }
            }
            catch {
                $script:CycleErrors++
                Write-Log 'ERROR' "Fehler beim Lesen von '$in': $($_.Exception.Message)" $route.Name
            }
        }
    }
    Invoke-ArchiveCleanup
    try { Invoke-MaxAgeCleanup } catch { Write-Log 'ERROR' "MaxAge-Aufraeumen: $($_.Exception.Message)" }
    if ($processed -gt 0) { Write-Log 'INFO' "Zyklus beendet: $processed Datei(en) bearbeitet, $($script:CycleErrors) Fehler." }
    else { Write-Log 'DEBUG' 'Zyklus beendet: keine Dateien.' }
}

#endregion

#region Installation ----------------------------------------------------------

function Install-Nmw {
    $ps = (Get-Command powershell.exe).Source
    # Absoluter Pfad: Task und Service starten nicht im aktuellen Verzeichnis
    $cfgFull = (Resolve-Path -LiteralPath $ConfigPath).Path
    $psArgs = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -ConfigPath "{1}"' -f $script:ScriptPath, $cfgFull
    if ($Mode -eq 'Task') {
        $psArgs += ' -Once'
        $action = New-ScheduledTaskAction -Execute $ps -Argument $psArgs
        $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) `
            -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes) -RepetitionDuration (New-TimeSpan -Days 3650)
        $settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1)
        Register-ScheduledTask -TaskName $Name -Action $action -Trigger $trigger -Settings $settings `
            -User 'SYSTEM' -RunLevel Highest -Force | Out-Null
        Write-Host "Scheduled Task '$Name' angelegt (alle $IntervalMinutes Min., Konto SYSTEM)."
        Write-Host 'Hinweis: Fuer Zugriff auf UNC-Shares ggf. Konto in der Aufgabenplanung aendern.'
    }
    else {
        & $NssmPath install $Name $ps $psArgs
        & $NssmPath set $Name AppDirectory $script:ScriptDir
        & $NssmPath set $Name Start SERVICE_AUTO_START
        Write-Host "Service '$Name' installiert. Start: Start-Service $Name"
        Write-Host 'Hinweis: Fuer UNC-Zugriff Konto setzen: nssm set <Name> ObjectName <Konto> <Passwort>'
    }
}

function Uninstall-Nmw {
    if ($Mode -eq 'Task') {
        Unregister-ScheduledTask -TaskName $Name -Confirm:$false
        Write-Host "Scheduled Task '$Name' entfernt."
    }
    else {
        & $NssmPath stop $Name
        & $NssmPath remove $Name confirm
    }
}

#endregion

#region Main ------------------------------------------------------------------

if ($Install) { Install-Nmw; return }
if ($Uninstall) { Uninstall-Nmw; return }

$fullCfgPath = try { (Resolve-Path -LiteralPath $ConfigPath).Path } catch { $ConfigPath }

$script:StopRequested = $false
$mutexName = 'Global\nanoMiddleWare_' + (Get-Sha256Hex $fullCfgPath.ToLower()).Substring(0, 16)
$mutex = New-Object Threading.Mutex($false, $mutexName)
$acquired = $false
try { $acquired = $mutex.WaitOne(0) }
catch [Threading.AbandonedMutexException] { $acquired = $true }
if (-not $acquired) {
    Write-Host '[WARN] Eine andere Instanz mit dieser Konfiguration laeuft bereits.' -ForegroundColor Yellow
    exit 3
}

$exitCode = 0
try {
    try { $script:Cfg = Read-Config $ConfigPath }
    catch {
        Write-Host "[ERROR] Konfigurationsfehler: $($_.Exception.Message)" -ForegroundColor Red
        exit 2   # finally-Block gibt den Mutex frei
    }
    Write-Log 'INFO' ("nanoMiddleWare {0} gestartet (Modus: {1}{2}), Config: {3}, {4} Route(n)." -f $script:Version,
        $(if ($Once) { 'Einzellauf' } else { 'Dauerlauf' }), $(if ($WhatIf) { ', DRY-RUN' } else { '' }),
        $fullCfgPath, $script:Cfg.Routes.Count)

    do {
        $script:CycleErrors = 0
        try { Invoke-Cycle }
        catch {
            $script:CycleErrors++
            Write-Log 'ERROR' "Zyklusfehler: $($_.Exception.Message)"
        }
        if ($Once) { break }
        Start-Sleep -Seconds $script:Cfg.IntervalSeconds
        try {
            $new = Read-Config $ConfigPath
            $script:Cfg = $new
        }
        catch {
            Write-Log 'ERROR' "Konfiguration ungueltig, verwende letzte gueltige: $($_.Exception.Message)"
        }
    } while (-not $script:StopRequested)

    if ($Once -and $script:CycleErrors -gt 0) { $exitCode = 1 }
}
finally {
    if ($script:Cfg) { Write-Log 'INFO' 'nanoMiddleWare beendet.' }
    if ($acquired) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
exit $exitCode

#endregion
