import Cocoa
import ApplicationServices
import Vision
import ImageIO

func checkAccessibility() -> Bool {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    return AXIsProcessTrustedWithOptions(options)
}

func sendKey(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
    let src = CGEventSource(stateID: .privateState)
    let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true)
    let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false)
    down?.flags = flags
    up?.flags = flags
    down?.post(tap: .cghidEventTap)
    usleep(20_000)
    up?.post(tap: .cghidEventTap)
    usleep(65_000)
}

func clearTextBox() {
    sendKey(0, flags: .maskCommand) // Cmd+A
    usleep(80_000)
    sendKey(51) // Delete
    usleep(120_000)
}

let letterKeyCodes: [Character: CGKeyCode] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7,
    "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
    "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37,
    "j": 38, "k": 40, "n": 45, "m": 46
]

let digitKeyCodes: [Int: CGKeyCode] = [
    1: 18, 2: 19, 3: 20, 4: 21, 5: 23,
    6: 22, 7: 26, 8: 28, 9: 25
]

let equalKey: CGKeyCode = 24       // '=' next page in Apple Chinese/Cantonese IM
let downArrowKey: CGKeyCode = 125  // Down arrow
let escapeKey: CGKeyCode = 53

func sendKeys(_ text: String) {
    for ch in text.lowercased() {
        if let code = letterKeyCodes[ch] {
            sendKey(code)
        }
    }
}

func captureScreen(to path: String) -> CGImage? {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    proc.arguments = ["-x", "-t", "png", path]
    do {
        try proc.run()
        proc.waitUntilExit()
    } catch {
        print("screencapture 失敗: \(error)")
        return nil
    }
    guard proc.terminationStatus == 0,
          let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let src = CGImageSourceCreateWithData(data as CFData, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        return nil
    }
    return img
}

func rgbaBytes(of image: CGImage) -> (bytes: [UInt8], width: Int, height: Int)? {
    let w = image.width
    let h = image.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: &bytes,
        width: w,
        height: h,
        bitsPerComponent: 8,
        bytesPerRow: w * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (bytes, w, h)
}

