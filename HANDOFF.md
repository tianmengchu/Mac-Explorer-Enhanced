# Mac Explorer Enhanced — 多模型协作交接与进度同步文档

> **给接手的 AI 模型**：开始任何修改前，请先完整阅读本文档与 `AGENTS.md`。每次完成修改并提交后，请务必更新本文档底部的 **「协作同步日志」** 与 **「当前未决/待办事项」**，以便下一个模型无缝接力。

---

## 1. 项目基本信息

- **本地工作目录**：`/Users/tian/Desktop/文件系统开发/Mac-Explorer`
- **GitHub 仓库**：`https://github.com/tianmengchu/Mac-Explorer-Enhanced`（Public，`main` 分支）
- **上游来源**：`https://github.com/qixiaoyu27/Mac-Explorer`（基准 `v1.12.0`，**AGPL-3.0** 协议，必须保留原版权声明并持续以 AGPL-3.0 开源）
- **技术栈**：纯原生 Swift + AppKit（已彻底剥离根目录旧 Electron 代码），macOS 13+，Apple Silicon（arm64）
- **应用标识**：
  - 应用名：`Mac Explorer`
  - 正式版 Bundle ID：`dev.tian.mac-explorer`（定义在 `native/Sources/ExplorerCore/AppIdentity.swift`）
  - 验证版 Bundle ID：`dev.tian.mac-explorer.validation`
  - 已发布 Release：`v1.12.0`（含 `.dmg`、`.zip`、`SHA256SUMS-native.txt`）

---

## 2. 当前进度与已完成里程碑（截至 `a605a05`）

主分支 `main` 已与 `origin/main` 完全同步，所有阶段均已验收并提交：

| Commit | 阶段 / 内容 | 核心改动 |
|---|---|---|
| `4640e53` | 上游导入 | 导入 `qixiaoyu27/Mac-Explorer` v1.12.0 |
| `1f8e898` | 阶段 1：工程地基与瘦身 | 独立 Bundle ID；`#if EXPLORER_VALIDATION_CHECKS` 剥离 24 个内置测试文件与 3 处测试枚举（整包 9.2 MB → 6.5 MB）；迁出 3 项共用资源并清理 2.2 万行 Electron 遗留；拆解 `BrowserController.swift`；修复 Swift 6 `@Sendable` 警告 |
| `a320933` | 阶段 2：键位、搜索与会话 | `Backspace` 改历史后退（`Alt+↑` 上一级）；Forward `Delete` 移到废纸篓；新增 `SpotlightSearch.swift`（`MDQuery` 加速 + 内容搜索 + 网络盘/临时目录自动回退）；搜索结果页纳入标签历史栈；升级完整会话恢复 |
| `656f559` | 阶段 3：双栏分屏模式 | 新增 `BrowserController+DualPane.swift`：视图菜单/`⌘⌥2`/`⌃⇧D` 开关、可拖拽分割条与比例持久化、`F6` 焦点切换 |
| `64baae8` | 阶段 4：传输、冲突与属性写入 | 传输面板暂停/继续 + 剩余时间预估（ETA）；同名文件夹安全合并；属性窗口支持写入隐藏、只读锁定与八进制 POSIX 权限 |
| `14b2269` | 阶段 5：缓存修正 | `FilePropertiesWriter` 写隐藏属性读回前清理 `URL.resourceValues` 缓存 |
| `838a7d1` | 深度审计与 10 项修复 | 修复 `--validation` 构建失败、传输暂停跨锁竞争与 `copyfile` 回调中断暂停、目录移动合并完整可撤销（空源目录入废纸篓）、`444` 文件取消只读与符号链接防穿透、非法八进制提示、双栏 6 处交互断层（工具栏/`⌘W` 路由、激活高亮条、右栏忙碌防退出、主题联动、会话保存/恢复）、关闭上游自动更新、补齐 19 条英/繁翻译、Python 3.9 打包兼容 |
| `90de006` | 默认目录调整 | 新增内置 `desktop`（桌面）启动位置并设为默认（同时更新设置下拉菜单与用户偏好 `startLocation=desktop`） |
| `a605a05` | 文档与开源发布 | 更新 `README.md` / `README.en.md` / `README.zh-TW.md` 标注上游来源与 AGPL-3.0 变更，推送至 GitHub 并发布 Release `v1.12.0` |

