<#
.SYNOPSIS
    Cleans up Scoop Firefox autostart/background-update leftovers and stops new
    launch-on-login entries from piling up after updates.

.DESCRIPTION
    THE PROBLEM
    -----------
    Firefox's "launch on login" setting is stored as a registry value named
    "Mozilla-Firefox-<install hash>" in:

        HKCU\Software\Microsoft\Windows\CurrentVersion\Run

    The hash is calculated from the Firefox installation directory. Scoop
    installs every new Firefox version into a new directory, so after each
    update Firefox thinks it is a new installation and may add another
    autostart entry. The old entries stay behind because the old version
    folders still exist. The same per-install hash churn also leaves one
    "Firefox Background Update ..." scheduled task per install under the
    Task Scheduler folder "\Mozilla\".

    WHAT THIS SCRIPT DOES
    ---------------------
    1. Removes Scoop-owned "Mozilla-Firefox-*" Run entries that point into the
       Firefox app directory being installed/updated/uninstalled (or into the
       extra app directories passed via -ExtraAppDir).
    2. Removes Scoop-owned "Firefox Background Update*" scheduled tasks whose
       action points into those app directories.
    3. On install/update (not with -Uninstall): writes a small, clearly marked
       block into the persisted profile's user.js:

           browser.startup.windowsLaunchOnLogin.defaultEnabled = false
           browser.startup.windowsLaunchOnLogin.alreadyApplied   = true

       This stops Firefox from turning launch-on-login back on by default for
       each new Scoop version. It does not lock the setting: the user can still
       enable or disable it normally in Firefox Settings > General > Startup.

    WHY ONLY "SCOOP-OWNED" ENTRIES?
    -------------------------------
    Only entries whose executable path lies inside the app directory passed via
    -Dir / -ExtraAppDir are touched. A normal (non-Scoop) Firefox installation
    in Program Files keeps its own autostart entry, and unrelated programs are
    never touched. If you want to remove ALL Firefox autostart entries, use the
    separate manual script firefox-purge-autostart.ps1.

    HOW SCOOP CALLS THIS
    --------------------
    The firefox-aoks manifest downloads and runs this script:
      * post_install  (install and update): -Dir $dir -PersistDir $persist_dir
                      plus -ExtraAppDir <old extras firefox app dir> when the
                      migration script took over an installed Scoop firefox.
      * pre_uninstall (uninstall and update): adds -Uninstall so only registry
                      entries/tasks are cleaned and user.js is left alone.

.PARAMETER Dir
    The Scoop app directory used by the hook ($dir). Usually the "current"
    junction during post_install or the version directory during pre_uninstall.
    The script uses its parent folder, for example:
        <scoop>\apps\firefox-aoks\current  ->  <scoop>\apps\firefox-aoks

.PARAMETER PersistDir
    The Scoop persist directory for firefox-aoks ($persist_dir). On install the
    user.js marker block is written to <PersistDir>\profile\user.js.

.PARAMETER ExtraAppDir
    Optional list of additional Scoop app directories to clean as well, for
    example the old Scoop "firefox" (extras) app directory after firefox-aoks
    has taken over its persisted data. Entries/tasks pointing into these folders
    are removed even if the folder no longer exists, so stale launcher entries
    do not survive an uninstall. Their profile/user.js is never modified.

.PARAMETER Uninstall
    Clean only Run entries and scheduled tasks; do not create or modify user.js.
    Used by the pre_uninstall hook so a user's profile file stays untouched when
    firefox-aoks is removed.

.EXAMPLE
    # What the manifest runs on install/update:
    .\firefox-cleanup.ps1 -Dir 'C:\ProgramData\scoop\apps\firefox-aoks\current' -PersistDir 'C:\ProgramData\scoop\persist\firefox-aoks'

.EXAMPLE
    # Also clean the old extras/firefox installation after taking over its data:
    .\firefox-cleanup.ps1 -Dir 'C:\ProgramData\scoop\apps\firefox-aoks\current' -PersistDir 'C:\ProgramData\scoop\persist\firefox-aoks' -ExtraAppDir 'C:\ProgramData\scoop\apps\firefox'

.NOTES
    This script is non-destructive to user data: it only removes autostart
    registry values and background-update scheduled tasks that point into the
    given Scoop app directories, and adds/replaces its own marked user.js block
    while preserving all other lines in user.js.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Dir,

    [Parameter(Mandatory = $true)]
    [string]$PersistDir,

    [string[]]$ExtraAppDir,

    [switch]$Uninstall
)