func cropChangedRegion(before: CGImage, after: CGImage) -> CGImage? {
    guard before.width == after.width, before.height == after.height,
          let b = rgbaBytes(of: before),
          let a = rgbaBytes(of: after) else {
        return after
    }
    let w = b.width
    let h = b.height
    let step = 4
    let startY = min(h, 90) // Skip macOS menu bar
    let stripH = 60
    let numYStrips = (h + stripH - 1) / stripH
    var yHist = [Int](repeating: 0, count: numYStrips)
    var pts: [(Int, Int)] = []
    pts.reserveCapacity(4096)

    for y in stride(from: startY, to: h, by: step) {
        let rowOffset = y * w * 4
        let yBin = y / stripH
        for x in stride(from: 0, to: w, by: step) {
            let idx = rowOffset + x * 4
            let dr = abs(Int(a.bytes[idx]) - Int(b.bytes[idx]))
            let dg = abs(Int(a.bytes[idx + 1]) - Int(b.bytes[idx + 1]))
            let db = abs(Int(a.bytes[idx + 2]) - Int(b.bytes[idx + 2]))
            if dr + dg + db > 30 {
                yHist[yBin] += 1
                pts.append((x, y))
            }
        }
    }

    if pts.count < 20 { return nil }

    // Find densest vertical strip (candidate bar)
    var peakYStrip = 0
    var peakYCount = 0
    for i in 0..<numYStrips {
        if yHist[i] > peakYCount {
            peakYCount = yHist[i]
            peakYStrip = i
        }
    }
    if peakYCount < 10 { return nil }

    let yThresh = max(5, peakYCount / 10)
    var topStrip = peakYStrip
    var botStrip = peakYStrip
    while topStrip > 0 && yHist[topStrip - 1] >= yThresh && (botStrip - topStrip) < 6 {
        topStrip -= 1
    }
    while botStrip < numYStrips - 1 && yHist[botStrip + 1] >= yThresh && (botStrip - topStrip) < 6 {
        botStrip += 1
    }
    let bandMinY = topStrip * stripH
    let bandMaxY = min(h, (botStrip + 1) * stripH)

    // Filter to points inside the vertical band and find densest horizontal cluster
    let stripW = 120
    let numXStrips = (w + stripW - 1) / stripW
    var xHist = [Int](repeating: 0, count: numXStrips)
    var bandPts: [(Int, Int)] = []
    for (x, y) in pts where y >= bandMinY && y <= bandMaxY {
        xHist[x / stripW] += 1
        bandPts.append((x, y))
    }
    if bandPts.isEmpty { return nil }

    var peakXStrip = 0
    var peakXCount = 0
    for i in 0..<numXStrips {
        if xHist[i] > peakXCount {
            peakXCount = xHist[i]
            peakXStrip = i
        }
    }
    let xThresh = max(5, peakXCount / 10)
    var leftStrip = peakXStrip
    var rightStrip = peakXStrip
    while leftStrip > 0 && xHist[leftStrip - 1] >= xThresh {
        leftStrip -= 1
    }
    while rightStrip < numXStrips - 1 && xHist[rightStrip + 1] >= xThresh {
        rightStrip += 1
    }
    let bandMinX = leftStrip * stripW
    let bandMaxX = min(w, (rightStrip + 1) * stripW)

    var minX = w, minY = h, maxX = 0, maxY = 0
    for (x, y) in bandPts where x >= bandMinX && x <= bandMaxX {
        if x < minX { minX = x }
        if x > maxX { maxX = x }
        if y < minY { minY = y }
        if y > maxY { maxY = y }
    }
    if minX >= maxX || minY >= maxY { return nil }

    let pad = 30
    let rx = max(0, minX - pad)
    let ry = max(0, minY - pad)
    let rw = min(w - rx, (maxX - minX) + pad * 2)
    let rh = min(h - ry, (maxY - minY) + pad * 2)
    return after.cropping(to: CGRect(x: rx, y: ry, width: rw, height: rh))
}

func ocrCandidates(from image: CGImage) -> (pairs: [(Int, String)], rawLines: [String]) {
    var observations: [VNRecognizedTextObservation] = []
    let request = VNRecognizeTextRequest { req, err in
        if let err = err {
            print("OCR error: \(err)")
            return
        }
        observations = (req.results as? [VNRecognizedTextObservation]) ?? []
    }
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["zh-Hant", "zh-Hans", "en-US"]
    request.usesLanguageCorrection = false

    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    try? handler.perform([request])

    // Sort top-to-bottom / left-to-right
    let sorted = observations.sorted { a, b in
        if abs(a.boundingBox.midY - b.boundingBox.midY) > 0.15 {
            return a.boundingBox.midY > b.boundingBox.midY
        }
        return a.boundingBox.minX < b.boundingBox.minX
    }

    let rawLines = sorted.compactMap { $0.topCandidates(1).first?.string }
    let joined = rawLines.joined(separator: " ")

    // Parse "1 字 2 字 ..." patterns
    var pairs: [(Int, String)] = []
    let pattern = #"([1-9])\s*([^\s1-9]+)"#
    if let regex = try? NSRegularExpression(pattern: pattern) {
        let ns = joined as NSString
        let matches = regex.matches(in: joined, range: NSRange(location: 0, length: ns.length))
        for m in matches {
            if let num = Int(ns.substring(with: m.range(at: 1))) {
                let text = ns.substring(with: m.range(at: 2))
                pairs.append((num, text))
            }
        }
    }
    return (pairs, rawLines)
}

func matchLongestPrefix(pairs: [(Int, String)], remaining: String) -> (pos: Int, matched: String)? {
    let chars = Array(remaining)
    for len in stride(from: chars.count, through: 1, by: -1) {
        let prefix = String(chars[0..<len])
        if let exact = pairs.first(where: { $0.1 == prefix }) {
            return (exact.0, prefix)
        }
    }
    if chars.count == 1, let hit = pairs.first(where: { $0.1.contains(remaining) }) {
        return (hit.0, remaining)
    }
    return nil
}

