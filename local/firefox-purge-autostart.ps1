<#
.SYNOPSIS
    Removes every Firefox "launch on login" autostart entry for the current user.

.DESCRIPTION
    WHAT IT DOES
    ------------
    Firefox stores its "launch on login" (autostart) setting as a value named
    "Mozilla-Firefox-<install hash>" in the current user's Run registry key:

        HKCU\Software\Microsoft\Windows\CurrentVersion\Run

    This script removes EVERY value whose name starts with "Mozilla-Firefox-"
    from that key, no matter which Firefox installation it points to:
      * a normal Mozilla Firefox installed in Program Files,
      * a Scoop-installed Firefox (extras/firefox or firefox-aoks),
      * an old Firefox version or an installation that no longer exists.

    Because each Firefox installation directory has its own install hash, these
    entries can pile up quickly (for example after Scoop Firefox updates).
    This script is the "remove them all" cleanup tool.

    WHY A SEPARATE SCRIPT?
    ----------------------
    firefox-cleanup.ps1 runs automatically during Scoop install/update/uninstall
    and is deliberately careful: it only removes entries that point into a
    specific Scoop app directory, so it never touches a normal Firefox
    installation. This script is the opposite: it is a manual tool that removes
    every Firefox autostart entry in the current user's Run key. Use it only
    when you really want all of them gone (for example before switching to a
    different Firefox installation).

    WHAT IT DOES NOT TOUCH
    ----------------------
      * Other Run values (other programs).
      * Windows' own "disabled startup app" override under
        HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run.
        (Microsoft/Mozilla treat that key as a user setting; leave it alone.)
      * Firefox profiles, bookmarks or scheduled background-update tasks.
      * Other Windows user accounts (HKCU = current user only; no admin needed).

    SAFE PREVIEW
    ------------
    Run with -WhatIf to see which entries would be removed without deleting
    anything.

.PARAMETER WhatIf
    Standard PowerShell switch: show what would be removed, change nothing.

.EXAMPLE
    .\firefox-purge-autostart.ps1
    Removes all "Mozilla-Firefox-*" values from the current user's Run key and
    prints every removed value with its command line.

.EXAMPLE
    .\firefox-purge-autostart.ps1 -WhatIf
    Shows what would be removed, but does not modify the registry.

.NOTES
    Author : AntonOks (scoop-aoks)
    Part of: https://github.com/AntonOks/scoop-aoks/tree/master/local
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param()

# The only registry location Firefox uses for its own launch-on-login entry.
# HKCU means this affects the user running the script, not all Windows users.
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

# Nothing to do if the Run key does not exist at all.
if (-not (Test-Path -LiteralPath $runKey)) {
    Write-Host 'No Firefox launch-on-login entries found.'
    return
}

try {
    $key = Get-Item -LiteralPath $runKey -ErrorAction Stop
} catch {
    Write-Warning "Could not open '$runKey': $($_.Exception.Message)"
    return
}

# Only look at values created by Firefox. Other programs' autostart entries
# are never touched, even if their names contain "Mozilla" or "Firefox".
$names = @($key.GetValueNames() | Where-Object { $_ -like 'Mozilla-Firefox-*' })
if ($names.Count -eq 0) {
    Write-Host 'No Firefox launch-on-login entries found.'
    return
}

$removed = 0
foreach ($name in $names) {
    # Read the command line first, only so we can show the user what was removed.
    # DoNotExpandEnvironmentNames keeps values like %ProgramFiles% readable.
    $value = $null
    try {
        $value = $key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } catch {
    }

    # ShouldProcess makes "-WhatIf" work: with -WhatIf it returns $false and the
    # removal is skipped (PowerShell prints a "What if:" line instead).
    if ($PSCmdlet.ShouldProcess("$runKey\$name", 'Remove launch-on-login entry')) {
        Remove-ItemProperty -LiteralPath $runKey -Name $name -ErrorAction SilentlyContinue

        # Re-read the value names to verify the entry is really gone.
        $stillExists = @($key.GetValueNames() | Where-Object { $_ -eq $name }).Count -gt 0
        if (-not $stillExists) {
            $removed++
            if ($value -is [string]) {
                Write-Host "Removed: $name = $value"
            } else {
                Write-Host "Removed: $name"
            }
        } else {
            Write-Warning "Could not remove '$name' from '$runKey'."
        }
    }
}

Write-Host "Removed $removed Firefox launch-on-login entry/entries."
