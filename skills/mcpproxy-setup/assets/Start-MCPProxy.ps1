$ErrorActionPreference = 'Stop'
$taskProxyRoot = Join-Path $env:USERPROFILE '.mcpproxy'
$taskConfigPath = Join-Path $taskProxyRoot 'mcp_config.json'
if (-not (Test-Path -LiteralPath $taskConfigPath)) {
    throw "MCPProxy config not found: $taskConfigPath"
}

$taskProxyConfig = Get-Content -LiteralPath $taskConfigPath -Raw | ConvertFrom-Json
$taskListen = if ($taskProxyConfig.listen) { [string]$taskProxyConfig.listen } else { '127.0.0.1:8080' }
$taskApiUrl = if ($taskListen -match '^https?://') { $taskListen.TrimEnd('/') } else { "http://$taskListen" }

$candidateDirs = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\mcpproxy'),
    (Join-Path $env:ProgramFiles 'mcpproxy')
)
$taskProxyProgram = $null
foreach ($dir in $candidateDirs) {
    if ($dir -and (Test-Path -LiteralPath (Join-Path $dir 'mcpproxy.exe'))) {
        $taskProxyProgram = $dir
        break
    }
}
if (-not $taskProxyProgram) {
    $cmd = Get-Command 'mcpproxy.exe' -ErrorAction SilentlyContinue
    if ($cmd) {
        $taskProxyProgram = Split-Path -Parent $cmd.Source
    }
}
if (-not $taskProxyProgram) {
    throw 'Could not locate mcpproxy.exe in standard install directories or PATH.'
}

function Start-ProxyProcess([string]$FileName, [string]$Arguments) {
    $taskStartInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $taskStartInfo.FileName = $FileName
    $taskStartInfo.Arguments = $Arguments
    $taskStartInfo.WorkingDirectory = $taskProxyRoot
    $taskStartInfo.UseShellExecute = $false
    $taskStartInfo.CreateNoWindow = $true
    $taskStartInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    # MCPProxy expects cmd.exe or a POSIX shell, not PowerShell's command syntax.
    $taskStartInfo.EnvironmentVariables['SHELL'] = $env:ComSpec
    if ($taskProxyConfig.api_key) {
        $taskStartInfo.EnvironmentVariables['MCPPROXY_API_KEY'] = [string]$taskProxyConfig.api_key
    }
    [System.Diagnostics.Process]::Start($taskStartInfo) | Out-Null
}

$taskCorePath = Join-Path $taskProxyProgram 'mcpproxy.exe'
$taskCoreRunning = Get-Process -Name 'mcpproxy' -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -eq $taskCorePath }
if (-not $taskCoreRunning) {
    Start-ProxyProcess $taskCorePath ('serve --config "' + $taskConfigPath + '" --log-to-file')
}

# The tray attaches to the same core. Wait briefly so it does not start a second one.
$taskProxyReady = $false
$statusHeaders = @{}
if ($taskProxyConfig.api_key) {
    $statusHeaders['X-API-Key'] = [string]$taskProxyConfig.api_key
}
for ($taskAttempt = 0; $taskAttempt -lt 60; $taskAttempt++) {
    try {
        $null = Invoke-RestMethod -Uri "$taskApiUrl/api/v1/status" -Headers $statusHeaders -TimeoutSec 1
        $taskProxyReady = $true
        break
    } catch {
        Start-Sleep -Milliseconds 500
    }
}
if (-not $taskProxyReady) {
    throw 'MCPProxy did not become ready. Check its local logs before starting the tray.'
}

$taskTrayPath = Join-Path $taskProxyProgram 'mcpproxy-tray.exe'
if (Test-Path -LiteralPath $taskTrayPath) {
    $taskTrayRunning = Get-Process -Name 'mcpproxy-tray' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -eq $taskTrayPath }
    if (-not $taskTrayRunning) {
        Start-ProxyProcess $taskTrayPath "--listen $taskListen"
    }
}
