# AGENTS.md — 无 Mac iPad 小工具（MemoCard / 墨卡）开发护栏

## 1. 架构与安全铁律
- 本项目在 Windows / Linux 下协作开发，**严禁**手动创建、编辑或提交 `.xcodeproj` / `project.pbxproj`。
- 所有 Target、源文件、资源与构建参数变更均通过 `project.yml` 与 `scripts/prepare_xcodegen.py`（XcodeGen）声明式维护。
- **严禁**读取、复制或向 Git 仓库提交任何 `*.p12`、`*.mobileprovision`、`*.cer`、`*.p8`、`profile.plist` 或真实 API Key。
- 真实证书的显式 `Bundle ID` 与 `App Group ID` 仅通过 GitHub Actions Secrets（`APP_BUNDLE_ID`、`APP_GROUP_ID`）在云端构建阶段注入；源码与 `apps.json` 保持脱敏占位符。

## 2. iPadOS 27 与签名兼容规范
- **严禁**设置已弃用的 `UIRequiresFullScreen = YES`，所有界面必须基于 `NavigationSplitView` 与自适应网格适配 iPad 分屏、台前调度与自由窗口缩放；禁止写死 `UIScreen.main.bounds`。
- 访问 App Groups 共享容器（`FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:)`）时**严禁**强制解包（`!`）；必须通过 `SharedStorage.shared` 统一访问并在返回 `nil` 时优雅降级至私有沙箱，防止通配符或单显式证书签名后闪退。
- 每次发版保持双包输出（`no-widget` 纯单 Target 保底版 + `with-widget` 含原生 WidgetKit 扩展版），且 `no-widget` 版本不得附带任何自定义 `.entitlements`。
- `Resources/WebRenderer/` 必须保持 100% 离线随包打包（`type: folder` 引用），禁止在 `renderer.html` 中引入外网 CDN 依赖。

## 3. 核心逻辑分层与 CI 自愈闭环
- 纯业务逻辑（掌握度归档规则、Markdown 纯文本摘要、小部件快照过滤、备份编解码、OpenAI 客户端）集中在 `Packages/MemoCardCore`，改动后必须保持 `swift test --package-path Packages/MemoCardCore` 全绿。
- 推送代码到 GitHub 后，使用 `.agents/skills/ios-ci-autofix/SKILL.md` 规定的闭环盯盘云端 `xcode-27` 编译结果；若编译失败，抓取完整日志定位修复并**提交新 commit**（不要运行 `gh run rerun --failed`）。
