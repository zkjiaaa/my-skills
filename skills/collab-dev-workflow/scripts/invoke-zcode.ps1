[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$PromptFile,

    [Parameter(Mandatory = $true)]
    [string]$OutFile,

    [string]$WorkDir = (Get-Location).Path,

    [ValidateSet('workspace-write', 'read-only', 'danger-full-access')]
    [string]$Sandbox = 'workspace-write',

    [ValidateSet('', 'build', 'edit', 'plan', 'yolo', 'guarded')]
    [string]$Mode = '',

    [string[]]$Attach,

    [string[]]$DisallowedTools,

    [switch]$NoBash,

    [string]$Resume = '',

    [switch]$Continue,

    [string]$Target = '',

    [string]$Locale = '',

    [string]$ZCodeEntry = '',

    [string]$BuiltinProviderConfig = '',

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

function Resolve-NodeExe {
    $nodeCmd = Get-Command node.exe -ErrorAction SilentlyContinue
    if (-not $nodeCmd) { $nodeCmd = Get-Command node -ErrorAction SilentlyContinue }
    if (-not $nodeCmd) {
        throw 'node executable not found in PATH (required to launch zcode.cjs)'
    }
    return $nodeCmd.Source
}

function Find-ZCodeBundledCjs {
    $candidates = New-Object System.Collections.Generic.List[string]

    foreach ($root in @(
        'E:\zcode',
        'D:\zcode',
        'C:\zcode',
        (Join-Path $env:LOCALAPPDATA 'Programs\ZCode'),
        (Join-Path $env:LOCALAPPDATA 'ZCode'),
        'C:\Program Files\ZCode',
        'D:\Program Files\ZCode'
    )) {
        if ($root) {
            $candidates.Add((Join-Path $root 'resources\glm\zcode.cjs'))
        }
    }

    try {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($dir in @(
            (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
            (Join-Path $env:USERPROFILE 'Desktop'),
            'C:\ProgramData\Microsoft\Windows\Start Menu\Programs'
        )) {
            if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
            $links = Get-ChildItem -LiteralPath $dir -Recurse -Filter '*ZCode*.lnk' -ErrorAction SilentlyContinue
            foreach ($lnk in @($links)) {
                $targetPath = $shell.CreateShortcut($lnk.FullName).TargetPath
                if ($targetPath -and (Test-Path -LiteralPath $targetPath -PathType Leaf)) {
                    $appDir = [System.IO.Path]::GetDirectoryName($targetPath)
                    $candidates.Add((Join-Path $appDir 'resources\glm\zcode.cjs'))
                }
            }
        }
    } catch {
        # Best-effort shortcut lookup only.
    }

    foreach ($cand in $candidates) {
        if ($cand -and (Test-Path -LiteralPath $cand -PathType Leaf)) {
            return (Resolve-Path -LiteralPath $cand).Path
        }
    }
    return $null
}

function Resolve-ZCodeLauncher {
    param([string]$ExplicitEntry, [string]$ExplicitProviderConfig)

    $entry = $ExplicitEntry
    if (-not $entry -and $env:ZCODE_CLI_ENTRY) {
        $entry = $env:ZCODE_CLI_ENTRY
    }

    $providerConfig = $ExplicitProviderConfig
    if (-not $providerConfig -and $env:ZCODE_BUILTIN_PROVIDER_CONFIG_FILE) {
        $providerConfig = $env:ZCODE_BUILTIN_PROVIDER_CONFIG_FILE
    }

    if ($entry) {
        $entryFull = Resolve-PsPath $entry
        if (-not (Test-Path -LiteralPath $entryFull -PathType Leaf)) {
            throw "ZCodeEntry not found: $entryFull"
        }
        if ($entryFull -match '\.(cjs|mjs|js)$') {
            $nodeExe = Resolve-NodeExe
            if (-not $providerConfig) {
                $glmDir = [System.IO.Path]::GetDirectoryName($entryFull)
                $resDir = [System.IO.Path]::GetDirectoryName($glmDir)
                $guess = Join-Path $resDir 'config\provider\zcode-builtin.json'
                if (Test-Path -LiteralPath $guess -PathType Leaf) {
                    $providerConfig = (Resolve-Path -LiteralPath $guess).Path
                }
            }
            return [pscustomobject]@{
                FilePath              = $nodeExe
                PrefixArgs            = @($entryFull)
                BuiltinProviderConfig = $providerConfig
                ResolvedEntry         = $entryFull
            }
        }
        return [pscustomobject]@{
            FilePath              = $entryFull
            PrefixArgs            = @()
            BuiltinProviderConfig = $providerConfig
            ResolvedEntry         = $entryFull
        }
    }

    foreach ($cmdName in @('zcode.exe', 'zcode.cmd')) {
        $cmd = Get-Command $cmdName -ErrorAction SilentlyContinue
        if ($cmd -and (Test-Path -LiteralPath $cmd.Source -PathType Leaf)) {
            return [pscustomobject]@{
                FilePath              = $cmd.Source
                PrefixArgs            = @()
                BuiltinProviderConfig = $providerConfig
                ResolvedEntry         = $cmd.Source
            }
        }
    }

    $cjs = Find-ZCodeBundledCjs
    if (-not $cjs) {
        throw 'zcode CLI not found in PATH or bundled desktop installation (expected resources\glm\zcode.cjs). Pass -ZCodeEntry or set ZCODE_CLI_ENTRY.'
    }

    $nodeExe = Resolve-NodeExe
    if (-not $providerConfig) {
        $glmDir = [System.IO.Path]::GetDirectoryName($cjs)
        $resDir = [System.IO.Path]::GetDirectoryName($glmDir)
        $guess = Join-Path $resDir 'config\provider\zcode-builtin.json'
        if (Test-Path -LiteralPath $guess -PathType Leaf) {
            $providerConfig = (Resolve-Path -LiteralPath $guess).Path
        }
    }

    return [pscustomobject]@{
        FilePath              = $nodeExe
        PrefixArgs            = @($cjs)
        BuiltinProviderConfig = $providerConfig
        ResolvedEntry         = $cjs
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

$launcher = Resolve-ZCodeLauncher -ExplicitEntry $ZCodeEntry -ExplicitProviderConfig $BuiltinProviderConfig

$effectiveMode = if ($Mode) {
    $Mode
} elseif ($Sandbox -eq 'read-only') {
    'plan'
} else {
    'yolo'
}

$effectiveDisallowed = New-Object System.Collections.Generic.List[string]
if ($Sandbox -eq 'read-only') {
    foreach ($tool in @('Edit', 'Write', 'MultiEdit', 'Bash')) {
        $effectiveDisallowed.Add($tool)
    }
}
if ($NoBash -and -not $effectiveDisallowed.Contains('Bash')) {
    $effectiveDisallowed.Add('Bash')
}
foreach ($tool in @($DisallowedTools)) {
    if ($tool -and -not $effectiveDisallowed.Contains($tool)) {
        $effectiveDisallowed.Add($tool)
    }
}

$tempPrompt = $null
try {
    $attachPromptPath = $promptFull
    $rawBytes = [System.IO.File]::ReadAllBytes($promptFull)
    if ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) {
        $tempPrompt = Join-Path ([System.IO.Path]::GetTempPath()) ("zcode-prompt-" + [System.Guid]::NewGuid().ToString('N') + '.md')
        $body = New-Object byte[] ($rawBytes.Length - 3)
        [System.Array]::Copy($rawBytes, 3, $body, 0, $body.Length)
        [System.IO.File]::WriteAllBytes($tempPrompt, $body)
        $attachPromptPath = $tempPrompt
    }

    $argsList = New-Object System.Collections.Generic.List[string]
    foreach ($prefixArg in $launcher.PrefixArgs) {
        $argsList.Add($prefixArg)
    }

    $argsList.Add('--cwd')
    $argsList.Add($workDirFull)
    $argsList.Add('--mode')
    $argsList.Add($effectiveMode)
    $argsList.Add('--no-color')
    $argsList.Add('--json')

    if ($Locale) {
        $argsList.Add('--locale')
        $argsList.Add($Locale)
    }
    if ($Resume) {
        $argsList.Add('--resume')
        $argsList.Add($Resume)
    } elseif ($Continue) {
        $argsList.Add('--continue')
    }

    if ($effectiveDisallowed.Count -gt 0) {
        $argsList.Add('--disallowed-tools')
        $argsList.Add(($effectiveDisallowed -join ','))
    }

    $argsList.Add('--attach')
    $argsList.Add($attachPromptPath)

    foreach ($extraAttach in @($Attach)) {
        if ($extraAttach) {
            if (-not (Test-Path -LiteralPath $extraAttach -PathType Leaf)) {
                throw "Attach file not found: $extraAttach"
            }
            $argsList.Add('--attach')
            $argsList.Add((Resolve-Path -LiteralPath $extraAttach).Path)
        }
    }

    foreach ($extra in @($ExtraArgs)) {
        if ($null -ne $extra -and $extra -ne '') {
            $argsList.Add($extra)
        }
    }

    if ($Target) {
        $argsList.Add('--target')
        $argsList.Add($Target)
    } else {
        $argsList.Add('--prompt')
        $argsList.Add('请严格按照首个附件中的完整任务提示词执行，遵守所有文件白名单、禁改项与输出要求；完成后直接输出简洁执行报告。')
    }

    $argString = ($argsList | ForEach-Object { Format-WinArg $_ }) -join ' '

    if ($DryRun) {
        Write-Output "DRY_RUN: true"
        Write-Output "LAUNCHER: $($launcher.FilePath)"
        Write-Output "RESOLVED_ENTRY: $($launcher.ResolvedEntry)"
        Write-Output "BUILTIN_PROVIDER_CONFIG: $($launcher.BuiltinProviderConfig)"
        Write-Output "WORKDIR: $workDirFull"
        Write-Output "SANDBOX: $Sandbox"
        Write-Output "MODE: $effectiveMode"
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

    $hadPrevProviderEnv = Test-Path Env:ZCODE_BUILTIN_PROVIDER_CONFIG_FILE
    $prevProviderEnv = if ($hadPrevProviderEnv) { $env:ZCODE_BUILTIN_PROVIDER_CONFIG_FILE } else { $null }
    try {
        if ($launcher.BuiltinProviderConfig) {
            $env:ZCODE_BUILTIN_PROVIDER_CONFIG_FILE = $launcher.BuiltinProviderConfig
        }

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $proc = Start-Process -FilePath $launcher.FilePath `
            -ArgumentList $argString `
            -WorkingDirectory $workDirFull `
            -RedirectStandardOutput $stdoutFull `
            -RedirectStandardError $stderrFull `
            -NoNewWindow `
            -Wait `
            -PassThru
        $sw.Stop()
    } finally {
        if ($hadPrevProviderEnv) {
            $env:ZCODE_BUILTIN_PROVIDER_CONFIG_FILE = $prevProviderEnv
        } else {
            Remove-Item Env:ZCODE_BUILTIN_PROVIDER_CONFIG_FILE -ErrorAction SilentlyContinue
        }
    }

    $rawStdout = if (Test-Path -LiteralPath $stdoutFull -PathType Leaf) {
        [System.IO.File]::ReadAllText($stdoutFull, $utf8NoBom)
    } else {
        ''
    }

    $finalText = ''
    $sessionId = ''
    $totalTokens = -1
    $projStatus = ''
    $isError = $false

    if ($Json) {
        $finalText = $rawStdout
    } elseif ($rawStdout.Trim().Length -gt 0) {
        try {
            $parsed = $rawStdout | ConvertFrom-Json
            if ($parsed.PSObject.Properties['sessionId'] -and $parsed.sessionId) {
                $sessionId = [string]$parsed.sessionId
            }
            if ($parsed.PSObject.Properties['usage'] -and $parsed.usage -and $parsed.usage.PSObject.Properties['totalTokens']) {
                $totalTokens = [int]$parsed.usage.totalTokens
            }
            if ($parsed.PSObject.Properties['projection'] -and $parsed.projection -and $parsed.projection.PSObject.Properties['status']) {
                $projStatus = [string]$parsed.projection.status
                if ($projStatus -eq 'error' -or $projStatus -eq 'failed') {
                    $isError = $true
                }
            }
            if ($parsed.PSObject.Properties['error'] -and $parsed.error) {
                $isError = $true
            }
            if ($parsed.PSObject.Properties['response'] -and $null -ne $parsed.response) {
                $finalText = [string]$parsed.response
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

    $sessionLabel = if ($sessionId) { $sessionId } else { 'none' }
    Write-Output ("exit_code={0} elapsed_sec={1:N1} sandbox={2} mode={3} session_id={4} total_tokens={5} out_bytes={6}" -f $effectiveExit, $sw.Elapsed.TotalSeconds, $Sandbox, $effectiveMode, $sessionLabel, $totalTokens, $outBytes)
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