func selectOnce(
    pinyin: String,
    target: String,
    maxPages: Int,
    beforePath: String,
    afterPath: String,
    skipIfFirst: Bool,
    logOCR: Bool
) -> (selected: Bool, alreadyFirst: Bool, page: Int, pos: Int, steps: [String], failedAt: String, lastOCR: String, failedCapture: Bool) {
    guard let beforeImg = captureScreen(to: beforePath) else {
        return (false, false, 0, 0, [], "", "", true)
    }

    sendKeys(pinyin)
    usleep(280_000)

    var remaining = target
    var steps: [String] = []
    var isFirstStep = true
    var firstPage = 0
    var firstPos = 0

    while !remaining.isEmpty {
        var prevRaw = ""
        var lastRaw = ""
        var usedDownArrowFallback = false
        var segMatched = false

        for page in 1...maxPages {
            guard let afterImg = captureScreen(to: afterPath) else { break }
            let cropped = cropChangedRegion(before: beforeImg, after: afterImg) ?? afterImg
            let (pairs, rawLines) = ocrCandidates(from: cropped)
            let rawStr = rawLines.joined(separator: " | ")
            lastRaw = rawStr

            if logOCR && isFirstStep {
                print("  [第 \(page) 頁 OCR] \(rawStr)")
            }

            if let hit = matchLongestPrefix(pairs: pairs, remaining: remaining),
               let keyCode = digitKeyCodes[hit.pos] {
                if skipIfFirst && isFirstStep && hit.matched == target && page == 1 && hit.pos == 1 {
                    sendKey(escapeKey)
                    usleep(120_000)
                    return (false, true, 1, 1, [], "", "", false)
                }
                sendKey(keyCode)
                usleep(220_000)
                steps.append("\(hit.matched)[P\(page)#\(hit.pos)]")
                if isFirstStep {
                    firstPage = page
                    firstPos = hit.pos
                    isFirstStep = false
                }
                remaining = String(remaining.dropFirst(hit.matched.count))
                segMatched = true
                break
            }

            if page > 1 && rawStr == prevRaw {
                if !usedDownArrowFallback {
                    usedDownArrowFallback = true
                    sendKey(downArrowKey)
                    usleep(220_000)
                    continue
                } else {
                    break
                }
            }
            prevRaw = rawStr

            sendKey(usedDownArrowFallback ? downArrowKey : equalKey)
            usleep(220_000)
        }

        if !segMatched {
            // Double ESC clears any partially selected multi-segment preedit
            sendKey(escapeKey)
            usleep(60_000)
            sendKey(escapeKey)
            usleep(120_000)
            return (false, false, firstPage, firstPos, steps, remaining, lastRaw, false)
        }
    }

    return (true, false, firstPage, firstPos, steps, "", "", false)
}

