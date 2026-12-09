param(
    [int]$LocalPort = 8765,
    [int]$DevicePort = 8765
)

$ErrorActionPreference = "Stop"

Write-Host "===============================================" -ForegroundColor Cyan
Write-Host " recall (RecallGlass) USB Wired Web Tunnel" -ForegroundColor Cyan
Write-Host "===============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "请确保 iPhone 已通过数据线连接电脑，且手机 App 已打开「局域网与有线互传（电脑网页 或 有线导入）」。"
Write-Host ""

$url = "http://127.0.0.1:$LocalPort"

function Open-WorkbenchBrowser {
    param([string]$TargetUrl)
    Start-Job -ScriptBlock {
        param($u)
        Start-Sleep -Seconds 2
        Start-Process $u
    } -ArgumentList $TargetUrl | Out-Null
}

$iproxy = Get-Command iproxy -ErrorAction SilentlyContinue
if ($iproxy) {
    Write-Host "[已检测到 iproxy] 正在转发 USB 端口 $LocalPort -> iPhone:$DevicePort ..." -ForegroundColor Green
    Write-Host "浏览器即将打开: $url （按 Ctrl+C 结束转发）"
    Open-WorkbenchBrowser -TargetUrl $url
    & iproxy $LocalPort $DevicePort
    exit $LASTEXITCODE
}

$pymobile = Get-Command pymobiledevice3 -ErrorAction SilentlyContinue
if ($pymobile) {
    Write-Host "[已检测到 pymobiledevice3] 正在转发 USB 端口 $LocalPort -> iPhone:$DevicePort ..." -ForegroundColor Green
    Write-Host "浏览器即将打开: $url （按 Ctrl+C 结束转发）"
    Open-WorkbenchBrowser -TargetUrl $url
    & pymobiledevice3 usbmux forward $LocalPort $DevicePort
    exit $LASTEXITCODE
}

$python = Get-Command python -ErrorAction SilentlyContinue
if ($python) {
    & python -c "import pymobiledevice3" 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[已检测到 python -m pymobiledevice3] 正在转发 USB 端口 $LocalPort -> iPhone:$DevicePort ..." -ForegroundColor Green
        Write-Host "浏览器即将打开: $url （按 Ctrl+C 结束转发）"
        Open-WorkbenchBrowser -TargetUrl $url
        & python -m pymobiledevice3 usbmux forward $LocalPort $DevicePort
        exit $LASTEXITCODE
    }
}

Write-Host "[未检测到 iproxy 或 pymobiledevice3]" -ForegroundColor Yellow
Write-Host ""
Write-Host "可选方式 1（零依赖直接文件共享 — 推荐）：" -ForegroundColor White
Write-Host "  1. 打开 Windows「Apple 设备」应用 / iTunes / 爱思助手"
Write-Host "  2. 进入 recall 的「文件共享」-> RecallSync 文件夹"
Write-Host "  3. 将 .recallpkg / .json / .txt(批量链接) / .md / 图片 / 视频拖入 Inbox/"
Write-Host "  4. 在手机「有线导入」里点击「扫描有线导入目录」即可入库"
Write-Host ""
Write-Host "可选方式 2（启用 USB 网页工作台隧道）：" -ForegroundColor White
Write-Host "  执行: pip install -U pymobiledevice3"
Write-Host "  然后重新双击本脚本，即可在电脑浏览器打开 $url"
Write-Host ""
Read-Host "按回车键退出"
