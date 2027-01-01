import Foundation
import SQLite3
import Synchronization

/// A conversation an agent has kept on disk.
public struct PastSession: Identifiable, Equatable, Sendable {
    public let agent: Agent
    /// What the agent's resume command takes.
    public let id: String
    public let title: String
    public let date: Date
    /// The file that holds it; for OpenCode, the database.
    public let source: URL

    public init(agent: Agent, id: String, title: String, date: Date, source: URL) {
        self.agent = agent
        self.id = id
        self.title = title
        self.date = date
        self.source = source
    }
}

public enum TranscriptEntry: Equatable, Sendable {
    case prompt(String)
    case answer(String)
    /// A tool the agent used, what on, and the start of what came back.
    case action(name: String, detail: String, result: String?)
    case note(String)
}

/// What was found in the files of conversations, so that only new and changed ones are read again.
private final class HistoryMemory: Sendable {
    struct Stamp: Equatable {
        let date: Date
        let size: Int
    }

    struct Found {
        let folder: String
        let session: PastSession
    }

    /// `found` is `nil` for a file that holds no conversation to list.
    private let files = Mutex<[URL: (stamp: Stamp, found: Found?)]>([:])

    func found(in url: URL, _ stamp: Stamp, read: () -> Found?) -> Found? {
        if let known = files.withLock({ $0[url] }), known.stamp == stamp { return known.found }
        let found = read()
        files.withLock { $0[url] = (stamp, found) }
        return found
    }
}

