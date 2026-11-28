# No param block: positional arguments are parsed manually so that a manifest name,
# a name with '.json', and a file path all work regardless of the current directory.
$bucketDir = "$PSScriptRoot\..\bucket"
$upstream = "<username>/<bucketname>:main"
$appArgs = @()

FOR ( $i = 0; $i -lt $args.Count; $i++ ) {
    IF ( $args[$i] -in @('-Upstream', '-u') ) {
        IF ( $i + 1 -lt $args.Count ) { $upstream = $args[++$i] }
    } ELSEIF ( $args[$i] -like '-Upstream=*' -or $args[$i] -like '-u=*' ) {
        $upstream = $args[$i].Substring( $args[$i].IndexOf('=') + 1 )
    } ELSEIF ( $args[$i] -in @('-BucketDir', '-BD') ) {
        IF ( $i + 1 -lt $args.Count ) { $bucketDir = $args[++$i] }
    } ELSEIF ( $args[$i] -like '-BucketDir=*' -or $args[$i] -like '-BD=*' ) {
        $bucketDir = $args[$i].Substring( $args[$i].IndexOf('=') + 1 )
    } ELSE {
        $appArgs += $args[$i]
    }
}

if (-not $env:SCOOP_HOME) { $env:SCOOP_HOME = Convert-Path (scoop prefix scoop) }
$autopr = "$env:SCOOP_HOME/bin/auto-pr.ps1"

$tokens = @()
$rest = @()
FOREACH ( $arg in $appArgs ) {
    IF ( $arg.StartsWith('-') ) { $rest += $arg } ELSE { $tokens += $arg }
}

$app = '*'
IF ( $tokens.Count -gt 0 ) {
    # Legacy form: a first positional '<user>/<repo>:<branch>' was the upstream
    IF ( $tokens[0] -match '^(.*)\/(.*):(.*)$' -and -not (Test-Path -LiteralPath $tokens[0] -PathType Leaf) ) {
        $upstream = $tokens[0]
        $tokens = @( $tokens | Select-Object -Skip 1 )
    }
    IF ( $tokens.Count -gt 0 ) { $app = $tokens[0] }
}

IF ( $app -ne '*' ) {
    IF ( Test-Path -LiteralPath $app -PathType Leaf ) {
        # Scoop's auto-pr handles paths itself, so omit -Dir
        & $autopr -Upstream $upstream -App (Resolve-Path -LiteralPath $app).Path @rest
        RETURN
    }
    IF ( $app.EndsWith('.json') ) {
        # Scoop appends '.json' itself -> avoid 'name.json.json'
        $app = [IO.Path]::GetFileNameWithoutExtension($app)
    }
}

& $autopr -Upstream $upstream -App $app -Dir $bucketDir @rest
