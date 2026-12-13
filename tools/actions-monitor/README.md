# RecallGlass Actions Monitor

本地深色玻璃拟态 GitHub Actions 实时监控面板，默认聚焦 `XinYunhang/RecallGlass` 的 **Unsigned IPA**（`.github/workflows/unsigned-ipa.yml` / `macos-26`）工作流。

## 快速使用

- **一键启动**：双击 `start-monitor.bat`（自动启动本地后台服务 + 系统托盘图标，并以 Edge 独立桌面窗口打开面板；若后台已在运行则直接唤起面板）。
- **停止服务**：点击界面右上角 **退出服务**、右键系统托盘图标选择 **退出监控服务**，或双击 `stop-monitor.bat`。

## 主要功能

1. **实时轮询与进度估算**：进行中构建自动以 3 秒频率轮询（空闲时 12 秒，支持自定义或暂停），结合近期成功构建的各 Step 历史均值实时估算完成度与剩余时间。
2. **完整构建上下文**：展示触发 Commit SHA、Commit Message、从 `project.yml` 解析的版本号（如 `v2.3.3 (16)`）、分支/触发方式、Runner 与触发时间。
3. **完成提醒与产物拉取**：构建结束时触发提示音 + Windows 桌面/托盘通知（支持开启「完成后自动拉取」）；点击 **一键拉取产物并校验** 可高速下载并解压 `Recall-Full-unsigned.ipa`、`Recall-AppOnly-unsigned.ipa`、`archive.log` 到 `d:\Gemini\RecallGlass\_ipa\`，并自动校验 `** ARCHIVE SUCCEEDED **`。
4. **日志与多工作流查看**：支持直接在内置玻璃弹窗中搜索/查看 `archive.log`，并支持切换到仓库全部 Workflows 与任意历史 Run 明细。

## 文件说明

- `start-monitor.bat` / `launch-monitor.ps1`：一键启动器与单实例检测
- `stop-monitor.bat`：命令行停止后台服务
- `monitor-server.ps1`：PowerShell 5.1 本地 HTTP 服务、Windows 原生 SChannel/HttpWebRequest GitHub 客户端（通过 `gh auth token` 内存鉴权，规避 OpenSSL EOF）、产物拉取与系统托盘进程
- `ui/`：`index.html`、`styles.css`、`app.js` 前端面板
