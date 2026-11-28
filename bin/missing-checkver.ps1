# No param block: positional arguments are parsed manually so that a manifest name,
# a name with '.json', and a file path all work regardless of the current directory.
$bucketDir = "$PSScriptRoot\..\bucket"
$appArgs = @()

FOR ( $i = 0; $i -lt $args.Count; $i++ ) {
    IF ( $args[$i] -in @('-BucketDir', '-BD') ) {
        IF ( $i + 1 -lt $args.Count ) { $bucketDir = $args[++$i] }
    } ELSEIF ( $args[$i] -like '-BucketDir=*' -or $args[$i] -like '-BD=*' ) {
        $bucketDir = $args[$i].Substring( $args[$i].IndexOf('=') + 1 )
    } ELSE {
        $appArgs += $args[$i]
    }
}

if (-not $env:SCOOP_HOME) { $env:SCOOP_HOME = Convert-Path (scoop prefix scoop) }
$missing_checkver = "$env:SCOOP_HOME/bin/missing-checkver.ps1"

$app = '*'
$rest = @()
$seenApp = $False
FOREACH ( $arg in $appArgs ) {
    IF ( -not $seenApp -and -not $arg.StartsWith('-') ) {
        $app = $arg
        $seenApp = $True
    } ELSE {
        $rest += $arg
    }
}

IF ( $app -ne '*' ) {
    IF ( Test-Path -LiteralPath $app -PathType Leaf ) {
        # Scoop's missing-checkver only takes a name + directory, so split the path
        $resolved = (Resolve-Path -LiteralPath $app).Path
        $bucketDir = Split-Path -Parent $resolved
        $app = [IO.Path]::GetFileNameWithoutExtension($resolved)
    } ELSEIF ( $app.EndsWith('.json') ) {
        # Scoop appends '.json' itself -> avoid 'name.json.json'
        $app = [IO.Path]::GetFileNameWithoutExtension($app)
    }
}

& $missing_checkver -App $app -Dir $bucketDir @rest
