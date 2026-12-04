import Foundation

enum SessionState: Int {
    case waiting = 0, working = 1, done = 2, idle = 3   // порядок = приоритет в списке

    var emoji: String {
        switch self {
        case .waiting: return "🟡"
        case .working: return "🟢"
        case .done:    return "✅"
        case .idle:    return "⚪️"
        }
    }
}

/// Одна сессия = одна вкладка Claude (оркестратор). Субагенты отдельно не отслеживаются.
final class Session {
    let id: String
    var cwd: String
    var state: SessionState = .idle
    var activity: String?
    var lastPrompt: String?
    var summary: String?               // первая строка моего последнего ответа
    var workStarted: Date?
    var lastDuration: TimeInterval?
    var lastUpdate = Date()

    init(id: String, cwd: String) {
        self.id = id
        self.cwd = cwd
    }

    var project: String {
        cwd.isEmpty ? "без папки" : (cwd as NSString).lastPathComponent
    }

    /// Строка статуса для меню и острова: «6 мин · Правлю main.py» или «за 6 мин · Починил парсер»
    var statusLine: String {
        switch state {
        case .working, .waiting:
            let elapsed = workStarted.map { SessionStore.duration(Date().timeIntervalSince($0)) }
            return [elapsed, activity].compactMap { $0 }.joined(separator: " · ")
        case .done:
            let took = lastDuration.map { "за " + SessionStore.duration($0) }
            return [took, summary ?? lastPrompt].compactMap { $0 }.joined(separator: " · ")
        case .idle:
            return lastPrompt ?? ""
        }
    }
}

final class SessionStore {
    private(set) var sessions: [String: Session] = [:]
    var onChange: (() -> Void)?
    var onFinished: ((Session) -> Void)?
    var onReaction: ((Reaction) -> Void)?

    var sorted: [Session] {
        sessions.values.sorted {
            $0.state.rawValue != $1.state.rawValue
                ? $0.state.rawValue < $1.state.rawValue
                : $0.project < $1.project
        }
    }

    func handle(_ e: [String: Any]) {
        guard let event = e["hook_event_name"] as? String,
              let sid = e["session_id"] as? String else { return }

        if event == "SessionEnd" {
            sessions[sid] = nil
            onChange?()
            return
        }

        let cwd = e["cwd"] as? String ?? ""
        let s: Session
        if let existing = sessions[sid] {
            s = existing
            if s.cwd.isEmpty { s.cwd = cwd }
        } else {
            s = Session(id: sid, cwd: cwd)
            sessions[sid] = s
        }
        s.lastUpdate = Date()

        let tool = e["tool_name"] as? String ?? ""
        let input = e["tool_input"] as? [String: Any] ?? [:]

        switch event {
        case "SessionStart":
            s.state = .idle

        case "UserPromptSubmit":
            if s.state != .working && s.state != .waiting { s.workStarted = Date() }
            s.state = .working
            s.activity = "Думаю…"
            s.summary = nil
            if let p = e["prompt"] as? String { s.lastPrompt = Self.short(p, 60) }

        case "PreToolUse":
            if s.workStarted == nil { s.workStarted = Date() }
            s.state = .working
            s.activity = Self.describe(tool: tool, input: input)

        case "PermissionRequest":
            s.state = .waiting
            s.activity = "Нужно разрешение: \(tool)"

        case "PostToolUse":
            // сюда попадаем, например, после того как ты дал разрешение
            s.state = .working
            if tool == "Bash", Self.isWin(input["command"] as? String ?? "") { onReaction?(.yay) }

        case "PostToolUseFailure":
            s.state = .working
            if tool == "Bash" {
                s.activity = "Команда упала, разбираюсь"
                onReaction?(.oops)
            }

        case "StopFailure":
            s.state = .done
            s.activity = nil
            s.workStarted = nil
            s.summary = "Остановился из-за ошибки API"
            Notifier.notify(title: "⚠️ \(s.project)", body: "Остановился из-за ошибки API", sound: "Basso", project: s.project)
            onReaction?(.oops)

        case "Notification":
            // После Stop Claude Code через минуту присылает «жду ввода» — это не повод дёргать ещё раз
            if s.state == .done { break }
            let msg = Self.friendly(e["message"] as? String ?? "")
            s.state = .waiting
            s.activity = msg
            Notifier.notify(title: "🟡 \(s.project)", body: msg, sound: "Funk", project: s.project)

        case "Stop":
            s.state = .done
            s.activity = nil
            if let started = s.workStarted { s.lastDuration = Date().timeIntervalSince(started) }
            s.workStarted = nil
            finish(s, direct: e["last_assistant_message"] as? String,
                   transcript: e["transcript_path"] as? String)

        default:
            break
        }
        onChange?()
    }

