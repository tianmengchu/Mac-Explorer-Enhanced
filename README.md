<div align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt="Mac Explorer 图标">
  <h1>Mac Explorer Enhanced</h1>
  <p><strong>简体中文</strong> &nbsp;·&nbsp; <a href="README.zh-TW.md">繁體中文</a> &nbsp;·&nbsp; <a href="README.en.md">English</a></p>
  <h3>基于开源项目 <a href="https://github.com/qixiaoyu27/Mac-Explorer">qixiaoyu27/Mac-Explorer</a> 的增强版</h3>
  <p>一款原生 macOS 文件管理器，让熟悉的 Windows 文件管理习惯，在 Mac 上继续。<br>从工作文档到生活照片，为每天与文件打交道的你而做。</p>
  <p>
    <a href="#来源与修改说明"><strong>来源与变更</strong></a> &nbsp;·&nbsp;
    <a href="#从源码构建与安装">从源码构建</a> &nbsp;·&nbsp;
    <a href="#日常所需触手可及">功能一览</a> &nbsp;·&nbsp;
    <a href="https://github.com/qixiaoyu27/Mac-Explorer">上游原项目</a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2013%2B-007ec6" alt="macOS 13+">
    <img src="https://img.shields.io/badge/chip-Apple%20Silicon-0e7490" alt="Apple Silicon">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0-4c8a10" alt="AGPL-3.0 license"></a>
    <a href="native/README.md"><img src="https://img.shields.io/badge/language-Swift-8641a5?logo=swift&amp;logoColor=white" alt="Swift"></a>
    <a href="native/README.md"><img src="https://img.shields.io/badge/interface-AppKit-d05b23" alt="AppKit"></a>
  </p>
</div>

<br>

## 来源与修改说明

