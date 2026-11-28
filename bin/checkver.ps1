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
$checkver = "$env:SCOOP_HOME/bin/checkver.ps1"

# First non-switch token is the app; forward every other argument verbatim.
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
        # real path (relative or absolute): Scoop handles paths itself, so omit -Dir
        & $checkver -App (Resolve-Path -LiteralPath $app).Path @rest
        RETURN
    }
    IF ( $app.EndsWith('.json') ) {
        # Scoop appends '.json' itself -> avoid 'name.json.json'
        $app = [IO.Path]::GetFileNameWithoutExtension($app)
    }
}

& $checkver -App $app -Dir $bucketDir @rest
