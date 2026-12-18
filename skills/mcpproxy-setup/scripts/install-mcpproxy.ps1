<#
.SYNOPSIS
Install MCPProxy on Windows and configure managed upstream MCP servers from
mcpproxy/servers.manifest.json, with optional startup and client integrations.

.DESCRIPTION
Designed for new Windows machine bootstrap and idempotent re-runs:
1. Installs or upgrades MCPProxy from GitHub Releases (smart-mcp-proxy/mcpproxy-go).
2. Installs local runtime dependencies:
   - npm global package @colbymchenry/codegraph (for codegraph MCP)
   - isolated Python venv + windows-computer-use-mcp==0.4.3 + background.py
3. Resolves secrets from local untracked files (mcp-secrets.local.json / .env),
   environment variables, existing mcp_config.json, or interactive prompts.
   Generates a random cryptographically secure api_key for MCPProxy on new machines.
4. Upserts managed servers into ~/.mcpproxy/mcp_config.json while preserving any
   existing custom servers (with automatic timestamped backups).
5. Interactively asks whether to configure Windows auto-start and AI clients
   (Antigravity, Codex, Claude Code).

.EXAMPLE
.\scripts\install-mcpproxy.ps1 -Status
.\scripts\install-mcpproxy.ps1 -DryRun
.\scripts\install-mcpproxy.ps1
.\scripts\install-mcpproxy.ps1 -Servers gitee,codegraph -Clients antigravity,codex
.\scripts\install-mcpproxy.ps1 -NonInteractive -Servers gitee,openpencil -SecretsFile ~\.mcpproxy\mcp-secrets.local.json
#>
[CmdletBinding()]
param(
    [switch]$Status,
    [switch]$DryRun,
    [string]$Version = "",
    [switch]$ForceReinstall,
    [switch]$SkipProxyInstall,
    [switch]$SkipDeps,
    [switch]$SkipStartup,
    [switch]$SkipStart,
    [string]$SecretsFile = "",
    [string[]]$Servers = @(),
    [string[]]$Clients = @(),
    [switch]$NonInteractive,
    [string]$Listen = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Ensure TLS 1.2+ on Windows PowerShell 5.1
try {
    $protocols = [System.Net.SecurityProtocolType]::Tls12
    if ([Enum]::GetNames([System.Net.SecurityProtocolType]) -contains "Tls13") {
        $protocols = $protocols -bor [System.Net.SecurityProtocolType]::Tls13
    }
    [System.Net.ServicePointManager]::SecurityProtocol = $protocols
} catch {
    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
}

$SkillRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$McpProxyAssetRoot = Join-Path $SkillRoot "assets"
$ManifestPath = Join-Path $McpProxyAssetRoot "servers.manifest.json"
$DataDir = Join-Path $env:USERPROFILE ".mcpproxy"
$ConfigPath = Join-Path $DataDir "mcp_config.json"
$StartupDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"
$StartupShortcutPath = Join-Path $StartupDir "MCPProxy.lnk"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Timestamp = Get-Date -Format "yyyyMMdd-HHmmss"

if (-not (Test-Path -LiteralPath $ManifestPath)) {
    throw "Manifest not found: $ManifestPath"
}

$Manifest = ([System.IO.File]::ReadAllText($ManifestPath, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace($Version)) {
    $Version = [string]$Manifest.mcpproxy.default_version
    if ([string]::IsNullOrWhiteSpace($Version)) { $Version = "latest" }
}
if ([string]::IsNullOrWhiteSpace($Listen)) {
    $Listen = [string]$Manifest.mcpproxy.listen
    if ([string]::IsNullOrWhiteSpace($Listen)) { $Listen = "127.0.0.1:8080" }
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Write-Section([string]$Title) {
    Write-Host ""
    Write-Host "=== $Title ===" -ForegroundColor Cyan
}

function Write-Info([string]$Msg) {
    Write-Host "[INFO] $Msg"
}

function Write-Ok([string]$Msg) {
    Write-Host "[OK]   $Msg" -ForegroundColor Green
}

function Write-Warn([string]$Msg) {
    Write-Host "[WARN] $Msg" -ForegroundColor Yellow
}

function Write-Plan([string]$Msg) {
    Write-Host "[PLAN] $Msg" -ForegroundColor Magenta
}

function Get-Prop {
    param([object]$Object, [string]$Name, $Default = $null)
    if ($null -eq $Object) { return $Default }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $Default
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop) { return $Default }
    return $prop.Value
}

function Set-Prop {
    param([object]$Object, [string]$Name, $Value)
    if ($Object -is [System.Collections.IDictionary]) {
        $Object[$Name] = $Value
        return
    }
    $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

function Mask-Secret([string]$Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return "(empty)" }
    if ($Value.Length -le 8) { return "****" }
    return ("****" + $Value.Substring($Value.Length - 4))
}

function Strip-BearerPrefix([string]$Token) {
    if ([string]::IsNullOrWhiteSpace($Token)) { return "" }
    $trimmed = $Token.Trim()
    if ($trimmed -match '^(?i)Bearer\s+(.+)$') {
        return $Matches[1].Trim()
    }
    return $trimmed
}

function New-RandomApiKey {
    $bytes = New-Object byte[] 48
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }
    $b64 = [Convert]::ToBase64String($bytes)
    return ($b64 -replace '\+', '-' -replace '/', '_' -replace '=', '')
}

function Prompt-YesNo {
    param(
        [string]$Question,
        [bool]$DefaultYes = $true
    )
    $hint = if ($DefaultYes) { "[Y/n]" } else { "[y/N]" }
    while ($true) {
        $answer = Read-Host "$Question $hint"
        if ([string]::IsNullOrWhiteSpace($answer)) {
            return $DefaultYes
        }
        $norm = $answer.Trim().ToLowerInvariant()
        if ($norm -in @("y", "yes")) { return $true }
        if ($norm -in @("n", "no")) { return $false }
        Write-Host "Please answer y or n." -ForegroundColor Yellow
    }
}

function Get-WindowsArch {
    $arch = $env:PROCESSOR_ARCHITECTURE
    if ($env:PROCESSOR_ARCHITEW6432) { $arch = $env:PROCESSOR_ARCHITEW6432 }
    switch ($arch.ToUpperInvariant()) {
        "ARM64" { return "arm64" }
        default { return "amd64" }
    }
}

function Find-McpProxyExe {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA "Programs\mcpproxy\mcpproxy.exe"),
        (Join-Path $env:ProgramFiles "mcpproxy\mcpproxy.exe")
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p)) {
            return $p
        }
    }
    $cmd = Get-Command "mcpproxy.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-InstalledMcpProxyVersion([string]$ExePath) {
    if (-not $ExePath -or -not (Test-Path -LiteralPath $ExePath)) {
        return $null
    }
    try {
        $out = (& $ExePath --version 2>&1) -join "`n"
        if ($out -match '(v\d+\.\d+\.\d+(?:[-+][A-Za-z0-9\.-]+)?)') {
            return $Matches[1]
        }
    } catch {
        return $null
    }
    return $null
}

