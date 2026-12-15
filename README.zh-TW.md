<div align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt="Mac Explorer 圖示">
  <h1>Mac Explorer Enhanced</h1>
  <p><a href="README.md">简体中文</a> &nbsp;·&nbsp; <strong>繁體中文</strong> &nbsp;·&nbsp; <a href="README.en.md">English</a></p>
  <h3>基於開源專案 <a href="https://github.com/qixiaoyu27/Mac-Explorer">qixiaoyu27/Mac-Explorer</a> 的增強版</h3>
  <p>一款原生 macOS 檔案管理器，讓熟悉的 Windows 檔案管理習慣，在 Mac 上延續。<br>從工作文件到生活照片，為每天與檔案打交道的你而做。</p>
  <p>
    <a href="#來源與修改說明"><strong>來源與變更</strong></a> &nbsp;·&nbsp;
    <a href="#從原始碼建置與安裝">從原始碼建置</a> &nbsp;·&nbsp;
    <a href="#日常所需觸手可及">功能一覽</a> &nbsp;·&nbsp;
    <a href="https://github.com/qixiaoyu27/Mac-Explorer">上游原專案</a>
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

## 來源與修改說明

> **上游專案來源**：本專案基於 [@qixiaoyu27](https://github.com/qixiaoyu27) 開源的 **[Mac-Explorer](https://github.com/qixiaoyu27/Mac-Explorer)**（`v1.12.0`，AGPL-3.0 授權）進行二次開發與功能增強。遵循 [AGPL-3.0](LICENSE) 開源授權，本專案繼續以 AGPL-3.0 開源釋出並完整保留原作者版權聲明。

**主要改動與增強（2026-12-14 至 2026-12-15）：**
- **雙欄分割瀏覽模式**：支援檢視選單或快速鍵（`⌘⌥2` / `⌃⇧D`）一鍵開關雙欄、拖曳分隔條並記住比例、`F6` 切換左右欄焦點、焦點高亮條與雙欄工作階段還原。
- **Spotlight 極速搜尋與內容搜尋**：本機目錄優先透過 macOS Spotlight（`MDQuery`）加速搜尋，新增「包含檔案內容」篩選，並將搜尋頁納入分頁歷史堆疊。
- **完整工作階段還原**：結束重啟後還原作用中分頁、各分頁歷史、選取項目、捲動位置與雙欄配置。
- **傳輸暫停/預估時間與目錄合併**：傳輸面板新增暫停/繼續與剩餘時間預估（ETA）；同名資料夾支援安全合併並完整支援 `⌘Z` 復原。
- **屬性寫入與預設習慣調整**：支援修改隱藏、唯讀/鎖定與八進位 POSIX 權限；`Backspace` 改為上一頁、Forward `Delete` 移至垃圾桶，預設啟動資料夾改為「桌面」。
- **工程瘦身與獨立化**：切換獨立 Bundle ID（`dev.tian.mac-explorer`）、剝離 24 個內建測試檔出正式版（整包由 9.2 MB 降至 6.5 MB）、清理舊 Electron 遺留目錄並拆解 `BrowserController.swift`。

## 從原始碼建置與安裝

需要 macOS 13+、Xcode Command Line Tools 與 Python 3：

```sh
python3 -I native/scripts/build.py
ditto "native/output/Mac Explorer.app" "/Applications/Mac Explorer.app"
```

<sub>支援 macOS 13 及以上 · Apple Silicon（M 系列）。上游原版安裝套件請前往 [qixiaoyu27/Mac-Explorer Releases](https://github.com/qixiaoyu27/Mac-Explorer/releases)。</sub>

## 日常所需，觸手可及

檔案管理貫穿一天裡許多細小的時刻。找到剛下載的附件，確認一份文件，把整理好的資料交給同事——這些小事，值得一套順手的工具。

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>瀏覽，井然有序</h3>
      <p>資料在下載目錄，成品在專案資料夾，參考內容又放在另一處。用多個分頁保留各自的位置，沿目錄樹瀏覽，或輸入路徑直達目的地。</p>
      <p>把常用資料夾釘選到快速存取，也能匯入 Finder 喜好項目，讓熟悉的位置隨手可達。</p>
    </td>
    <td width="50%" valign="top">
      <h3>檢視，恰到好處</h3>
      <p>挑照片時看大圖示，整理文件時看名稱、日期和大小。八種檢視適應不同內容，每個資料夾記住自己的配置與排序。</p>
      <p>不確定是不是要找的檔案？按下空白鍵快速預覽，看過之後再決定。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>整理，順手完成</h3>
      <p>把零散的下載歸檔，為文件改個清楚的名稱，將準備好的資料打包。剪下、貼上、拖放、重新命名與復原，延續熟悉的操作順序。</p>
      <p>收到壓縮檔時，先瀏覽內容再決定解壓縮；需要分享時，也可以直接建立 ZIP。</p>
    </td>
    <td width="50%" valign="top">
      <h3>習慣，由你定義</h3>
      <p>喜歡明亮清晰，或習慣深色環境，都可以選擇，也可以跟隨系統。簡體中文、繁體中文與英文，讓介面用你熟悉的語言表達。</p>
      <p>將常用操作留在工具列，把快速鍵調成順手的組合，讓工具配合你的節奏。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>不同位置，一處瀏覽</h3>
      <p>本機文件、iCloud Drive、外接磁碟和網路共享，各有各的用途。用熟悉的導覽方式存取這些位置，減少來回尋找入口。</p>
      <p>從個人資料到共享資料夾，讓日常整理有一個清晰的起點。</p>
    </td>
    <td width="50%" valign="top">
      <h3>專案細節，隨時查看</h3>
      <p>處理程式碼專案時，透過 Git / SVN 整合查看檔案狀態與差異，依需要完成版本管理操作。</p>
      <p>不需要這些功能時，可以關閉偵測，將注意力留給眼前的檔案。</p>
    </td>
  </tr>
</table>

<br>

## 熟悉，也尊重你的選擇

### 和 Finder 一起，各得其所

你可以繼續使用 Finder，也可以在需要目錄樹、多分頁或熟悉的剪下貼上流程時開啟 Mac Explorer。它們可以共存，不必一次改變所有習慣。資料夾存取權限仍由 macOS 管理，系統整合功能由你主動開啟。

### 認真對待每一次整理

檔案裡裝著工作成果，也可能是只拍過一次的照片。一般刪除會移至系統垃圾桶；複製、移動與解壓縮遇到同名檔案時，不會默默覆寫。處理檔案時，讓結果清楚、讓必要的確認被看見，是我們看重的基本體驗。

### 免費開源，一起慢慢打磨

你可以自由使用，也可以查看原始碼、提出改進或參與開發。一處不順手的互動、一則不夠清楚的提示，都值得被認真討論。我們希望在這些具體的小事裡，讓 Mac Explorer 越來越好用。

<details>
<summary>常用快速鍵</summary>

| 操作 | 快速鍵 |
| --- | --- |
| 複製 / 剪下 / 貼上 | ⌘C / ⌘X / ⌘V |
| 新增分頁 | ⌘T |
| 前往資料夾 | ⇧⌘G |
| 搜尋 | ⌘F |
| 重新命名 | Return 或 F2 |
| 快速查看 | Space |
| 移至垃圾桶 | ⌘⌫ |
| 開啟設定 | ⌘, |

更多操作與自訂選項可在應用程式選單和設定中查看。

</details>

## 意見回饋與參與

如果某個步驟讓你停下來想了想，或某個熟悉的操作還不夠順手，歡迎 [告訴我們](https://github.com/qixiaoyu27/Mac-Explorer/issues)。描述你當時想做什麼、遇到了什麼，會幫助我們理解問題；回報問題時，請附上應用程式與 macOS 版本、重現步驟，並隱去私人資訊。

也歡迎參與程式碼、測試和文件改進，相關說明見 [開發文件](native/README.md) 與 [貢獻約定](AGENTS.md)。感謝每一位願意花時間試用、回饋和貢獻的人，讓這個專案一點點變得更完善。

<details>
<summary>版本策略</summary>

<a id="版本策略"></a>

採用 SemVer：相容修復更新 PATCH，相容功能更新 MINOR，不相容變更更新 MAJOR。版本號僅在正式發布到 GitHub 時更新，日常開發、測試和本機建置不遞增；已發布版本、tag 和附件不覆寫。

</details>

---

[AGPL-3.0 開源授權](LICENSE) · 介面圖示包含 [Lucide artwork（ISC）](native/ICON-LICENSE.txt)
