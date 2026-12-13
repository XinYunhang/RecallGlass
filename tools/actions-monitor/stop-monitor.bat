@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$p = Join-Path ($env:LOCALAPPDATA) 'RecallGlassActionsMonitor\server.json'; $url = 'http://127.0.0.1:18475'; $serverPid = $null; if (Test-Path $p) { try { $j = (Get-Content $p -Raw | ConvertFrom-Json); if ($j.url) { $url = $j.url.TrimEnd('/') }; $serverPid = $j.pid } catch {} }; try { Invoke-RestMethod -Method Post -Uri ($url + '/api/shutdown') -TimeoutSec 3 | Out-Null; Write-Host 'Actions Monitor stopped.' -ForegroundColor Green } catch { if ($serverPid) { Stop-Process -Id $serverPid -Force -ErrorAction SilentlyContinue; Write-Host 'Actions Monitor process terminated.' -ForegroundColor Yellow } else { Write-Host 'No running Actions Monitor found.' -ForegroundColor Gray } }"