function Backup-FileIfExists([string]$FilePath) {
    if (-not (Test-Path -LiteralPath $FilePath)) { return $null }
    $backupPath = "$FilePath.bak-$Timestamp"
    Copy-Item -LiteralPath $FilePath -Destination $backupPath -Force
    return $backupPath
}

function Write-Utf8NoBom([string]$FilePath, [string]$Content) {
    $parent = Split-Path -Parent $FilePath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($FilePath, $Content, $Utf8NoBom)
}

function Get-PortFromListen([string]$ListenAddr) {
    if ($ListenAddr -match ':(\d+)$') { return $Matches[1] }
    return "8080"
}

function Get-ClientEndpoint([string]$ListenAddr) {
    $port = Get-PortFromListen $ListenAddr
    return "http://localhost:$port/mcp/all"
}

function Get-HealthUrl([string]$ListenAddr) {
    if ($ListenAddr -match '^https?://') {
        return ($ListenAddr.TrimEnd('/') + "/api/v1/status")
    }
    return "http://$ListenAddr/api/v1/status"
}

function Load-DotEnvFile([string]$Path, [hashtable]$Target) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    foreach ($line in [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith("#")) { continue }
        if ($trimmed -match '^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
            $k = $Matches[1].Trim()
            $v = $Matches[2].Trim()
            if (($v.StartsWith('"') -and $v.EndsWith('"')) -or ($v.StartsWith("'") -and $v.EndsWith("'"))) {
                if ($v.Length -ge 2) { $v = $v.Substring(1, $v.Length - 2) }
            }
            if (-not [string]::IsNullOrWhiteSpace($v) -and -not $Target.ContainsKey($k)) {
                $Target[$k] = $v
            }
        }
    }
}

function Load-SecretsJsonFile([string]$Path, [hashtable]$Target) {
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    $obj = $raw | ConvertFrom-Json
    foreach ($prop in $obj.PSObject.Properties) {
        $val = [string]$prop.Value
        if (-not [string]::IsNullOrWhiteSpace($val) -and -not $Target.ContainsKey($prop.Name)) {
            $Target[$prop.Name] = $val
        }
    }
}

function Load-AllSecrets([object]$ExistingConfig) {
    $secrets = @{}

    # 1. Explicit -SecretsFile
    if (-not [string]::IsNullOrWhiteSpace($SecretsFile)) {
        if (-not (Test-Path -LiteralPath $SecretsFile)) {
            throw "Specified -SecretsFile not found: $SecretsFile"
        }
        if ($SecretsFile.EndsWith(".json", [System.StringComparison]::OrdinalIgnoreCase)) {
            Load-SecretsJsonFile $SecretsFile $secrets
        } else {
            Load-DotEnvFile $SecretsFile $secrets
        }
    }

    # 2. Local untracked defaults (~/.mcpproxy and skill assets dir)
    Load-SecretsJsonFile (Join-Path $DataDir "mcp-secrets.local.json") $secrets
    Load-SecretsJsonFile (Join-Path $McpProxyAssetRoot "mcp-secrets.local.json") $secrets
    Load-DotEnvFile (Join-Path $McpProxyAssetRoot ".env") $secrets
    Load-DotEnvFile (Join-Path $SkillRoot ".env") $secrets

    # 3. Environment variables
    $envKeys = @("MCPPROXY_API_KEY")
    foreach ($srv in $Manifest.servers) {
        $auth = Get-Prop $srv "auth"
        if ($auth) {
            $envVar = [string](Get-Prop $auth "env_var" "")
            if ($envVar) { $envKeys += $envVar }
        }
    }
    foreach ($ek in $envKeys) {
        $ev = [Environment]::GetEnvironmentVariable($ek)
        if (-not [string]::IsNullOrWhiteSpace($ev) -and -not $secrets.ContainsKey($ek)) {
            $secrets[$ek] = $ev
        }
    }

    # 4. Reuse existing config values as fallback
    if ($ExistingConfig) {
        $existingKey = [string](Get-Prop $ExistingConfig "api_key" "")
        if (-not [string]::IsNullOrWhiteSpace($existingKey) -and -not $secrets.ContainsKey("mcpproxy_api_key")) {
            $secrets["mcpproxy_api_key"] = $existingKey
        }
        $existingServers = @(Get-Prop $ExistingConfig "mcpServers" @())
        foreach ($srv in $Manifest.servers) {
            $auth = Get-Prop $srv "auth"
            if (-not $auth) { continue }
            $secretKey = [string](Get-Prop $auth "secret_key" "")
            if (-not $secretKey -or $secrets.ContainsKey($secretKey)) { continue }
            $match = $existingServers | Where-Object { (Get-Prop $_ "name") -eq $srv.name } | Select-Object -First 1
            if ($match) {
                $headers = Get-Prop $match "headers"
                $authHeader = [string](Get-Prop $headers "Authorization" "")
                $token = Strip-BearerPrefix $authHeader
                if (-not [string]::IsNullOrWhiteSpace($token)) {
                    $secrets[$secretKey] = $token
                }
            }
        }
    }

    return $secrets
}

function Resolve-SecretValue {
    param(
        [hashtable]$Secrets,
        [string]$SecretKey,
        [string]$EnvVar
    )
    if ($SecretKey -and $Secrets.ContainsKey($SecretKey) -and -not [string]::IsNullOrWhiteSpace($Secrets[$SecretKey])) {
        return [string]$Secrets[$SecretKey]
    }
    if ($EnvVar -and $Secrets.ContainsKey($EnvVar) -and -not [string]::IsNullOrWhiteSpace($Secrets[$EnvVar])) {
        return [string]$Secrets[$EnvVar]
    }
    return ""
}

function Get-NpmGlobalRoot {
    $npmCmd = Get-Command "npm.cmd" -ErrorAction SilentlyContinue
    if (-not $npmCmd) { $npmCmd = Get-Command "npm" -ErrorAction SilentlyContinue }
    if (-not $npmCmd) { return $null }
    try {
        $root = (& $npmCmd.Source root -g 2>$null | Select-Object -First 1)
        if ($root) { return $root.Trim() }
    } catch {
        return $null
    }
    return $null
}

function Get-NodeExePath {
    $nodeCmd = Get-Command "node.exe" -ErrorAction SilentlyContinue
    if (-not $nodeCmd) { $nodeCmd = Get-Command "node" -ErrorAction SilentlyContinue }
    if ($nodeCmd) { return $nodeCmd.Source }
    return $null
}

function Test-McpProxyRunning([string]$ListenAddr, [string]$ApiKey) {
    $url = Get-HealthUrl $ListenAddr
    $headers = @{}
    if (-not [string]::IsNullOrWhiteSpace($ApiKey)) {
        $headers["X-API-Key"] = $ApiKey
    }
    try {
        $null = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 2
        return $true
    } catch {
        return $false
    }
}

function Stop-McpProxyProcesses {
    foreach ($procName in @("mcpproxy-tray", "mcpproxy")) {
        $procs = @(Get-Process -Name $procName -ErrorAction SilentlyContinue)
        foreach ($p in $procs) {
            try {
                Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
            } catch {}
        }
    }
    Start-Sleep -Milliseconds 800
}

