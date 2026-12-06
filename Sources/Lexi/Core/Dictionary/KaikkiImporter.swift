import Foundation
import SQLite3

/// Progress snapshot emitted while downloading and indexing a Kaikki dictionary pack.
struct ImportProgress: Sendable {
    enum Stage: String, Sendable {
        case downloading = "Downloading"
        case indexing = "Indexing"
        case finalizing = "Finalizing"
        case completed = "Completed"
    }

    let languageCode: String
    let stage: Stage
    let fractionCompleted: Double
    let detail: String
}

/// Pure Swift streaming downloader & SQLite indexer for Kaikki.org (.jsonl / .jsonl.gz) dumps.
actor KaikkiImporter {
    enum ImportError: LocalizedError {
        case invalidURL
        case downloadFailed(String)
        case decompressionFailed(String)
        case databaseError(String)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .invalidURL: return "Invalid Kaikki dictionary URL."
            case .downloadFailed(let msg): return "Download failed: \(msg)"
            case .decompressionFailed(let msg): return "Decompression failed: \(msg)"
            case .databaseError(let msg): return "Database error: \(msg)"
            case .cancelled: return "Import cancelled."
            }
        }
    }

    private let posRank: [String: Int] = [
        "noun": 1, "verb": 2, "adj": 3, "adv": 4, "pron": 5, "prep": 6,
        "conj": 7, "det": 8, "art": 9, "intj": 10, "num": 11, "phrase": 12,
        "proverb": 13, "name": 14, "contraction": 15, "abbrev": 16,
        "prefix": 20, "suffix": 21, "affix": 22, "infix": 23,
        "character": 25, "symbol": 26, "punct": 27
    ]

    private let ignoredFormTags: Set<String> = [
        "table-tags", "inflection-template", "class", "canonical", "romanization", "error-unknown-tag"
    ]

    private let ignoredSenseTags: Set<String> = [
        "error-unknown-tag", "no-gloss", "empty-gloss"
    ]

    func downloadAndInstall(
        item: KaikkiCatalogItem,
        destinationDirectory: URL,
        onProgress: @escaping @Sendable (ImportProgress) -> Void
    ) async throws -> URL {
        guard let url = URL(string: item.downloadURL) else {
            throw ImportError.invalidURL
        }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("lexi-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let downloadedFile = tempDir.appendingPathComponent("kaikki-\(item.code).jsonl.gz")

        onProgress(ImportProgress(
            languageCode: item.code,
            stage: .downloading,
            fractionCompleted: 0.0,
            detail: "Connecting to kaikki.org…"
        ))

        try await downloadFile(from: url, to: downloadedFile, langCode: item.code, onProgress: onProgress)

        try Task.checkCancellation()

        let destURL = destinationDirectory.appendingPathComponent("\(item.code).sqlite")
        try await buildDatabase(
            from: downloadedFile,
            outputURL: destURL,
            langCode: item.code,
            langName: item.displayName,
            nativeName: item.nativeName,
            sourceURL: item.downloadURL,
            onProgress: onProgress
        )

        onProgress(ImportProgress(
            languageCode: item.code,
            stage: .completed,
            fractionCompleted: 1.0,
            detail: "Ready for offline lookup"
        ))
        return destURL
    }

    func importLocalFile(
        fileURL: URL,
        langCode: String,
        langName: String,
        nativeName: String,
        destinationDirectory: URL,
        onProgress: @escaping @Sendable (ImportProgress) -> Void
    ) async throws -> URL {
        try FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let destURL = destinationDirectory.appendingPathComponent("\(langCode.lowercased()).sqlite")

        if fileURL.pathExtension.lowercased() == "sqlite" || fileURL.pathExtension.lowercased() == "db" {
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: fileURL, to: destURL)
            onProgress(ImportProgress(
                languageCode: langCode,
                stage: .completed,
                fractionCompleted: 1.0,
                detail: "Imported SQLite dictionary"
            ))
            return destURL
        }

        try await buildDatabase(
            from: fileURL,
            outputURL: destURL,
            langCode: langCode.lowercased(),
            langName: langName,
            nativeName: nativeName,
            sourceURL: fileURL.lastPathComponent,
            onProgress: onProgress
        )
        onProgress(ImportProgress(
            languageCode: langCode,
            stage: .completed,
            fractionCompleted: 1.0,
            detail: "Ready for offline lookup"
        ))
        return destURL
    }

    // MARK: - Streaming Download with Progress

    private func downloadFile(
        from remoteURL: URL,
        to localURL: URL,
        langCode: String,
        onProgress: @escaping @Sendable (ImportProgress) -> Void
    ) async throws {
        let delegate = DownloadDelegate(langCode: langCode, onProgress: onProgress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let (tempURL, response) = try await session.download(from: remoteURL, delegate: delegate)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw ImportError.downloadFailed("HTTP \(code)")
        }
        if FileManager.default.fileExists(atPath: localURL.path) {
            try FileManager.default.removeItem(at: localURL)
        }
        try FileManager.default.moveItem(at: tempURL, to: localURL)
    }

    // MARK: - Streaming JSONL / JSONL.GZ -> SQLite

    private func buildDatabase(
        from inputURL: URL,
        outputURL: URL,
        langCode: String,
        langName: String,
        nativeName: String,
        sourceURL: String,
        onProgress: @escaping @Sendable (ImportProgress) -> Void
    ) async throws {
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmpURL = outputURL.appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: tmpURL)

        var db: OpaquePointer?
        guard sqlite3_open_v2(tmpURL.path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              let db else {
            throw ImportError.databaseError("Could not open SQLite database.")
        }
        defer { sqlite3_close(db) }

        let setupSQL = """
            PRAGMA journal_mode = OFF;
            PRAGMA synchronous = OFF;
            PRAGMA cache_size = -65536;
            PRAGMA temp_store = MEMORY;
            PRAGMA page_size = 8192;

            CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            CREATE TABLE entries (
                id INTEGER PRIMARY KEY,
                word TEXT NOT NULL,
                word_lower TEXT NOT NULL,
                pos TEXT NOT NULL,
                rank INTEGER NOT NULL DEFAULT 50,
                payload TEXT NOT NULL
            );
            CREATE TABLE forms (
                form_lower TEXT NOT NULL,
                target_word_lower TEXT NOT NULL,
                tags TEXT
            );
            """
        guard sqlite3_exec(db, setupSQL, nil, nil, nil) == SQLITE_OK else {
            throw ImportError.databaseError("Failed to create schema.")
        }

        var insertEntryStmt: OpaquePointer?
        var insertFormStmt: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT INTO entries (word, word_lower, pos, rank, payload) VALUES (?, ?, ?, ?, ?);", -1, &insertEntryStmt, nil)
        sqlite3_prepare_v2(db, "INSERT INTO forms (form_lower, target_word_lower, tags) VALUES (?, ?, ?);", -1, &insertFormStmt, nil)
        defer {
            sqlite3_finalize(insertEntryStmt)
            sqlite3_finalize(insertFormStmt)
        }

        let isGzipped = inputURL.pathExtension.lowercased() == "gz"
        let process: Process?
        let fileHandle: FileHandle

        if isGzipped {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
            p.arguments = ["-dc", inputURL.path]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            try p.run()
            process = p
            fileHandle = pipe.fileHandleForReading
        } else {
            process = nil
            fileHandle = try FileHandle(forReadingFrom: inputURL)
        }
        defer {
            try? fileHandle.close()
            if let process, process.isRunning { process.terminate() }
        }

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        let encoder = JSONEncoder()

        var buffer = Data()
        buffer.reserveCapacity(262_144)
        var insertedEntries = 0
        var uniqueWords = Set<String>()
        var batchCount = 0

        sqlite3_exec(db, "BEGIN TRANSACTION;", nil, nil, nil)

        onProgress(ImportProgress(
            languageCode: langCode,
            stage: .indexing,
            fractionCompleted: 0.52,
            detail: "Parsing dictionary entries…"
        ))

        let newlineByte = UInt8(ascii: "\n")

        while true {
            try Task.checkCancellation()
            let chunk = fileHandle.readData(ofLength: 131_072)
            if chunk.isEmpty { break }
            buffer.append(chunk)

            var startIdx = buffer.startIndex
            while let nlIdx = buffer[startIdx...].firstIndex(of: newlineByte) {
                let lineData = buffer[startIdx..<nlIdx]
                startIdx = buffer.index(after: nlIdx)

                if !lineData.isEmpty {
                    if let parsed = parseKaikkiLine(Data(lineData), encoder: encoder) {
                        uniqueWords.insert(parsed.wordLower)

                        sqlite3_reset(insertEntryStmt)
                        sqlite3_bind_text(insertEntryStmt, 1, parsed.word, -1, transient)
                        sqlite3_bind_text(insertEntryStmt, 2, parsed.wordLower, -1, transient)
                        sqlite3_bind_text(insertEntryStmt, 3, parsed.pos, -1, transient)
                        sqlite3_bind_int(insertEntryStmt, 4, Int32(parsed.rank))
                        sqlite3_bind_text(insertEntryStmt, 5, parsed.payloadJSON, -1, transient)
                        sqlite3_step(insertEntryStmt)

                        for (formLower, targetLower, tags) in parsed.forms {
                            sqlite3_reset(insertFormStmt)
                            sqlite3_bind_text(insertFormStmt, 1, formLower, -1, transient)
                            sqlite3_bind_text(insertFormStmt, 2, targetLower, -1, transient)
                            if let tags {
                                sqlite3_bind_text(insertFormStmt, 3, tags, -1, transient)
                            } else {
                                sqlite3_bind_null(insertFormStmt, 3)
                            }
                            sqlite3_step(insertFormStmt)
                        }

                        insertedEntries += 1
                        batchCount += 1

                        if batchCount >= 10_000 {
                            sqlite3_exec(db, "COMMIT; BEGIN TRANSACTION;", nil, nil, nil)
                            batchCount = 0
                            onProgress(ImportProgress(
                                languageCode: langCode,
                                stage: .indexing,
                                fractionCompleted: min(0.88, 0.52 + Double(insertedEntries) / 2_000_000.0),
                                detail: "Indexed \(insertedEntries.formatted()) entries…"
                            ))
                        }
                    }
                }
            }
            if startIdx > buffer.startIndex {
                buffer.removeSubrange(buffer.startIndex..<startIdx)
            }
        }

        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
        process?.waitUntilExit()

        onProgress(ImportProgress(
            languageCode: langCode,
            stage: .finalizing,
            fractionCompleted: 0.92,
            detail: "Building search indexes…"
        ))

        let finalizeSQL = """
            CREATE TABLE forms_dedup (
                form_lower TEXT NOT NULL,
                target_word_lower TEXT NOT NULL,
                tags TEXT
            );
            INSERT INTO forms_dedup (form_lower, target_word_lower, tags)
            SELECT form_lower, target_word_lower, MIN(tags)
            FROM forms
            GROUP BY form_lower, target_word_lower;
            DROP TABLE forms;
            ALTER TABLE forms_dedup RENAME TO forms;

            CREATE INDEX idx_entries_word_lower ON entries(word_lower, rank);
            CREATE INDEX idx_forms_form_lower ON forms(form_lower);
            """
        guard sqlite3_exec(db, finalizeSQL, nil, nil, nil) == SQLITE_OK else {
            throw ImportError.databaseError("Failed to create indexes.")
        }

        var formCount = 0
        var countStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM forms;", -1, &countStmt, nil) == SQLITE_OK {
            if sqlite3_step(countStmt) == SQLITE_ROW {
                formCount = Int(sqlite3_column_int64(countStmt, 0))
            }
        }
        sqlite3_finalize(countStmt)

        let isoDate = ISO8601DateFormatter().string(from: Date())
        let meta: [(String, String)] = [
            ("schema_version", "1"),
            ("lang_code", langCode),
            ("lang_name", langName),
            ("native_name", nativeName),
            ("source", "kaikki.org"),
            ("source_url", sourceURL),
            ("entry_count", "\(insertedEntries)"),
            ("word_count", "\(uniqueWords.count)"),
            ("form_count", "\(formCount)"),
            ("built_at", isoDate)
        ]

        var metaStmt: OpaquePointer?
        sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO metadata (key, value) VALUES (?, ?);", -1, &metaStmt, nil)
        for (k, v) in meta {
            sqlite3_reset(metaStmt)
            sqlite3_bind_text(metaStmt, 1, k, -1, transient)
            sqlite3_bind_text(metaStmt, 2, v, -1, transient)
            sqlite3_step(metaStmt)
        }
        sqlite3_finalize(metaStmt)
        sqlite3_exec(db, "ANALYZE;", nil, nil, nil)

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        try FileManager.default.moveItem(at: tmpURL, to: outputURL)
    }

    private struct ParsedLine {
        let word: String
        let wordLower: String
        let pos: String
        let rank: Int
        let payloadJSON: String
        let forms: [(String, String, String?)]
    }

    private func parseKaikkiLine(_ data: Data, encoder: JSONEncoder) -> ParsedLine? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        guard let rawWord = obj["word"] as? String else { return nil }
        let word = rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, word.count <= 120 else { return nil }

        let pos = ((obj["pos"] as? String) ?? "other").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if pos == "soft-redirect" || pos == "hard-redirect" { return nil }

        guard let rawSenses = obj["senses"] as? [[String: Any]], !rawSenses.isEmpty else { return nil }

        var senses: [WordSense] = []
        var allFormOf = true

        for s in rawSenses {
            let glosses = (s["glosses"] as? [String]) ?? (s["raw_glosses"] as? [String]) ?? []
            let cleaned = glosses.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            guard !cleaned.isEmpty else { continue }

            let gloss: String
            if cleaned.count >= 2, cleaned[0].count < 45, cleaned[0].hasSuffix(":") {
                gloss = "\(cleaned[0]) \(cleaned.last!)"
            } else {
                gloss = cleaned.last!
            }

            let tags = ((s["tags"] as? [String]) ?? [])
                .filter { !ignoredSenseTags.contains($0) && $0.count <= 28 }
                .prefix(5)
                .map { $0 }

            let formOf = extractWords(s["form_of"] as? [[String: Any]] ?? s["alt_of"] as? [[String: Any]], limit: 3)
            if formOf.isEmpty && !tags.contains("form-of") {
                allFormOf = false
            }

            var examples: [WordExample] = []
            if let rawEx = s["examples"] as? [[String: Any]] {
                for ex in rawEx {
                    let text = ((ex["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, text.count <= 260 else { continue }
                    let rawTr = ((ex["translation"] as? String) ?? (ex["english"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let tr = (!rawTr.isEmpty && rawTr != text && rawTr.count <= 260) ? rawTr : nil
                    examples.append(WordExample(text: text, translation: tr))
                    if examples.count >= 2 { break }
                }
            }

            let syns = extractWords(s["synonyms"] as? [[String: Any]], limit: 6)
            let ants = extractWords(s["antonyms"] as? [[String: Any]], limit: 4)

            senses.append(WordSense(
                gloss: gloss,
                tags: tags.isEmpty ? nil : tags,
                examples: examples.isEmpty ? nil : examples,
                synonyms: syns.isEmpty ? nil : syns,
                antonyms: ants.isEmpty ? nil : ants,
                formOf: formOf.isEmpty ? nil : formOf
            ))
            if senses.count >= 18 { break }
        }

        guard !senses.isEmpty else { return nil }

        var ipas: [IPAItem] = []
        if let sounds = obj["sounds"] as? [[String: Any]] {
            var seen = Set<String>()
            for snd in sounds {
                guard let ipa = snd["ipa"] as? String, !ipa.isEmpty, seen.insert(ipa).inserted else { continue }
                let tags = ((snd["tags"] as? [String]) ?? []).filter { $0.count <= 32 }.prefix(3).map { $0 }
                ipas.append(IPAItem(ipa: ipa, tags: tags.isEmpty ? nil : tags))
                if ipas.count >= 3 { break }
            }
        }

        var etymology = ((obj["etymology_text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if etymology.count > 420 {
            etymology = String(etymology.prefix(417)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }

        let topSyns = extractWords(obj["synonyms"] as? [[String: Any]], limit: 8)
        let topAnts = extractWords(obj["antonyms"] as? [[String: Any]], limit: 6)

        let payload = EntryPayload(
            senses: senses,
            ipas: ipas.isEmpty ? nil : ipas,
            etymology: etymology.isEmpty ? nil : etymology,
            synonyms: topSyns.isEmpty ? nil : topSyns,
            antonyms: topAnts.isEmpty ? nil : topAnts
        )
        guard let payloadData = try? encoder.encode(payload),
              let payloadJSON = String(data: payloadData, encoding: .utf8) else { return nil }

        let wordLower = word.lowercased()
        let rank = (posRank[pos] ?? 18) + (allFormOf ? 40 : 0)

        var forms: [(String, String, String?)] = []
        if let rawForms = obj["forms"] as? [[String: Any]], !allFormOf {
            for fm in rawForms {
                guard let fText = (fm["form"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !fText.isEmpty, fText.count <= 64 else { continue }
                let fTags = (fm["tags"] as? [String]) ?? []
                if fTags.contains(where: { ignoredFormTags.contains($0) }) { continue }
                let fLower = fText.lowercased()
                if fLower == wordLower { continue }
                let tagStr = fTags.isEmpty ? nil : String(fTags.joined(separator: ", ").prefix(64))
                forms.append((fLower, wordLower, tagStr))
            }
        }
        if allFormOf {
            for s in senses {
                for target in (s.formOf ?? []) {
                    let tLower = target.lowercased()
                    if tLower != wordLower {
                        let tagStr = s.tags?.joined(separator: ", ") ?? "inflection"
                        forms.append((wordLower, tLower, String(tagStr.prefix(64))))
                    }
                }
            }
        }

        return ParsedLine(
            word: word,
            wordLower: wordLower,
            pos: pos,
            rank: rank,
            payloadJSON: payloadJSON,
            forms: forms
        )
    }

    private func extractWords(_ items: [[String: Any]]?, limit: Int) -> [String] {
        guard let items else { return [] }
        var seen = Set<String>()
        var out: [String] = []
        for item in items {
            guard let raw = item["word"] as? String else { continue }
            let w = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !w.isEmpty, !w.hasPrefix("Template:"), seen.insert(w.lowercased()).inserted else { continue }
            out.append(w)
            if out.count >= limit { break }
        }
        return out
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let langCode: String
    let onProgress: @Sendable (ImportProgress) -> Void

    init(langCode: String, onProgress: @escaping @Sendable (ImportProgress) -> Void) {
        self.langCode = langCode
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let writtenStr = ByteCountFormatter.string(fromByteCount: totalBytesWritten, countStyle: .file)
        if totalBytesExpectedToWrite > 0 {
            let pct = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            let totalStr = ByteCountFormatter.string(fromByteCount: totalBytesExpectedToWrite, countStyle: .file)
            onProgress(ImportProgress(
                languageCode: langCode,
                stage: .downloading,
                fractionCompleted: pct * 0.5,
                detail: "\(writtenStr) / \(totalStr)"
            ))
        } else {
            onProgress(ImportProgress(
                languageCode: langCode,
                stage: .downloading,
                fractionCompleted: 0.25,
                detail: "Downloaded \(writtenStr)…"
            ))
        }
    }
}