    /// Достаём итог из моего последнего ответа и только потом уведомляем.
    /// Небольшая пауза — чтобы Claude Code успел дописать лог сессии.
    private func finish(_ s: Session, direct: String?, transcript: String?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            let text = direct.flatMap(Self.firstLine) ?? transcript.flatMap(Self.lastAssistantText)
            s.summary = text.map { Self.short($0, 90) }

            let body = s.summary ?? s.lastPrompt.map { "Готово: \($0)" } ?? "Готово"
            Notifier.notify(title: "✅ \(s.project)", body: body, sound: "Glass", project: s.project)
            self.onFinished?(s)
            self.onChange?()
        }
    }

    /// После ответа из чёлки — снова «работаю»
    func markWorking(_ sid: String) {
        guard let s = sessions[sid], s.state == .waiting else { return }
        s.state = .working
        s.activity = "Продолжаю…"
        onChange?()
    }

    func clearDone() {
        sessions = sessions.filter { $0.value.state != .done && $0.value.state != .idle }
        onChange?()
    }

    func prune() {
        let before = sessions.count
        sessions = sessions.filter { Date().timeIntervalSince($0.value.lastUpdate) < Config.staleAfter }
        if sessions.count != before { onChange?() }
    }

    // MARK: - Итог из лога сессии

    /// Читаем хвост JSONL-лога и ищем последний текстовый ответ ассистента
    static func lastAssistantText(path: String) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 256_000 ? size - 256_000 : 0)
        guard let data = try? h.readToEnd() else { return nil }

        for line in String(decoding: data, as: UTF8.self).split(separator: "\n").reversed() {
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  obj["type"] as? String == "assistant",
                  let message = obj["message"] as? [String: Any],
                  let content = message["content"] as? [[String: Any]] else { continue }
            let texts = content.compactMap { block -> String? in
                block["type"] as? String == "text" ? block["text"] as? String : nil
            }
            if let text = texts.last, let first = firstLine(text) { return first }
        }
        return nil
    }

    /// Первая непустая строка без markdown-мусора
    static func firstLine(_ text: String) -> String? {
        for raw in text.components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            while line.hasPrefix("#") || line.hasPrefix(">") || line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            line = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            if !line.isEmpty { return line }
        }
        return nil
    }

    // MARK: - Человекочитаемые описания

    static func describe(tool: String, input: [String: Any]) -> String {
        func file(_ key: String) -> String {
            guard let path = input[key] as? String else { return "" }
            return (path as NSString).lastPathComponent
        }
        switch tool {
        case "Read":                  return "Читаю \(file("file_path"))"
        case "Edit", "MultiEdit":     return "Правлю \(file("file_path"))"
        case "Write":                 return "Пишу \(file("file_path"))"
        case "NotebookEdit":          return "Правлю ноутбук \(file("notebook_path"))"
        case "Bash":                  return "$ " + short(input["command"] as? String ?? "", 45)
        case "Grep", "Glob":          return "Ищу по коду"
        case "WebSearch", "WebFetch": return "Ищу в интернете"
        case "TodoWrite":             return "Обновляю план"
        case "Agent", "Task":         return "Раздаю задачу агенту: " + short(input["description"] as? String ?? "", 35)
        default:
            if tool.hasPrefix("mcp__") {
                return "Инструмент " + (tool.components(separatedBy: "__").last ?? tool)
            }
            return tool
        }
    }

    /// Успешная команда, которой стоит порадоваться: коммит или прогон тестов
    static func isWin(_ command: String) -> Bool {
        let c = command.lowercased()
        let wins = ["git commit", "pytest", "npm test", "npm run test", "yarn test", "pnpm test",
                    "jest", "vitest", "go test", "cargo test", "swift test", "xcodebuild test", "make test",
                    "python -m unittest", "python3 -m unittest"]
        return wins.contains { c.contains($0) }
    }

    static func friendly(_ msg: String) -> String {
        let m = msg.lowercased()
        if m.contains("permission") {
            if let r = msg.range(of: "to use ") { return "Нужно разрешение: " + String(msg[r.upperBound...]) }
            return "Нужно разрешение"
        }
        if m.contains("waiting for your input") { return "Жду твоего ответа" }
        return msg.isEmpty ? "Нужно твоё внимание" : msg
    }

    static func duration(_ t: TimeInterval) -> String {
        let minutes = Int(t / 60)
        if minutes < 1 { return "<1 мин" }
        if minutes < 60 { return "\(minutes) мин" }
        return "\(minutes / 60) ч \(minutes % 60) мин"
    }

    static func short(_ s: String, _ limit: Int) -> String {
        let oneLine = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return oneLine.count > limit ? String(oneLine.prefix(limit)) + "…" : oneLine
    }
}
