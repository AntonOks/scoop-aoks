<#
.SYNOPSIS
    Updates one or more manifests and pushes them to your scoop GIT repo.
.DESCRIPTION
    Uses checkver.ps1 to find manifests, which have an "update available", updates them one after the other, commits them to your GIT repo and and pushes them to your ORIGIN.
.PARAMETER Manifests
    Specify manifest(s) to be updated.
.PARAMETER BucketDir
    Specify directory with manifests.
#>

param(
    [Alias('App', 'Name')]
    [String[]] $Manifests,
    [Alias('V')]
    [Switch] $Verbose,

    [Alias('BD')]
    [ValidateScript( { if ( Test-Path $_ -Type Container) { $true } else { $false } })]
    [String] $BucketDir = "$PSScriptRoot\..\bucket"
)
#
begin {
    [BOOL]$GITPULLED = $False
    [BOOL]$GITDOPUSH = $False
    [BOOL]$failed = $False

    IF ( -NOT $env:SCOOP_HOME ) { $env:SCOOP_HOME = Convert-Path (scoop prefix scoop) }
    $checkverScript = "$env:SCOOP_HOME\bin\checkver.ps1"
    IF ( -NOT (Test-Path -Path $checkverScript) ) {
        Write-Host "  ERROR - `"$checkverScript`" is required but cannot be found."
        EXIT 1
    }

    $BucketDir = (Resolve-Path -Path $BucketDir).Path

    # Resolve the repo root once, so all git commands work regardless of the caller's
    # current working directory, instead of silently assuming $PWD is the repo.
    $RepoRoot = & git -C $BucketDir rev-parse --show-toplevel 2>$null
    IF ( $LASTEXITCODE -ne 0 -or -NOT $RepoRoot ) {
        Write-Host "  ERROR - `"$BucketDir`" does not appear to be inside a git repository."
        EXIT 1
    }
    $RepoRoot = (Resolve-Path -Path $RepoRoot).Path
}
#
process {
    $apps = IF ( $Manifests ) { $Manifests } ELSE { @('*') }
    [ARRAY]$manifestsStatus = @(
        FOREACH ( $app in $apps ) {
            & $checkverScript -App $app -Dir $BucketDir 6>&1
        }
    )

    # checkver.ps1 emits one captured record (via the information stream, 6>&1) per
    # Write-Host call. Each app's block starts with a record that is *exactly*
    # "<app>: " (name, colon, single trailing space, nothing else) and is followed by
    # a variable number of further records (version, messages, "autoupdate available",
    # ...). Rather than assuming a fixed record count per app (which breaks whenever
    # checkver.ps1 emits an extra/missing line, e.g. on certain error paths), detect
    # block boundaries by scanning for the next start-of-block record.
    $startOfBlock = '^(?<TOOL>\S+):[ ]$'

    FOR ( $i=0; $i -lt $manifestsStatus.length; ) {
        IF ( $Verbose ) { Write-Host "   INFO - Working on line NR $i" }

        IF ( $manifestsStatus[$i] -match $startOfBlock ) {
            $TOOL = $Matches.TOOL

            $blockEnd = $i + 1
            WHILE ( $blockEnd -lt $manifestsStatus.length -and $manifestsStatus[$blockEnd] -notmatch $startOfBlock ) {
                $blockEnd++
            }
            $block = $manifestsStatus[($i + 1)..($blockEnd - 1)]
            $VERSION = IF ( $block.Length -gt 0 ) { $block[0] } ELSE { $null }
            $autoupdateAvailable = @($block | Where-Object { $_ -match ' autoupdate available' }).Length -gt 0

            IF ( $Verbose ) { Write-Host "   INFO - `$TOOL is `"$TOOL`", `$VERSION is `"$VERSION`"" }

            IF ( $autoupdateAvailable ) {
                IF ( -NOT $GITPULLED ) {
                    & git -C $RepoRoot pull --ff-only -q
                    IF ( $LASTEXITCODE -ne 0 ) {
                        Write-Host "  ERROR - 'git pull --ff-only' failed (exit code $LASTEXITCODE). Aborting."
                        EXIT 1
                    }
                    $GITPULLED = $True
                }

                $manifestFile = Join-Path $BucketDir "${TOOL}.json"
                $updateOk = $True
                TRY {
                    IF ( (Get-Content $manifestFile -Raw) -match '\$match' ) {
                        # autoupdate uses '$match*' variables, which only a full check populates
                        & $checkverScript -App $TOOL -Dir $BucketDir -Update -ThrowError
                    } ELSE {
                        # reuse the version from the initial check: no second request, no version drift
                        & $checkverScript -App $TOOL -Dir $BucketDir -Update -Version $VERSION -ThrowError
                    }
                } CATCH {
                    Write-Host "  ERROR - update failed for ${TOOL}: $($_.Exception.Message)"
                    $failed = $True
                    $updateOk = $False
                }

                IF ( $updateOk ) {
                    $VERSION = (Get-Content $manifestFile -Raw | ConvertFrom-Json).version

                    IF ( -NOT $env:I_AM_A_GITHUB_ACTION ) {
                      & git -C $RepoRoot add $manifestFile
                      IF ( $LASTEXITCODE -ne 0 ) { $failed = $True }
                      & git -C $RepoRoot commit -m "${TOOL}: Update to $VERSION" -- $manifestFile
                      IF ( $LASTEXITCODE -ne 0 ) { $failed = $True } ELSE { $GITDOPUSH = $True }
                    }
                }
            }
            $i = $blockEnd
        } ELSE {
            $i++
        }
    }

    IF ( $GITDOPUSH ) {
        & git -C $RepoRoot push -q
        IF ( $LASTEXITCODE -ne 0 ) {
            Write-Host "  ERROR - 'git push' failed (exit code $LASTEXITCODE)."
            $failed = $True
        }
    }

    IF ( $failed ) { EXIT 1 } ELSE { EXIT 0 }
}
