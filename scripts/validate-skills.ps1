<#
.SYNOPSIS
Validate skills.manifest.json and all Skill directories in this repository.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ManifestPath = Join-Path $RepoRoot "skills.manifest.json"
$SkillsRoot = Join-Path $RepoRoot "skills"

$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

if (-not (Test-Path -LiteralPath $ManifestPath)) {
    throw "Manifest not found: $ManifestPath"
}

$manifestText = [System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8)
$manifest = $manifestText | ConvertFrom-Json

$registeredNames = @{}
$registeredPaths = @{}
$categoryDirs = @{}

foreach ($entry in $manifest.skills) {
    $name = $entry.name
    if ([string]::IsNullOrWhiteSpace($name)) {
        $errors.Add("Manifest contains a skill entry with empty 'name'.")
        continue
    }
    if ($registeredNames.ContainsKey($name)) {
        $errors.Add("Duplicate skill name in manifest: '$name'.")
    }
    $registeredNames[$name] = $true

    $skillDir = Join-Path $RepoRoot ($entry.path -replace "/", "\")
    $resolvedSkillDir = [System.IO.Path]::GetFullPath($skillDir).TrimEnd("\")
    $registeredPaths[$resolvedSkillDir] = $true
    $parentDir = [System.IO.Path]::GetFullPath((Split-Path -Path $resolvedSkillDir -Parent)).TrimEnd("\")
    $resolvedSkillsRoot = [System.IO.Path]::GetFullPath($SkillsRoot).TrimEnd("\")
    if ($parentDir -ine $resolvedSkillsRoot) {
        $categoryDirs[$parentDir] = $true
    }
    if (-not (Test-Path -LiteralPath $skillDir -PathType Container)) {
        $errors.Add("[$name] Directory not found: $skillDir")
        continue
    }

    if (Test-Path -LiteralPath (Join-Path $skillDir ".git")) {
        $errors.Add("[$name] Nested .git directory detected inside skill folder. Remove it before committing.")
    }

    $skillMd = Join-Path $skillDir "SKILL.md"
    if (-not (Test-Path -LiteralPath $skillMd -PathType Leaf)) {
        $errors.Add("[$name] Missing SKILL.md")
    } else {
        $bytes = [System.IO.File]::ReadAllBytes($skillMd)
        if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
            $errors.Add("[$name] SKILL.md contains a UTF-8 BOM, which can break YAML frontmatter parsing.")
        }

        $content = [System.IO.File]::ReadAllText($skillMd, [System.Text.Encoding]::UTF8)
        if ($content -notmatch '(?s)\A---\r?\n(.*?)\r?\n---') {
            $errors.Add("[$name] SKILL.md is missing valid YAML frontmatter delimited by '---'.")
        } else {
            $frontmatter = $Matches[1]
            if ($frontmatter -notmatch '(?m)^name:\s*\S+') {
                $errors.Add("[$name] SKILL.md frontmatter is missing 'name'.")
            }
            if ($frontmatter -notmatch '(?m)^description:\s*\S+') {
                $errors.Add("[$name] SKILL.md frontmatter is missing 'description'.")
            }
        }
    }

    if (-not $entry.targets -or $entry.targets.Count -eq 0) {
        $warnings.Add("[$name] No sync targets configured in manifest.")
    } else {
        foreach ($t in $entry.targets) {
            if (-not $manifest.targets.PSObject.Properties[$t]) {
                $errors.Add("[$name] Unknown target '$t' (not defined in manifest.targets).")
            }
        }
    }
}

if (Test-Path -LiteralPath $SkillsRoot -PathType Container) {
    Get-ChildItem -LiteralPath $SkillsRoot -Directory | ForEach-Object {
        $dirFull = [System.IO.Path]::GetFullPath($_.FullName).TrimEnd("\")
        if ($categoryDirs.ContainsKey($dirFull)) {
            Get-ChildItem -LiteralPath $_.FullName -Directory | ForEach-Object {
                $subFull = [System.IO.Path]::GetFullPath($_.FullName).TrimEnd("\")
                if (-not $registeredPaths.ContainsKey($subFull)) {
                    $warnings.Add("Unregistered directory under $(Split-Path $dirFull -Leaf)/: '$($_.Name)' (not listed in skills.manifest.json).")
                }
            }
        } elseif (-not $registeredPaths.ContainsKey($dirFull)) {
            $warnings.Add("Unregistered directory under skills/: '$($_.Name)' (not listed in skills.manifest.json).")
        }
    }
}

$guardrailsDir = Join-Path $RepoRoot "plugins\core-guardrails"
if (Test-Path -LiteralPath $guardrailsDir -PathType Container) {
    $guardrailsPluginJson = Join-Path $guardrailsDir "plugin.json"
    $guardrailsAgentsMd = Join-Path $guardrailsDir "rules\AGENTS.md"
    if (-not (Test-Path -LiteralPath $guardrailsPluginJson -PathType Leaf)) {
        $errors.Add("[core-guardrails] Missing plugin.json")
    } else {
        try {
            $pdata = ([System.IO.File]::ReadAllText($guardrailsPluginJson, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
            if ([string]::IsNullOrWhiteSpace([string]$pdata.name)) {
                $errors.Add("[core-guardrails] plugin.json missing non-empty 'name'.")
            }
        } catch {
            $errors.Add("[core-guardrails] Invalid plugin.json: $($_.Exception.Message)")
        }
    }
    if (-not (Test-Path -LiteralPath $guardrailsAgentsMd -PathType Leaf)) {
        $errors.Add("[core-guardrails] Missing rules/AGENTS.md")
    } else {
        $rBytes = [System.IO.File]::ReadAllBytes($guardrailsAgentsMd)
        if ($rBytes.Length -ge 3 -and $rBytes[0] -eq 0xEF -and $rBytes[1] -eq 0xBB -and $rBytes[2] -eq 0xBF) {
            $errors.Add("[core-guardrails] rules/AGENTS.md contains a UTF-8 BOM.")
        }
        $rText = [System.IO.File]::ReadAllText($guardrailsAgentsMd, [System.Text.Encoding]::UTF8)
        if ($rText -match '\A---\r?\n') {
            $errors.Add("[core-guardrails] rules/AGENTS.md must be plain Markdown without YAML frontmatter.")
        }
    }
}

foreach ($w in $warnings) {
    Write-Warning $w
}

if ($errors.Count -gt 0) {
    foreach ($e in $errors) {
        Write-Error $e
    }
    exit 1
}

Write-Output "Validation passed: $($manifest.skills.Count) skill(s) checked, 0 errors, $($warnings.Count) warning(s)."
exit 0