/// Reads the histories the three agents keep, and changes nothing in them.
public struct History: Sendable {
    private let claude: URL
    private let codex: URL
    private let openCode: URL
    /// How much of the end of a long conversation is shown.
    private let window: Int
    /// Shared by the copies of this value.
    private let memory = HistoryMemory()

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, window: Int = 2_000_000) {
        claude = home.appending(path: ".claude/projects")
        codex = home.appending(path: ".codex/sessions")
        openCode = home.appending(path: ".local/share/opencode/opencode.db")
        self.window = window
    }

    /// The newest conversations started in `folder`, of all agents together. Not all of them once the task is cancelled.
    public func sessions(of folder: String, limit: Int = .max) -> [PastSession] {
        let all = claudeSessions(folder, limit) + codexSessions(folder, limit) + openCodeSessions(folder, limit)
        return Array(all.sorted { $0.date > $1.date }.prefix(limit))
    }

    /// `isFinished` leaves out the text OpenCode is still writing. The others keep only what is complete.
    public func transcript(of session: PastSession, isFinished: Bool = false) -> [TranscriptEntry] {
        switch session.agent {
        case .claude: claudeTranscript(session.source)
        case .codex: codexTranscript(session.source)
        case .opencode: openCodeTranscript(session.id, isFinished: isFinished)
        }
    }

    // MARK: The conversation of a tab

    /// The conversation a tab is in, once its agent has begun to keep it. `searches`: look through all the files of
    /// Codex when it has not told which one.
    public func session(_ reference: ConversationReference, searches: Bool = true) -> PastSession? {
        let id = reference.id ?? ""
        let source: URL? = switch reference.agent {
        case .opencode: id.isEmpty ? nil : openCode
        case .claude: Self.reported(reference.path)
        case .codex: Self.reported(reference.path) ?? (searches ? codexFile(id) : nil)
        }
        return source.map { PastSession(agent: reference.agent, id: id, title: "", date: .distantPast, source: $0) }
    }

    /// The path comes from outside: only a plain file of the right kind is opened.
    private static func reported(_ path: String?) -> URL? {
        guard let path, path.hasSuffix(".jsonl"),
              let type = try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType,
              type == .typeRegular else { return nil }
        return URL(fileURLWithPath: path)
    }

    private func codexFile(_ id: String) -> URL? {
        guard !id.isEmpty else { return nil }
        return Self.newest(in: codex, deep: true) {
            $0.lastPathComponent.hasPrefix("rollout-") && $0.lastPathComponent.hasSuffix("\(id).jsonl")
        }.first?.0
    }

    /// Differs once something was added. SQLite writes next to its database first, into the `-wal` file.
    public func version(of session: PastSession) -> [String] {
        [session.source.path, session.source.path + "-wal"].map { path in
            // Not from the URL, which remembers what it was told before.
            let values = try? FileManager.default.attributesOfItem(atPath: path)
            let date = (values?[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
            return "\(date) \(values?[.size] as? Int ?? 0)"
        }
    }

    // MARK: Claude Code

    /// The name Claude Code gives the folder of a project's conversations.
    static func claudeFolder(_ path: String) -> String {
        String(path.utf16.map { unit in
            let scalar = UnicodeScalar(unit)
            guard let scalar, scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) else { return "-" }
            return Character(scalar)
        })
    }

    private func claudeSessions(_ folder: String, _ limit: Int) -> [PastSession] {
        let directory = claude.appending(path: Self.claudeFolder(folder))
        var found: [PastSession] = []
        for (url, stamp) in Self.newest(in: directory, where: { $0.pathExtension == "jsonl" }) {
            guard found.count < limit, !Task.isCancelled else { break }
            let file = memory.found(in: url, stamp) {
                claudeSession(url, stamp.date).map { .init(folder: folder, session: $0) }
            }
            if let file { found.append(file.session) }
        }
        return found
    }

    private func claudeSession(_ url: URL, _ date: Date) -> PastSession? {
        let head = Self.records(url, first: 262_144)
        let tail = Self.records(url, last: 262_144)
        // `claude -p` and the SDK, such as the question about plan limits, are not conversations.
        let entrypoint = head.lazy.compactMap { $0["entrypoint"] as? String }.first
        if entrypoint?.hasPrefix("sdk") == true || tail.contains(where: { $0["type"] as? String == "continued-in" }) {
            return nil
        }
        func last(_ type: String, _ key: String) -> String? {
            tail.last { $0["type"] as? String == type }?[key] as? String
        }
        let title = last("custom-title", "customTitle") ?? last("ai-title", "aiTitle")
            ?? last("agent-name", "agentName") ?? Self.firstPrompt(claudeEntries(head)) ?? last("last-prompt", "lastPrompt")
        guard let title else { return nil }
        return PastSession(agent: .claude, id: url.deletingPathExtension().lastPathComponent,
                           title: Self.oneLine(title), date: date, source: url)
    }

    private func claudeTranscript(_ url: URL) -> [TranscriptEntry] {
        Self.cut(url, window) + claudeEntries(Self.records(url, last: window))
    }

    private func claudeEntries(_ records: [[String: Any]]) -> [TranscriptEntry] {
        var entries: [TranscriptEntry] = []
        // Where each tool call is, to add its result.
        var calls: [String: Int] = [:]
        for record in records {
            guard let type = record["type"] as? String, type == "user" || type == "assistant",
                  record["isSidechain"] as? Bool != true, record["isMeta"] as? Bool != true,
                  let message = record["message"] as? [String: Any] else { continue }
            if record["isCompactSummary"] as? Bool == true {
                entries.append(.note("Earlier part summarised"))
                continue
            }
            let blocks = message["content"] as? [[String: Any]]
                ?? [["type": "text", "text": message["content"] as? String ?? ""]]
            for block in blocks {
                switch block["type"] as? String {
                case "text":
                    let text = block["text"] as? String ?? ""
                    if type == "assistant" {
                        Self.add(.answer(text), text, to: &entries)
                    } else if let prompt = Self.typed(text) {
                        entries.append(.prompt(prompt))
                    }
                case "tool_use":
                    if let id = block["id"] as? String { calls[id] = entries.count }
                    entries.append(.action(name: block["name"] as? String ?? "Tool",
                                           detail: Self.detail(block["input"]), result: nil))
                case "tool_result":
                    if let id = block["tool_use_id"] as? String, let index = calls[id] {
                        Self.attach(Self.text(block["content"]), to: index, in: &entries)
                    }
                default: break
                }
            }
        }
        return entries
    }

    /// What the user typed, without what Claude Code wraps around it or writes in their name.
    static func typed(_ text: String) -> String? {
        var text = text.replacingOccurrences(of: #"(?s)<system-reminder>.*?</system-reminder>"#, with: "",
                                             options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<command-") {
            func tag(_ name: String) -> String {
                guard let start = text.range(of: "<\(name)>"), let end = text.range(of: "</\(name)>"),
                      start.upperBound <= end.lowerBound else { return "" }
                return String(text[start.upperBound..<end.lowerBound])
            }
            text = "\(tag("command-name")) \(tag("command-args"))".trimmingCharacters(in: .whitespaces)
        }
        // Other notes from the program itself arrive as tags.
        let isNote = text.range(of: #"^<[a-z][a-z_-]*[ >]"#, options: .regularExpression) != nil
        return text.isEmpty || isNote ? nil : text
    }

    // MARK: Codex

    private func codexSessions(_ folder: String, _ limit: Int) -> [PastSession] {
        var found: [PastSession] = []
        for (url, stamp) in Self.newest(in: codex, deep: true, where: { $0.lastPathComponent.hasPrefix("rollout-") }) {
            guard found.count < limit, !Task.isCancelled else { break }
            let file = memory.found(in: url, stamp) { codexSession(url, stamp.date) }
            if let file, file.folder == folder { found.append(file.session) }
        }
        return found
    }

    /// Of any folder: Codex keeps them all together.
    private func codexSession(_ url: URL, _ date: Date) -> HistoryMemory.Found? {
        let head = Self.records(url, first: 262_144)
        guard let meta = head.first(where: { $0["type"] as? String == "session_meta" })?["payload"] as? [String: Any],
              let folder = meta["cwd"] as? String, let id = meta["id"] as? String else { return nil }
        // Subagents describe their source as an object; `codex exec` runs one task and ends.
        if let source = meta["source"], (source as? String).map({ $0 == "exec" }) ?? true { return nil }
        guard let title = Self.firstPrompt(codexEntries(head)) else { return nil }
        return .init(folder: folder, session: PastSession(agent: .codex, id: id, title: Self.oneLine(title),
                                                          date: date, source: url))
    }

    private func codexTranscript(_ url: URL) -> [TranscriptEntry] {
        Self.cut(url, window) + codexEntries(Self.records(url, last: window))
    }

    private func codexEntries(_ records: [[String: Any]]) -> [TranscriptEntry] {
        var entries: [TranscriptEntry] = []
        var calls: [String: Int] = [:]
        for record in records where record["type"] as? String == "response_item" {
            guard let item = record["payload"] as? [String: Any], let type = item["type"] as? String else { continue }
            switch type {
            case "message":
                let text = Self.text(item["content"])
                if item["role"] as? String == "assistant" {
                    Self.add(.answer(text), text, to: &entries)
                } else if item["role"] as? String == "user", !text.hasPrefix("# AGENTS.md"), let prompt = Self.typed(text) {
                    entries.append(.prompt(prompt))
                }
            case "function_call", "custom_tool_call", "local_shell_call":
                if let id = item["call_id"] as? String { calls[id] = entries.count }
                let arguments = (item["arguments"] as? String).flatMap {
                    try? JSONSerialization.jsonObject(with: Data($0.utf8))
                }
                let input = arguments ?? item["action"] ?? item["input"]
                entries.append(.action(name: item["name"] as? String ?? "shell", detail: Self.detail(input), result: nil))
            case "function_call_output", "custom_tool_call_output":
                if let id = item["call_id"] as? String, let index = calls[id] {
                    Self.attach(Self.text(item["output"]), to: index, in: &entries)
                }
            default: break
            }
        }
        return entries
    }

    // MARK: OpenCode

    private func openCodeSessions(_ folder: String, _ limit: Int) -> [PastSession] {
        query("""
            SELECT id, title, time_updated FROM session_v2 s
            WHERE directory = ?1 AND parent_id IS NULL AND time_archived IS NULL
              AND EXISTS (SELECT 1 FROM session_message m WHERE m.session_id = s.id AND m.type = 'user')
            ORDER BY time_updated DESC LIMIT \(limit)
            """, folder).map { row in
            PastSession(agent: .opencode, id: row[0], title: Self.oneLine(row[1].isEmpty ? "Untitled" : row[1]),
                        date: Date(timeIntervalSince1970: (Double(row[2]) ?? 0) / 1000), source: openCode)
        }
    }

    private func openCodeTranscript(_ id: String, isFinished: Bool) -> [TranscriptEntry] {
        let rows = query("""
            SELECT m.type, m.data, p.data, json_extract(m.data, '$.time.completed') IS NULL
              AND p.ordinal = (SELECT max(ordinal) FROM session_part WHERE message_id = m.id) FROM
              (SELECT * FROM session_message WHERE session_id = ?1 ORDER BY seq DESC LIMIT 400) m
            LEFT JOIN session_part p ON p.message_id = m.id ORDER BY m.seq, p.ordinal
            """, id)
        var entries: [TranscriptEntry] = []
        for row in rows {
            func object(_ text: String) -> [String: Any] {
                (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
            }
            if row[0] == "user", let text = object(row[1])["text"] as? String, !text.isEmpty {
                entries.append(.prompt(text))
            } else if row[0] == "compaction" {
                entries.append(.note("Earlier part summarised"))
            } else if row[0] == "assistant" {
                let part = object(row[2])
                if part["type"] as? String == "text", let text = part["text"] as? String {
                    if isFinished, row[3] == "1" { continue }
                    Self.add(.answer(text), text, to: &entries)
                } else if part["type"] as? String == "tool" {
                    let state = part["state"] as? [String: Any]
                    let result = Self.text(state?["content"])
                    entries.append(.action(name: part["name"] as? String ?? "tool", detail: Self.detail(state?["input"]),
                                           result: result.isEmpty ? nil : String(result.prefix(2000))))
                }
            }
        }
        return entries
    }

    private func query(_ sql: String, _ value: String) -> [[String]] {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(openCode.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        sqlite3_busy_timeout(database, 500)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        // SQLite copies the text before `bind` returns.
        sqlite3_bind_text(statement, 1, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        var rows: [[String]] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append((0..<sqlite3_column_count(statement)).map { column in
                sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
            })
        }
        return rows
    }

    // MARK: Reading

    private static func newest(in directory: URL, deep: Bool = false,
                               where matches: (URL) -> Bool) -> [(URL, HistoryMemory.Stamp)] {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files: [URL] = if deep {
            manager.enumerator(at: directory, includingPropertiesForKeys: keys)?.compactMap { $0 as? URL } ?? []
        } else {
            (try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        }
        return files.filter(matches).map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return (url, .init(date: values?.contentModificationDate ?? .distantPast, size: values?.fileSize ?? 0))
        }
        .sorted { $0.1.date > $1.1.date }
    }

    /// The JSON lines at the start or the end of a file; a line cut in two is left out.
    private static func records(_ url: URL, first: Int? = nil, last: Int? = nil) -> [[String: Any]] {
        guard let file = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? file.close() }
        let size = (try? file.seekToEnd()) ?? 0
        let count = UInt64(first ?? last ?? 0)
        let start = last != nil && size > count ? size - count : 0
        guard (try? file.seek(toOffset: start)) != nil, var data = try? file.read(upToCount: Int(count)) else { return [] }
        if start > 0 { data = data.firstIndex(of: 10).map { data[data.index(after: $0)...] } ?? Data() }
        return data.split(separator: 10).compactMap { line in
            (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any]
        }
    }

    private static func cut(_ url: URL, _ window: Int) -> [TranscriptEntry] {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return size > window ? [.note("Earlier messages not shown")] : []
    }

    private static func add(_ entry: TranscriptEntry, _ text: String, to entries: inout [TranscriptEntry]) {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { entries.append(entry) }
    }

    private static func attach(_ result: String, to index: Int, in entries: inout [TranscriptEntry]) {
        guard !result.isEmpty, case let .action(name, detail, _) = entries[index] else { return }
        entries[index] = .action(name: name, detail: detail, result: String(result.prefix(2000)))
    }

    private static func firstPrompt(_ entries: [TranscriptEntry]) -> String? {
        for entry in entries { if case let .prompt(text) = entry { return text } }
        return nil
    }

    /// Text that comes as a string, a list of blocks, or an object around one of them.
    private static func text(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let blocks = value as? [[String: Any]] {
            return blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
        }
        return (value as? [String: Any]).map { text($0["content"] ?? $0["output"]) } ?? ""
    }

    /// The part of a tool's input that says what it worked on.
    private static func detail(_ input: Any?) -> String {
        if let text = input as? String { return oneLine(text) }
        guard let input = input as? [String: Any] else { return "" }
        for key in ["command", "cmd", "file_path", "path", "pattern", "query", "url", "description", "prompt", "code"] {
            if let text = input[key] as? String { return oneLine(text) }
            if let words = input[key] as? [String] { return oneLine(words.joined(separator: " ")) }
        }
        return ""
    }

    private static func oneLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return String(line.trimmingCharacters(in: .whitespaces).prefix(120))
    }
}
