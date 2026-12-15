<#
.SYNOPSIS
Sync skills defined in skills.manifest.json to target agent directories.
- For Antigravity (`gemini`): manages `~/.gemini/config/skills.json` (`entries` + `include_only`)
  pointing directly to this repo's `skills/` directory, because Antigravity does not follow
  Windows Directory Junctions inside `~/.gemini/config/skills/`. Any duplicate/stale entry
  under `~/.gemini/config/skills/<name>` is cleaned up (real directories are backed up first).
- For other targets (e.g., `codex`, `agents`): creates Windows Directory Junctions.

.EXAMPLE
.\scripts\sync-skills.ps1 -Status
.\scripts\sync-skills.ps1 -DryRun
.\scripts\sync-skills.ps1
.\scripts\sync-skills.ps1 -Skill codex-collab-workflow
#>
[CmdletBinding()]
param(
    [switch]$Status,
    [switch]$DryRun,
    [string[]]$Skill,
    [string]$BackupRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$RepoSkillsRoot = (Join-Path $RepoRoot "skills")
$RepoSkillsRootForward = $RepoSkillsRoot -replace "\\", "/"
$ManifestPath = Join-Path $RepoRoot "skills.manifest.json"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

if (-not (Test-Path -LiteralPath $ManifestPath)) {
    throw "Manifest not found: $ManifestPath"
}

if ([string]::IsNullOrWhiteSpace($BackupRoot)) {
    $BackupRoot = Join-Path $env:USERPROFILE ".skill-backups"
}

function Expand-UserPath {
    param([string]$InputPath)
    if ($InputPath -eq "~") {
        return $env:USERPROFILE
    }
    if ($InputPath.StartsWith("~/") -or $InputPath.StartsWith("~\")) {
        $rest = $InputPath.Substring(2) -replace "/", "\"
        return Join-Path $env:USERPROFILE $rest
    }
    return [Environment]::ExpandEnvironmentVariables($InputPath)
}

function Normalize-Path {
    param([string]$InputPath)
    return ([System.IO.Path]::GetFullPath($InputPath)).TrimEnd("\")
}

function Normalize-ForwardPath {
    param([string]$InputPath)
    if ([string]::IsNullOrWhiteSpace($InputPath)) { return "" }
    $expanded = Expand-UserPath $InputPath
    if ($expanded -match '^[A-Za-z]:[/\\]' -or $expanded.StartsWith("\\")) {
        return ((Normalize-Path $expanded) -replace "\\", "/").TrimEnd("/")
    }
    return ($expanded -replace "\\", "/").TrimEnd("/")
}

function Get-ReparseTargetPath {
    param([System.IO.FileSystemInfo]$Item)
    if (-not $Item.LinkType) {
        return $null
    }
    $target = $Item.Target
    if ($target -is [System.Array]) {
        if ($target.Length -eq 0) { return $null }
        $target = $target[0]
    }
    if ([string]::IsNullOrWhiteSpace($target)) {
        return $null
    }
    if ($target.StartsWith("\??\")) {
        $target = $target.Substring(4)
    }
    return Normalize-Path $target
}

function Get-PropertyValue {
    param(
        [object]$Object,
        [string]$PropertyName
    )
    if ($null -eq $Object) { return $null }
    $prop = $Object.PSObject.Properties[$PropertyName]
    if ($null -eq $prop) { return $null }
    return $prop.Value
}

$manifestJson = [System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8)
$manifest = $manifestJson | ConvertFrom-Json

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$summary = New-Object System.Collections.Generic.List[object]

# Collect all manifest skills that target gemini (always full set for skills.json include_only)
$allGeminiSkills = New-Object System.Collections.Generic.List[string]
foreach ($entry in $manifest.skills) {
    if ($entry.targets -contains "gemini") {
        $allGeminiSkills.Add([string]$entry.name)
    }
}

$geminiNeedsSync = $false

foreach ($entry in $manifest.skills) {
    if ($Skill -and ($Skill -notcontains $entry.name)) {
        continue
    }

    $srcRel = $entry.path -replace "/", "\"
    $srcPath = Normalize-Path (Join-Path $RepoRoot $srcRel)
    if (-not (Test-Path -LiteralPath $srcPath -PathType Container)) {
        throw "Skill source directory missing for '$($entry.name)': $srcPath"
    }

    foreach ($targetKey in $entry.targets) {
        $targetProp = $manifest.targets.PSObject.Properties[$targetKey]
        if (-not $targetProp) {
            throw "Unknown target '$targetKey' referenced by skill '$($entry.name)'"
        }

        $targetBase = Normalize-Path (Expand-UserPath $targetProp.Value)
        $destPath = Join-Path $targetBase $entry.name
        $action = ""
        $state = ""
        $detail = ""

        if ($targetKey -eq "gemini") {
            $geminiNeedsSync = $true
            if (Test-Path -LiteralPath $destPath) {
                $item = Get-Item -LiteralPath $destPath -Force
                if ($item.LinkType) {
                    $state = "STALE_LINK"
                    $detail = "Remove junction at $destPath (Antigravity uses skills.json)"
                    if ($Status) {
                        $action = "CheckOnly"
                    } elseif ($DryRun) {
                        $action = "WouldRemoveStaleLink"
                    } else {
                        [System.IO.Directory]::Delete($destPath)
                        $state = "SKILLS_JSON"
                        $action = "RemovedStaleLink"
                        $detail = "Managed via skills.json ($RepoSkillsRootForward)"
                    }
                } else {
                    $state = "DUPLICATE_DIR"
                    $backupDir = Join-Path (Join-Path (Join-Path $BackupRoot $timestamp) $targetKey) $entry.name
                    $detail = "Duplicate real dir at $destPath"
                    if ($Status) {
                        $action = "CheckOnly"
                    } elseif ($DryRun) {
                        $action = "WouldBackupAndRemove"
                        $detail = "Backup to $backupDir -> managed via skills.json"
                    } else {
                        $backupParent = Split-Path -Path $backupDir -Parent
                        if (-not (Test-Path -LiteralPath $backupParent)) {
                            New-Item -ItemType Directory -Path $backupParent -Force | Out-Null
                        }
                        Move-Item -LiteralPath $destPath -Destination $backupDir
                        $state = "SKILLS_JSON"
                        $action = "BackedUpAndRemoved"
                        $detail = "Backup: $backupDir"
                    }
                }
            } else {
                $state = "SKILLS_JSON"
                $action = "ViaSkillsJson"
                $detail = "$RepoSkillsRootForward (include_only)"
            }
        } else {
            if (Test-Path -LiteralPath $destPath) {
                $item = Get-Item -LiteralPath $destPath -Force
                if ($item.LinkType) {
                    $existingTarget = Get-ReparseTargetPath $item
                    if ($existingTarget -and ($existingTarget -ieq $srcPath)) {
                        $state = "LINKED"
                        $action = "NoOp"
                        $detail = $existingTarget
                    } else {
                        $state = "LINK_MISMATCH"
                        $detail = "Points to '$existingTarget' (expected '$srcPath')"
                        if ($Status) {
                            $action = "CheckOnly"
                        } elseif ($DryRun) {
                            $action = "WouldRelink"
                        } else {
                            [System.IO.Directory]::Delete($destPath)
                            New-Item -ItemType Junction -Path $destPath -Target $srcPath | Out-Null
                            $state = "LINKED"
                            $action = "Relinked"
                            $detail = $srcPath
                        }
                    }
                } else {
                    $state = "REAL_DIR"
                    $backupDir = Join-Path (Join-Path (Join-Path $BackupRoot $timestamp) $targetKey) $entry.name
                    $detail = "Existing non-link path at $destPath"
                    if ($Status) {
                        $action = "CheckOnly"
                    } elseif ($DryRun) {
                        $action = "WouldBackupAndLink"
                        $detail = "Backup to $backupDir -> Junction to $srcPath"
                    } else {
                        $backupParent = Split-Path -Path $backupDir -Parent
                        if (-not (Test-Path -LiteralPath $backupParent)) {
                            New-Item -ItemType Directory -Path $backupParent -Force | Out-Null
                        }
                        Move-Item -LiteralPath $destPath -Destination $backupDir
                        New-Item -ItemType Junction -Path $destPath -Target $srcPath | Out-Null
                        $state = "LINKED"
                        $action = "BackedUpAndLinked"
                        $detail = "Backup: $backupDir"
                    }
                }
            } else {
                $state = "MISSING"
                $detail = $destPath
                if ($Status) {
                    $action = "CheckOnly"
                } elseif ($DryRun) {
                    $action = "WouldLink"
                    $detail = "Junction to $srcPath"
                } else {
                    if (-not (Test-Path -LiteralPath $targetBase)) {
                        New-Item -ItemType Directory -Path $targetBase -Force | Out-Null
                    }
                    New-Item -ItemType Junction -Path $destPath -Target $srcPath | Out-Null
                    $state = "LINKED"
                    $action = "Linked"
                    $detail = $srcPath
                }
            }
        }

        $summary.Add([PSCustomObject]@{
            Skill  = $entry.name
            Target = $targetKey
            State  = $state
            Action = $action
            Detail = $detail
        })
    }
}

# Reconcile ~/.gemini/config/skills.json when gemini target is defined in manifest
$geminiTargetProp = $manifest.targets.PSObject.Properties["gemini"]
if ($geminiTargetProp -and ($geminiNeedsSync -or (-not $Skill))) {
    $geminiSkillsDir = Normalize-Path (Expand-UserPath $geminiTargetProp.Value)
    $geminiConfigDir = Split-Path -Path $geminiSkillsDir -Parent
    $skillsJsonPath = Join-Path $geminiConfigDir "skills.json"
    $expectedIncludeOnly = @($allGeminiSkills | Sort-Object -Unique)

    $existingObj = $null
    $existingEntries = New-Object System.Collections.Generic.List[object]
    $matchedEntry = $null
    $otherEntries = New-Object System.Collections.Generic.List[object]

    if (Test-Path -LiteralPath $skillsJsonPath) {
        $existingText = [System.IO.File]::ReadAllText($skillsJsonPath, [System.Text.Encoding]::UTF8)
        if (-not [string]::IsNullOrWhiteSpace($existingText)) {
            $existingObj = $existingText | ConvertFrom-Json
            $rawEntries = Get-PropertyValue -Object $existingObj -PropertyName "entries"
            if ($rawEntries) {
                foreach ($e in @($rawEntries)) {
                    $existingEntries.Add($e)
                    $ePath = Get-PropertyValue -Object $e -PropertyName "path"
                    if ((Normalize-ForwardPath $ePath) -ieq (Normalize-ForwardPath $RepoSkillsRootForward)) {
                        $matchedEntry = $e
                    } else {
                        $otherEntries.Add($e)
                    }
                }
            }
        }
    }

    $inSync = $false
    if ($expectedIncludeOnly.Count -eq 0) {
        $inSync = ($null -eq $matchedEntry)
    } elseif ($null -ne $matchedEntry) {
        $curPath = [string](Get-PropertyValue -Object $matchedEntry -PropertyName "path")
        $curInclude = @(Get-PropertyValue -Object $matchedEntry -PropertyName "include_only" | Where-Object { $_ } | Sort-Object -Unique)
        $sameInclude = ($curInclude.Count -eq $expectedIncludeOnly.Count) -and ((($curInclude -join "`n") -ceq ($expectedIncludeOnly -join "`n")))
        $inSync = ($curPath -ceq $RepoSkillsRootForward) -and $sameInclude
    }

    if ($inSync) {
        $summary.Add([PSCustomObject]@{
            Skill  = "(skills.json)"
            Target = "gemini"
            State  = "SYNCED"
            Action = "NoOp"
            Detail = "$skillsJsonPath -> $($expectedIncludeOnly -join ', ')"
        })
    } else {
        $cfgState = if ($null -eq $matchedEntry) { "MISSING_ENTRY" } else { "OUT_OF_SYNC" }
        $cfgDetail = "$skillsJsonPath -> $RepoSkillsRootForward [$($expectedIncludeOnly -join ', ')]"
        if ($Status) {
            $cfgAction = "CheckOnly"
        } elseif ($DryRun) {
            $cfgAction = "WouldUpdateSkillsJson"
        } else {
            if (-not (Test-Path -LiteralPath $geminiConfigDir)) {
                New-Item -ItemType Directory -Path $geminiConfigDir -Force | Out-Null
            }
            $newEntries = New-Object System.Collections.ArrayList
            foreach ($oe in $otherEntries) {
                [void]$newEntries.Add($oe)
            }
            if ($expectedIncludeOnly.Count -gt 0) {
                [void]$newEntries.Add([PSCustomObject]@{
                    path         = $RepoSkillsRootForward
                    include_only = @($expectedIncludeOnly)
                })
            }

            $existingInherits = Get-PropertyValue -Object $existingObj -PropertyName "inherits"
            if ($null -ne $existingInherits) {
                $outObj = [PSCustomObject]@{
                    inherits = @($existingInherits)
                    entries  = @($newEntries.ToArray())
                }
            } else {
                $outObj = [PSCustomObject]@{
                    entries = @($newEntries.ToArray())
                }
            }

            $jsonOut = ($outObj | ConvertTo-Json -Depth 10) + "`n"
            [System.IO.File]::WriteAllText($skillsJsonPath, $jsonOut, $Utf8NoBom)

            $cfgState = "SYNCED"
            $cfgAction = "UpdatedSkillsJson"
        }

        $summary.Add([PSCustomObject]@{
            Skill  = "(skills.json)"
            Target = "gemini"
            State  = $cfgState
            Action = $cfgAction
            Detail = $cfgDetail
        })
    }
}

$summary | Format-Table -AutoSize