function New-DefaultMcpConfig([string]$ListenAddr, [string]$ApiKey) {
    $allowedVars = @(
        "PATH", "HOME", "TMPDIR", "TEMP", "TMP", "SHELL", "TERM", "LANG",
        "USER", "USERNAME", "USERPROFILE", "APPDATA", "LOCALAPPDATA",
        "PROGRAMFILES", "SYSTEMROOT", "COMSPEC",
        "LC_ALL", "LC_CTYPE", "LC_NUMERIC", "LC_TIME", "LC_COLLATE",
        "LC_MONETARY", "LC_MESSAGES", "LC_PAPER", "LC_NAME", "LC_ADDRESS",
        "LC_TELEPHONE", "LC_MEASUREMENT", "LC_IDENTIFICATION",
        "DOCKER_HOST", "DOCKER_CONTEXT", "DOCKER_CONFIG", "DOCKER_CERT_PATH", "DOCKER_TLS_VERIFY",
        "NVM_DIR", "ASDF_DIR", "PYENV_ROOT", "VOLTA_HOME", "HOMEBREW_PREFIX", "COLIMA_HOME"
    )
    return [ordered]@{
        listen = $ListenAddr
        enable_socket = $true
        data_dir = $DataDir
        debug_search = $false
        mcpServers = @()
        tools_limit = [int](Get-Prop $Manifest.mcpproxy "tools_limit" 15)
        tool_response_limit = 0
        call_tool_timeout = [string](Get-Prop $Manifest.mcpproxy "call_tool_timeout" "2m0s")
        toon_output = "off"
        toon_min_savings_pct = 15
        init_timeout = [string](Get-Prop $Manifest.mcpproxy "init_timeout" "1m30s")
        environment = [ordered]@{
            inherit_system_safe = $true
            allowed_system_vars = $allowedVars
            custom_vars = @{}
            enhance_path = $false
        }
        logging = [ordered]@{
            level = "info"
            enable_file = $true
            enable_console = $true
            filename = "main.log"
            max_size = 10
            max_backups = 5
            max_age = 30
            compress = $true
            json_format = $false
        }
        api_key = $ApiKey
        require_mcp_auth = $true
        read_only_mode = $false
        disable_management = $true
        allow_server_add = $true
        allow_server_remove = $true
        enable_prompts = $true
        aggregate_upstream_prompts = $false
        aggregate_upstream_resources = $false
        enable_skills = $true
        check_server_repo = $true
        docker_isolation = [ordered]@{
            enabled = $false
        }
        tls = [ordered]@{
            enabled = $false
            require_client_cert = $false
            hsts = $true
        }
        tokenizer = [ordered]@{
            enabled = $true
            default_model = "gpt-4"
            encoding = "cl100k_base"
        }
        enable_code_execution = $false
        intent_declaration = [ordered]@{
            strict_server_validation = $true
        }
        sensitive_data_detection = [ordered]@{
            enabled = $true
            scan_requests = $true
            scan_responses = $true
            max_payload_size_kb = 1024
            entropy_threshold = 4.5
            categories = [ordered]@{
                api_token = $true
                auth_token = $true
                cloud_credentials = $true
                credit_card = $true
                database_credential = $true
                high_entropy = $true
                private_key = $true
                sensitive_file = $true
            }
        }
        output_validation = [ordered]@{
            mode = "warn"
            max_bytes = 5242880
            max_depth = 64
            missing_structured_content = "allow"
        }
        output_sanitisation = [ordered]@{
            response_action = "spotlight"
            strip_classes = @("ansi", "c0c1", "bidi", "zero_width")
            max_redactions = 100
        }
        telemetry = [ordered]@{
            enabled = $false
            notice_shown = $true
        }
        routing_mode = [string](Get-Prop $Manifest.mcpproxy "routing_mode" "direct")
        direct_tool_response_mode = [string](Get-Prop $Manifest.mcpproxy "direct_tool_response_mode" "full")
    }
}

# ---------------------------------------------------------------------------
# Client Updaters
# ---------------------------------------------------------------------------
function Update-AntigravityClient([string]$Endpoint, [string]$ApiKey) {
    $path = Join-Path $env:USERPROFILE ".gemini\antigravity\mcp_config.json"
    if ($DryRun) {
        Write-Plan "Would upsert mcpproxy ($Endpoint) in $path"
        return
    }
    $cfg = $null
    if (Test-Path -LiteralPath $path) {
        $bak = Backup-FileIfExists $path
        Write-Info "Backed up Antigravity config -> $bak"
        $raw = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $cfg = $raw | ConvertFrom-Json
        }
    }
    if ($null -eq $cfg) {
        $cfg = [PSCustomObject]@{ mcpServers = [PSCustomObject]@{} }
    }
    $serversObj = Get-Prop $cfg "mcpServers"
    if ($null -eq $serversObj) {
        $serversObj = [PSCustomObject]@{}
        Set-Prop $cfg "mcpServers" $serversObj
    }
    $entry = [ordered]@{
        serverUrl = $Endpoint
        headers = [ordered]@{
            "X-API-Key" = $ApiKey
        }
        timeoutSeconds = 120
    }
    Set-Prop $serversObj "mcpproxy" $entry
    Write-Utf8NoBom $path (($cfg | ConvertTo-Json -Depth 12) + "`n")
    Write-Ok "Updated Antigravity MCP config: $path"
}

function Update-CodexClient([string]$Endpoint, [string]$ApiKey) {
    $path = Join-Path $env:USERPROFILE ".codex\config.toml"
    $block = @(
        "[mcp_servers.mcpproxy]",
        "url = `"$Endpoint`"",
        "startup_timeout_sec = 30",
        "tool_timeout_sec = 120",
        "",
        "[mcp_servers.mcpproxy.http_headers]",
        "X-API-Key = `"$ApiKey`""
    ) -join "`n"

    if ($DryRun) {
        Write-Plan "Would upsert [mcp_servers.mcpproxy] ($Endpoint) in $path"
        return
    }

    if (-not (Test-Path -LiteralPath $path)) {
        Write-Utf8NoBom $path ($block + "`n")
        Write-Ok "Created Codex config with mcpproxy: $path"
        return
    }

    $bak = Backup-FileIfExists $path
    Write-Info "Backed up Codex config -> $bak"

    $lines = [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)
    $out = New-Object System.Collections.Generic.List[string]
    $skipping = $false
    $inserted = $false

    foreach ($line in $lines) {
        $trimmed = $line.Trim()
        if ($trimmed -match '^\[(.+)\]$') {
            $section = $Matches[1].Trim()
            if ($section -eq "mcp_servers.mcpproxy" -or $section -eq "mcp_servers.mcpproxy.http_headers") {
                if (-not $inserted) {
                    foreach ($bl in ($block -split "`n")) { $out.Add($bl) }
                    $inserted = $true
                }
                $skipping = $true
                continue
            } else {
                if ($skipping) {
                    $out.Add("")
                }
                $skipping = $false
            }
        }
        if (-not $skipping) {
            $out.Add($line)
        }
    }

    if (-not $inserted) {
        if ($out.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($out[$out.Count - 1])) {
            $out.Add("")
        }
        foreach ($bl in ($block -split "`n")) { $out.Add($bl) }
    }

    Write-Utf8NoBom $path (($out -join "`n").TrimEnd() + "`n")
    Write-Ok "Updated Codex config: $path"
}

