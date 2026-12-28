# nanoMiddleWare

[Deutsch](README.md) | **English**

A single PowerShell script that moves files from input directories to one or more target directories (local or UNC). A file is archived only after **all** targets have received it. Runs as a scheduled task or as a service.

- No modules to install, no database
- Configured with a readable PSD1 file
- Requirements: Windows with PowerShell 5.1 or newer (service mode also needs [NSSM](https://nssm.cc/))

> **Warning: this script deletes files.** By default, files in input and output directories are deleted after 30 days, and that means **all** files, including ones nanoMiddleWare never touched. Read [Deleting old files](#deleting-old-files-maxage) before the first run.

> Console messages, log entries, the built-in help and the comments in the configuration files are in **German**.

## Features

- Routes: 1..n inputs → 1..n outputs, with include and exclude filters
- No duplicate delivery: state is kept per file, after a partial failure only the missing targets are served
- Receivers never see partial files: copy to a staging area, then atomic rename
- Existing target files are never overwritten
- Detects files that are still being written (minimum age and exclusive open)
- Retry in the next cycle, after `MaxAttempts` the file goes to the error folder
- Archive per route and day, with a retention period
- One log file per day, limited number kept
- Single-instance protection, dry run (`-WhatIf`), installer for task and service

Not included: error notifications (e-mail or similar), subdirectories, SFTP, changing or validating file contents.

## Quick start

1. Download the repository. Windows may block scripts downloaded from the internet. If so, run once:
   ```powershell
   Unblock-File .\nanoMiddleWare.ps1
   ```
2. Copy the example configuration next to the script and adjust the paths:
   ```powershell
   Copy-Item .\examples\nanoMiddleWare.simple.config.psd1 .\nanoMiddleWare.config.psd1
   ```
3. Create the input and output directories. The script does not create them (it does create log, state, archive and error).
4. Dry run, which copies, moves and deletes nothing (a log is written):
   ```powershell
   .\nanoMiddleWare.ps1 -Once -WhatIf
   ```
5. Single run or continuous run:
   ```powershell
   .\nanoMiddleWare.ps1 -Once    # one cycle
   .\nanoMiddleWare.ps1          # loop every IntervalSeconds, stop with Ctrl+C
   ```

If the execution policy blocks scripts: `powershell -ExecutionPolicy Bypass -File .\nanoMiddleWare.ps1 -Once -WhatIf`

## How it works

Each cycle processes every enabled route:

1. **Detect:** files directly in each input (no subfolders), filtered by `Include`/`Exclude`, oldest first. A file is ready when it has been unchanged for `MinFileAgeSeconds` and can be opened exclusively. Otherwise it is checked again in the next cycle.
2. **Deliver:** to all outputs of the route. If the file name already exists in a target, that is an error and nothing is overwritten. State is saved after each successful target.
3. **Archive:** once all targets have the file, it is moved to `<Archive>\<Route>\yyyy-MM-dd\`.
4. **Errors:** the file stays in the input and is retried in the next cycle. After `MaxAttempts` it is moved to `<Error>\<Route>\` together with `<file>.state.json`. An unreachable target does not hold up the others.
5. **Clean up:** old archive folders and old files are deleted (see below).

The copy in the target gets the **delivery time** as its modification date. The original date is preserved on the archived file.

### Deleting old files (MaxAge)

To keep directories from filling up, the script deletes files by age (last modification):

| Field | Default | Applies to |
|---|---|---|
| `InputMaxAgeDays` | 30 | Files directly in the inputs |
| `OutputMaxAgeDays` | 30 | Files directly in the outputs |
| `ErrorMaxAgeDays` | 90 | `<Error>\<Route>`, age counted from the move |
| `ArchiveRetentionDays` | 30 | Daily folders in the archive |

`0` = never delete. Know this before keeping the defaults:

- **Every** old enough file in the directory is deleted, regardless of `Include`/`Exclude` and of who put it there.
- **Inputs:** what counts is the file's modification date, not how long it has been in the input. A file that is already older than `InputMaxAgeDays` when it arrives and cannot be delivered on the first attempt (target offline, file locked) is **deleted at the end of that same cycle**. If such files can occur, set `InputMaxAgeDays = 0`.
- Every deletion is logged, for inputs as `WARN`. The check runs at the end of a cycle, in loop mode at most once an hour.

### Logging

One file per day, `nanoMiddleWare_yyyy-MM-dd.log` (UTF-8). The newest `LogKeepFiles` (default 10) are kept. Line format:

```
2026-11-19 17:48:29.411 [INFO] [Route] Message
```

Levels: `DEBUG`, `INFO` (default), `WARN`, `ERROR`. Cycles without files only appear at `DEBUG`. Configuration errors and "another instance is running" only appear on the console, because the log is not available yet.

nanoMiddleWare does not actively report errors. **You have to monitor the log and the error folder yourself.**

## Configuration

The script reads `nanoMiddleWare.config.psd1` from its own folder, or the file given with `-ConfigPath`. Relative paths are relative to the folder of the configuration file. In loop mode the file is re-read before every cycle.

| Example | Contents |
|---|---|
| [examples/nanoMiddleWare.simple.config.psd1](examples/nanoMiddleWare.simple.config.psd1) | One input, two outputs, default values |
| [examples/nanoMiddleWare.full.config.psd1](examples/nanoMiddleWare.full.config.psd1) | All fields with comments, several routes |

Minimal configuration:

```powershell
@{
    LogDirectory     = 'C:\nmw\log'
    StateDirectory   = 'C:\nmw\state'
    ArchiveDirectory = 'C:\nmw\archive'
    ErrorDirectory   = 'C:\nmw\error'

    Routes = @(
        @{
            Name    = 'Distribution'
            Inputs  = @('C:\nmw\in')
            Outputs = @('C:\nmw\out1', '\\server\share\in')
        }
    )
}
```

### Global fields

| Field | Default | Meaning |
|---|---|---|
| `LogDirectory`, `StateDirectory`, `ArchiveDirectory`, `ErrorDirectory` | required | Working directories |
| `IntervalSeconds` | 30 | Pause between cycles in loop mode |
| `LogLevel` | `INFO` | Minimum level written to the log |
| `LogKeepFiles` | 10 | Number of daily logs |
| `MinFileAgeSeconds` | 5 | How long a file must be unchanged (*) |
| `MaxAttempts` | 5 | Attempts before the error folder (*) |
| `TargetStagingDirectory` | `.nmw_tmp` | Staging subfolder in the target |
| `InputMaxAgeDays`, `OutputMaxAgeDays`, `ErrorMaxAgeDays`, `ArchiveRetentionDays` | see above | (*) |

(*) can be overridden per route.

### Route fields

| Field | Default | Meaning |
|---|---|---|
| `Name` | required | Unique, without `\ / : * ? " < > \|` |
| `Enabled` | `$true` | `$false` skips the route |
| `Inputs` | required | Paths, or `@{ Path = '…'; MaxAgeDays = 7 }` |
| `Outputs` | required | Paths, or `@{ Path = '…'; Staging = '…'; MaxAgeDays = 7 }` |
| `Include` | `@('*')` | Only matching file names (wildcards) |
| `Exclude` | none | Never these file names |

Unknown field names are **silently ignored**, so check your spelling.

### Staging

So that a receiver never sees a partial file, it is first written to a staging area and then renamed into the target directory.

| Setting | Effect |
|---|---|
| `TargetStagingDirectory = '.nmw_tmp'` (default) | Subfolder in every target |
| `TargetStagingDirectory = ''` | Temporary file directly in the target |
| `@{ Path = '\\erp\inbox'; Staging = '\\erp\staging' }` | Staging per output, may be outside the target |

A staging path must be on the same volume or share as the target, otherwise the rename is not atomic. The script rejects such a configuration. If a receiver watches the target recursively, put staging outside of it or use `''`.

## Parameters

| Parameter | Meaning |
|---|---|
| `-ConfigPath` | Configuration file |
| `-Once` | Exactly one cycle |
| `-WhatIf` | Dry run, log only |
| `-Install` / `-Uninstall` | Register or remove task or service |
| `-Mode Task\|Service` | Kind of installation (default `Task`) |
| `-IntervalMinutes` | Task repetition in minutes (default 1) |
| `-NssmPath` | Path to `nssm.exe` |
| `-Name` | Name of task or service (default `nanoMiddleWare`) |
| `-Help`, `--help`, `-h` | Show help |

Exit codes with `-Once`: `0` OK, `1` file error, `2` configuration error, `3` another instance is running.

## Running as task or service

Both need a PowerShell **as administrator**. Check configuration and paths with `-Once -WhatIf` first. The scheduled task is the simpler choice: every run is a fresh process and no extra program is needed. A service is worthwhile for intervals below one minute.

### Option A: scheduled task (recommended)

```powershell
.\nanoMiddleWare.ps1 -Install -Mode Task -IntervalMinutes 1 -ConfigPath D:\nmw\config.psd1
```

The task runs as `SYSTEM`, which is enough for local paths. For UNC shares set a service account (with the "Log on as a batch job" right), in Task Scheduler or with PowerShell:

```powershell
Set-ScheduledTask -TaskName nanoMiddleWare -User 'DOMAIN\svc-nmw' -Password '<password>'
```

Test with `Start-ScheduledTask nanoMiddleWare`, then check `Get-ScheduledTaskInfo nanoMiddleWare` and the log. Remove with `.\nanoMiddleWare.ps1 -Uninstall -Mode Task`

### Option B: service via NSSM

```powershell
.\nanoMiddleWare.ps1 -Install -Mode Service -NssmPath C:\tools\nssm.exe -ConfigPath D:\nmw\config.psd1

# Check the parameters (quotes!), fix with "nssm edit nanoMiddleWare" if needed
C:\tools\nssm.exe get nanoMiddleWare AppParameters

# Service account (required for UNC) and restart after a crash
C:\tools\nssm.exe set nanoMiddleWare ObjectName 'DOMAIN\svc-nmw' '<password>'
C:\tools\nssm.exe set nanoMiddleWare AppExit Default Restart
C:\tools\nssm.exe set nanoMiddleWare AppRestartDelay 10000

Start-Service nanoMiddleWare
```

Stopping the service ends the script without an orderly shutdown. The file in progress stays in the input and is not delivered twice after the restart. An orphaned `.nmwtmp` file may remain in the staging area. Remove with `.\nanoMiddleWare.ps1 -Uninstall -Mode Service -NssmPath C:\tools\nssm.exe`

### Permissions of the executing account

| Directory | Rights |
|---|---|
| Input | Read, write (exclusive open), delete and move |
| Output | List, create (including the staging folder), write attributes, rename, delete |
| Log, state, archive, error | Read, write, create, delete |

nanoMiddleWare stores no credentials.

## Guarantees and limits

What the script aims for:

- A source file is archived only after all targets have received it.
- A target gets the same file (same path, size, modification time) only once, even after a restart.
- Target files are never overwritten and only appear when complete.

Not guaranteed:

- No checksum comparison after copying.
- Read-only files in an input are **not** delivered (they never count as ready and are only subject to `InputMaxAgeDays`). The log mentions this only at `DEBUG`.
- No guaranteed order, no real-time delivery.
- A file dropped in again unchanged while its state still exists counts as already delivered.
- Not a replacement for backups, no high availability.
- A target must not also be an input of the same route (endless loop), the script does not check this.

## Test

Local test scenario on Windows, works only inside `test\work`:

```powershell
powershell -ExecutionPolicy Bypass -File .\test\Run-TestScenario.ps1
```

## License and liability

[MIT License](LICENSE), Copyright (c) 2026 Thomas Hottinger. Anyone may use, change and redistribute the code, including commercially. The only obligation is to keep the copyright and license notice. The software is provided **without any warranty or liability**. Use at your own risk.

Parts of the code were written with the help of an AI assistant (Claude).

## Specification

[doc/AppSpec.md](doc/AppSpec.md) (German)