# Returns $true when $Path points to somewhere inside $Prefix (or equals it).
# Both are compared case-insensitively because Windows paths are not case
# sensitive. $Prefix is expected to end with a backslash (for example
# "C:\ProgramData\scoop\apps\firefox-aoks\") so that a sibling folder such as
# "firefox-aoks2" does not falsely match.
function Test-UnderAppDir {
    param(
        [string]$Path,
        [string]$Prefix
    )

    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }

    try {
        $fullPath = [System.IO.Path]::GetFullPath($Path)
    } catch {
        return $false
    }

    return $fullPath.StartsWith($Prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

# Removes Firefox launch-on-login values from the current user's Run key, but
# ONLY values that look like a Firefox autostart entry AND whose firefox.exe
# lives under $Prefix.
#
# A Firefox autostart value looks like:
#     Name : Mozilla-Firefox-<hash>
#     Data : "<path>\firefox.exe" -os-autostart
#
# Entries of other programs, regular Firefox installs (Program Files), and
# values with unexpected contents are left alone.
function Remove-ScoopFirefoxAutostartEntries {
    param([string]$Prefix)

    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    if (-not (Test-Path -LiteralPath $runKey)) { return }

    try {
        $key = Get-Item -LiteralPath $runKey -ErrorAction Stop
    } catch {
        return
    }

    # Only values created by Firefox are candidates.
    $names = @($key.GetValueNames() | Where-Object { $_ -like 'Mozilla-Firefox-*' })
    foreach ($name in $names) {
        $value = $null
        try {
            # DoNotExpandEnvironmentNames keeps the raw command line readable.
            $value = $key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        } catch {
            continue
        }

        if ($value -isnot [string]) { continue }

        # Parse: optional quoted executable, then the -os-autostart argument.
        # Examples matched:
        #   "C:\...\firefox.exe" -os-autostart
        #   C:\...\firefox.exe -os-autostart
        $command = $value.Trim()
        if ($command -notmatch '^(?:"(?<exe>[^"]+)"|(?<exe>\S+))\s+-os-autostart(?:\s|$)') { continue }

        $exe = $Matches['exe']
        if ([System.IO.Path]::GetFileName($exe) -ine 'firefox.exe') { continue }

        # Finally check that the executable is inside the Scoop app directory
        # we are responsible for. This is what protects other installations.
        if (Test-UnderAppDir -Path $exe -Prefix $Prefix) {
            Remove-ItemProperty -LiteralPath $runKey -Name $name -ErrorAction SilentlyContinue
        }
    }
}

# Removes "Firefox Background Update*" scheduled tasks that belong to the given
# Scoop app directory. Firefox creates one such task per install hash inside
# Task Scheduler's "\Mozilla\" folder; argument lists and/or the executed
# program reference the Firefox installation directory.
function Remove-ScoopFirefoxScheduledTasks {
    param(
        [string]$AppDir,
        [string]$Prefix
    )

    # The ScheduledTasks module is available on Windows 8/Server 2012 and newer.
    if (-not (Get-Command -Name Get-ScheduledTask -ErrorAction SilentlyContinue)) { return }

    try {
        $tasks = @(Get-ScheduledTask -TaskPath '\Mozilla\' -ErrorAction SilentlyContinue)
    } catch {
        return
    }

    foreach ($task in $tasks) {
        # Only Firefox background-update tasks; other Mozilla tasks are ignored.
        if ($task.TaskName -notlike 'Firefox Background Update*') { continue }

        $belongsToApp = $false
        foreach ($action in @($task.Actions)) {
            if ($null -eq $action) { continue }

            # Match if the program that is started is inside our app directory...
            if (Test-UnderAppDir -Path $action.Execute -Prefix $Prefix) {
                $belongsToApp = $true
                break
            }

            # ...or if the arguments mention the app directory (for example in
            # a log file path or command line argument).
            if ($action.Arguments -and $action.Arguments.IndexOf($AppDir, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $belongsToApp = $true
                break
            }
        }

        if ($belongsToApp) {
            Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -Confirm:$false -ErrorAction SilentlyContinue
        }
    }
}

# Writes/updates a marked block in <PersistDir>\profile\user.js so Firefox does
# not automatically enable "launch on login" again for every new Scoop version.
#
# user.js is a normal Firefox startup preferences file. Lines in it override
# prefs.js on every start, but Firefox never edits user.js itself. Only our
# marker-delimited block is written; any other user.js content is preserved.
# The two prefs below stop the first-run default enablement without locking the
# feature - the checkbox in Firefox Settings still works normally.
function Set-FirefoxLaunchOnLoginOptOut {
    param([string]$PersistDir)

    $profileDir = Join-Path -Path $PersistDir -ChildPath 'profile'
    $userJs = Join-Path -Path $profileDir -ChildPath 'user.js'

    # Marker lines let us find and replace our block later without touching
    # anything else the user may have put into user.js.
    $begin = '// >>> scoop-aoks firefox launch-on-login >>>'
    $end = '// <<< scoop-aoks firefox launch-on-login <<<'
    $block = @(
        $begin
        'user_pref("browser.startup.windowsLaunchOnLogin.defaultEnabled", false);'
        'user_pref("browser.startup.windowsLaunchOnLogin.alreadyApplied", true);'
        $end
    ) -join "`r`n"

    # Read existing user.js if present; otherwise make sure the profile folder
    # exists so the file can be created (this is what happens on a fresh install
    # before Scoop creates the persist links).
    $content = ''
    if (Test-Path -LiteralPath $userJs) {
        try {
            $content = [System.IO.File]::ReadAllText($userJs)
        } catch {
            return
        }
    } else {
        try {
            New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
        } catch {
            return
        }
    }

    # If our marker block is already there (for example from an earlier update
    # or a migrated profile), replace exactly that block with the current one.
    # Otherwise append the block after the existing content, separated by an
    # empty line.
    $pattern = '(?s)' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end)
    if ([regex]::IsMatch($content, $pattern)) {
        $evaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($match) $block }
        $content = [regex]::Replace($content, $pattern, $evaluator)
    } else {
        if ($content.Length -gt 0) {
            $content = $content.TrimEnd("`r", "`n") + "`r`n`r`n"
        }
        $content += $block + "`r`n"
    }

    try {
        # UTF-8 without BOM: Firefox reads user.js as UTF-8 and a BOM could
        # confuse the first preference line.
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($userJs, $content, $utf8NoBom)
    } catch {
    }
}

# ---------------------------------------------------------------------------
# Main flow
# ---------------------------------------------------------------------------

# -Dir is the "current" junction or a version folder, for example
# "<scoop>\apps\firefox-aoks\current". Its parent is the app directory that
# actually "owns" the autostart entries and scheduled tasks.
$appDir = Split-Path -Path $Dir -Parent
if ([string]::IsNullOrWhiteSpace($appDir) -or -not (Test-Path -LiteralPath $appDir)) {
    return
}

$appDir = [System.IO.Path]::GetFullPath($appDir).TrimEnd('\')
$cleanupAppDirs = @($appDir)

# Additional app dirs (for example the old Scoop 'firefox' app after its persisted
# data was taken over). Their entries/tasks are cleaned even if the directory no
# longer exists, so stale launchers don't survive an uninstall.
foreach ($extra in @($ExtraAppDir)) {
    if ([string]::IsNullOrWhiteSpace($extra)) { continue }

    try {
        $extraFull = [System.IO.Path]::GetFullPath($extra).TrimEnd('\')
    } catch {
        continue
    }

    if ([string]::IsNullOrWhiteSpace($extraFull)) { continue }
    if ($cleanupAppDirs -contains $extraFull) { continue }
    $cleanupAppDirs += $extraFull
}

# Clean registry Run entries and background-update tasks for each directory.
# The trailing backslash turns the folder into a path prefix for matching.
foreach ($targetAppDir in $cleanupAppDirs) {
    $targetPrefix = $targetAppDir + '\'
    Remove-ScoopFirefoxAutostartEntries -Prefix $targetPrefix
    Remove-ScoopFirefoxScheduledTasks -AppDir $targetAppDir -Prefix $targetPrefix
}

# On install/update, also prevent Firefox from recreating launch-on-login by
# default on every new version. On uninstall (-Uninstall), leave user.js as-is.
if (-not $Uninstall) {
    Set-FirefoxLaunchOnLoginOptOut -PersistDir $PersistDir
}