function Update-ClaudeCodeClient([string]$Endpoint, [string]$ApiKey) {
    $path = Join-Path $env:USERPROFILE ".claude.json"
    if ($DryRun) {
        Write-Plan "Would upsert mcpServers.mcpproxy ($Endpoint) in $path"
        return
    }
    if (Test-Path -LiteralPath $path) {
        $bak = Backup-FileIfExists $path
        Write-Info "Backed up Claude Code config -> $bak"
    }

    # Use Node.js (or Python fallback) instead of PS 5.1 ConvertFrom-Json because
    # .claude.json can be large and contain case-sensitive keys.
    $nodeExe = Get-NodeExePath
    if ($nodeExe) {
        $js = @'
const fs = require('fs');
const path = process.argv[1];
const url = process.argv[2];
const apiKey = process.argv[3];
let data = {};
if (fs.existsSync(path)) {
  const raw = fs.readFileSync(path, 'utf8').trim();
  if (raw) data = JSON.parse(raw);
}
if (!data.mcpServers || typeof data.mcpServers !== 'object') {
  data.mcpServers = {};
}
data.mcpServers.mcpproxy = {
  type: 'http',
  url: url,
  headers: { 'X-API-Key': apiKey }
};
fs.writeFileSync(path, JSON.stringify(data, null, 2) + '\n', 'utf8');
'@
        & $nodeExe -e $js $path $Endpoint $ApiKey
        if ($LASTEXITCODE -ne 0) {
            throw "Failed updating Claude Code config via node.exe"
        }
        Write-Ok "Updated Claude Code config: $path"
        return
    }

    $pyCmd = Get-Command "python.exe" -ErrorAction SilentlyContinue
    if ($pyCmd) {
        $py = @'
import json, os, sys
path, url, key = sys.argv[1], sys.argv[2], sys.argv[3]
data = {}
if os.path.exists(path):
    with open(path, 'r', encoding='utf-8') as f:
        raw = f.read().strip()
        if raw:
            data = json.loads(raw)
servers = data.setdefault('mcpServers', {})
servers['mcpproxy'] = {
    'type': 'http',
    'url': url,
    'headers': {'X-API-Key': key}
}
with open(path, 'w', encoding='utf-8', newline='\n') as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
    f.write('\n')
'@
        & $pyCmd.Source -c $py $path $Endpoint $ApiKey
        if ($LASTEXITCODE -ne 0) {
            throw "Failed updating Claude Code config via python.exe"
        }
        Write-Ok "Updated Claude Code config: $path"
        return
    }

    Write-Warn "Neither node.exe nor python.exe found; skipped updating $path to avoid PowerShell JSON truncation."
}

