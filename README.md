# SiriRemoteMini

用 Apple TV 的 Siri Remote 控制 Mac 的 macOS 選單列小工具，適合把 Mac mini 接上電視使用。遙控器的觸控面就像一個小觸控板，可以移動游標、點擊、拖曳和捲動網頁，實體按鍵則用來導覽、播放／暫停及調整音量。不需要安裝瀏覽器擴充功能。

> **Siri 鍵與麥克風：** Siri 鍵只會開啟 macOS 的 Siri。本程式不會擷取或傳送遙控器麥克風的聲音，語音輸入需要使用 Mac 本身或外接的麥克風。Mac mini 沒有內建麥克風，如果沒有接上其他麥克風，Siri 會開啟但聽不到聲音。

## 觸控面操作

觸控面固定為觸控板，不需要切換模式：

- **中央或左側開始滑動：** 移動游標。小幅移動較慢，方便精準對準；大幅移動會加速。
- **按下觸控面：** 滑鼠左鍵。在游標區域內按住後滑動可以拖曳；長按的功能依前景 App 而定（見下表）。
- **從右側邊緣開始滑動：** 上下捲動頁面。

### 網頁式下拉：直覺式滑動捲動

要瀏覽網頁或其他可捲動的內容時，**把手指放在遙控器觸控面的右側邊緣，再往上或往下滑動**。網頁式下拉採直覺式操作：本程式會依照手指上下移動的方向和距離，送出連續的像素級捲動事件，不必一直按方向鍵。滑得多就捲得多，手指停止或抬起就停止；抬起後不會有慣性捲動。預設為自然捲動：手指向下滑動會把頁面內容往下拉，捲回上方的內容；手指向上滑動，頁面內容會跟著往上移，顯示下方的內容。這是單純的捲動功能，不會觸發瀏覽器的「下拉重新整理」。

```text
遙控器觸控面（上方朝前）
┌─────────────────────┬─────┐
│                     │  ↑  │
│     移動游標        │ 捲動 │  ← 右側 20%
│                     │  ↓  │
└─────────────────────┴─────┘
```

- 預設的捲動區是觸控面從左往右 **80% 到 100%** 的範圍，也就是最右側約五分之一。
- **手勢由手指最初接觸的位置決定。** 從右側開始，整個滑動過程都是捲動，即使中途滑出右側區域也一樣，而且游標不會移動。從中央開始，即使滑到右側，仍然只會移動游標。
- 要切換捲動和移動游標，先抬起手指，再從想用的區域重新開始。指頭滑到底時，也可以抬起手指，放回右側再滑一次。
- 捲動只支援垂直方向，左右移動不會產生水平捲動。舊版那種在觸控面上輕掃、直接送方向鍵的模式已不再使用；觸控面只會移動游標或捲動。
- 捲動區大小（`rightEdgeScrollThreshold`）、捲動靈敏度（`scrollSensitivity`）和游標靈敏度（`trackpadSensitivity`）都可以在設定檔調整。

## 支援的遙控器

**實測結果：第四代 Siri Remote 的體感最好。** 在 Mac mini（macOS 27.3.1）上實際使用過第一代、第三代和第四代，其中第四代的操作感覺最佳。作者實測時，休眠後第一代大約要 3～4 秒才能操作，第四代在 1 秒內就能喚醒並操作。

| 世代 | 型號 | Product ID | 實測情況 |
| --- | --- | --- | --- |
| 第一代（黑色玻璃觸控面） | A1513、A1962 | `0x0266`、`0x026D` | 實際使用過 A1962；可用，但休眠後恢復操作較慢。沒有實體方向環。 |
| 第二代（鋁合金、Lightning） | A2540 | `0x0314` | 程式已加入支援，沿用鋁合金遙控器的行為，**尚未用實體遙控器驗證**。 |
| 第三代（鋁合金、USB-C） | A2854 | `0x0315` | 實際使用過，操作正常。 |
| 第四代（鋁合金、USB-C） | — | `0x0316` | **實測體感最好**，沿用第三代的按鍵對應。 |

## 按鍵功能

預設按住 0.45 秒以上視為長按。

