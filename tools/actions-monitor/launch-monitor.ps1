param(
    [int]$Port = 18475,
    [switch]$Console
)

$ErrorActionPreference = "Stop"

$LocalAppData = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { $env:TEMP }
$RuntimeInfoPath = Join-Path (Join-Path $LocalAppData "RecallGlassActionsMonitor") "server.json"
$ServerScript = Join-Path $PSScriptRoot "monitor-server.ps1"

function Test-MonitorHealth {
    param([string]$BaseUrl)
    try {
        $resp = Invoke-RestMethod -Uri ($BaseUrl.TrimEnd("/") + "/api/health") -TimeoutSec 5
        if ($resp -and $resp.ok -and $resp.app -eq "recallglass-actions-monitor") {
            return $resp
        }
    } catch {}
    return $null
}

function Find-AppBrowser {
    $candidates = @(
        "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        "C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        (Join-Path $env:LOCALAPPDATA "Microsoft\Edge\Application\msedge.exe")
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    try {
        $reg = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe" -ErrorAction SilentlyContinue
        if ($reg -and $reg.'(default)' -and (Test-Path $reg.'(default)')) { return $reg.'(default)' }
    } catch {}
    $chrome = "C:\Program Files\Google\Chrome\Application\chrome.exe"
    if (Test-Path $chrome) { return $chrome }
    return $null
}

function Open-Dashboard {
    param([string]$Url)
    $browser = Find-AppBrowser
    if ($browser) {
        Start-Process -FilePath $browser -ArgumentList "--app=$Url", "--window-size=840,515" | Out-Null
    } else {
        Start-Process $Url | Out-Null
    }
}

# 1. Check if server is already running
$existingUrl = $null
if (Test-Path $RuntimeInfoPath) {
    try {
        $info = ([System.IO.File]::ReadAllText($RuntimeInfoPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
        if ($info.url -and (Test-MonitorHealth -BaseUrl $info.url)) {
            $existingUrl = [string]$info.url
        }
    } catch {}
}
if (-not $existingUrl) {
    $defaultUrl = "http://127.0.0.1:$Port/"
    if (Test-MonitorHealth -BaseUrl $defaultUrl) {
        $existingUrl = $defaultUrl
    }
}

if ($existingUrl) {
    Open-Dashboard -Url $existingUrl
    exit 0
}

# 2. Launch monitor-server.ps1
if ($Console) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ServerScript -Port $Port -OpenBrowser
    exit $LASTEXITCODE
}

$argList = @(
    "-NoProfile",
    "-ExecutionPolicy", "Bypass",
    "-WindowStyle", "Hidden",
    "-File", "`"$ServerScript`"",
    "-Port", "$Port"
)
Start-Process -FilePath "powershell.exe" -ArgumentList $argList -WindowStyle Hidden | Out-Null

# 3. Wait until local server responds, then launch Edge --app window
$deadline = [datetime]::UtcNow.AddSeconds(10)
$readyUrl = $null
while ([datetime]::UtcNow -lt $deadline) {
    Start-Sleep -Milliseconds 200
    if (Test-Path $RuntimeInfoPath) {
        try {
            $info = ([System.IO.File]::ReadAllText($RuntimeInfoPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
            if ($info.url -and (Test-MonitorHealth -BaseUrl $info.url)) {
                $readyUrl = [string]$info.url
                break
            }
        } catch {}
    }
    $fallbackUrl = "http://127.0.0.1:$Port/"
    if (Test-MonitorHealth -BaseUrl $fallbackUrl) {
        $readyUrl = $fallbackUrl
        break
    }
}

if (-not $readyUrl) {
    Write-Host "Monitor server did not respond within 10s. Run with -Console to inspect output." -ForegroundColor Red
    exit 1
}

Open-Dashboard -Url $readyUrl
exit 0