# ---------------------------------------------------------------------------
# Status Mode (Read-Only)
# ---------------------------------------------------------------------------
function Show-Status {
    Write-Section "MCPProxy Status"
    $exe = Find-McpProxyExe
    $ver = Get-InstalledMcpProxyVersion $exe
    $existingCfg = $null
    if (Test-Path -LiteralPath $ConfigPath) {
        $existingCfg = ([System.IO.File]::ReadAllText($ConfigPath, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
    }
    $listenEff = if ($existingCfg -and (Get-Prop $existingCfg "listen")) { [string]$existingCfg.listen } else { $Listen }
    $apiKeyEff = if ($existingCfg) { [string](Get-Prop $existingCfg "api_key" "") } else { "" }
    $running = Test-McpProxyRunning $listenEff $apiKeyEff

    Write-Host ("  Binary      : {0}" -f ($(if ($exe) { $exe } else { "NOT INSTALLED" })))
    Write-Host ("  Version     : {0}" -f ($(if ($ver) { $ver } else { "-" })))
    Write-Host ("  Config      : {0} ({1})" -f $ConfigPath, ($(if (Test-Path -LiteralPath $ConfigPath) { "exists" } else { "missing" })))
    Write-Host ("  Listen      : {0}" -f $listenEff)
    Write-Host ("  API Key     : {0}" -f (Mask-Secret $apiKeyEff))
    Write-Host ("  Service     : {0}" -f ($(if ($running) { "ONLINE" } else { "OFFLINE" })))
    Write-Host ("  Startup .lnk: {0}" -f ($(if (Test-Path -LiteralPath $StartupShortcutPath) { "configured" } else { "missing" })))

    Write-Section "Managed Upstream Servers (Manifest)"
    $existingServers = if ($existingCfg) { @(Get-Prop $existingCfg "mcpServers" @()) } else { @() }
    $npmRoot = Get-NpmGlobalRoot
    $rows = New-Object System.Collections.Generic.List[object]

    foreach ($srv in $Manifest.servers) {
        $platforms = @(Get-Prop $srv "platforms" @())
        if ($platforms.Count -gt 0 -and ($platforms -notcontains "windows")) {
            continue
        }
        $match = $existingServers | Where-Object { (Get-Prop $_ "name") -eq $srv.name } | Select-Object -First 1
        $cfgState = if (-not $match) { "missing" } elseif (Get-Prop $match "enabled" $false) { "enabled" } else { "disabled" }
        $depState = "n/a"

        $installer = [string](Get-Prop $srv "installer" "")
        if ($installer -eq "npm-global") {
            $entryRel = ([string](Get-Prop $srv "entrypoint_rel" "")) -replace '/', '\'
            $entryFull = if ($npmRoot -and $entryRel) { Join-Path $npmRoot $entryRel } else { "" }
            $depState = if ($entryFull -and (Test-Path -LiteralPath $entryFull)) { "installed" } else { "missing" }
        } elseif ($installer -eq "python-venv") {
            $sub = [string](Get-Prop $srv "target_subdir" $srv.name)
            $venvPy = Join-Path $DataDir "$sub\venv\Scripts\python.exe"
            $scriptTarget = Join-Path $DataDir "$sub\$(Get-Prop $srv 'script_name' 'background.py')"
            if ((Test-Path -LiteralPath $venvPy) -and (Test-Path -LiteralPath $scriptTarget)) {
                $depState = "installed"
            } else {
                $depState = "missing"
            }
        } elseif (Get-Prop $srv "auth") {
            $headers = if ($match) { Get-Prop $match "headers" } else { $null }
            $tok = Strip-BearerPrefix ([string](Get-Prop $headers "Authorization" ""))
            $depState = if ($tok) { "token " + (Mask-Secret $tok) } else { "token missing" }
        }

        $rows.Add([PSCustomObject]@{
            Name = $srv.name
            Protocol = $srv.protocol
            Config = $cfgState
            Dependency = $depState
        })
    }
    $rows | Format-Table -AutoSize

    $managedNames = @($Manifest.servers | ForEach-Object { $_.name })
    $extraServers = @($existingServers | Where-Object { $managedNames -notcontains (Get-Prop $_ "name") })
    if ($extraServers.Count -gt 0) {
        Write-Host ("  Extra local servers preserved: {0}" -f (($extraServers | ForEach-Object { $_.name }) -join ", "))
    }

    Write-Section "Client Integrations"
    $agPath = Join-Path $env:USERPROFILE ".gemini\antigravity\mcp_config.json"
    $agState = "not configured"
    if (Test-Path -LiteralPath $agPath) {
        $agRaw = [System.IO.File]::ReadAllText($agPath, [System.Text.Encoding]::UTF8)
        if ($agRaw -match '"mcpproxy"') { $agState = "configured" } else { $agState = "file exists (no mcpproxy)" }
    }
    $codexPath = Join-Path $env:USERPROFILE ".codex\config.toml"
    $codexState = "not configured"
    if (Test-Path -LiteralPath $codexPath) {
        $codexRaw = [System.IO.File]::ReadAllText($codexPath, [System.Text.Encoding]::UTF8)
        if ($codexRaw -match '\[mcp_servers\.mcpproxy\]') { $codexState = "configured" } else { $codexState = "file exists (no mcpproxy)" }
    }
    $claudePath = Join-Path $env:USERPROFILE ".claude.json"
    $claudeState = "not configured"
    if (Test-Path -LiteralPath $claudePath) {
        $claudeRaw = [System.IO.File]::ReadAllText($claudePath, [System.Text.Encoding]::UTF8)
        if ($claudeRaw -match '"mcpproxy"') { $claudeState = "configured" } else { $claudeState = "file exists (no mcpproxy)" }
    }

    Write-Host ("  Antigravity : {0} ({1})" -f $agState, $agPath)
    Write-Host ("  Codex       : {0} ({1})" -f $codexState, $codexPath)
    Write-Host ("  Claude Code : {0} ({1})" -f $claudeState, $claudePath)
}

if ($Status) {
    Show-Status
    exit 0
}

# ---------------------------------------------------------------------------
# Step 1: Install / Upgrade MCPProxy
# ---------------------------------------------------------------------------
Write-Section "Step 1: MCPProxy Binary"
$arch = Get-WindowsArch
$proxyExe = Find-McpProxyExe
$installedVer = Get-InstalledMcpProxyVersion $proxyExe

if ($SkipProxyInstall) {
    Write-Info "Skipped MCPProxy binary installation (-SkipProxyInstall)."
    if ($proxyExe) {
        Write-Ok "Using existing MCPProxy ($installedVer) at $proxyExe"
    } else {
        Write-Warn "mcpproxy.exe was not found on this machine."
    }
} else {
    $ghRepo = [string]$Manifest.mcpproxy.repo
    $apiUri = if ($Version -eq "latest") {
        "https://api.github.com/repos/$ghRepo/releases/latest"
    } else {
        $tagNorm = if ($Version.StartsWith("v")) { $Version } else { "v$Version" }
        "https://api.github.com/repos/$ghRepo/releases/tags/$tagNorm"
    }

    Write-Info "Checking GitHub release ($Version) for $ghRepo ($arch)..."
    $release = Invoke-RestMethod -Uri $apiUri -Headers @{ "User-Agent" = "my-skills-mcpproxy-installer" }
    $targetTag = [string]$release.tag_name
    Write-Info "Target release: $targetTag | Installed: $(if ($installedVer) { $installedVer } else { 'none' })"

    $needsInstall = $ForceReinstall -or (-not $proxyExe) -or ($installedVer -ne $targetTag)
    if (-not $needsInstall) {
        Write-Ok "MCPProxy $installedVer is already up to date ($proxyExe)."
    } else {
        $asset = $release.assets | Where-Object { $_.name -match "^mcpproxy-setup-.*-$arch\.exe$" } | Select-Object -First 1
        if (-not $asset) {
            throw "Could not find Windows installer asset for arch '$arch' in release $targetTag."
        }
        $installerPath = Join-Path $env:TEMP $asset.name
        if ($DryRun) {
            Write-Plan "Would download $($asset.browser_download_url) -> $installerPath"
            Write-Plan "Would stop running mcpproxy processes and run silent setup (/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS)"
        } else {
            Write-Info "Downloading $($asset.name) ($([math]::Round($asset.size / 1MB, 1)) MB)..."
            Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $installerPath -UseBasicParsing
            Stop-McpProxyProcesses
            Write-Info "Running silent installer..."
            $proc = Start-Process -FilePath $installerPath -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS" -Wait -PassThru
            if ($proc.ExitCode -ne 0) {
                throw "MCPProxy installer exited with code $($proc.ExitCode)"
            }
            Remove-Item -LiteralPath $installerPath -Force -ErrorAction SilentlyContinue
            $proxyExe = Find-McpProxyExe
            $installedVer = Get-InstalledMcpProxyVersion $proxyExe
            if (-not $proxyExe) {
                throw "MCPProxy installation completed, but mcpproxy.exe could not be located."
            }
            Write-Ok "Installed MCPProxy $installedVer at $proxyExe"
        }
    }
}

# ---------------------------------------------------------------------------
# Step 2: Load Existing Config & Secrets
# ---------------------------------------------------------------------------
Write-Section "Step 2: Secrets & API Key"
$existingConfig = $null
if (Test-Path -LiteralPath $ConfigPath) {
    $existingConfig = ([System.IO.File]::ReadAllText($ConfigPath, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
    Write-Info "Loaded existing config from $ConfigPath"
}

$secrets = Load-AllSecrets $existingConfig

$apiKey = Resolve-SecretValue -Secrets $secrets -SecretKey "mcpproxy_api_key" -EnvVar "MCPPROXY_API_KEY"
if ([string]::IsNullOrWhiteSpace($apiKey)) {
    if ($DryRun) {
        $apiKey = "<auto-generated-random-api-key>"
        Write-Plan "Would generate a new random 48-byte MCPProxy api_key"
    } else {
        $apiKey = New-RandomApiKey
        Write-Ok "Generated new MCPProxy api_key ($(Mask-Secret $apiKey))"
    }
} else {
    Write-Ok "Using MCPProxy api_key ($(Mask-Secret $apiKey))"
}

# ---------------------------------------------------------------------------
# Step 3: Prepare Upstream MCP Dependencies & Server Entries
# ---------------------------------------------------------------------------
Write-Section "Step 3: Upstream MCP Servers & Dependencies"
$managedEntries = New-Object System.Collections.Generic.List[object]
$nowIso = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
$existingServers = if ($existingConfig) { @(Get-Prop $existingConfig "mcpServers" @()) } else { @() }

$availableServers = New-Object System.Collections.Generic.List[object]
foreach ($srv in $Manifest.servers) {
    $platforms = @(Get-Prop $srv "platforms" @())
    if ($platforms.Count -gt 0 -and ($platforms -notcontains "windows")) {
        Write-Info "Skipping '$($srv.name)' (not targeted for windows)."
        continue
    }
    $availableServers.Add($srv)
}

function Resolve-ServerSelection {
    param(
        [string[]]$RawTokens,
        [System.Collections.Generic.List[object]]$Available
    )
    $picked = New-Object System.Collections.Generic.List[string]
    $flat = New-Object System.Collections.Generic.List[string]
    foreach ($t in $RawTokens) {
        foreach ($part in ($t -split ",")) {
            $norm = $part.Trim().ToLowerInvariant()
            if ($norm) { $flat.Add($norm) }
        }
    }
    if ($flat.Count -eq 0 -or ($flat -contains "all")) {
        foreach ($s in $Available) { $picked.Add([string]$s.name) }
        return $picked
    }
    if ($flat -contains "none") {
        return $picked
    }
    foreach ($tok in $flat) {
        if ($tok -match '^\d+$') {
            $idx = [int]$tok - 1
            if ($idx -ge 0 -and $idx -lt $Available.Count) {
                $sn = [string]$Available[$idx].name
                if (-not $picked.Contains($sn)) { $picked.Add($sn) }
            } else {
                Write-Warn "Server index '$tok' out of range (1..$($Available.Count)); ignored."
            }
        } else {
            $match = $Available | Where-Object { ([string]$_.name).ToLowerInvariant() -eq $tok } | Select-Object -First 1
            if ($match) {
                $sn = [string]$match.name
                if (-not $picked.Contains($sn)) { $picked.Add($sn) }
            } else {
                Write-Warn "Unknown or unsupported server '$tok' for Windows; ignored."
            }
        }
    }
    return $picked
}

$selectedServerNames = New-Object System.Collections.Generic.List[string]
if ($Servers -and $Servers.Count -gt 0) {
    $selectedServerNames = Resolve-ServerSelection -RawTokens $Servers -Available $availableServers
    Write-Info ("Selected upstream server(s): {0}" -f ($(if ($selectedServerNames.Count -gt 0) { $selectedServerNames -join ", " } else { "none" })))
} elseif (-not $NonInteractive -and -not $DryRun) {
    Write-Info "Available upstream MCP servers for Windows:"
    for ($i = 0; $i -lt $availableServers.Count; $i++) {
        $s = $availableServers[$i]
        $cur = $existingServers | Where-Object { (Get-Prop $_ "name") -eq $s.name } | Select-Object -First 1
        $curState = if (-not $cur) { "not configured" } elseif (Get-Prop $cur "enabled" $false) { "enabled" } else { "disabled" }
        Write-Host ("  [{0}] {1} ({2}) [{3}] - {4}" -f ($i + 1), $s.name, $s.protocol, $curState, (Get-Prop $s "description" ""))
    }
    $choice = Read-Host "Select servers to install/update (comma-separated numbers or names, 'all', or 'none') [all]"
    if ([string]::IsNullOrWhiteSpace($choice)) {
        $selectedServerNames = Resolve-ServerSelection -RawTokens @("all") -Available $availableServers
    } else {
        $selectedServerNames = Resolve-ServerSelection -RawTokens @($choice) -Available $availableServers
    }
    Write-Info ("Selected upstream server(s): {0}" -f ($(if ($selectedServerNames.Count -gt 0) { $selectedServerNames -join ", " } else { "none" })))
} else {
    foreach ($s in $availableServers) { $selectedServerNames.Add([string]$s.name) }
    Write-Info ("Selected upstream server(s): {0}" -f ($(if ($selectedServerNames.Count -gt 0) { $selectedServerNames -join ", " } else { "none" })))
}

foreach ($srv in $availableServers) {
    $name = [string]$srv.name
    if (-not $selectedServerNames.Contains($name)) {
        Write-Info "Skipping '$name' (not selected)."
        continue
    }
    $protocol = [string]$srv.protocol
    $prev = $existingServers | Where-Object { (Get-Prop $_ "name") -eq $name } | Select-Object -First 1
    $createdIso = if ($prev -and (Get-Prop $prev "created")) { [string]$prev.created } else { $nowIso }

    if ($protocol -eq "streamable-http") {
        $url = [string]$srv.url
        $auth = Get-Prop $srv "auth"
        $enabled = [bool](Get-Prop $srv "enabled" $true)
        $headers = [ordered]@{}

        if ($auth -and (Get-Prop $auth "type") -eq "bearer") {
            $secretKey = [string](Get-Prop $auth "secret_key" "")
            $envVar = [string](Get-Prop $auth "env_var" "")
            $promptText = [string](Get-Prop $auth "prompt" "$name Bearer Token")
            $token = Strip-BearerPrefix (Resolve-SecretValue -Secrets $secrets -SecretKey $secretKey -EnvVar $envVar)

            if ([string]::IsNullOrWhiteSpace($token) -and (-not $NonInteractive) -and (-not $DryRun)) {
                Write-Host ""
                $entered = Read-Host "Enter $promptText (press Enter to skip and leave '$name' disabled)"
                $token = Strip-BearerPrefix $entered
            }

            if ([string]::IsNullOrWhiteSpace($token)) {
                $enabled = $false
                Write-Warn "Server '$name': no token provided -> configured as DISABLED (set $secretKey in mcp-secrets.local.json or env $envVar later)."
            } else {
                $headers["Authorization"] = "Bearer $token"
                Write-Ok "Server '$name': streamable-http ready (token $(Mask-Secret $token))"
            }
        }

        $entry = [ordered]@{
            quarantined = $false
            name = $name
            url = $url
            protocol = "streamable-http"
            oauth = $null
            enabled = $enabled
            created = $createdIso
            updated = $nowIso
        }
        if ($headers.Count -gt 0) {
            $entry["headers"] = $headers
        }
        $managedEntries.Add($entry)
        continue
    }

    if ($protocol -eq "stdio") {
        $installer = [string](Get-Prop $srv "installer" "")

        if ($installer -eq "npm-global") {
            $pkg = [string]$srv.package
            $entryRel = ([string]$srv.entrypoint_rel) -replace '/', '\'
            $nodeExe = Get-NodeExePath
            $npmCmd = Get-Command "npm.cmd" -ErrorAction SilentlyContinue
            if (-not $npmCmd) { $npmCmd = Get-Command "npm" -ErrorAction SilentlyContinue }

            if (-not $nodeExe -or -not $npmCmd) {
                Write-Warn "Server '$name': Node.js/npm not found in PATH. Install Node.js LTS first, then re-run. Skipping '$name'."
                continue
            }

            $npmRoot = Get-NpmGlobalRoot
            $entryFull = if ($npmRoot) { Join-Path $npmRoot $entryRel } else { "" }

            if (-not $SkipDeps) {
                if (-not $entryFull -or -not (Test-Path -LiteralPath $entryFull)) {
                    if ($DryRun) {
                        Write-Plan "Would install npm global package: npm install -g $pkg"
                    } else {
                        Write-Info "Installing global npm package: $pkg ..."
                        & $npmCmd.Source install -g $pkg
                        if ($LASTEXITCODE -ne 0) {
                            throw "Failed to install npm global package $pkg"
                        }
                        $npmRoot = Get-NpmGlobalRoot
                        $entryFull = Join-Path $npmRoot $entryRel
                    }
                } else {
                    Write-Ok "npm package $pkg already installed ($entryFull)"
                }
            }

            if (-not $DryRun -and (-not $entryFull -or -not (Test-Path -LiteralPath $entryFull))) {
                Write-Warn "Server '$name': entrypoint '$entryFull' not found. Marking disabled."
                $enabled = $false
            } else {
                $enabled = [bool](Get-Prop $srv "enabled" $true)
            }

            $argsList = New-Object System.Collections.Generic.List[string]
            $argsList.Add($entryFull)
            foreach ($a in @(Get-Prop $srv "extra_args" @())) {
                $argsList.Add([string]$a)
            }

            $envMap = [ordered]@{}
            $manifestEnv = Get-Prop $srv "env"
            if ($manifestEnv) {
                foreach ($ep in $manifestEnv.PSObject.Properties) {
                    $envMap[$ep.Name] = [string]$ep.Value
                }
            }

            $entry = [ordered]@{
                quarantined = $false
                name = $name
                protocol = "stdio"
                command = ($nodeExe -replace '\\', '/')
                args = @($argsList)
                working_dir = $env:USERPROFILE
                oauth = $null
                enabled = $enabled
                created = $createdIso
                updated = $nowIso
            }
            if ($envMap.Count -gt 0) {
                $entry["env"] = $envMap
            }
            $managedEntries.Add($entry)
            Write-Ok "Server '$name': stdio configured via $nodeExe"
            continue
        }

        if ($installer -eq "python-venv") {
            $pkg = [string]$srv.package
            $pkgVer = [string]$srv.package_version
            $pyVer = [string](Get-Prop $srv "python_version" "3.12")
            $srcScriptRel = [string]$srv.source_script
            $srcScriptFull = Join-Path $SkillRoot ($srcScriptRel -replace '/', '\')
            $targetSubdir = [string](Get-Prop $srv "target_subdir" $name)
            $scriptName = [string](Get-Prop $srv "script_name" "background.py")
            $targetDir = Join-Path $DataDir $targetSubdir
            $targetScript = Join-Path $targetDir $scriptName
            $venvDir = Join-Path $targetDir "venv"
            $venvPython = Join-Path $venvDir "Scripts\python.exe"
            $pkgSpec = if ($pkgVer) { "$pkg==$pkgVer" } else { $pkg }

            if (-not (Test-Path -LiteralPath $srcScriptFull)) {
                throw "Bundled script not found: $srcScriptFull"
            }

            if ($DryRun) {
                Write-Plan "Would copy $srcScriptFull -> $targetScript"
                if (-not $SkipDeps) {
                    Write-Plan "Would ensure Python venv at $venvDir with $pkgSpec"
                }
            } else {
                if (-not (Test-Path -LiteralPath $targetDir)) {
                    New-Item -ItemType Directory -Path $targetDir -Force | Out-Null
                }
                Copy-Item -LiteralPath $srcScriptFull -Destination $targetScript -Force
                Write-Ok "Synced $scriptName -> $targetScript"

                if (-not $SkipDeps) {
                    $needInstallPkg = $true
                    if (Test-Path -LiteralPath $venvPython) {
                        try {
                            $curVer = (& $venvPython -c "from importlib.metadata import version; print(version('$pkg'))" 2>$null | Select-Object -First 1)
                            if ($curVer -and ($curVer.Trim() -eq $pkgVer)) {
                                $needInstallPkg = $false
                                Write-Ok "Python venv already has $pkgSpec ($venvPython)"
                            }
                        } catch {
                            $needInstallPkg = $true
                        }
                    }

                    if ($needInstallPkg) {
                        $uvCmd = Get-Command "uv.exe" -ErrorAction SilentlyContinue
                        if (-not $uvCmd) { $uvCmd = Get-Command "uv" -ErrorAction SilentlyContinue }

                        if ($uvCmd) {
                            if (-not (Test-Path -LiteralPath $venvPython)) {
                                Write-Info "Creating Python $pyVer venv via uv at $venvDir ..."
                                & $uvCmd.Source venv --python $pyVer $venvDir
                                if ($LASTEXITCODE -ne 0) {
                                    Write-Warn "uv venv --python $pyVer failed, retrying with default Python..."
                                    & $uvCmd.Source venv $venvDir
                                    if ($LASTEXITCODE -ne 0) {
                                        throw "Failed to create venv via uv at $venvDir"
                                    }
                                }
                            }
                            Write-Info "Installing $pkgSpec into $venvDir via uv ..."
                            & $uvCmd.Source pip install --python $venvPython $pkgSpec
                            if ($LASTEXITCODE -ne 0) {
                                throw "Failed to install $pkgSpec via uv pip"
                            }
                        } else {
                            $pyCmd = Get-Command "python.exe" -ErrorAction SilentlyContinue
                            if (-not $pyCmd) { $pyCmd = Get-Command "python" -ErrorAction SilentlyContinue }
                            if (-not $pyCmd) {
                                Write-Warn "Server '$name': neither uv nor python found in PATH. Install uv (recommended) or Python 3.12+ and re-run. Skipping '$name'."
                                continue
                            }
                            if (-not (Test-Path -LiteralPath $venvPython)) {
                                Write-Info "Creating Python venv at $venvDir ..."
                                & $pyCmd.Source -m venv $venvDir
                                if ($LASTEXITCODE -ne 0) {
                                    throw "Failed to create Python venv at $venvDir"
                                }
                            }
                            Write-Info "Installing $pkgSpec via pip ..."
                            & $venvPython -m pip install --upgrade $pkgSpec
                            if ($LASTEXITCODE -ne 0) {
                                throw "Failed to install $pkgSpec via pip"
                            }
                        }
                        Write-Ok "Installed $pkgSpec in $venvDir"
                    }
                }
            }

            $argsList = New-Object System.Collections.Generic.List[string]
            foreach ($fl in @(Get-Prop $srv "python_flags" @())) {
                $argsList.Add([string]$fl)
            }
            $argsList.Add($targetScript)

            $enabled = [bool](Get-Prop $srv "enabled" $true)
            if (-not $DryRun -and -not (Test-Path -LiteralPath $venvPython)) {
                Write-Warn "Server '$name': venv python missing at $venvPython. Marking disabled."
                $enabled = $false
            }

            $entry = [ordered]@{
                quarantined = $false
                name = $name
                protocol = "stdio"
                command = $venvPython
                args = @($argsList)
                oauth = $null
                enabled = $enabled
                created = $createdIso
                updated = $nowIso
            }
            $managedEntries.Add($entry)
            Write-Ok "Server '$name': stdio configured via $venvPython"
            continue
        }
    }
}

# ---------------------------------------------------------------------------
# Step 4: Write ~/.mcpproxy/mcp_config.json (Upsert Managed Servers)
# ---------------------------------------------------------------------------
Write-Section "Step 4: Write MCPProxy Config"
$configObj = $null
if ($existingConfig) {
    $configObj = $existingConfig
    Set-Prop $configObj "listen" $Listen
    Set-Prop $configObj "data_dir" $DataDir
    Set-Prop $configObj "api_key" $apiKey
    Set-Prop $configObj "require_mcp_auth" $true
    Set-Prop $configObj "routing_mode" ([string](Get-Prop $Manifest.mcpproxy "routing_mode" "direct"))
    Set-Prop $configObj "direct_tool_response_mode" ([string](Get-Prop $Manifest.mcpproxy "direct_tool_response_mode" "full"))
} else {
    $configObj = New-DefaultMcpConfig -ListenAddr $Listen -ApiKey $apiKey
}

$managedNames = @($managedEntries | ForEach-Object { $_["name"] })
$finalServers = New-Object System.Collections.Generic.List[object]

# Preserve any existing non-managed servers (e.g., custom internal MCPs)
foreach ($oldSrv in $existingServers) {
    $oldName = [string](Get-Prop $oldSrv "name" "")
    if ($oldName -and ($managedNames -notcontains $oldName)) {
        $finalServers.Add($oldSrv)
    }
}
foreach ($mSrv in $managedEntries) {
    $finalServers.Add($mSrv)
}

Set-Prop -Object $configObj -Name "mcpServers" -Value ($finalServers.ToArray())

if ($DryRun) {
    $managedSummary = if ($managedNames.Count -gt 0) { $managedNames -join ", " } else { "none" }
    Write-Plan "Would write $ConfigPath with $($finalServers.Count) server(s) (managed updated: $managedSummary)"
} else {
    if (-not (Test-Path -LiteralPath $DataDir)) {
        New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
    }
    if (Test-Path -LiteralPath $ConfigPath) {
        $bak = Backup-FileIfExists $ConfigPath
        Write-Info "Backed up existing config -> $bak"
    }
    $jsonText = ($configObj | ConvertTo-Json -Depth 16) + "`n"
    Write-Utf8NoBom $ConfigPath $jsonText
    Write-Ok "Wrote $ConfigPath ($($finalServers.Count) server(s))"
}

# ---------------------------------------------------------------------------
# Step 5: Windows Auto-Start (Interactive Prompt unless -SkipStartup / -NonInteractive)
# ---------------------------------------------------------------------------
Write-Section "Step 5: Windows Auto-Start"
$doStartup = $false
if ($SkipStartup) {
    Write-Info "Skipped Windows auto-start (-SkipStartup)."
} elseif ($NonInteractive) {
    $doStartup = $true
} elseif ($DryRun) {
    $doStartup = $true
} else {
    $doStartup = Prompt-YesNo -Question "Configure Windows auto-start (Start-MCPProxy.ps1 + Startup folder shortcut)?" -DefaultYes $true
}

$targetLauncher = Join-Path $DataDir "Start-MCPProxy.ps1"
if ($doStartup) {
    $srcLauncher = Join-Path $McpProxyAssetRoot "Start-MCPProxy.ps1"
    if ($DryRun) {
        Write-Plan "Would copy $srcLauncher -> $targetLauncher"
        Write-Plan "Would create Startup shortcut: $StartupShortcutPath"
    } else {
        Copy-Item -LiteralPath $srcLauncher -Destination $targetLauncher -Force
        Write-Ok "Synced launcher -> $targetLauncher"

        $ws = New-Object -ComObject WScript.Shell
        $sc = $ws.CreateShortcut($StartupShortcutPath)
        $sc.TargetPath = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
        $sc.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$targetLauncher`""
        $sc.WorkingDirectory = $DataDir
        $sc.WindowStyle = 7
        $sc.Save()
        Write-Ok "Created Startup shortcut: $StartupShortcutPath"
    }
} else {
    Write-Info "Windows auto-start not configured."
}

# ---------------------------------------------------------------------------
# Step 6: AI Client Integrations (Interactive Prompt or -Clients)
# ---------------------------------------------------------------------------
Write-Section "Step 6: Client Integrations"
$clientEndpoint = Get-ClientEndpoint $Listen
$selectedClients = New-Object System.Collections.Generic.List[string]

if ($Clients -and $Clients.Count -gt 0) {
    foreach ($c in $Clients) {
        foreach ($part in ($c -split ",")) {
            $norm = $part.Trim().ToLowerInvariant()
            if ($norm -and $norm -ne "none" -and -not $selectedClients.Contains($norm)) {
                $selectedClients.Add($norm)
            }
        }
    }
} elseif (-not $NonInteractive -and -not $DryRun) {
    $hasAg = Test-Path -LiteralPath (Join-Path $env:USERPROFILE ".gemini\antigravity")
    $hasCodex = Test-Path -LiteralPath (Join-Path $env:USERPROFILE ".codex")
    $hasClaude = (Test-Path -LiteralPath (Join-Path $env:USERPROFILE ".claude.json")) -or [bool](Get-Command "claude" -ErrorAction SilentlyContinue)

    Write-Info "Select which AI clients should connect to MCPProxy ($clientEndpoint):"
    if (Prompt-YesNo -Question ("  Configure Antigravity (~/.gemini/antigravity/mcp_config.json) [detected: {0}]?" -f $hasAg) -DefaultYes $hasAg) {
        $selectedClients.Add("antigravity")
    }
    if (Prompt-YesNo -Question ("  Configure Codex (~/.codex/config.toml) [detected: {0}]?" -f $hasCodex) -DefaultYes $hasCodex) {
        $selectedClients.Add("codex")
    }
    if (Prompt-YesNo -Question ("  Configure Claude Code (~/.claude.json) [detected: {0}]?" -f $hasClaude) -DefaultYes $false) {
        $selectedClients.Add("claude")
    }
} else {
    Write-Info "No -Clients specified in non-interactive/dry-run mode; skipping client config edits."
}

foreach ($client in $selectedClients) {
    switch ($client) {
        "antigravity" { Update-AntigravityClient -Endpoint $clientEndpoint -ApiKey $apiKey }
        "codex"       { Update-CodexClient -Endpoint $clientEndpoint -ApiKey $apiKey }
        "claude"      { Update-ClaudeCodeClient -Endpoint $clientEndpoint -ApiKey $apiKey }
        default       { Write-Warn "Unknown client name '$client' (supported: antigravity, codex, claude)." }
    }
}

# ---------------------------------------------------------------------------
# Step 7: Start / Reload MCPProxy & Health Check
# ---------------------------------------------------------------------------
Write-Section "Step 7: Start & Verify"
if ($SkipStart) {
    Write-Info "Skipped starting MCPProxy (-SkipStart)."
} elseif ($DryRun) {
    Write-Plan "Would start/restart MCPProxy using $targetLauncher and verify $clientEndpoint"
} else {
    if (-not (Test-Path -LiteralPath $targetLauncher)) {
        Copy-Item -LiteralPath (Join-Path $McpProxyAssetRoot "Start-MCPProxy.ps1") -Destination $targetLauncher -Force
    }
    if (Test-McpProxyRunning $Listen $apiKey) {
        Write-Info "Restarting running MCPProxy to apply updated configuration..."
        Stop-McpProxyProcesses
    }
    Write-Info "Starting MCPProxy core and tray..."
    & $targetLauncher
    if (Test-McpProxyRunning $Listen $apiKey) {
        Write-Ok "MCPProxy is ONLINE at http://$Listen"
        $exe = Find-McpProxyExe
        if ($exe) {
            Write-Host ""
            & $exe upstream list
        }
    } else {
        Write-Warn "MCPProxy did not respond to health check at $(Get-HealthUrl $Listen). Check $DataDir\logs\main.log."
    }
}

Write-Host ""
Write-Ok "Done! Endpoint for MCP clients: $clientEndpoint"
