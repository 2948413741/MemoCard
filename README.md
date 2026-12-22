# 墨卡 MemoCard — iPadOS 原生复习卡片与手写便签工具

面向无 Mac 环境的 iPadOS 原生 SwiftUI 复习卡片应用，配合 GitHub Actions（`xcode-27`）云端无证书编译未签名 `.ipa`、AltStore v2 软件源（`apps.json`）与 iPad 端本地自签（Feather / KSign）构成完整开发与更新闭环。

## 核心功能

- **灵活便签卡（多内容自由组合）**：每张卡片支持同时组合 **Markdown（含离线 KaTeX LaTeX 数学公式与代码高亮）**、**多张图片** 与 **Apple Pencil 手写画布（PencilKit，支持空白/方格/横线/点阵纸纹与便签底色）**，并可按需开启 **自测答案遮罩区**。
- **掌握程度与自动归档（防积压核心）**：四级掌握度（生疏 / 模糊 / 熟悉 / 已掌握）；标为 **「已掌握」** 后自动移入独立归档区，主便签墙与桌面小部件仅展示未掌握内容，支持随时搜索、一键解档与归档随机抽查。
- **沉浸复习模式**：全屏无干扰复习队列（默认生疏优先），支持点击揭晓自测答案与底部 Liquid Glass 四级评分条。
- **多源快捷录入**：一键新建手写便签、剪贴板粘贴图片/文本、系统照片库与文件导入、相机文档扫描（`VNDocumentCameraViewController`）。
- **自定义 OpenAI 兼容 AI 助手**：在 App 设置页填入 `Base URL`、`Model` 与 `API Key`（Key 仅存本机 Keychain，不入仓库、不入备份），支持 **图片/手写 OCR 转 Markdown（含公式）** 与 **AI 提炼复习要点及自测答案**。
- **原生 WidgetKit 桌面小部件 + 快捷指令**：支持 iPad 中/大/超大尺寸、长按配置学科与“生疏优先”策略、小部件内置 **「换一张」** 与 **「已掌握」** 交互按钮及深链直达卡片。
- **离线全量备份与 Ad Hoc 诊断**：通过系统“文件”选择器导出/导入完整 JSON 备份（含图片、手写矢量与归档状态，自动剔除 API Key），并内置 `OSLogStore` 诊断日志查看与导出。

## 双包构建策略与 GitHub Secrets 配置

本项目源码严格脱敏（不包含任何证书、私钥、真实 Bundle ID 或 App Group ID）。如需云端编译出的 `.ipa` 直接匹配你的显式描述文件：

1. 在 GitHub 仓库进入 **Settings → Secrets and variables → Actions → Repository secrets**，按需添加：
   - `APP_BUNDLE_ID`：你的显式 Bundle ID（例如 `com.example.yourapp`）。不配置时默认使用 `com.personal.memocard`，也可在 Feather / KSign 签名时由签名器自动改写。
   - `APP_GROUP_ID`：描述文件中授权的 App Group（例如 `group.com.example.shared`），仅在含小部件版本生效；未配置时运行时自动降级至私有沙箱，不会闪退。
2. 推送 `v*` 标签（如 `git tag v1.0.0 && git push origin v1.0.0`）或在 Actions 页面手动运行 **Release Dual Unsigned iPad IPAs**，即可一次产出两个未签名包并自动刷新 `apps.json`：
   - `MemoCard-no-widget-unsigned.ipa`：**纯单 Target 保底版**（无扩展、无自定义 Entitlements），确保单显式 `.mobileprovision` 100% 顺利安装，并仍保留主 App 内置的 iPadOS 快捷指令（`AppIntents`）。
   - `MemoCard-with-widget-unsigned.ipa`：**含原生 WidgetKit 小部件版**（适用于通配符证书或同时拥有 `.widget` 描述文件的场景）。

## iPad 端签名安装与软件源订阅

1. 在 **Feather** 或 **KSign** 的软件源（Sources）中添加本仓库的 `apps.json` 直链：
   ```text
   https://raw.githubusercontent.com/2948413741/MemoCard/main/apps.json
   ```
2. **安装模式提醒（规避 `backloop.dev` 停服）**：请勿使用会卡在 Ready 的 Fully Local 模式，在 Feather / KSign 的 **Settings → Installation** 中切换为 **Semi Local**，或配置配对文件 + **LocalDevVPN** 改用更快的 **idevice** 本地通道。
3. 本仓库永不保存任何 `.p12` 与 `.mobileprovision`，代码签名全程仅在你的 iPad 本地完成。