func stripQuotes(_ s: String) -> String {
    let trimmed = s.trimmingCharacters(in: .whitespaces)
    if trimmed.count >= 2,
       (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")) ||
       (trimmed.hasPrefix("'") && trimmed.hasSuffix("'")) {
        return String(trimmed.dropFirst().dropLast())
    }
    return trimmed
}

func loadBatchEntries(from path: String, start: Int, limit: Int) -> [(String, String)] {
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
        return []
    }
    var all: [(String, String)] = []
    for line in content.split(whereSeparator: \.isNewline) {
        let rawTrimmed = line.trimmingCharacters(in: .whitespaces)
        if rawTrimmed.isEmpty || rawTrimmed.hasPrefix("#") || rawTrimmed == "---" || rawTrimmed == "..." {
            continue
        }
        // Strip inline comments
        let withoutComment: String
        if let hashIdx = rawTrimmed.firstIndex(of: "#") {
            withoutComment = String(rawTrimmed[..<hashIdx]).trimmingCharacters(in: .whitespaces)
        } else {
            withoutComment = rawTrimmed
        }
        if withoutComment.isEmpty { continue }

        let pinyin: String
        let target: String
        if let colonIdx = withoutComment.firstIndex(of: ":") {
            pinyin = stripQuotes(String(withoutComment[..<colonIdx]))
            target = stripQuotes(String(withoutComment[withoutComment.index(after: colonIdx)...]))
        } else if withoutComment.contains("\t") {
            let cols = withoutComment.split(separator: "\t").map(String.init)
            guard cols.count >= 2 else { continue }
            pinyin = stripQuotes(cols[0])
            target = stripQuotes(cols[1])
        } else if withoutComment.contains(",") {
            let cols = withoutComment.split(separator: ",").map(String.init)
            guard cols.count >= 2 else { continue }
            pinyin = stripQuotes(cols[0])
            target = stripQuotes(cols[1])
        } else {
            let cols = withoutComment.split(whereSeparator: \.isWhitespace).map(String.init)
            guard cols.count >= 2 else { continue }
            pinyin = stripQuotes(cols[0])
            target = stripQuotes(cols[1])
        }

        if !pinyin.isEmpty && !target.isEmpty {
            all.append((pinyin, target))
        }
    }
    let startIdx = max(0, start - 1)
    if startIdx >= all.count { return [] }
    let endIdx = limit > 0 ? min(all.count, startIdx + limit) : all.count
    return Array(all[startIdx..<endIdx])
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("用法:")
    print("  \(args[0]) --ocr-train <拼音> <目標字> [次數=10]")
    print("  \(args[0]) --batch <yaml檔案> [重複=3] [起始=1] [上限=50]")
    print("  \(args[0]) --boost <拼音> [次數=20]   (當目標字已在第 1 位時快速連刷)")
    exit(0)
}

if !checkAccessibility() {
    print("ERROR: 需要「輔助使用 (Accessibility)」權限。")
    exit(1)
}

let beforePath = "/tmp/tyim_before.png"
let afterPath = "/tmp/tyim_after.png"
defer {
    try? FileManager.default.removeItem(atPath: beforePath)
    try? FileManager.default.removeItem(atPath: afterPath)
}

