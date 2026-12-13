# RecallGlass v2 开发规范与架构红线

本项目为 **RecallGlass v2**（SwiftUI + SwiftData，最低系统要求 **iOS 26.0**，使用 **XcodeGen + GitHub Actions** 构建）。底层解析器与本地媒体归档模块复用现有实现，**UI、导航与状态管理严格遵循 100% 原生极简架构**。

---

## 一、产品范围边界（严禁私自扩项）

1. **主导航结构**：原生 `TabView` 底部包含 **瀑布流 / 添加（居中拦截触发新建链接 Sheet）/ 分类**，并保留顶部原生 `+` 按钮入口。
2. **核心链路**：
   - 链接获取与归档：粘贴链接 / 剪贴板识别 / 系统 Share Extension → Extractor 解析 → 本地下载归档 → SwiftData 落库。
   - 瀑布流展示：双列不等高视觉瀑布流（利用 `coverAspectRatio` 预占坑，零跳动），原生搜索，点击卡片原生缩放进入详情页查看图文/实况图/视频。
   - 按来源分类：按 `SourcePlatform` 自动聚合为双列 Bento 拼图白卡，覆盖三种数量状态：**1 条单图铺满**、**2 条左右对半分**、**3 条及以上左 1 大右 2 小**（避免 2 条时出现留白块），点击原生缩放进入该来源瀑布流子页。
   - 大图预览（`MediaLightboxView`）：使用原生 `.fullScreenCover` 与原生缩放/翻页，**严禁**手写 `DragGesture + offset` 模拟下拉关闭，避免手势冲突。
3. **明令禁止的功能**：严禁引入局域网/有线互传（LAN/USB/Bonjour/HTTP Server）、AI 对话、文本高亮、自定义文件夹管理与拖拽、或自定义拟物卡片。

---

## 二、视觉与交互红线（全程严格遵守）

1. **100% 原生导航与转场**
   - 所有导航、标题栏、工具栏、搜索、弹窗、菜单与缩放转场必须使用 iOS 26 原生 API：`TabView`、`NavigationStack`、`.navigationTitle`、`.toolbar`、`.searchable`、`.sheet`、`.fullScreenCover`、`.contextMenu`、`.navigationTransition(.zoom)`。
   - **严禁**隐藏系统导航栏手绘顶栏（不得复用自定义毛玻璃顶栏）。
   - **严禁**使用 `overlay` / `ZStack` + `offset` + `DragGesture` 模拟二级页面、弹窗、抽屉或侧滑返回。

2. **严禁手写坐标与延时编排**
   - **严禁**使用 `GeometryReader` / `onGeometryChange` 采集坐标做跨容器飞入动画，禁止手写坐标插值或用 `matchedGeometryEffect` 替代原生转场。
   - **严禁**在 View 层使用 `DispatchQueue.main.asyncAfter` 或裸 `Task.sleep` 编排动画阶段、控制 TabBar 显隐或延迟切换视图状态。

3. **防命名空间与导航栈冲突**
   - 不同转场链路（如「瀑布流卡片 → 详情页」、「分类来源卡 → 来源子瀑布流」、「来源子瀑布流卡片 → 详情页」）必须使用**各自独立的 `@Namespace`**，严禁跨层级复用同一个命名空间或重复 `sourceID`。
   - **严禁**嵌套 `NavigationStack`（每个 Tab 顶层仅允许存在一个 `NavigationStack`）。

4. **视觉克制与 120Hz 布局稳定**
   - 整体采用浅暖灰微点阵底纹 + 纯白连续圆角卡片（`RoundedRectangle(cornerRadius:style:.continuous)`），严格保持**内外圆角同心**（`innerRadius = outerRadius - padding`）。
   - 所有封面与异步媒体必须提前使用 `coverAspectRatio` / 固定 `aspectRatio` 锁定尺寸占坑，严禁加载完成后撑开或挤动下方视图。
   - 必须复用图片降采样内存缓存 `ImageMemoryCache`（`CGImageSource` 后台降采样），严禁在主线程同步解码原图，保障双列瀑布流 120Hz 顺滑滚动。

5. **小文件原则与自定义动画审批**
   - **单个 SwiftUI View 文件不得超过 250 行**，超出必须拆分为独立子视图或辅助组件文件。
   - 如确需超出系统原生 API 的自定义动画，必须先向用户说明原生 API 无法满足的原因，经确认后再编码。