> **上游项目来源**：本项目基于 [@qixiaoyu27](https://github.com/qixiaoyu27) 开源的 **[Mac-Explorer](https://github.com/qixiaoyu27/Mac-Explorer)**（`v1.12.0`，AGPL-3.0 协议）进行二次开发与功能增强。遵循 [AGPL-3.0](LICENSE) 开源协议，本项目继续以 AGPL-3.0 开源发布并完整保留原作者版权声明。

**主要改动与增强（2026-12-14 至 2026-12-15）：**
- **双栏 / 分屏浏览模式**：支持视图菜单或快捷键（`⌘⌥2` / `⌃⇧D`）一键开关双栏、拖拽分割条并记住比例、`F6` 切换左右栏焦点、2pt 激活栏高亮、顶部工具栏与 `⌘W` 自动路由至当前激活栏，并支持双栏会话持久化。
- **Spotlight 极速搜索与内容搜索**：本地目录优先调用 macOS Spotlight（`MDQuery`）加速搜索，新增「包含文件内容」筛选项，网络卷与临时目录自动回退递归遍历；搜索结果页纳入标签历史栈，后退/前进/切换标签不丢失搜索状态。
- **完整会话恢复**：退出重启后完整恢复活动标签、各标签历史栈、选中项、滚动位置、搜索状态以及双栏布局。
- **传输体验与安全冲突处理**：传输进度面板增加**暂停 / 继续**（支持大文件实时暂停）与**剩余时间预估（ETA）**；同名文件夹冲突新增**安全合并**（移动合并完成后空源目录移入回收站，完整支持 `⌘Z` 撤销）。
- **属性窗口写入**：常规与权限页支持修改**隐藏、只读/锁定（兼容 `uchg` 与 `444` 权限）及八进制 POSIX 权限**，带身份校验、符号链接保护、读回验证与非法输入提示。
- **默认体验调整**：`Backspace` 改为历史后退（`Alt+↑` 上一级），Forward `Delete`（`Fn+⌫` / `Del`）直接移到废纸篓；新增「桌面」启动位置并设为默认打开目录。
- **工程瘦身与独立化**：切换独立 Bundle ID（`dev.tian.mac-explorer`），将 24 个内置测试文件从正式版二进制剥离（整包由 9.2 MB 缩减至 6.5 MB），清理历史 Electron 遗留目录，将 `BrowserController.swift` 按职责拆分为 5 个文件，并补齐全部新增文案的英文/繁体翻译。

## 从源码构建与安装

需要 macOS 13+、Xcode Command Line Tools 与 Python 3：

```sh
python3 -I native/scripts/build.py
ditto "native/output/Mac Explorer.app" "/Applications/Mac Explorer.app"
```

<sub>支持 macOS 13 及以上 · Apple Silicon（M 系列）。上游原版安装包请前往 [qixiaoyu27/Mac-Explorer Releases](https://github.com/qixiaoyu27/Mac-Explorer/releases)。</sub>

## 日常所需，触手可及

文件管理贯穿一天里许多细小的时刻。找到刚下载的附件，确认一份文档，把整理好的资料交给同事——这些小事，值得一套顺手的工具。

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>浏览，有条不紊</h3>
      <p>资料在下载目录，成品在项目文件夹，参考内容又放在另一处。用多个标签页保留各自的位置，沿目录树浏览，或输入路径直达目的地。</p>
      <p>把常用文件夹固定到快速访问，也能导入 Finder 收藏夹，让熟悉的位置随手可达。</p>
    </td>
    <td width="50%" valign="top">
      <h3>查看，恰到好处</h3>
      <p>挑照片时看大图标，整理文档时看名称、日期和大小。八种视图适应不同内容，每个文件夹记住自己的布局与排序。</p>
      <p>不确定是不是要找的文件？按下空格快速预览，看过之后再决定。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>整理，顺手完成</h3>
      <p>把零散的下载归档，为文档改个清楚的名字，将准备好的资料打包。剪切、粘贴、拖放、重命名与撤销，延续熟悉的操作顺序。</p>
      <p>收到压缩包时，先浏览内容再决定解压；需要分享时，也可以直接创建 ZIP。</p>
    </td>
    <td width="50%" valign="top">
      <h3>习惯，由你定义</h3>
      <p>喜欢明亮清晰，或习惯深色环境，都可以选择，也可以跟随系统。简体中文、繁体中文与英文，让界面用你熟悉的语言表达。</p>
      <p>将常用操作留在工具栏，把快捷键调成顺手的组合，让工具配合你的节奏。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>不同位置，一处浏览</h3>
      <p>本机文稿、iCloud Drive、外接磁盘和网络共享，各有各的用途。用熟悉的导航方式访问这些位置，减少来回寻找入口。</p>
      <p>从个人资料到共享文件夹，让日常整理有一个清晰的起点。</p>
    </td>
    <td width="50%" valign="top">
      <h3>项目细节，随时查看</h3>
      <p>处理代码项目时，通过 Git / SVN 集成查看文件状态与差异，按需完成版本管理操作。</p>
      <p>不需要这些功能时，可以关闭检测，将注意力留给眼前的文件。</p>
    </td>
  </tr>
</table>

<br>

## 熟悉，也尊重你的选择

### 和 Finder 一起，各得其所

你可以继续使用 Finder，也可以在需要目录树、多标签或熟悉的剪切粘贴流程时打开 Mac Explorer。它们可以共存，不必一次改变所有习惯。文件夹访问权限仍由 macOS 管理，系统集成功能由你主动开启。

### 认真对待每一次整理

文件里装着工作成果，也可能是只拍过一次的照片。普通删除会进入系统回收站；复制、移动与解压遇到重名文件时，不会静默覆盖。处理文件时，让结果清楚、让必要的确认被看见，是我们看重的基本体验。

### 免费开源，一起慢慢打磨

你可以自由使用，也可以查看源代码、提出改进或参与开发。一处不顺手的交互、一条不够清楚的提示，都值得被认真讨论。我们希望在这些具体的小事里，让 Mac Explorer 越来越好用。

<details>
<summary>常用快捷键</summary>

| 操作 | 快捷键 |
| --- | --- |
| 复制 / 剪切 / 粘贴 | ⌘C / ⌘X / ⌘V |
| 新建标签页 | ⌘T |
| 前往文件夹 | ⇧⌘G |
| 搜索 | ⌘F |
| 重命名 | Return 或 F2 |
| 快速查看 | Space |
| 移到回收站 | ⌘⌫ |
| 打开设置 | ⌘, |

更多操作与自定义选项可在应用菜单和设置中查看。

</details>

## 反馈与参与

如果某一步让你停下来想了想，或某个熟悉的操作还不够顺手，欢迎 [告诉我们](https://github.com/qixiaoyu27/Mac-Explorer/issues)。描述你当时想做什么、遇到了什么，会帮助我们理解问题；报告故障时，请附上应用与 macOS 版本、复现步骤，并隐去私人信息。

也欢迎参与代码、测试和文档改进，相关说明见 [开发文档](native/README.md) 与 [贡献约定](AGENTS.md)。感谢每一位愿意花时间试用、反馈和贡献的人，让这个项目一点点变得更完善。

<details>
<summary>版本策略</summary>

<a id="版本策略"></a>

采用 SemVer：兼容修复更新 PATCH，兼容功能更新 MINOR，不兼容变更更新 MAJOR。版本号仅在正式发布到 GitHub 时更新，日常开发、测试和本地构建不递增；已发布版本、tag 和附件不覆盖。

</details>

---

[AGPL-3.0 开源许可](LICENSE) · 界面图标包含 [Lucide artwork（ISC）](native/ICON-LICENSE.txt)
