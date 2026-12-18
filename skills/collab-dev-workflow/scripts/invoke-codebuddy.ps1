[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$PromptFile,

    [Parameter(Mandatory = $true)]
    [string]$OutFile,

    [string]$WorkDir = (Get-Location).Path,

    [ValidateSet('workspace-write', 'read-only', 'danger-full-access')]
    [string]$Sandbox = 'workspace-write',

    [string]$Model = '',

    [string]$Effort = 'high',

    [int]$MaxTurns = 0,

    [string[]]$AddDir,

    [string[]]$DisallowedTools,

    [switch]$KeepMcp,

    [switch]$PersistSession,

    [switch]$Json,

    [string]$LogFile,

    [string]$StdoutLog,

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

function Resolve-CodeBuddyLauncher {
    $exeCmd = Get-Command codebuddy.exe -ErrorAction SilentlyContinue
    if ($exeCmd -and (Test-Path -LiteralPath $exeCmd.Source -PathType Leaf)) {
        return [pscustomobject]@{ FilePath = $exeCmd.Source; PrefixArgs = @() }
    }

    $cmdShim = Get-Command codebuddy.cmd -ErrorAction SilentlyContinue
    $shimPath = if ($cmdShim) {
        $cmdShim.Source
    } else {
        Join-Path $env:APPDATA 'npm\codebuddy.cmd'
    }
    if (-not (Test-Path -LiteralPath $shimPath -PathType Leaf)) {
        throw "codebuddy executable not found in PATH or $shimPath"
    }

    $shimDir = [System.IO.Path]::GetDirectoryName($shimPath)
    $jsEntry = Join-Path $shimDir 'node_modules\@tencent-ai\codebuddy-code\bin\codebuddy'
    if (Test-Path -LiteralPath $jsEntry -PathType Leaf) {
        $localNode = Join-Path $shimDir 'node.exe'
        $nodeExe = if (Test-Path -LiteralPath $localNode -PathType Leaf) {
            $localNode
        } else {
            $nodeCmd = Get-Command node.exe -ErrorAction SilentlyContinue
            if (-not $nodeCmd) { $nodeCmd = Get-Command node -ErrorAction SilentlyContinue }
            if (-not $nodeCmd) { throw "node executable not found for codebuddy shim: $shimPath" }
            $nodeCmd.Source
        }
        return [pscustomobject]@{ FilePath = $nodeExe; PrefixArgs = @($jsEntry) }
    }

    return [pscustomobject]@{ FilePath = $shimPath; PrefixArgs = @() }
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

$launcher = Resolve-CodeBuddyLauncher

$argsList = New-Object System.Collections.Generic.List[string]
foreach ($prefixArg in $launcher.PrefixArgs) {
    $argsList.Add($prefixArg)
}

$argsList.Add('-p')
$argsList.Add('--output-format')
$argsList.Add('json')

if (-not $PersistSession) {
    $argsList.Add('--no-session-persistence')
}
if (-not $KeepMcp) {
    $argsList.Add('--strict-mcp-config')
}

$effectiveDisallowed = New-Object System.Collections.Generic.List[string]
if ($Sandbox -eq 'read-only') {
    $argsList.Add('--permission-mode')
    $argsList.Add('plan')
    $argsList.Add('--tools')
    $argsList.Add('Read,Grep,Glob,LS')
} elseif ($Sandbox -eq 'workspace-write') {
    # Headless coding mode: use dontAsk + explicit allowedTools so --disallowedTools hard-blocks git mutations and package installs.
    # (Note: -y / --dangerously-skip-permissions bypasses --disallowedTools in codebuddy 2.191.3.)
    $argsList.Add('--permission-mode')
    $argsList.Add('dontAsk')
    $argsList.Add('--allowedTools')
    foreach ($allowed in @('Read', 'Write', 'Edit', 'MultiEdit', 'Glob', 'Grep', 'LS', 'Bash')) {
        $argsList.Add($allowed)
    }
    foreach ($guard in @(
        'Bash(git add:*)',
        'Bash(git commit:*)',
        'Bash(git push:*)',
        'Bash(git merge:*)',
        'Bash(git rebase:*)',
        'Bash(git reset:*)',
        'Bash(git checkout:*)',
        'Bash(git switch:*)',
        'Bash(git branch:*)',
        'Bash(git worktree:*)',
        'Bash(npm install:*)',
        'Bash(pnpm install:*)',
        'Bash(composer install:*)',
        'Bash(composer update:*)'
    )) {
        $effectiveDisallowed.Add($guard)
    }
} elseif ($Sandbox -eq 'danger-full-access') {
    $argsList.Add('-y')
}

foreach ($tool in @($DisallowedTools)) {
    if ($tool -and -not $effectiveDisallowed.Contains($tool)) {
        $effectiveDisallowed.Add($tool)
    }
}
if ($effectiveDisallowed.Count -gt 0) {
    $argsList.Add('--disallowedTools')
    foreach ($tool in $effectiveDisallowed) {
        $argsList.Add($tool)
    }
}

if ($Model) {
    $argsList.Add('--model')
    $argsList.Add($Model)
}
if ($Effort) {
    $argsList.Add('--effort')
    $argsList.Add($Effort)
}
if ($MaxTurns -gt 0) {
    $argsList.Add('--max-turns')
    $argsList.Add([string]$MaxTurns)
}
foreach ($dir in @($AddDir)) {
    if ($dir) {
        $argsList.Add('--add-dir')
        $argsList.Add((Resolve-PsPath $dir))
    }
}
foreach ($extra in @($ExtraArgs)) {
    if ($null -ne $extra -and $extra -ne '') {
        $argsList.Add($extra)
    }
}

$argString = ($argsList | ForEach-Object { Format-WinArg $_ }) -join ' '

if ($DryRun) {
    Write-Output "DRY_RUN: true"
    Write-Output "LAUNCHER: $($launcher.FilePath)"
    Write-Output "WORKDIR: $workDirFull"
    Write-Output "SANDBOX: $Sandbox"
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
    $proc = Start-Process -FilePath $launcher.FilePath `
        -ArgumentList $argString `
        -WorkingDirectory $workDirFull `
        -RedirectStandardInput $stdinFile `
        -RedirectStandardOutput $stdoutFull `
        -RedirectStandardError $stderrFull `
        -NoNewWindow `
        -Wait `
        -PassThru
    $sw.Stop()

    $rawStdout = if (Test-Path -LiteralPath $stdoutFull -PathType Leaf) {
        [System.IO.File]::ReadAllText($stdoutFull, $utf8NoBom)
    } else {
        ''
    }

    $finalText = ''
    $detectedModel = ''
    $isError = $false
    $denialsCount = 0

    if ($Json) {
        $finalText = $rawStdout
    } elseif ($rawStdout.Trim().Length -gt 0) {
        try {
            $parsed = $rawStdout | ConvertFrom-Json
            $items = if ($parsed -is [System.Array]) { $parsed } else { @($parsed) }
            $resultObj = $null
            $lastAssistantText = ''
            foreach ($item in $items) {
                if ($null -eq $item) { continue }
                if ($item.PSObject.Properties['providerData'] -and $item.providerData -and $item.providerData.PSObject.Properties['model'] -and $item.providerData.model) {
                    $detectedModel = [string]$item.providerData.model
                }
                if ($item.PSObject.Properties['type'] -and $item.type -eq 'result') {
                    $resultObj = $item
                }
                if ($item.PSObject.Properties['type'] -and $item.type -eq 'message' -and $item.PSObject.Properties['role'] -and $item.role -eq 'assistant' -and $item.PSObject.Properties['content']) {
                    $parts = @()
                    foreach ($c in @($item.content)) {
                        if ($c -and $c.PSObject.Properties['text'] -and $c.text) {
                            $parts += [string]$c.text
                        }
                    }
                    if ($parts.Count -gt 0) {
                        $lastAssistantText = ($parts -join "`n")
                    }
                }
            }
            if ($resultObj) {
                if ($resultObj.PSObject.Properties['is_error'] -and $resultObj.is_error -eq $true) {
                    $isError = $true
                }
                if ($resultObj.PSObject.Properties['permission_denials'] -and $resultObj.permission_denials) {
                    $denialsCount = @($resultObj.permission_denials).Count
                }
                if ($resultObj.PSObject.Properties['result'] -and $null -ne $resultObj.result) {
                    $finalText = [string]$resultObj.result
                } elseif ($lastAssistantText) {
                    $finalText = $lastAssistantText
                }
            } elseif ($lastAssistantText) {
                $finalText = $lastAssistantText
            } else {
                $finalText = $rawStdout
            }
        } catch {
            $finalText = $rawStdout
        }
    }

    if ($finalText.Length -gt 0) {
        [System.IO.File]::WriteAllText($outFull, $finalText, $utf8NoBom)
    }

    $outBytes = if (Test-Path -LiteralPath $outFull -PathType Leaf) {
        (Get-Item -LiteralPath $outFull).Length
    } else {
        -1
    }

    $effectiveExit = if ($proc.ExitCode -ne 0) {
        $proc.ExitCode
    } elseif ($isError) {
        1
    } else {
        0
    }

    $modelLabel = if ($detectedModel) { $detectedModel } elseif ($Model) { $Model } else { 'default' }
    Write-Output ("exit_code={0} elapsed_sec={1:N1} sandbox={2} model={3} is_error={4} permission_denials={5} out_bytes={6}" -f $effectiveExit, $sw.Elapsed.TotalSeconds, $Sandbox, $modelLabel, $isError, $denialsCount, $outBytes)
    Write-Output "out_file=$outFull"
    Write-Output "stdout_log=$stdoutFull"
    Write-Output "stderr_log=$stderrFull"

    if ($effectiveExit -ne 0 -and (Test-Path -LiteralPath $stderrFull -PathType Leaf)) {
        $tail = Get-Content -LiteralPath $stderrFull -Encoding UTF8 -Tail 20 -ErrorAction SilentlyContinue
        if ($tail) {
            Write-Output '--- stderr tail (last 20 lines) ---'
            $tail | ForEach-Object { Write-Output $_ }
        }
    }

    exit $effectiveExit
} finally {
    if ($tempPrompt -and (Test-Path -LiteralPath $tempPrompt -PathType Leaf)) {
        Remove-Item -LiteralPath $tempPrompt -Force -ErrorAction SilentlyContinue
    }
}
