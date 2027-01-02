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
.\scripts\sync-skills.ps1 -Skill collab-dev-workflow
.\scripts\sync-skills.ps1 -Rules
#>
[CmdletBinding()]
param(
    [switch]$Status,
    [switch]$DryRun,
    [switch]$Rules,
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

# Collect all manifest skills that target gemini, grouped by parent directory
# so Windows ~/.gemini/config/skills.json obeys Antigravity's one-level entry scan
$geminiByParent = @{}
$geminiManagedRoots = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
foreach ($entry in $manifest.skills) {
    if ($entry.targets -contains "gemini") {
        $entrySrcRel = $entry.path -replace "/", "\"
        $entrySrcPath = Normalize-Path (Join-Path $RepoRoot $entrySrcRel)
        $parentForward = ((Split-Path -Path $entrySrcPath -Parent) -replace "\\", "/").TrimEnd("/")
        if (-not $geminiByParent.ContainsKey($parentForward)) {
            $geminiByParent[$parentForward] = New-Object System.Collections.Generic.List[string]
        }
        $geminiByParent[$parentForward].Add([string]$entry.name)
        [void]$geminiManagedRoots.Add((Normalize-ForwardPath $parentForward))
    }
}
[void]$geminiManagedRoots.Add((Normalize-ForwardPath $RepoSkillsRootForward))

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

    $existingObj = $null
    $otherEntries = New-Object System.Collections.Generic.List[object]
    $existingManaged = @{}

    if (Test-Path -LiteralPath $skillsJsonPath) {
        $existingText = [System.IO.File]::ReadAllText($skillsJsonPath, [System.Text.Encoding]::UTF8)
        if (-not [string]::IsNullOrWhiteSpace($existingText)) {
            $existingObj = $existingText | ConvertFrom-Json
            $rawEntries = Get-PropertyValue -Object $existingObj -PropertyName "entries"
            if ($rawEntries) {
                foreach ($e in @($rawEntries)) {
                    $ePath = Get-PropertyValue -Object $e -PropertyName "path"
                    $normEPath = Normalize-ForwardPath $ePath
                    if ($geminiManagedRoots.Contains($normEPath) -or $normEPath.StartsWith((Normalize-ForwardPath $RepoSkillsRootForward) + "/", [System.StringComparison]::OrdinalIgnoreCase)) {
                        $existingManaged[$normEPath] = $e
                    } else {
                        $otherEntries.Add($e)
                    }
                }
            }
        }
    }

    $expectedParents = @($geminiByParent.Keys | Sort-Object)
    $inSync = ($expectedParents.Count -eq $existingManaged.Count)
    $detailParts = New-Object System.Collections.Generic.List[string]
    foreach ($pf in $expectedParents) {
        $expectedInc = @($geminiByParent[$pf] | Sort-Object -Unique)
        $detailParts.Add("$pf [$($expectedInc -join ', ')]")
        $normPf = Normalize-ForwardPath $pf
        if (-not $existingManaged.ContainsKey($normPf)) {
            $inSync = $false
            continue
        }
        $me = $existingManaged[$normPf]
        $curPath = [string](Get-PropertyValue -Object $me -PropertyName "path")
        $curInclude = @(Get-PropertyValue -Object $me -PropertyName "include_only" | Where-Object { $_ } | Sort-Object -Unique)
        $sameInclude = ($curInclude.Count -eq $expectedInc.Count) -and ((($curInclude -join "`n") -ceq ($expectedInc -join "`n")))
        if (($curPath -cne $pf) -or (-not $sameInclude)) {
            $inSync = $false
        }
    }

    if ($inSync) {
        $summary.Add([PSCustomObject]@{
            Skill  = "(skills.json)"
            Target = "gemini"
            State  = "SYNCED"
            Action = "NoOp"
            Detail = "$skillsJsonPath -> $($detailParts -join ' | ')"
        })
    } else {
        $cfgState = if ($existingManaged.Count -eq 0) { "MISSING_ENTRY" } else { "OUT_OF_SYNC" }
        $cfgDetail = "$skillsJsonPath -> $($detailParts -join ' | ')"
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
            foreach ($pf in $expectedParents) {
                $expectedInc = @($geminiByParent[$pf] | Sort-Object -Unique)
                if ($expectedInc.Count -gt 0) {
                    [void]$newEntries.Add([PSCustomObject]@{
                        path         = $pf
                        include_only = @($expectedInc)
                    })
                }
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

# Sync always-on core-guardrails rule plugin (Antigravity + Codex) when -Rules is passed or on full sync
$guardrailsSrcDir = Join-Path $RepoRoot "plugins\core-guardrails"
$guardrailsRulesSrc = Join-Path $guardrailsSrcDir "rules\AGENTS.md"
if ((Test-Path -LiteralPath $guardrailsSrcDir -PathType Container) -and (Test-Path -LiteralPath $guardrailsRulesSrc -PathType Leaf) -and ($Rules -or (-not $Skill))) {
    # 1. Antigravity plugin target (copy real files to avoid Windows Junction issues)
    $pluginDest = Normalize-Path (Expand-UserPath "~/.gemini/config/plugins/core-guardrails")
    $pluginRelFiles = @("plugin.json", "README.md", "rules\AGENTS.md")
    $pluginInSync = (Test-Path -LiteralPath $pluginDest -PathType Container)
    if ($pluginInSync) {
        $destItem = Get-Item -LiteralPath $pluginDest -Force
        if ($destItem.LinkType) { $pluginInSync = $false }
    }
    if ($pluginInSync) {
        foreach ($rel in $pluginRelFiles) {
            $sf = Join-Path $guardrailsSrcDir $rel
            if (-not (Test-Path -LiteralPath $sf -PathType Leaf)) { continue }
            $df = Join-Path $pluginDest $rel
            if (-not (Test-Path -LiteralPath $df -PathType Leaf)) {
                $pluginInSync = $false
                break
            }
            $sb = [System.IO.File]::ReadAllBytes($sf)
            $db = [System.IO.File]::ReadAllBytes($df)
            if ($sb.Length -ne $db.Length -or (-not [System.Linq.Enumerable]::SequenceEqual($sb, $db))) {
                $pluginInSync = $false
                break
            }
        }
    }
    if ($pluginInSync) {
        $summary.Add([PSCustomObject]@{
            Skill  = "(core-guardrails)"
            Target = "gemini-plugin"
            State  = "SYNCED"
            Action = "NoOp"
            Detail = $pluginDest
        })
    } else {
        $pState = if (Test-Path -LiteralPath $pluginDest) { "OUT_OF_SYNC" } else { "MISSING" }
        if ($Status) {
            $pAction = "CheckOnly"
        } elseif ($DryRun) {
            $pAction = "WouldCopyPlugin"
        } else {
            if (Test-Path -LiteralPath $pluginDest) {
                $destItem = Get-Item -LiteralPath $pluginDest -Force
                if ($destItem.LinkType) {
                    Remove-Item -LiteralPath $pluginDest -Force
                }
            }
            foreach ($rel in $pluginRelFiles) {
                $sf = Join-Path $guardrailsSrcDir $rel
                if (-not (Test-Path -LiteralPath $sf -PathType Leaf)) { continue }
                $df = Join-Path $pluginDest $rel
                $dfParent = Split-Path -Path $df -Parent
                if (-not (Test-Path -LiteralPath $dfParent -PathType Container)) {
                    New-Item -ItemType Directory -Path $dfParent -Force | Out-Null
                }
                [System.IO.File]::WriteAllBytes($df, [System.IO.File]::ReadAllBytes($sf))
            }
            $pState = "SYNCED"
            $pAction = "CopiedPlugin"
        }
        $summary.Add([PSCustomObject]@{
            Skill  = "(core-guardrails)"
            Target = "gemini-plugin"
            State  = $pState
            Action = $pAction
            Detail = $pluginDest
        })
    }

    # 2. Codex global AGENTS.md managed block
    $codexAgentsPath = Normalize-Path (Expand-UserPath "~/.codex/AGENTS.md")
    $beginMarker = "<!-- BEGIN my-skills:core-guardrails -->"
    $endMarker = "<!-- END my-skills:core-guardrails -->"
    $rulesBody = ([System.IO.File]::ReadAllText($guardrailsRulesSrc, [System.Text.Encoding]::UTF8)).Trim()
    $managedBlock = "$beginMarker`n$rulesBody`n$endMarker`n"

    $existingAgents = if (Test-Path -LiteralPath $codexAgentsPath -PathType Leaf) {
        [System.IO.File]::ReadAllText($codexAgentsPath, [System.Text.Encoding]::UTF8)
    } else { "" }

    if ($existingAgents.Contains($beginMarker) -and $existingAgents.Contains($endMarker)) {
        $rx = [regex]::new([regex]::Escape($beginMarker) + ".*?" + [regex]::Escape($endMarker) + "\r?\n?", [System.Text.RegularExpressions.RegexOptions]::Singleline)
        $desiredAgents = $rx.Replace($existingAgents, { param($m) $managedBlock }, 1)
    } else {
        $stripped = $existingAgents.Trim()
        $h2Count = ([regex]::Matches($stripped, "(?m)^## ")).Count
        $isLegacyEgoOnly = $stripped.StartsWith("# 用户全局偏好") -and $stripped.Contains("## 浏览器操作") -and ($h2Count -eq 1) -and $stripped.Contains("ego-browser")
        if ([string]::IsNullOrWhiteSpace($stripped) -or $isLegacyEgoOnly) {
            $desiredAgents = $managedBlock
        } else {
            $desiredAgents = $managedBlock + "`n" + $existingAgents.TrimStart()
        }
    }

    if ((Test-Path -LiteralPath $codexAgentsPath -PathType Leaf) -and ($existingAgents -ceq $desiredAgents)) {
        $summary.Add([PSCustomObject]@{
            Skill  = "(core-guardrails)"
            Target = "codex-rules"
            State  = "SYNCED"
            Action = "NoOp"
            Detail = $codexAgentsPath
        })
    } else {
        $cState = if (Test-Path -LiteralPath $codexAgentsPath -PathType Leaf) { "OUT_OF_SYNC" } else { "MISSING" }
        if ($Status) {
            $cAction = "CheckOnly"
        } elseif ($DryRun) {
            $cAction = "WouldUpdateAgentsMd"
        } else {
            $codexDir = Split-Path -Path $codexAgentsPath -Parent
            if (-not (Test-Path -LiteralPath $codexDir -PathType Container)) {
                New-Item -ItemType Directory -Path $codexDir -Force | Out-Null
            }
            [System.IO.File]::WriteAllText($codexAgentsPath, $desiredAgents, $Utf8NoBom)
            $cState = "SYNCED"
            $cAction = "UpdatedAgentsMd"
        }
        $summary.Add([PSCustomObject]@{
            Skill  = "(core-guardrails)"
            Target = "codex-rules"
            State  = $cState
            Action = $cAction
            Detail = $codexAgentsPath
        })
    }
}

$summary | Format-Table -AutoSize