| 按鍵 | 短按 | 長按 |
| --- | --- | --- |
| 觸控面／中央選擇鍵 | 滑鼠左鍵；按住並在游標區域內移動可拖曳 | 一般為滑鼠右鍵；Infuse 為全螢幕（Control+Command+F）；TV、IINA、VLC、QuickTime 為 F |
| 方向環 上／下／左／右 | 鍵盤方向鍵 | 無 |
| MENU／返回 | Escape | 無 |
| TV／Home | 指揮中心（Mission Control） | 一般為 Command+Tab；Safari、Chrome、Arc 為下一個分頁（Command+Shift+]） |
| 播放／暫停 | 一般為播放／暫停；Infuse、TV、IINA、VLC、QuickTime 為空白鍵 | 關閉螢幕（睡眠顯示器） |
| 音量 + ／音量 − | 提高／降低音量 | 長按音量 − 為靜音 |
| 靜音（鋁合金遙控器） | 靜音 | 無 |
| Siri | 開啟 macOS Siri | 開啟 macOS Siri |
| 電源（鋁合金遙控器） | 忽略，避免誤觸 | 關閉螢幕 |
| 電源（第一代） | 關閉螢幕 | 無 |

## 系統需求與權限

- **macOS 13 Ventura 或更新版本**（部署目標）。目前實際使用的環境是 macOS 27.3.1 的 Apple 晶片 Mac mini，其他 macOS 版本和 Intel Mac 尚未實測。
- 一支已在「系統設定 → 藍牙」中與 Mac 配對的 Siri Remote。
- 自行建置需要 Xcode 或 Command Line Tools，Swift 5.9 以上。執行測試需要支援 Swift Testing 的工具鏈（Swift 6 以上）。
- 在「系統設定 → 隱私權與安全性」開啟以下權限，也可以從本程式的選單列項目點選前往：
  - **輔助使用（Accessibility）：** 讓程式送出滑鼠點擊、捲動和鍵盤事件。
  - **輸入監控（Input Monitoring）：** 讓程式讀取並接管遙控器的按鍵。
- 藍牙配對與連線由 macOS 系統負責。本程式透過 IOKit HID 讀取遙控器，沒有另外要求藍牙權限。
- 預設會**獨佔接管遙控器的按鍵介面**，避免同一按鍵產生重複動作；獨佔失敗時會退回共享模式。觸控面仍保留給系統的多點觸控框架。

## 建置與安裝

```bash
cd SiriRemoteMini
./build_app.sh
swift test
```

建置完成後會產生 `dist/SiriRemoteMini.app`。從選單列結束舊版 SiriRemoteMini 後，再安裝：

```bash
ditto dist/SiriRemoteMini.app /Applications/SiriRemoteMini.app
open /Applications/SiriRemoteMini.app
```

本程式不會顯示在 Dock，只會出現在螢幕上方的選單列。**第一次從 `/Applications` 啟動時，會自動加入登入項目**；不需要的話，可在選單列取消勾選「登入時自動啟動」。

### Bundle ID 與簽章

- 預設 Bundle ID 是佔位用的 `com.example.SiriRemoteMini`。建議在 `build_app.sh` 中改成自己的反向網域名稱，或用 `BUNDLE_ID` 環境變數指定。變更 Bundle ID 後，macOS 會把它視為不同的 App，需要重新授予權限。
- 預設使用 ad-hoc 簽章（`SIGN_IDENTITY=-`），不會自動使用鑰匙圈裡的憑證。使用 ad-hoc 簽章時，重新建置後可能需要再次授予輔助使用和輸入監控權限。
- 若要用自己的憑證簽章，設定 `SIGN_IDENTITY`。可用 `security find-identity -v -p codesigning` 查看可用的憑證。

```bash
# 自訂 Bundle ID
BUNDLE_ID=com.yourname.SiriRemoteMini ./build_app.sh

# 使用自己的簽章憑證
SIGN_IDENTITY="Your Signing Identity" BUNDLE_ID=com.yourname.SiriRemoteMini ./build_app.sh

# 指定建置與輸出目錄（預設為 .build/ 和 dist/）
BUILD_DIR=/tmp/siri-build DIST_DIR=/tmp/siri-dist ./build_app.sh
```

建置腳本會覆寫輸出目錄中的 `SiriRemoteMini.app`，請不要把 `DIST_DIR` 設成 `/Applications`。腳本本身不會自動安裝 App。

## 自訂設定

第一次啟動會建立 `~/.config/siri-remote-mini/config.json`。可從選單列開啟，修改後選擇「重新載入設定檔」。

- `globalProfile` 是全域按鍵設定，`appProfiles` 可依前景 App 的 Bundle ID 覆寫部分按鍵。
- 在所有 App 中，觸控面短按固定為左鍵、方向鍵固定送出鍵盤方向鍵、MENU／返回短按固定為 Escape。
- `seizeDevice` 設為 `false` 可改用共享模式。
- 檔案中的 `defaultMode`、`preferredMode`、`swipeDeadzone`、`swipeCooldown` 是舊版留下的欄位，目前不影響操作。
- `invertY` 預設為 `true`，會**同時**影響游標和捲動的垂直方向。
- 注意：如果設定檔不是有效的格式，程式載入時會退回預設值並覆寫該檔案。修改前建議先備份。

