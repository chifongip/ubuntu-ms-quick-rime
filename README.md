# Ubuntu IBus + Rime 微軟速成輸入法設定

這是一個整理好的 **Ubuntu IBus + Rime 微軟速成（Quick5）** 跨電腦快速部署設定庫，專注於繁體中文輸入，重現 Windows 微軟速成的操作習慣，並透過 `librime-plugin-lua` 實作繁體中文關聯字選單。

## 目錄結構

```text
ubuntu-ms-quick-rime/
├── config/
│   ├── assoc.txt             # 繁體中文關聯字詞庫
│   ├── default.custom.yaml   # Rime 全域設定（預設方案 quick5）
│   ├── ms_quick.dict.yaml    # 微軟速成碼表（含香港增補字符集字元）
│   ├── quick5.custom.yaml    # 速成方案自訂補丁（每頁 9 字、Lua 擴充與按鍵綁定）
│   ├── quick5.schema.yaml    # 微軟速成模式方案定義（繁體中文）
│   └── rime.lua              # 空白鍵分流與關聯字視窗 Lua 腳本
├── install.sh                # 一鍵安裝與部署腳本
├── .gitignore
└── README.md
```

## 微軟速成操作行為說明

### 1. 基本輸入與選字
- **每頁 9 個候選字**：`quick5.custom.yaml` 設定 `menu/page_size: 9`（支援數字鍵 `1`–`9` 選字）。
- **單碼按空白鍵直接上字**：輸入 1 碼倉頡字母（`a`–`z`）後按 `Space`，直接送出該單碼對應字（由 `rime.lua` 的 `ms_quick_processor` 處理）。
- **雙碼按空白鍵翻頁**：輸入 2 碼組字時，按 `Space` 向後翻頁（`Page_Down`），按 `-` 向前翻頁（`Page_Up`）。
- **`BackSpace` 一鍵清空組字**：組字狀態（`composing`）下按 `BackSpace`，映射為 `Escape` 直接清空整個組字碼，而非只刪一碼。

### 2. 繁體中文關聯字視窗
透過 `librime-plugin-lua` 載入 `rime.lua` 與 `assoc.txt`，在輸入文字上屏後自動彈出關聯字候選視窗（並透過 `ms_quick_assoc_filter` 過濾非關聯字項目，避免混入標點符號候選）：
- **每次打字只觸發一次**：透過鍵盤輸入上字後觸發關聯字視窗；選取關聯字後直接上字，不會連鎖再次彈出視窗。
- **關聯字視窗翻頁**：支援 `Space`、`Page_Down`、`=`、`Down` 向後循環換頁；`Page_Up`、`-`、`Up` 向前循環換頁（若候選字不超過 9 個則維持目前頁面）。
- **選字並維持中文**：按 `Shift + 1` ~ `Shift + 9` 選取對應關聯字上屏，並自動攔截隨後的 `Shift` 放開事件，維持中文輸入模式。
- **關閉視窗並切換英文**：單按左/右 `Shift` 並放開，關閉關聯字視窗並切換為英文模式（`ascii_mode`）。
- **關閉視窗並維持中文**：按 `BackSpace` 或 `Esc`，關閉關聯字視窗並維持中文輸入模式。
- **直接繼續打字**：在關聯字視窗開啟時直接按其他字母鍵，會關閉關聯字視窗並進入下一字的輸入。

## 新電腦快速部署

```bash
git clone https://github.com/chifongip/ubuntu-ms-quick-rime.git ~/ubuntu-ms-quick-rime
cd ~/ubuntu-ms-quick-rime
./install.sh
```

`install.sh` 會自動執行以下動作：
1. 檢查並安裝 `ibus-rime`、`librime-plugin-lua` 與 `rime-data-quick`（若系統已安裝則略過；若 Ubuntu apt 來源無 `rime-data-quick` 亦會自動略過，因 `config/` 已內含 `quick5.schema.yaml` 與 `ms_quick.dict.yaml`）。
2. 若目標電腦已有 `~/.config/ibus/rime/`，先備份為 `~/.config/ibus/rime.bak.<timestamp>`。
3. 將 `config/` 內的設定檔複製到 `~/.config/ibus/rime/`。
4. 刪除 `~/.config/ibus/rime/build/`，若系統有 `rime_deployer` 則先行預編譯，再執行 `ibus restart` 重新載入。

部署完成後，到 Ubuntu **設定 → 鍵盤 → 輸入來源** 新增「中文（Rime）」，切換後按 `` Ctrl + ` `` 或 `F4` 選擇「**微軟速成模式**」即可使用。

## 日後手動擴充 `assoc.txt` 詞庫

`config/assoc.txt` 採用 **UTF-8 純文字** 與 **Tab 分隔**格式，每一行對應一個觸發字及其關聯字清單：

```text
<觸發字><TAB><關聯字連續字元>
```

範例（注意中間為 `Tab` 字元 `\t`，右側字元之間不加空白）：

```text
一	個些下樣般種點定次直起年天切部句步家條位款張段邊
對	於方比應手象你我面話抗他不了待此外着其稱照接她人性
```

### 更新步驟
1. 編輯專案內的 `config/assoc.txt`，新增或調整對應的 `<觸發字>\t<關聯字>` 行（若該觸發字已存在，請直接編輯同一行）。
2. 重新執行部署或同步到本機 Rime 目錄並重啟 IBus：
   ```bash
   cp config/assoc.txt ~/.config/ibus/rime/assoc.txt
   ibus restart
   ```
   （或直接執行 `./install.sh` 重新部署。）
3. 若需要備份到 GitHub，記得將更新後的 `config/assoc.txt` 提交並 push。
