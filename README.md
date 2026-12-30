# apple-jyutping-highsq-raiser

透過 macOS 原生 **Vision OCR + 模擬鍵盤（CGEvent）** 自動選取高頻廣東話字詞，幫 Apple 內建「廣東話拼音（`com.apple.inputmethod.TYIM`）」拉高常用字詞的動態詞頻排序。

Boost dynamic candidate ranking in macOS built-in Cantonese Pinyin (Jyutping) by automating typing, diff-cropped Vision OCR candidate detection, and selection using frequency lists derived from [`rime/rime-cantonese`](https://github.com/rime/rime-cantonese).

## 為什麼需要這個工具？

* macOS 內建廣東話拼音的靜態詞庫位於受 SIP 保護的系統唯讀磁區，無法直接編輯字頻表。
* 新版 macOS 將輸入法候選字視窗隔離，`AXUIElement` 無法直接讀取候選字清單。
* 「替代文字」會在英文模式撞碼時直接取代。

本工具改用前後畫面差異裁切＋Vision OCR 辨識候選字視窗，並以隔離的 `.privateState` `CGEvent`（強制清空 `flags` 避免誤觸 `Fn+E` Emoji / `Fn+D` 聽寫）精準選取目標字詞，藉此訓練系統的動態學習詞庫。

## 系統權限需求 / Required Permissions

使用前請在 **系統設定 → 隱私權與安全性** 為你執行指令的 Terminal App 開啟：
1. **輔助使用（Accessibility）** — 模擬鍵盤輸入與選字
2. **螢幕錄製（Screen Recording）** — 擷取候選字視窗畫面供 Vision OCR 辨識

## 編譯與產生詞頻清單 / Build & Generate Lists

```bash
make build   # swiftc -O train_tyim.swift -o train_tyim
make lists   # 下載 rime-cantonese 與香港小學學習字詞表並產生 YAML 清單
```

* `top_chars.yaml`：每個無聲調粵拼音節最高頻的第一名**單字**（依詞頻降序）
* `top_words.yaml`：前 2,000 個最高頻 2～4 字**廣東話詞語**（每個無聲調拼音取第一名）
* `edb_chars.yaml`：限定在**香港教育局《香港小學學習字詞表》**收錄範圍內的單字清單（每個無聲調音節取第一名）
* `edb_words.yaml`：所有字皆屬於**《香港小學學習字詞表》**的高頻 2～4 字詞語清單（前 2,000 個）

### 自訂或修改清單（YAML 格式 & `customs.yaml`）

產生的清單採用直覺易讀的 YAML 格式，可直接用任意文字編輯器增刪或調整順序（解析器同時向下相容 TSV / CSV / 空白分隔）：

```yaml
# 格式：<粵拼>: <目標字詞>  # 詞頻（可自由增刪或調整順序）
hai: 係  # 1124459
ge: 嘅   # 975006
daa: 打
```

如果你只想補幾個自己的常用字詞、而且**不知道粵拼**，可以直接編輯 `customs.yaml` 並以 `_:` 開頭：

```yaml
_: 唔該
_: 食咗飯未
```

然後執行 `make lists`（或 `python3 build_lists.py`），腳本會自動從 `rime-cantonese` 讀音表反查並**原地補回正確的無聲調粵拼**（例如 `mgoi: 唔該`），接著執行：

```bash
./train_tyim --batch customs.yaml 3 1 0
```

## 使用方式 / Usage

執行後在倒數結束前，請切到一個空白輸入框（例如備忘錄／文字編輯）並確認目前輸入法為 **廣東話拼音**。

### 1. 批量訓練（推薦）
```bash
# 語法：./train_tyim --batch <yaml檔案> [重複=3] [起始=1] [上限=50]
./train_tyim --batch top_chars.yaml 3 1 20
./train_tyim --batch top_words.yaml 3 1 30
./train_tyim --batch edb_chars.yaml 3 1 50
./train_tyim --batch edb_words.yaml 3 1 50
# 上限填 0 代表從起始筆數一路跑到結尾
./train_tyim --batch top_chars.yaml 3 1 0
```
* 若目標字詞**已在第 1 頁第 1 位**，會自動按 `ESC` 跳過。
* 若整個多字詞尚未在 Apple 內建詞庫中，會自動採用**最長前綴分詞選字**（例如 `米哈遊` → `米哈` + `遊` 或 `米` + `哈` + `遊`），在同一次組字流程中完成拼裝，讓系統學會該新詞。
* 每選滿 25 次會自動 `Cmd+A` + `Delete` 清空文字框。

### 2. 單一字詞 OCR 訓練
```bash
./train_tyim --ocr-train daa 打 10
```

### 3. 快速強化第 1 位（目標字詞已排第 1 位時）
```bash
./train_tyim --boost daa 20
```

## 清理 / Clean

```bash
make clean
```

## 資料來源與致謝 / Attribution

* 詞頻與粵拼讀音資料來自 [`rime/rime-cantonese`](https://github.com/rime/rime-cantonese)（`essay-cantonese.txt`、`jyut6ping3.chars.dict.yaml`、`jyut6ping3.words.dict.yaml`），以 **CC-BY-4.0** 授權釋出。
* 香港小學字表來自 [`rime-aca/character_set`](https://github.com/rime-aca/character_set) 的 `香港小學學習字詞表.txt`（參照香港教育局《香港小學學習字詞表》）。

本 repo 不直接內含下載的原始詞庫檔案，請透過 `make lists` 自動產生。
