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
    prints every removed v