---

## 3. 用户已确认的产品边界（不要擅自违背）

### ✅ 已确认保留/实现的特性
- 保持应用名 `Mac Explorer`，使用独立 Bundle ID `dev.tian.mac-explorer`
- 默认打开目录为**桌面（`desktop`）**
- `Backspace` = 历史后退（`Alt+↑` = 上一级）；Forward `Delete` = 移到废纸篓
- Spotlight 极速搜索 + 内容搜索 + 搜索页入标签历史栈 + 完整会话恢复
- 双栏分屏、传输暂停/ETA、同名目录安全合并（可撤销）、属性写入（隐藏/只读/POSIX 权限）

### ❌ 用户明确决定「不做」的项（未经用户重新确认，勿擅自添加）
- 不做「Windows / macOS」全局快捷键方案一键切换
- 不做侧边栏拖拽调宽
- 不做图标/平铺视图二维方向键导航改造
- 不做 `⌘⇧T` 重新打开已关闭标签页

---

## 4. 核心代码地图

- **身份与配置**：`native/Sources/ExplorerCore/AppIdentity.swift`
- **搜索与会话**：
  - `native/Sources/ExplorerCore/SpotlightSearch.swift`（`MDQuery` 本地极速/内容搜索）
  - `native/Sources/ExplorerCore/FileSearch.swift`（递归搜索与 Spotlight 回退调度）
  - `native/Sources/ExplorerCore/NativeSessions.swift`（`NativeSavedTab` / `NativeSavedWindow` 含双栏与搜索状态、`NativeStartLocation` 默认 `.desktop`）
- **文件操作、传输与属性**：
  - `native/Sources/ExplorerCore/FileTransferControl.swift`（暂停/取消 `NSCondition`、`copyfile` 回调中断暂停）
  - `native/Sources/ExplorerCore/FileActions.swift`（安全传输、同名文件替换、同名目录可撤销合并）
  - `native/Sources/ExplorerCore/FileProperties.swift`（`FilePropertiesReader` & `FilePropertiesWriter`）
- **主控制器（已按职责拆分为 6 个文件）**：
  - `native/Sources/MacExplorerNative/BrowserController.swift`（核心状态、存储属性、布局、`deinit`）
  - `native/Sources/MacExplorerNative/BrowserController+DualPane.swift`（双栏容器、拖拽分割条、焦点路由 `activePaneBrowser`）
  - `native/Sources/MacExplorerNative/BrowserController+Views.swift`（表格/网格数据源、分组、拖放）
  - `native/Sources/MacExplorerNative/BrowserController+TabsAndSearch.swift`（标签、搜索、会话恢复）
  - `native/Sources/MacExplorerNative/BrowserController+Menus.swift`（菜单、命令分发、属性/设置弹窗）
  - `native/Sources/MacExplorerNative/BrowserController+FileOperations.swift`（新建、重命名、复制粘贴、删除、撤销重做、压缩包）
- **多语言词条**：`native/Resources/locales/en.json`、`native/Resources/locales/zh-TW.json`

---

## 5. 构建、测试与避坑清单

### 常用构建与验证命令（均在仓库根目录执行）
```sh
# 正式版与验证版构建（改完代码后两者都必须编译通过）
python3 -I native/scripts/build.py
python3 -I native/scripts/build.py --validation

# 必跑回归检查
python3 -I native/scripts/check-localization.py
python3 -I native/scripts/check-core.py
python3 -I native/scripts/check-deletion-ui.py
python3 -I native/scripts/check-transfer-ui.py
python3 -I native/scripts/check-icons.py
python3 -I native/scripts/check-desktop.py
python3 -I native/scripts/check-trash.py
python3 -I native/scripts/check-native-install.py
python3 -I native/scripts/smoke.py --validation

# 打包发布 DMG / ZIP / SHA256SUMS
python3 -I native/scripts/package-release.py
```

