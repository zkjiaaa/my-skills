[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$PromptFile,

    [Parameter(Mandatory = $true)]
    [string]$OutFile,

    [string]$WorkDir = (Get-Location).Path,

    [ValidateSet('read-only', 'workspace-write', 'danger-full-access')]
    [string]$Sandbox = 'read-only',

    [string]$Model,

    [string]$Effort,

    [string[]]$Config,

    [string[]]$AddDir,

    [string[]]$Image,

    [string]$OutputSchema,

    [string]$LogFile,

    [string]$StdoutLog,

    [switch]$Json,

    [switch]$PersistSession,

    [switch]$RequireGitRepo,

    [string[]]$ExtraArgs,

    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

function Format-WinArg {
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value)
    if ($Value.Length -eq 0) { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    $escaped = [regex]::Replace($Value, '(\\*)"', '$1$1\"')
    $escaped = [regex]::Replace($escaped, '(\\+)$', '$1$1')
    return '"' + $escaped + '"'
}

function Resolve-PsPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Ensure-ParentDir {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    $parent = [System.IO.Path]::GetDirectoryName($FilePath)
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
}

if (-not (Test-Path -LiteralPath $PromptFile -PathType Leaf)) {
    throw "PromptFile not found: $PromptFile"
}
$promptFull = (Resolve-Path -LiteralPath $PromptFile).Path
if ((Get-Item -LiteralPath $promptFull).Length -eq 0) {
    throw "PromptFile is empty: $promptFull"
}

if (-not (Test-Path -LiteralPath $WorkDir -PathType Container)) {
    throw "WorkDir not found: $WorkDir"
}
$workDirFull = (Resolve-Path -LiteralPath $WorkDir).Path

$outFull = Resolve-PsPath $OutFile
$outDir = [System.IO.Path]::GetDirectoryName($outFull)
$outStem = [System.IO.Path]::GetFileNameWithoutExtension($outFull)

$stderrFull = if ($LogFile) {
    Resolve-PsPath $LogFile
} else {
    Join-Path $outDir ($outStem + '.stderr.log')
}
$stdoutFull = if ($StdoutLog) {
    Resolve-PsPath $StdoutLog
} else {
    Join-Path $outDir ($outStem + '.stdout.log')
}

if ($stderrFull -ieq $stdoutFull) {
    throw "LogFile and StdoutLog must be different paths: $stderrFull"
}

$codexCmd = Get-Command codex -ErrorAction SilentlyContinue
$codexExe = if ($codexCmd) {
    $codexCmd.Source
} else {
    Join-Path $env:LOCALAPPDATA 'Programs\OpenAI\Codex\bin\codex.exe'
}
if (-not (Test-Path -LiteralPath $codexExe -PathType Leaf)) {
    throw "codex executable not found in PATH or $codexExe"
}

$argsList = New-Object System.Collections.Generic.List[string]
$argsList.Add('exec')
$argsList.Add('--sandbox')
$argsList.Add($Sandbox)
$argsList.Add('--color')
$argsList.Add('never')
$argsList.Add('-C')
$argsList.Add($workDirFull)
$argsList.Add('-o')
$argsList.Add($outFull)

if (-not $PersistSession) { $argsList.Add('--ephemeral') }
if (-not $RequireGitRepo) { $argsList.Add('--skip-git-repo-check') }
if ($Json) { $argsList.Add('--json') }

$effectiveModel = if ($PSBoundParameters.ContainsKey('Model')) {
    $Model
} elseif ($Sandbox -eq 'read-only') {
    'gpt-6.3-astra'
} else {
    'gpt-6.1-sol'
}

if ($effectiveModel) {
    $argsList.Add('-m')
    $argsList.Add($effectiveModel)
}
if ($Effort) {
    $argsList.Add('-c')
    $argsList.Add(('model_reasoning_effort="{0}"' -f $Effort))
}
foreach ($kv in @($Config)) {
    if ($kv) {
        $argsList.Add('-c')
        $argsList.Add($kv)
    }
}
foreach ($dir in @($AddDir)) {
    if ($dir) {
        $argsList.Add('--add-dir')
        $argsList.Add((Resolve-PsPath $dir))
    }
}
foreach ($img in @($Image)) {
    if ($img) {
        if (-not (Test-Path -LiteralPath $img -PathType Leaf)) {
            throw "Image file not found: $img"
        }
        $argsList.Add('-i')
        $argsList.Add((Resolve-Path -LiteralPath $img).Path)
    }
}
if ($OutputSchema) {
    if (-not (Test-Path -LiteralPath $OutputSchema -PathType Leaf)) {
        throw "OutputSchema not found: $OutputSchema"
    }
    $argsList.Add('--output-schema')
    $argsList.Add((Resolve-Path -LiteralPath $OutputSchema).Path)
}
foreach ($extra in @($ExtraArgs)) {
    if ($null -ne $extra -and $extra -ne '') {
        $argsList.Add($extra)
    }
}
$argsList.Add('-')

$argString = ($argsList | ForEach-Object { Format-WinArg $_ }) -join ' '
$modelLabel = if ($effectiveModel) { $effectiveModel } else { '<config.toml>' }

if ($DryRun) {
    Write-Output "DRY_RUN: true"
    Write-Output "CODEX_EXE: $codexExe"
    Write-Output "MODEL: $modelLabel"
    Write-Output "PROMPT_FILE: $promptFull"
    Write-Output "OUT_FILE: $outFull"
    Write-Output "STDOUT_LOG: $stdoutFull"
    Write-Output "STDERR_LOG: $stderrFull"
    Write-Output "ARGS: $argString"
    exit 0
}

Ensure-ParentDir $outFull
Ensure-ParentDir $stdoutFull
Ensure-ParentDir $stderrFull

if (Test-Path -LiteralPath $outFull -PathType Leaf) {
    Remove-Item -LiteralPath $outFull -Force
}

$stdinFile = $promptFull
$tempPrompt = $null
try {
    $rawBytes = [System.IO.File]::ReadAllBytes($promptFull)
    if ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) {
        $tempPrompt = [System.IO.Path]::GetTempFileName()
        $body = New-Object byte[] ($rawBytes.Length - 3)
        [System.Array]::Copy($rawBytes, 3, $body, 0, $body.Length)
        [System.IO.File]::WriteAllBytes($tempPrompt, $body)
        $stdinFile = $tempPrompt
    }

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $proc = Start-Process -FilePath $codexExe `
        -ArgumentList $argString `
        -WorkingDirectory $workDirFull `
        -RedirectStandardInput $stdinFile `
        -RedirectStandardOutput $stdoutFull `
        -RedirectStandardError $stderrFull `
        -NoNewWindow `
        -Wait `
        -PassThru
    $sw.Stop()

    $outBytes = if (Test-Path -LiteralPath $outFull -PathType Leaf) {
        (Get-Item -LiteralPath $outFull).Length
    } else {
        -1
    }

    Write-Output ("exit_code={0} elapsed_sec={1:N1} sandbox={2} model={3} out_bytes={4}" -f $proc.ExitCode, $sw.Elapsed.TotalSeconds, $Sandbox, $modelLabel, $outBytes)
    Write-Output "out_file=$outFull"
    Write-Output "stdout_log=$stdoutFull"
    Write-Output "stderr_log=$stderrFull"

    if ($proc.ExitCode -ne 0 -and (Test-Path -LiteralPath $stderrFull -PathType Leaf)) {
        $tail = Get-Content -LiteralPath $stderrFull -Encoding UTF8 -Tail 20 -ErrorAction SilentlyContinue
        if ($tail) {
            Write-Output '--- stderr tail (last 20 lines) ---'
            $tail | ForEach-Object { Write-Output $_ }
        }
    }

    exit $proc.ExitCode
} finally {
    if ($tempPrompt -and (Test-Path -LiteralPath $tempPrompt -PathType Leaf)) {
        Remove-Item -LiteralPath $tempPrompt -Force -ErrorAction SilentlyContinue
    }
}
