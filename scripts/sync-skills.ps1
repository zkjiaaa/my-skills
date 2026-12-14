<#
.SYNOPSIS
Sync skills defined in skills.manifest.json to target agent directories using Windows Directory Junctions.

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
$ManifestPath = Join-Path $RepoRoot "skills.manifest.json"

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

$manifestJson = [System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8)
$manifest = $manifestJson | ConvertFrom-Json

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$summary = New-Object System.Collections.Generic.List[object]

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
                        # Safe removal of directory junction/symlink without touching target contents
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

        $summary.Add([PSCustomObject]@{
            Skill  = $entry.name
            Target = $targetKey
            State  = $state
            Action = $action
            Detail = $detail
        })
    }
}

$summary | Format-Table -AutoSize
