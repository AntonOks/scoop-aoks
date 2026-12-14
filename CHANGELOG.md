# Changelog

All notable changes to this repository's tooling and manifests are documented in this file.

## [next] - 2026-11-30

### Fixed

- `bucket/duck-aoks.json`
  - Take the version and installer from GitHub Releases instead of `dist.duck.sh`. The
    latter returns `403 Forbidden` for some networks at the Apache level (independent of
    the user-agent), which broke both `checkver` and installs. GitHub publishes the same
    MSI plus its SHA-256 digest; `checkver` reads the asset name because the release tag
    (`release-9-6-0`) does not contain the full file version.
  - Update to version `9.6.0.46406` and add an `arm64` architecture alongside `64bit`.
- `bucket/filezilla-aoks.json`
  - Fix the broken manifest. The project's download pages are now served with an
    AES-encrypted `contentwrapper` that only yields short-lived signed CDN URLs, the old
    `download.filezilla-project.org/client/FileZilla_*_win{32,64}.zip` paths redirect to
    the homepage, and FileZilla's terms prohibit package managers from downloading from
    their servers. Use the same workaround as Scoop Extras: install from the Chocolatey
    package (`filezilla.<version>.nupkg`), keep only the installer for the requested
    architecture in `pre_install`, and extract it with `Expand-7zipArchive` through an
    `installer.script`.
  - Update to version `3.72.1`. `checkver` reads the version from the Chocolatey package
    page and `autoupdate` rebuilds both the package URL and its SHA-256 hash from that
    page.
  - Keep the existing `fzdefaults.xml` generation and configuration migration in
    `pre_install`, and drop the now-unused Firefox `useragent` overrides.
- `bucket/transwiz-aoks.json`
  - Fetch the version page with `curl.exe` in a `checkver.script` instead of relying on
    `checkver.url`. forensit.com is behind Cloudflare, which answers `.NET` HTTP clients
    and any user-agent carrying the `PowerShell/*` token with `403 Forbidden`, so
    `checkver` failed on released Scoop; curl with a Scoop user-agent gets `200`. The
    existing `>Transwiz ([\d.]+)<` regex is unchanged.
- `bin/Update-AutoupdateManifests.ps1`
  - Stop parsing `checkver.ps1`'s captured output with fixed per-app offsets
    (`$i + 1`, `$i + 3`, `$i + 4`). That layout only holds as long as `checkver.ps1`
    emits exactly 2 or 4 `Write-Host` records per app; any extra/missing message
    (for example on some of its error paths) silently misaligned the parsing.
    Each app's block is now delimited by scanning for the next "start of block"
    record, and the "autoupdate available" marker is searched for anywhere inside
    the block instead of at a hard-coded index.
  - Anchor and tighten the tool-name regex from the unanchored, greedy
    `(?<TOOL>.+):` to `^(?<TOOL>\S+):[ ]$`, matching only a genuine
    "start of block" record (name, colon, single trailing space) instead of
    potentially matching further into a line that merely contains a colon.
  - Resolve the git repository root once (via `git -C $BucketDir rev-parse
    --show-toplevel`) and run every `git` command against it explicitly
    (`git -C $RepoRoot ...`). Previously all `git pull`/`add`/`commit`/`push`
    calls relied on the caller's current working directory already being the
    repository, and would fail or operate on the wrong repository otherwise.

## [0.003] - 2026-11-28

### Fixed

- `bin/Update-AutoupdateManifests.ps1`
  - Restrict each commit to the updated manifest by passing it as a pathspec
    (`git commit -m "..." -- <manifest>`). Previously `git commit` committed the whole
    index, so unrelated staged changes could be bundled into the per-manifest commit.

## [0.002] - 2026-11-28

### Fixed

- `bin/Update-AutoupdateManifests.ps1`
  - Honor the `-Manifests` parameter: only the requested manifest(s) are checked instead of
    always scanning the whole bucket.
  - Honor the `-BucketDir` parameter: `checkver.ps1` is now called directly with
    `-Dir $BucketDir` (and manifests are resolved from it) instead of relying on the
    hard-coded `..\bucket` path in the `bin\checkver.ps1` wrapper.
  - Stop hiding failures with an unconditional `exit 0`. Failed autoupdates, `git add`,
    `git commit` and `git push` now set a failure flag, and the script exits with code `1`.
  - The `git pull` guard (review item 1) was already fixed in `0.001`; no further change
    was needed for this round.

## [0.001] - 2026-11-28

### Fixed

- `bin/Update-AutoupdateManifests.ps1`
  - Pin the autoupdate to the version returned by the initial check by calling
    `checkver.ps1 <app> -Update -Version <version>`. This removes the redundant second
    network request and prevents the committed version from drifting away from the version
    that triggered the update.
  - Manifests whose `autoupdate` block references `$match*` variables (for example
    `$matchTag` or `$matchCodename`) are still re-checked with a full
    `checkver.ps1 <app> -Update`, because those variables are only populated by a full check.
  - Read the version back from the updated manifest before committing, so the commit message
    always matches what was actually written to the file.
  - Use `git pull --ff-only` and abort the run when it fails, instead of a plain `git pull`
    that could create merge commits or leave the repository in a conflicted state.
  - Fix the `git pull` guard: `-not $GITPULLED | Out-Null` always evaluated to `$false`, so
    the pull never ran. The pull now executes once before the first update.
