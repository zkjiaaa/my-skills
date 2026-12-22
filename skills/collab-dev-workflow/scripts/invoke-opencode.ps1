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

    [string]$Agent = '',

    [string[]]$Attach,

    [string[]]$DeniedBash,

    [switch]$NoBash,

    [string]$Session = '',

    [switch]$Continue,

    [switch]$PersistSession,

    [switch]$UseService,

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

function Resolve-OpenCodeLauncher {
    $exeCmd = Get-Command opencode.exe -ErrorAction SilentlyContinue
    if ($exeCmd -and (Test-Path -LiteralPath $exeCmd.Source -PathType Leaf)) {
        return [pscustomobject]@{ FilePath = $exeCmd.Source; PrefixArgs = @() }
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:APPDATA) {
        $candidates.Add((Join-Path $env:APPDATA 'npm\node_modules\@opencode\cli\bin\opencode.exe'))
        $candidates.Add((Join-Path $env:APPDATA 'npm\node_modules\opencode-ai\bin\opencode.exe'))
    }
    if ($env:USERPROFILE) {
        $candidates.Add((Join-Path $env:USERPROFILE '.opencode\bin\opencode.exe'))
    }

    $cmdShim = Get-Command opencode.cmd -ErrorAction SilentlyContinue
    if ($cmdShim -and (Test-Path -LiteralPath $cmdShim.Source -PathType Leaf)) {
        $shimDir = [System.IO.Path]::GetDirectoryName($cmdShim.Source)
        $candidates.Insert(0, (Join-Path $shimDir 'node_modules\@opencode\cli\bin\opencode.exe'))
        $candidates.Insert(1, (Join-Path $shimDir 'node_modules\opencode-ai\bin\opencode.exe'))
    }

    foreach ($cand in $candidates) {
        if ($cand -and (Test-Path -LiteralPath $cand -PathType Leaf)) {
            return [pscustomobject]@{ FilePath = (Resolve-Path -LiteralPath $cand).Path; PrefixArgs = @() }
        }
    }

    if ($cmdShim -and (Test-Path -LiteralPath $cmdShim.Source -PathType Leaf)) {
        return [pscustomobject]@{ FilePath = $cmdShim.Source; PrefixArgs = @() }
    }

    throw 'opencode executable not found in PATH or %APPDATA%\npm\node_modules\@opencode\cli\bin\opencode.exe'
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

$launcher = Resolve-OpenCodeLauncher

$effectiveAgent = if ($Agent) {
    $Agent
} elseif ($Sandbox -eq 'read-only') {
    'plan'
} else {
    'build'
}

$permObj = @{}
if ($Sandbox -eq 'read-only') {
    $permObj['edit'] = 'deny'
    $permObj['write'] = 'deny'
    $permObj['bash'] = 'deny'
} elseif ($Sandbox -eq 'workspace-write') {
    if ($NoBash) {
        $permObj['bash'] = 'deny'
    } else {
        $bashRules = [ordered]@{
            'git add*'          = 'deny'
            'git commit*'       = 'deny'
            'git push*'         = 'deny'
            'git merge*'        = 'deny'
            'git rebase*'       = 'deny'
            'git reset*'        = 'deny'
            'git checkout*'     = 'deny'
            'git switch*'       = 'deny'
            'git branch*'       = 'deny'
            'git worktree*'     = 'deny'
            'npm install*'      = 'deny'
            'pnpm install*'     = 'deny'
            'composer install*' = 'deny'
            'composer update*'  = 'deny'
        }
        foreach ($rule in @($DeniedBash)) {
            if ($rule) {
                $bashRules[$rule] = 'deny'
            }
        }
        $permObj['bash'] = $bashRules
    }
} elseif ($Sandbox -eq 'danger-full-access') {
    if ($NoBash) {
        $permObj['bash'] = 'deny'
    } elseif ($DeniedBash -and @($DeniedBash).Count -gt 0) {
        $bashRules = [ordered]@{}
        foreach ($rule in @($DeniedBash)) {
            if ($rule) {
                $bashRules[$rule] = 'deny'
            }
        }
        if ($bashRules.Count -gt 0) {
            $permObj['bash'] = $bashRules
        }
    }
}

$inlineConfigJson = if ($permObj.Count -gt 0) {
    @{ permission = $permObj } | ConvertTo-Json -Depth 6 -Compress
} else {
    ''
}

$useStandalone = (-not $UseService) -or ($inlineConfigJson.Length -gt 0)

$argsList = New-Object System.Collections.Generic.List[string]
foreach ($prefixArg in $launcher.PrefixArgs) {
    $argsList.Add($prefixArg)
}

if ($useStandalone) {
    $argsList.Add('--standalone')
}

$argsList.Add('run')
$argsList.Add('--format')
$argsList.Add('json')
$argsList.Add('--auto')
$argsList.Add('--agent')
$argsList.Add($effectiveAgent)

if (-not $PersistSession) {
    $argsList.Add('--archived')
}
if ($Model) {
    $argsList.Add('--model')
    $argsList.Add($Model)
}
if ($Session) {
    $argsList.Add('--session')
    $argsList.Add($Session)
} elseif ($Continue) {
    $argsList.Add('--continue')
}
foreach ($file in @($Attach)) {
    if ($file) {
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
            throw "Attach file not found: $file"
        }
        $argsList.Add('--file')
        $argsList.Add((Resolve-Path -LiteralPath $file).Path)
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
    Write-Output "AGENT: $effectiveAgent"
    Write-Output "STANDALONE: $useStandalone"
    Write-Output "PROMPT_FILE: $promptFull"
    Write-Output "OUT_FILE: $outFull"
    Write-Output "STDOUT_LOG: $stdoutFull"
    Write-Output "STDERR_LOG: $stderrFull"
    Write-Output "INLINE_CONFIG: $inlineConfigJson"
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
$hadPrevConfigEnv = Test-Path Env:OPENCODE_CONFIG_CONTENT
$prevConfigEnv = if ($hadPrevConfigEnv) { $env:OPENCODE_CONFIG_CONTENT } else { $null }

try {
    $rawBytes = [System.IO.File]::ReadAllBytes($promptFull)
    if ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) {
        $tempPrompt = [System.IO.Path]::GetTempFileName()
        $body = New-Object byte[] ($rawBytes.Length - 3)
        [System.Array]::Copy($rawBytes, 3, $body, 0, $body.Length)
        [System.IO.File]::WriteAllBytes($tempPrompt, $body)
        $stdinFile = $tempPrompt
    }

    if ($inlineConfigJson.Length -gt 0) {
        $env:OPENCODE_CONFIG_CONTENT = $inlineConfigJson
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
    $sessionId = ''
    $totalInputTokens = 0
    $totalOutputTokens = 0
    $isError = $false
    $errorMsg = ''

    if ($Json) {
        $finalText = $rawStdout
    } elseif ($rawStdout.Trim().Length -gt 0) {
        $msgTexts = [ordered]@{}
        $lastTextFallback = New-Object System.Collections.Generic.List[string]
        $parsedAny = $false

        foreach ($line in ($rawStdout -split "`r?`n")) {
            $trimmed = $line.Trim()
            if (-not $trimmed) { continue }
            if (-not $trimmed.StartsWith('{')) { continue }
            try {
                $ev = $trimmed | ConvertFrom-Json
                $parsedAny = $true
            } catch {
                continue
            }

            if ($ev.PSObject.Properties['sessionID'] -and $ev.sessionID) {
                $sessionId = [string]$ev.sessionID
            }

            $evType = if ($ev.PSObject.Properties['type']) { [string]$ev.type } else { '' }
            if ($evType -eq 'error') {
                $isError = $true
                if ($ev.PSObject.Properties['error'] -and $ev.error) {
                    if ($ev.error -is [string]) {
                        $errorMsg = $ev.error
                    } elseif ($ev.error.PSObject.Properties['message'] -and $ev.error.message) {
                        $errorMsg = [string]$ev.error.message
                    } elseif ($ev.error.PSObject.Properties['data'] -and $ev.error.data -and $ev.error.data.PSObject.Properties['message']) {
                        $errorMsg = [string]$ev.error.data.message
                    } else {
                        $errorMsg = ($ev.error | ConvertTo-Json -Compress)
                    }
                }
            } elseif ($evType -eq 'text' -and $ev.PSObject.Properties['part'] -and $ev.part) {
                $part = $ev.part
                if ($part.PSObject.Properties['text'] -and $null -ne $part.text) {
                    $t = [string]$part.text
                    $mid = if ($part.PSObject.Properties['messageID'] -and $part.messageID) { [string]$part.messageID } else { '' }
                    if ($mid) {
                        if (-not $msgTexts.Contains($mid)) {
                            $msgTexts[$mid] = New-Object System.Collections.Generic.List[string]
                        }
                        $msgTexts[$mid].Add($t)
                    } else {
                        $lastTextFallback.Add($t)
                    }
                }
            } elseif ($evType -eq 'step_finish' -and $ev.PSObject.Properties['part'] -and $ev.part) {
                $part = $ev.part
                if ($part.PSObject.Properties['tokens'] -and $part.tokens) {
                    if ($part.tokens.PSObject.Properties['input'] -and $null -ne $part.tokens.input) {
                        $totalInputTokens += [int]$part.tokens.input
                    }
                    if ($part.tokens.PSObject.Properties['output'] -and $null -ne $part.tokens.output) {
                        $totalOutputTokens += [int]$part.tokens.output
                    }
                }
            }
        }

        if ($msgTexts.Count -gt 0) {
            $keys = @($msgTexts.Keys)
            for ($i = $keys.Count - 1; $i -ge 0; $i--) {
                $candidate = ($msgTexts[$keys[$i]] -join '')
                if ($candidate.Trim().Length -gt 0) {
                    $finalText = $candidate
                    break
                }
            }
        } elseif ($lastTextFallback.Count -gt 0) {
            $finalText = ($lastTextFallback -join '')
        } elseif (-not $parsedAny) {
            $finalText = $rawStdout
        } elseif ($errorMsg) {
            $finalText = "ERROR: $errorMsg"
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

    $modelLabel = if ($Model) { $Model } else { 'default' }
    $sessionLabel = if ($sessionId) { $sessionId } else { 'none' }
    Write-Output ("exit_code={0} elapsed_sec={1:N1} sandbox={2} agent={3} model={4} session_id={5} in_tokens={6} out_tokens={7} is_error={8} out_bytes={9}" -f $effectiveExit, $sw.Elapsed.TotalSeconds, $Sandbox, $effectiveAgent, $modelLabel, $sessionLabel, $totalInputTokens, $totalOutputTokens, $isError, $outBytes)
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
    if ($hadPrevConfigEnv) {
        $env:OPENCODE_CONFIG_CONTENT = $prevConfigEnv
    } else {
        Remove-Item Env:OPENCODE_CONFIG_CONTENT -ErrorAction SilentlyContinue
    }
    if ($tempPrompt -and (Test-Path -LiteralPath $tempPrompt -PathType Leaf)) {
        Remove-Item -LiteralPath $tempPrompt -Force -ErrorAction SilentlyContinue
    }
}
