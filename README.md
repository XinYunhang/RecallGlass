# recall (RecallGlass)

基于 **iOS 26 液态玻璃（Liquid Glass）** 与纯原生 **SwiftUI + SwiftData** 打造的个人多平台私人收藏夹与排版阅读器。

## 核心特性

1. **iOS 26 原生 Liquid Glass 设计**
   - 首页顶部清透青蓝渐变 `MeshGradient` + 悬浮液态玻璃顶栏与胶囊筛选条。
   - 双列瀑布流卡片（自适应封面比例、右上角 `LIVE` / 视频 / 多图数量角标、干净摘要、作者头像）。
   - 详情页重新排版：作者信息、干净可复制正文、可点击 `#标签` 胶囊、私人笔记与文本高亮摘录、BGM 试听、纵向高清媒体流。

2. **抖音 / X / 网页 智能提取与防失效归档**
   - **抖音**：优先走移动端分享页 SSR（`window._ROUTER_DATA` / `iesdouyin.com/share/...`）及 `slidesinfo` 协议解析，未命中或遇到实况动态轨缺失时自动调用共享 Cookie 的隐形 `WKWebView` 旁听补全；所有图片、视频、BGM、头像全部下载到本地沙盒永久保存。
   - **动态图片 / 实况照片（Live Photo）真实呈现**：图文中的实况图不会降级成带进度条的视频播放器，而是展示带 `LIVE` 玻璃角标的真实动态照片（轻点或长按无边框流畅播放，原生动画 WebP/GIF 亦自动播放），支持一键合成并保存到系统相册为**原生 Apple 实况照片**。
   - **X（Twitter）**：通过 FxTwitter / VxTwitter JSON 接口极速提取正文、引用推文、原图、GIF 与高清视频。

3. **系统分享扩展 + 剪贴板自动识别**
   - 支持个人付费证书下开启 App Group（`group.com.xinyunhang.recallglass`），可在抖音 / X 的系统分享菜单中直接存入 `recall`。
   - 同时支持打开 App 自动检测剪贴板中的分享口令/链接一键导入。

---

## 使用 GitHub Actions 云 Mac 自动编译 `.ipa`

1. 将 `RecallGlass` 目录推到你的 **GitHub 公开仓库**（或带免费 macOS 额度的仓库）。
2. 在仓库 **Actions** 页面选择 **Unsigned IPA** 工作流，点击 **Run workflow**（或向 `main` 分支 push 代码自动触发）。
3. 构建完成后，在 Artifacts 中下载：
   - **`Recall-Full-unsigned-ipa`**：完整包（含系统分享扩展 `RecallShareExtension.appex`，推荐用个人付费证书 / 全权限描述文件签名）。
   - **`Recall-AppOnly-unsigned-ipa`**：纯单 App 包（已移除 `PlugIns`，如果签名工具不支持多 Bundle ID 扩展，用这个包最省事）。
4. 下载 `.ipa` 后使用你的个人付费证书签名安装到运行 iOS 26 的 iPhone 上即可使用。