## 閒置自動停止

連續 **180 秒（3 分鐘）**沒有觸碰觸控面或按下按鍵，程式會停止讀取觸控資料，以節省遙控器電力。程式每 5 秒檢查一次，所以實際停止時間可能比 3 分鐘晚幾秒；手指仍放在觸控面上時不會停止。

停止期間實體按鍵仍然可用，**按下任一有對應功能的實體按鍵**即會恢復觸控，該按鍵也會執行原本的功能。遙控器重新連線時也會恢復。這個時間固定寫在 `Sources/RemoteCore/TouchIdlePolicy.swift`，無法從 `config.json` 修改。

## 專案結構

| 路徑 | 內容 |
| --- | --- |
| `Sources/SiriRemoteMini/` | 選單列 App、HID 讀取、觸控資料橋接、事件送出 |
| `Sources/RemoteCore/` | 遙控器型號、按鍵解碼、手勢判斷、設定檔、閒置邏輯 |
| `Sources/CMultitouchShim/` | 動態載入 MultitouchSupport 的 C 介面 |
| `Tests/RemoteCoreTests/` | 核心邏輯單元測試 |
| `build_app.sh` | 建置、打包並簽章 |

## 已知限制

- 觸控功能依賴 macOS 未公開的 `MultitouchSupport.framework`，未來的 macOS 更新可能使它失效。
- 無法使用遙控器內建的麥克風，原因見本文開頭。
- 不支援水平觸控捲動、多指手勢（只讀取第一個觸點）或慣性捲動。
- 第一代遙控器沒有實體方向環，休眠後恢復操作也比第四代慢。第二代尚未實機驗證。
- 同時連接多支觸控家族相同的遙控器時，程式可能會接上不只一支觸控面；建議一次只使用一支。
- 選單列介面只有繁體中文。
- 程式會把診斷紀錄寫入 `~/Library/Logs/SiriRemoteMini-diag.log`，其中包含按鍵事件和部分觸控座標。紀錄只存在本機，且程式不會自動清除，需要時請自行刪除。分享給他人前請先檢查內容。
- 本儲存庫只提供原始碼，沒有提供經過 Apple 公證（notarization）的預先建置版本。

## 參考

讀取並單獨接管遙控器按鍵介面的做法，參考了 [adriel/siri-remote-control](https://github.com/adriel/siri-remote-control)。

## 免責聲明

本專案是非官方的個人專案，與 Apple Inc. 無關，也未獲 Apple 認可或贊助。Apple、macOS、Mac mini、Apple TV、Siri 和 Siri Remote 是 Apple Inc. 的商標。

## 授權

本專案採用 MIT License，詳見 `LICENSE`。

---

## English summary

SiriRemoteMini is a macOS menu bar app that lets an Apple TV Siri Remote control a Mac.

- **Cursor and clicks:** Start a swipe in the center or left part of the touch surface to move the cursor. Click the touch surface to left-click; hold and move to drag.
- **Scrolling:** Scroll by **starting a single-finger swipe on the right edge of the remote's touch surface** (the rightmost 20% by default) and moving up or down. The page scrolls continuously in proportion to the finger movement. Lift your finger and start again elsewhere to switch between scrolling and moving the cursor. By default, swiping up moves the content up to show what is further down the page, and swiping down returns toward the top. There is no momentum scrolling or pull-to-refresh.
- **Supported remotes:** The code supports the 1st, 2nd, 3rd and 4th generation Siri Remote. **In actual use, the 4th generation feels the best.** The 1st and 3rd generations were also used; the 1st generation takes longer to respond after sleep. The 2nd generation has not been tested on real hardware.
- **Microphone:** The Siri button only opens macOS Siri. The remote's microphone is not used.
- **Idle stop:** After 3 minutes without touch or button activity, the touch stream stops to save battery. Pressing a mapped physical button resumes it.
- **Requirements:** macOS 13 or later (tested on an Apple silicon Mac mini running macOS 27.3.1). Pair the remote over Bluetooth, then grant **Accessibility** and **Input Monitoring** permissions.
- **Build:** Run `./build_app.sh`, then copy `dist/SiriRemoteMini.app` to `/Applications`. The build uses ad-hoc signing by default; set `SIGN_IDENTITY` and `BUNDLE_ID` to customize signing and the placeholder bundle identifier `com.example.SiriRemoteMini`.
- **Disclaimer:** This project is not affiliated with or endorsed by Apple Inc.
- **License:** MIT (see `LICENSE`).