if args[1] == "--ocr-train", args.count >= 4 {
    let pinyin = args[2]
    let target = args[3]
    let count = args.count >= 5 ? (Int(args[4]) ?? 10) : 10

    print("OCR 自動找字訓練：拼音=\(pinyin) 目標字=\(target) 次數=\(count)")
    print("請在 4 秒內切到空白輸入框（例如備忘錄）並確認輸入法是「廣東話拼音」...")
    for s in (1...4).reversed() {
        print("  倒數 \(s) 秒...")
        sleep(1)
    }

    var successCount = 0
    for round in 1...count {
        let res = selectOnce(
            pinyin: pinyin,
            target: target,
            maxPages: 15,
            beforePath: beforePath,
            afterPath: afterPath,
            skipIfFirst: false,
            logOCR: round == 1
        )
        if res.failedCapture {
            print("截圖失敗！請確認 Terminal 已開啟「系統設定 → 隱私權與安全性 → 螢幕錄製」權限。")
            exit(1)
        }
        if res.selected {
            successCount += 1
            if res.steps.count > 1 {
                print("[\(round)/\(count)] 分詞選取「\(target)」（\(res.steps.joined(separator: " + "))）→ 已選取")
            } else {
                print("[\(round)/\(count)] 第 \(res.page) 頁第 \(res.pos) 位找到「\(target)」→ 已選取")
            }
        } else {
            print("[\(round)/\(count)] 未找到「\(target)」，已按 ESC 取消")
        }
        usleep(120_000)
    }
    print("訓練結束！成功選取 \(successCount)/\(count) 次。")

} else if args[1] == "--batch", args.count >= 3 {
    let tsvPath = args[2]
    let repeats = args.count >= 4 ? (Int(args[3]) ?? 3) : 3
    let start = args.count >= 5 ? (Int(args[4]) ?? 1) : 1
    let limit = args.count >= 6 ? (Int(args[5]) ?? 50) : 50

    let entries = loadBatchEntries(from: tsvPath, start: start, limit: limit)
    guard !entries.isEmpty else {
        print("ERROR: 找不到或無法讀取有效的 YAML/TSV/CSV 條目：\(tsvPath)")
        exit(1)
    }

    print("批量訓練：來源=\(tsvPath) 範圍=第 \(start) 筆起共 \(entries.count) 字 每字最多重複=\(repeats) 次")
    print("（若目標字已在第 1 頁第 1 位會自動跳過；每選滿 25 次會自動 Cmd+A 清空文字框）")
    print("請在 5 秒內切到空白輸入框（例如備忘錄）並確認輸入法是「廣東話拼音」...")
    for s in (1...5).reversed() {
        print("  倒數 \(s) 秒...")
        sleep(1)
    }

    var totalSelected = 0
    var skippedCount = 0
    var trainedWords = 0
    var notFoundWords = 0
    var selectionsSinceClear = 0

    for (idx, pair) in entries.enumerated() {
        let (pinyin, target) = pair
        let label = "[\(idx + 1)/\(entries.count)] \(pinyin) → \(target)"
        var wordSelected = 0
        var stoppedAsFirst = false

        for rep in 1...max(1, repeats) {
            let res = selectOnce(
                pinyin: pinyin,
                target: target,
                maxPages: 15,
                beforePath: beforePath,
                afterPath: afterPath,
                skipIfFirst: true,
                logOCR: false
            )
            if res.failedCapture {
                print("截圖失敗！請確認 Terminal 已開啟「系統設定 → 隱私權與安全性 → 螢幕錄製」權限。")
                exit(1)
            }
            if res.alreadyFirst {
                if rep == 1 {
                    skippedCount += 1
                    print("\(label)：已在第 1 位，跳過")
                } else {
                    stoppedAsFirst = true
                    print("\(label)：第 \(rep) 次已升至第 1 位，提前結束")
                }
                break
            }
            if res.selected {
                wordSelected += 1
                totalSelected += 1
                selectionsSinceClear += 1
                if res.steps.count > 1 {
                    print("\(label)：第 \(rep)/\(repeats) 次（分詞：\(res.steps.joined(separator: " + "))）→ 已選取")
                } else {
                    print("\(label)：第 \(rep)/\(repeats) 次（第 \(res.page) 頁第 \(res.pos) 位）→ 已選取")
                }
                if selectionsSinceClear >= 25 {
                    clearTextBox()
                    selectionsSinceClear = 0
                }
            } else {
                let done = res.steps.isEmpty ? "" : "，已完成 \(res.steps.joined(separator: " + "))"
                let ocrPreview = String(res.lastOCR.prefix(80))
                print("\(label)：第 \(rep)/\(repeats) 次未找到（卡在「\(res.failedAt)」\(done) | 最後 OCR: \(ocrPreview)）")
                if rep == 1 {
                    notFoundWords += 1
                }
                break
            }
        }
        if wordSelected > 0 {
            trainedWords += 1
            if !stoppedAsFirst {
                usleep(100_000)
            }
        }
    }

    print("批量完成！訓練 \(trainedWords) 字（共選取 \(totalSelected) 次），已在第 1 位跳過 \(skippedCount) 字，未找到 \(notFoundWords) 字。")

} else if args[1] == "--boost", args.count >= 3 {
    let pinyin = args[2]
    let count = args.count >= 4 ? (Int(args[3]) ?? 20) : 20
    print("快速強化第 1 位：拼音=\(pinyin) 次數=\(count)")
    print("請確認目標字目前已經排在第 1 位！4 秒後開始...")
    sleep(4)
    for _ in 1...count {
        sendKeys(pinyin)
        usleep(120_000)
        sendKey(digitKeyCodes[1]!)
        usleep(100_000)
    }
    print("完成！已強化第 1 位 \(count) 次。")
} else {
    print("參數錯誤，請使用 --ocr-train <拼音> <目標字> [次數]、--batch <yaml> [重複] [起始] [上限] 或 --boost <拼音> [次數]")
}
