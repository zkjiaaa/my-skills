<#
.SYNOPSIS
Scaffold a new skill from templates/skill-template and register it in skills.manifest.json.

.EXAMPLE
.\scripts\new-skill.ps1 -Name "my-new-skill" -Targets @("gemini") -Notes "My skill description"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Name,

    [string[]]$Targets = @("gemini"),

    [string]$Category = "",

    [string]$Notes = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

if ($Name -notmatch '^[a-z0-9][a-z0-9\-_]*$') {
    throw "Invalid skill name '$Name'. Use lowercase letters, digits, '-' or '_', starting with a letter or digit."
}
$Targets = @($Targets | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

if (-not [string]::IsNullOrWhiteSpace($Category) -and $Category -notmatch '^[a-z0-9][a-z0-9\-_]*$') {
    throw "Invalid category '$Category'. Use lowercase letters, digits, '-' or '_', starting with a letter or digit."
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ManifestPath = Join-Path $RepoRoot "skills.manifest.json"
$TemplatePath = Join-Path $RepoRoot "templates\skill-template\SKILL.md"
$SkillBaseDir = if ([string]::IsNullOrWhiteSpace($Category)) { Join-Path $RepoRoot "skills" } else { Join-Path (Join-Path $RepoRoot "skills") $Category }
$SkillRelPath = if ([string]::IsNullOrWhiteSpace($Category)) { "skills/$Name" } else { "skills/$Category/$Name" }
$SkillDir = Join-Path $SkillBaseDir $Name

if (Test-Path -LiteralPath $SkillDir) {
    throw "Skill directory already exists: $SkillDir"
}

$manifestText = [System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8)
$manifest = $manifestText | ConvertFrom-Json

foreach ($existing in $manifest.skills) {
    if ($existing.name -eq $Name) {
        throw "Skill '$Name' is already registered in skills.manifest.json"
    }
}

foreach ($t in $Targets) {
    if (-not $manifest.targets.PSObject.Properties[$t]) {
        throw "Unknown target '$t'. Available targets: $($manifest.targets.PSObject.Properties.Name -join ', ')"
    }
}

New-Item -ItemType Directory -Path $SkillDir -Force | Out-Null

$templateContent = [System.IO.File]::ReadAllText($TemplatePath, [System.Text.Encoding]::UTF8)
$rendered = $templateContent.Replace("skill-name-placeholder", $Name)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $SkillDir "SKILL.md"), $rendered, $utf8NoBom)

$newEntry = [PSCustomObject]@{
    name    = $Name
    path    = $SkillRelPath
    targets = @($Targets)
    notes   = $Notes
}

$updatedSkills = New-Object System.Collections.ArrayList
foreach ($s in $manifest.skills) {
    [void]$updatedSkills.Add($s)
}
[void]$updatedSkills.Add($newEntry)

$updatedManifest = [PSCustomObject]@{
    version = $manifest.version
    targets = $manifest.targets
    skills  = @($updatedSkills)
}

$rawJson = $updatedManifest | ConvertTo-Json -Depth 6
if (Get-Command node -ErrorAction SilentlyContinue) {
    $pretty = $rawJson | node -e "const fs=require('fs');const d=JSON.parse(fs.readFileSync(0,'utf8'));process.stdout.write(JSON.stringify(d,null,2)+'\n');"
    [System.IO.File]::WriteAllText($ManifestPath, $pretty, $utf8NoBom)
} else {
    $lfJson = ($rawJson -replace "`r`n", "`n") + "`n"
    [System.IO.File]::WriteAllText($ManifestPath, $lfJson, $utf8NoBom)
}

Write-Output "Created skill '$Name' at $SkillDir and registered it in skills.manifest.json."
Write-Output "Next steps:"
Write-Output "  1. Edit $SkillRelPath/SKILL.md"
Write-Output "  2. Run .\scripts\validate-skills.ps1"
Write-Output "  3. Run .\scripts\sync-skills.ps1"
