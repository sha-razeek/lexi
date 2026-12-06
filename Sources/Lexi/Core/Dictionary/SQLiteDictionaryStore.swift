import Foundation
import SQLite3

/// Thread-safe, zero-dependency read-only SQLite store for a single language dictionary.
final class SQLiteDictionaryStore: @unchecked Sendable {
    let dbURL: URL
    let languageCode: String
    private var db: OpaquePointer?
    private let lock = NSLock()
    private let decoder = JSONDecoder()

    private(set) var metadata: [String: String] = [:]

    init?(url: URL) {
        self.dbURL = url
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
        self.db = handle

        // Tune read-only performance (mmap for blazing fast lookups)
        sqlite3_exec(handle, "PRAGMA mmap_size = 67108864;", nil, nil, nil)
        sqlite3_exec(handle, "PRAGMA cache_size = -16384;", nil, nil, nil)

        var meta: [String: String] = [:]
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT key, value FROM metadata;", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let k = sqlite3_column_text(stmt, 0), let v = sqlite3_column_text(stmt, 1) {
                    meta[String(cString: k)] = String(cString: v)
                }
            }
        }
        sqlite3_finalize(stmt)

        guard let code = meta["lang_code"], !code.isEmpty else {
            sqlite3_close(handle)
            self.db = nil
            return nil
        }

        self.metadata = meta
        self.languageCode = code
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
        lock.unlock()
    }

    func makePackInfo(isEnabled: Bool) -> InstalledLanguagePack {
        let catalog = KaikkiCatalogItem.item(for: languageCode)
        let attrs = (try? FileManager.default.attributesOfItem(atPath: dbURL.path)) ?? [:]
        let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        return InstalledLanguagePack(
            code: languageCode,
            displayName: metadata["lang_name"] ?? catalog?.displayName ?? languageCode.uppercased(),
            nativeName: metadata["native_name"] ?? catalog?.nativeName ?? languageCode.uppercased(),
            badgeText: catalog?.badgeText ?? languageCode.uppercased(),
            accentHex: catalog?.accentHex ?? "#6366F1",
            wordCount: Int(metadata["word_count"] ?? "") ?? 0,
            entryCount: Int(metadata["entry_count"] ?? "") ?? 0,
            formCount: Int(metadata["form_count"] ?? "") ?? 0,
            fileSizeBytes: fileSize,
            dbURL: dbURL,
            builtAt: metadata["built_at"] ?? "",
            isEnabled: isEnabled
        )
    }

    /// Exact case-insensitive lookup for a word.
    func exactEntries(for query: String, limit: Int = 16) -> [DictionaryEntry] {
        let lower = query.lowercased()
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }

        let sql = """
            SELECT id, word, pos, rank, payload
            FROM entries
            WHERE word_lower = ?
            ORDER BY rank ASC, id ASC
            LIMIT ?;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, lower, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_int(stmt, 2, Int32(limit))

        var results: [DictionaryEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = sqlite3_column_int64(stmt, 0)
            guard let wordPtr = sqlite3_column_text(stmt, 1),
                  let posPtr = sqlite3_column_text(stmt, 2),
                  let payloadPtr = sqlite3_column_text(stmt, 4) else { continue }
            let word = String(cString: wordPtr)
            let pos = String(cString: posPtr)
            let rank = Int(sqlite3_column_int(stmt, 3))
            let payloadLen = Int(sqlite3_column_bytes(stmt, 4))
            let payloadData = Data(bytes: payloadPtr, count: payloadLen)

            guard let payload = try? decoder.decode(EntryPayload.self, from: payloadData) else { continue }
            results.append(
                DictionaryEntry(
                    id: id,
                    word: word,
                    languageCode: languageCode,
                    pos: pos,
                    rank: rank,
                    ipas: payload.ipas ?? [],
                    etymology: payload.etymology,
                    senses: payload.senses,
                    synonyms: payload.synonyms ?? [],
                    antonyms: payload.antonyms ?? []
                )
            )
        }
        return results
    }

    /// Finds base lemmas for an inflected/derived form (e.g. "running" -> "run", "mengecat" -> "cat").
    func lemmaMatches(for query: String, limit: Int = 4) -> [LemmaMatch] {
        let lower = query.lowercased()
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }

        let sql = """
            SELECT target_word_lower, tags
            FROM forms
            WHERE form_lower = ?
            LIMIT ?;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, lower, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_int(stmt, 2, Int32(limit))

        var matches: [LemmaMatch] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let targetPtr = sqlite3_column_text(stmt, 0) else { continue }
            let target = String(cString: targetPtr)
            let tags = sqlite3_column_text(stmt, 1).map { String(cString: $0) }
            matches.append(LemmaMatch(form: query, lemma: target, tags: tags))
        }
        return matches
    }

    /// Fast prefix suggestions using range scan on indexed `word_lower`.
    func prefixSuggestions(for prefix: String, limit: Int = 8) -> [String] {
        let lower = prefix.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return [] }
        guard let upper = nextLexicographicString(lower) else { return [] }

        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }

        let sql = """
            SELECT DISTINCT word
            FROM entries
            WHERE word_lower >= ? AND word_lower < ?
            ORDER BY word_lower ASC, rank ASC
            LIMIT ?;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(stmt, 1, lower, -1, transient)
        sqlite3_bind_text(stmt, 2, upper, -1, transient)
        sqlite3_bind_int(stmt, 3, Int32(limit))

        var out: [String] = []
        var seen = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let ptr = sqlite3_column_text(stmt, 0) {
                let w = String(cString: ptr)
                if seen.insert(w.lowercased()).inserted {
                    out.append(w)
                }
            }
        }
        return out
    }

    private func nextLexicographicString(_ s: String) -> String? {
        var scalars = Array(s.unicodeScalars)
        while let last = scalars.popLast() {
            if let next = UnicodeScalar(last.value + 1) {
                scalars.append(next)
                return String(String.UnicodeScalarView(scalars))
            }
        }
        return nil
    }
}
