import AppKit
import Combine
import Foundation

/// Central state: sessions, pending items, decisions. Main-thread only.
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var sessions: [String: Session] = [:]
    @Published private(set) var items: [PendingItem] = []       // newest first
    @Published var focused = false                               // overlay has keyboard focus
    @Published var hoveredItem: UUID?

    var onItemsChanged: (() -> Void)?
    private var timers: [UUID: Timer] = [:]
    private var exitWatchers: [String: DispatchSourceProcess] = [:]
    /// The session the user last typed into: drawn as Maneki. Every other visible session is a kitten.
    private(set) var currentSessionId: String?
    private var lastOtherApp: NSRunningApplication?

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier { self.lastOtherApp = app }
            self.userArrived(at: app)
        }
        lastOtherApp = NSWorkspace.shared.frontmostApplication
        // Safety net for sessions whose exit we could not watch (no pid found) or whose subagents never reported back.
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.sweep() }
    }

    /// Sessions the cat should know about: started real work, not a headless `claude -p` run.
    var visibleSessions: [Session] {
        sessions.values.filter { $0.activated && !$0.headless && $0.id != "__test" }.sorted { $0.lastActivity > $1.lastActivity }
    }
    var currentSession: Session? {
        if let id = currentSessionId, let s = sessions[id], s.activated, !s.headless { return s }
        return nil
    }

    var pendingCount: Int { items.count }
    var blockingCount: Int { items.filter { $0.kind.isBlocking }.count }
    var previousApp: NSRunningApplication? { lastOtherApp }

    // MARK: - Ingest

    func handle(_ env: HookEnvelope, _ conn: HookConnection) {
        let session = upsertSession(env)
        let event = env.eventName
        let realActivity: Set<String> = ["UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest", "Notification", "Stop", "SubagentStart"]
        if realActivity.contains(event) { session.activated = true; session.lastActivity = Date() }
        // Any sign of progress means the user already answered (in the terminal or on a card).
        if ["UserPromptSubmit", "PostToolUse", "PostToolUseFailure", "Stop", "SessionEnd"].contains(event)
            || (event == "PreToolUse" && env.payload["tool_name"] as? String != "AskUserQuestion") { session.waitingSince = nil }
        // Maneki stays with one session: the one you last typed into, else the first one that showed up.
        if session.activated, !session.headless, currentSession == nil || sessions[currentSessionId ?? ""] == nil { currentSessionId = session.id }
        Log.event(["kind": "hook", "event": event, "session": session.id, "project": session.projectName, "host": session.host.name])

        switch event {
        case "PermissionRequest":
            guard let tool = env.payload["tool_name"] as? String else { conn.passthrough(); return }
            let input = env.payload["tool_input"] as? [String: Any] ?? [:]
            let suggestions = env.payload["permission_suggestions"] as? [[String: Any]] ?? []
            session.waitingSince = Date()
            enqueue(PendingItem(session: session, kind: .permission(tool: tool, input: input, suggestions: suggestions),
                                connection: conn, deadline: Date().addingTimeInterval(540)))

        case "PreToolUse":
            guard env.payload["tool_name"] as? String == "AskUserQuestion" else { conn.passthrough(); return }
            let input = env.payload["tool_input"] as? [String: Any] ?? [:]
            let qs = Question.parse(input["questions"])
            guard !qs.isEmpty else { conn.passthrough(); return }
            session.waitingSince = Date()
            enqueue(PendingItem(session: session, kind: .question(questions: qs, originalInput: input), connection: conn, deadline: Date().addingTimeInterval(540)))

        case "Stop":
            // Never hold Claude's turn. The follow-up goes through the session's messaging socket instead.
            conn.passthrough()
            if env.payload["stop_hook_active"] as? Bool == true { return }
            let bgRunning = !((env.payload["background_tasks"] as? [[String: Any]]) ?? []).isEmpty
            if !bgRunning { session.working = false; session.finishedAt = Date() }
            if let bg = env.payload["background_tasks"] as? [[String: Any]], !bg.isEmpty { return }
            var summary = (env.payload["last_assistant_message"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if summary.isEmpty { summary = Transcript.lastAssistantText(path: session.transcriptPath) }
            summary = summary.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .replacingOccurrences(of: "[#*`_>]+", with: "", options: .regularExpression)
            if summary.count > 220 { summary = String(summary.prefix(220)) + "…" }
            // One "Finished" card per session: a newer turn replaces the older card.
            items.removeAll { if case .finished = $0.kind, $0.session.id == session.id { return true }; return false }
            enqueue(PendingItem(session: session, kind: .finished(summary: summary), connection: nil, deadline: nil))

        case "Notification":
            conn.passthrough()
            let type = env.payload["notification_type"] as? String ?? ""
            let msg = (env.payload["message"] as? String) ?? ""
            if ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"].contains(type) { session.waitingSince = session.waitingSince ?? Date() }
            // If this session already has a card (permission, question or finished), a "waiting" notice adds nothing.
            if items.contains(where: { $0.session.id == session.id }) { return }
            switch type {
            case "permission_prompt": enqueue(PendingItem(session: session, kind: .info(text: msg.isEmpty ? "Claude is waiting for permission in \(session.host.name)." : msg), connection: nil, deadline: nil))
            case "idle_prompt": enqueue(PendingItem(session: session, kind: .info(text: msg.isEmpty ? "Claude is waiting for your input." : msg), connection: nil, deadline: nil))
            case "elicitation_dialog", "elicitation_url_dialog": enqueue(PendingItem(session: session, kind: .info(text: msg.isEmpty ? "An MCP server needs your input in \(session.host.name)." : msg), connection: nil, deadline: nil))
            case "agent_needs_input": enqueue(PendingItem(session: session, kind: .info(text: msg.isEmpty ? "A background agent needs your input." : msg), connection: nil, deadline: nil))
            default: break
            }

        case "UserPromptSubmit":
            conn.passthrough()
            // The user is typing in this session → anything we hold for it is stale.
            resolveAll(for: session.id, passthrough: true)
            session.working = true; session.finishedAt = nil
            if !session.headless { currentSessionId = session.id }

        case "PostToolUse", "PostToolUseFailure":
            conn.passthrough()
            session.working = true
            if let aid = env.payload["agent_id"] as? String, !aid.isEmpty, session.subagents[aid] != nil { session.subagents[aid] = Date() }
            // The tool ran, so a card still asking about this exact call was answered in the terminal.
            if let tool = env.payload["tool_name"] as? String {
                let input = Self.canonical(env.payload["tool_input"])
                for it in items where it.session.id == session.id {
                    if case .permission(let t, let i, _) = it.kind, t == tool, Self.canonical(i) == input { it.connection?.passthrough(); remove(it) }
                }
            }

        case "SubagentStart":
            conn.passthrough()
            if let aid = env.payload["agent_id"] as? String, !aid.isEmpty { session.subagents[aid] = Date() }
        case "SubagentStop":
            conn.passthrough()
            if let aid = env.payload["agent_id"] as? String, !aid.isEmpty { session.subagents.removeValue(forKey: aid) }
            else { session.subagents.removeAll() }
        case "SessionStart": conn.passthrough()
        case "SessionEnd":
            conn.passthrough()
            endSession(session.id, reason: "session-end")
        default: conn.passthrough()
        }
    }

    @discardableResult
    private func upsertSession(_ env: HookEnvelope) -> Session {
        let app = ProcessTree.owningApp(from: env.ppid)
        let host = Host.detect(env: env.env, bundleIdFromProcess: app?.bundleIdentifier)
        let s: Session
        if let existing = sessions[env.sessionId] {
            s = existing; s.cwd = env.cwd; s.env = env.env
            if s.hostPid == nil { s.hostPid = app?.processIdentifier }
            if s.host == .unknown { s.host = host }
        } else {
            s = Session(id: env.sessionId, cwd: env.cwd, host: host, hostPid: app?.processIdentifier, env: env.env)
            sessions[s.id] = s
        }
        if s.claudePid == nil, let cp = ProcessTree.claudeProcess(fromShimParent: env.ppid) { s.claudePid = cp; watchExit(of: s) }
        if let t = env.payload["transcript_path"] as? String { s.transcriptPath = t }
        s.lastSeen = Date()
        return s
    }

    // MARK: - Session lifecycle

    /// SessionEnd is not guaranteed (closed window, crash, kill -9): end the session when its `claude` process exits.
    private func watchExit(of s: Session) {
        guard let pid = s.claudePid, exitWatchers[s.id] == nil else { return }
        if kill(pid, 0) != 0 && errno == ESRCH { DispatchQueue.main.async { self.endSession(s.id, reason: "process-gone") }; return }
        let src = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        let sid = s.id
        src.setEventHandler { [weak self] in self?.endSession(sid, reason: "process-exit") }
        src.resume(); exitWatchers[s.id] = src
    }

    private func endSession(_ id: String, reason: String) {
        guard sessions[id] != nil else { return }
        exitWatchers.removeValue(forKey: id)?.cancel()
        resolveAll(for: id, passthrough: true)
        sessions.removeValue(forKey: id)
        if currentSessionId == id { currentSessionId = nil }
        Log.event(["kind": "session-ended", "session": id, "reason": reason])
    }

    private func sweep() {
        let now = Date()
        for s in Array(sessions.values) where s.id != "__test" {
            if let pid = s.claudePid, kill(pid, 0) != 0, errno == ESRCH { endSession(s.id, reason: "sweep-dead"); continue }
            // No pid to watch and silent for hours, or a pre-warmed session that never did anything.
            if s.claudePid == nil, now.timeIntervalSince(s.lastSeen) > 6 * 3600 { endSession(s.id, reason: "sweep-stale"); continue }
            if !s.activated, now.timeIntervalSince(s.lastSeen) > 600, !items.contains(where: { $0.session.id == s.id }) { endSession(s.id, reason: "sweep-prewarm"); continue }
            // A missed SubagentStop must not leave a subagent "running" forever.
            s.subagents = s.subagents.filter { now.timeIntervalSince($0.value) < 20 * 60 }
            if s.working, now.timeIntervalSince(s.lastActivity) > 15 * 60 { s.working = false }
        }
    }

    static func canonical(_ v: Any?) -> Data? {
        guard let v, JSONSerialization.isValidJSONObject(v) else { return nil }
        return try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys])
    }

    // MARK: - Queue

    private func enqueue(_ item: PendingItem) {
        if Prefs.paused { item.connection?.passthrough(); return }
        // "Only when you're away": if the owning app is frontmost, let Claude's own prompt handle it.
        // One app can host many sessions (Warp/iTerm tabs, VS Code panes): an ask from another tab still needs a card.
        if !Prefs.showWhenHostInFront, let front = NSWorkspace.shared.frontmostApplication, let hp = item.session.hostPid,
           front.processIdentifier == hp, !item.kind.needsAnswer || item.session.id == currentSessionId {
            Log.event(["kind": "silenced-host-in-front", "session": item.session.id, "host": item.session.host.name])
            item.connection?.passthrough(); return
        }
        // Collapse duplicate informational items per session.
        if case .info = item.kind { items.removeAll { if case .info = $0.kind, $0.session.id == item.session.id { return true }; return false } }
        items.insert(item, at: 0)
        item.connection?.onPeerClosed = { [weak self, weak item] in
            guard let self, let item, self.items.contains(where: { $0.id == item.id }) else { return }
            Log.event(["kind": "peer-closed", "session": item.session.id])
            self.remove(item)
        }
        if let deadline = item.deadline {
            let t = Timer(fire: deadline, interval: 0, repeats: false) { [weak self, weak item] _ in
                guard let self, let item else { return }
                self.expire(item)
            }
            RunLoop.main.add(t, forMode: .common); timers[item.id] = t
        }
        if Prefs.soundEnabled { if case .info = item.kind {} else { NSSound(named: "Tink")?.play() } }
        onItemsChanged?()
    }

    private func expire(_ item: PendingItem) {
        timers[item.id]?.invalidate(); timers[item.id] = nil
        item.connection?.passthrough(); remove(item)       // safety net below Claude's own hook timeout
    }

    private func remove(_ item: PendingItem) {
        timers[item.id]?.invalidate(); timers[item.id] = nil
        items.removeAll { $0.id == item.id }
        if items.isEmpty, focused { OverlayController.shared.unfocus() }
        onItemsChanged?()
    }

    /// The user switched to the app that owns this session → hand everything back to Claude's native prompt.
    private func userArrived(at app: NSRunningApplication) {
        guard !Prefs.showWhenHostInFront else { return }
        let pid = app.processIdentifier
        for item in items where item.session.hostPid == pid && (!item.kind.needsAnswer || item.session.id == currentSessionId) { item.connection?.passthrough(); remove(item) }
    }

    private func resolveAll(for sessionId: String, passthrough: Bool) {
        for item in items where item.session.id == sessionId { if passthrough { item.connection?.passthrough() }; remove(item) }
    }

    // MARK: - Decisions

    func allow(_ item: PendingItem, always: Bool) {
        guard case .permission(let tool, let input, let suggestions) = item.kind else { return }
        var decision: [String: Any] = ["behavior": "allow"]
        var written: [String] = []
        if always {
            let rules = PermissionSummary.alwaysRules(tool: tool, input: input, suggestions: suggestions, cwd: item.session.cwd)
            decision["updatedPermissions"] = rules
            written = rules.flatMap { ($0["rules"] as? [[String: Any]]) ?? [] }.map(PermissionSummary.describe)
        }
        item.connection?.reply(["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]])
        var entry: [String: Any] = ["kind": "decision", "session": item.session.id, "tool": tool, "chip": PermissionSummary.chip(tool: tool, input: input), "decision": always ? "allow-always" : "allow", "cwd": item.session.cwd]
        if always { entry["rules"] = written }
        Log.event(entry)
        remove(item)
    }

    func deny(_ item: PendingItem) {
        guard case .permission(let tool, let input, _) = item.kind else { return }
        item.connection?.reply(["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "deny", "message": "Denied by the user from Beckon."]]])
        Log.event(["kind": "decision", "session": item.session.id, "tool": tool, "chip": PermissionSummary.chip(tool: tool, input: input), "decision": "deny"])
        remove(item)
    }

    /// Select an option for the current question; single-select advances/sends automatically.
    func choose(_ item: PendingItem, option: Int) {
        guard case .question(let qs, _) = item.kind, qs.indices.contains(item.currentQuestion) else { return }
        let q = qs[item.currentQuestion]
        var set = item.answers[item.currentQuestion] ?? []
        if q.multiSelect { if set.contains(option) { set.remove(option) } else { set.insert(option) } } else { set = [option] }
        item.answers[item.currentQuestion] = set
        if !q.multiSelect { advanceQuestion(item) }
    }

    /// The typed "Other" answer was submitted. Single choice: it is the answer. Multi: it joins the ticked ones.
    func submitOther(_ item: PendingItem) {
        guard case .question(let qs, _) = item.kind, qs.indices.contains(item.currentQuestion) else { return }
        let i = item.currentQuestion
        let text = (item.otherText[i] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !(item.answers[i] ?? []).isEmpty else { return }
        if !qs[i].multiSelect, !text.isEmpty { item.answers[i] = [] }
        item.editingOther = false
        advanceQuestion(item)
    }

    func advanceQuestion(_ item: PendingItem) {
        guard case .question(let qs, let original) = item.kind else { return }
        if item.currentQuestion + 1 < qs.count { item.currentQuestion += 1; item.cursor = 0; item.editingOther = false; onItemsChanged?(); return }
        // All answered → reply. Shape: answers keyed by question text, labels comma-joined for multi-select,
        // a typed "Other" answer appended (multi) or used as the answer (single), as Claude's own prompt does.
        var answers: [String: Any] = [:]
        for (i, q) in qs.enumerated() {
            var labels = (item.answers[i] ?? []).sorted().compactMap { q.options.indices.contains($0) ? q.options[$0].label : nil }
            let other = (item.otherText[i] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !other.isEmpty { if q.multiSelect { labels.append(other) } else { labels = [other] } }
            answers[q.text] = labels.joined(separator: ", ")
        }
        var updated = original; updated["answers"] = answers
        item.connection?.reply(["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "allow", "updatedInput": updated]])
        Log.event(["kind": "answer", "session": item.session.id, "answers": answers])
        remove(item)
    }

    func sendReply(_ item: PendingItem) {
        guard case .finished = item.kind, !item.sent else { return }
        let text = item.replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        item.sendError = nil
        MessagingClient.send(text, to: item.session) { [weak self, weak item] result in
            guard let self, let item else { return }
            switch result {
            case .success:
                Log.event(["kind": "reply", "transport": "messaging-socket", "session": item.session.id, "text": text])
                item.sent = true; self.onItemsChanged?()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self, weak item] in if let item { self?.remove(item) } }
            case .failure(let f):
                Log.event(["kind": "reply-failed", "session": item.session.id, "error": f.localizedDescription])
                item.sendError = f.localizedDescription; self.onItemsChanged?()
            }
        }
    }

    /// Dismiss: for blocking items this is a passthrough (Claude shows its own prompt / stops normally).
    func dismiss(_ item: PendingItem) {
        item.connection?.passthrough()
        remove(item)
    }

    /// "Take me to Claude": bring the owning terminal/IDE forward and hand every pending item of that
    /// session back to Claude's native prompt, so the user arrives at a terminal that is ready for them.
    func jump(to item: PendingItem) {
        let sid = item.session.id
        for it in items where it.session.id == sid { it.connection?.passthrough(); remove(it) }
        Log.event(["kind": "jump", "session": sid, "host": item.session.host.name])
        if focused { OverlayController.shared.unfocus() }
        if let pid = item.session.hostPid, let app = NSRunningApplication(processIdentifier: pid) { app.activate(options: [.activateIgnoringOtherApps]) }
        else if let bid = item.session.host.bundleId, let app = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first { app.activate(options: [.activateIgnoringOtherApps]) }
    }

    /// Bring a session's terminal / IDE forward (clicking a kitten that has nothing waiting).
    func jump(toSession id: String) {
        guard let s = sessions[id] else { return }
        Log.event(["kind": "jump", "session": id, "host": s.host.name, "from": "kitten"])
        if let pid = s.hostPid, let app = NSRunningApplication(processIdentifier: pid) { app.activate(options: [.activateIgnoringOtherApps]) }
        else if let bid = s.host.bundleId, let app = NSRunningApplication.runningApplications(withBundleIdentifier: bid).first { app.activate(options: [.activateIgnoringOtherApps]) }
    }

    /// Make a waiting item the active one (moves it to the top of the panel).
    func promote(_ item: PendingItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }), i > 0 else { return }
        items.remove(at: i); items.insert(item, at: 0); hoveredItem = nil; onItemsChanged?()
    }

    /// Synthetic card used by onboarding and the "Test alert" menu item.
    func pushTestCard() {
        let s = sessions["__test"] ?? Session(id: "__test", cwd: NSHomeDirectory() + "/Developer/your-project", host: Host(name: "Beckon", bundleId: nil, glyph: "bell"), hostPid: nil, env: [:])
        sessions["__test"] = s
        enqueue(PendingItem(session: s, kind: .permission(tool: "Bash", input: ["command": "npm test -- --coverage"], suggestions: []), connection: nil, deadline: nil))
    }
}