### ⚠️ 踩过的坑与硬性纪律
1. **扩展文件禁止存储属性（尤其是条件编译块内）**：`#if EXPLORER_DELETION_TESTS` 等宏下的存储属性必须留在 `BrowserController.swift` 主类体中，否则 `build.py --validation` 和 `check-deletion-ui.py` 会编译失败。
2. **新增中文文案必须补翻译**：代码中每新增一处 `NL("...")` 或 `failure("...")` 中文文案，必须同步添加到 `native/Resources/locales/en.json` 和 `zh-TW.json`，否则 `check-localization.py` 会报错。
3. **工具链版本注意**：本机为 Swift 6.4 + macOS 自带 Python 3.9。手写 Python 脚本不要用 Python 3.11+ API（如 `hashlib.file_digest`）；手工链接 SwiftPM 中间产物的检查脚本需传 `--build-system native`。
4. **文件安全红线**：绝不静默覆盖或永久删除用户文件；所有破坏性测试仅在新建临时目录运行；修改符号链接属性时禁止 `chmod` 穿透目标；修改 `URLResourceValues` 后若需读回校验，务必先调用 `removeAllCachedResourceValues()`。
5. **上游更新隔离**：`Application.swift` 默认关闭对上游 `qixiaoyu27/Mac-Explorer` 的自动更新轮询（需 `enableUpstreamUpdateChecks` 显式开启），勿重新默认打开，否则会因 Bundle ID 不匹配导致更新失败。
6. **不激活前台窗口 & 不强覆盖运行中应用**：自动化检查禁止使用 `--foreground` / `--direct-launch`；更新 `/Applications/Mac Explorer.app` 前先检查 `pgrep -fl MacExplorerNative`。
7. **GitHub 推送技巧**：若本机网络下 `git push` 遇 HTTP/2 超时，可使用 `git -c http.version=HTTP/1.1 -c http.postBuffer=524288000 push`。

---

## 6. 当前未决 / 可选后续事项

- [ ] **本地安装同步提醒**：`90de006`（默认启动文件夹改为桌面）已编入 `native/output/Mac Explorer.app` 并打进 Release `v1.12.0`，但上次构建时用户正打开着 `/Applications/Mac Explorer.app` 未强退覆盖。若需将最新构建安装到 `/Applications/Mac Explorer.app`，请先退出运行中的 `Mac Explorer` 再执行 `rm -rf "/Applications/Mac Explorer.app" && ditto "native/output/Mac Explorer.app" "/Applications/Mac Explorer.app"`。
- [ ] **可选增强**：属性写入接入 `⌘Z` 撤销栈；在真实 NAS/SMB 与 5–10 万文件大目录做实机性能与边界压测；后续若发新版记得递增 `native/VERSION` 再打包发布新 tag。

---

## 7. 协作同步日志（每次修改后由当前 AI 追加）

| 日期 | 模型 / 助手 | Commit | 改动摘要 | 验证状态 | 备注 / 交接给下一位 |
|---|---|---|---|---|---|
| 2026-12-14 ~ 2026-12-15 | Antigravity (Claude Opus 5.5 / Gemini 4 Neon) | `1f8e898` ~ `a605a05` | 完成阶段 1–5 全部开发、10 项审计修复、默认打开桌面、README 来源标注、推送 GitHub 并发布 `v1.12.0` Release | 全量 10 套检查脚本 + 349 项 AppKit 回归 + 专项边缘测试全部通过 | 见第 6 节本地 `/Applications` 覆盖提醒；开始新功能前先 `git pull` 并确认当前分支干净 |
