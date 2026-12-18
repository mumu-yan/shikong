import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case overview = "空间概览", threads = "全部对话", materials = "素材库", cleanup = "清理建议", details = "占用明细"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .threads: "bubble.left.and.bubble.right"
        case .materials: "photo.on.rectangle.angled"
        case .cleanup: "sparkles"
        case .details: "chart.pie"
        }
    }
}
enum Modal: Identifiable {
    case help, info(Resource), confirm([Resource]), result(MoveResult), warning
    var id: String {
        switch self {
        case .help: "help"
        case .info(let r): "info"+r.id
        case .confirm: "confirm"
        case .result: "result"
        case .warning: "warning"
        }
    }
}

final class Store: ObservableObject {
    @Published var report = Report()
    @Published var scanning = false
    @Published var progress = 0.0
    @Published var ready = false
    @Published var moving = false
    @Published var running = codex_running() != 0
    @Published var page: Page = .overview
    @Published var focus: String?
    @Published var threadQuery = ""
    @Published var threadFilter = 0
    @Published var threadOrder = 0
    @Published var assetQuery = ""
    @Published var assetFilter = 0
    @Published var assetOrder = 0
    @Published var cleanupFilter = 0
    @Published var modal: Modal? {
        didSet { live.setBlocked(modal != nil); updateStatusChecks() }
    }
    @Published var monitorHealthy = true
    @Published var updating = false
    @Published var selected = Set<String>()
    @Published var monitor = UserDefaults.standard.object(forKey:"monitor") as? Bool ?? true {
        didSet {
            guard oldValue != monitor else { return }
            UserDefaults.standard.set(monitor,forKey:"monitor")
            if monitor { live.start(); live.requestFull() }
            else { live.stop(); monitorHealthy = true }
        }
    }
    private let queue = DispatchQueue(label:"local.shikong.scan",qos:.utility,autoreleaseFrequency:.workItem)
    private let engine = ScanEngine()
    private var inBackground = false
    private var trimWork: DispatchWorkItem?
    private let live = LiveMonitor(roots:.local)
    private var statusTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    var names = [String:String]()
    var thread: Conversation? { report.conversations.first { $0.id == focus } }
    var picks: [Resource] { report.resources.filter { selected.contains($0.id) } }
    var busy: Bool { scanning || moving }
    func start() {
        live.refresh = { [weak self] changes in self?.scan(changed:changes,automatic:true) }
        live.status = { [weak self] healthy in
            if self?.monitorHealthy != healthy { self?.monitorHealthy = healthy }
        }
        if monitor { live.start() }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main) { [weak self] _ in
            self?.live.requestFull()
            self?.checkRunning()
        })
        for name in [NSWorkspace.didLaunchApplicationNotification,NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName:name,object:nil,queue:.main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.bundleIdentifier == "com.openai.codex" || app?.localizedName == "ChatGPT" {
                    self?.checkRunning()
                    self?.live.requestFull()
                }
            })
        }
        scan()
    }
    func stop() {
        trimWork?.cancel()
        live.stop()
        statusTimer?.invalidate()
        for token in observers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        observers.removeAll()
    }
    func setBackground(_ value:Bool) {
        guard inBackground != value else { return }
        inBackground = value
        trimWork?.cancel()
        trimWork = nil
        if value {
            suspendStatusChecks()
            scheduleTrim()
        }
    }
    private func scheduleTrim() {
        guard inBackground, trimWork == nil else { return }
        // A single delayed release after the view or old folder snapshot is
        // deallocated. Never trim on every append or schedule a polling timer.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.trimWork = nil
            if self.inBackground { self.queue.async { trim_idle_memory() } }
        }
        trimWork = work
        DispatchQueue.main.asyncAfter(deadline:.now()+1,execute:work)
    }
    private func checkRunning() {
        let active = codex_running() != 0
        if active != running { running = active }
    }
    func suspendStatusChecks() {
        statusTimer?.invalidate()
        statusTimer = nil
    }
    func updateStatusChecks() {
        suspendStatusChecks()
        // Check command-line processes only while the user is looking at cleanup controls.
        guard NSApp.isActive, !inBackground else { return }
        checkRunning()
        if page == .cleanup || modal != nil {
            statusTimer = Timer.scheduledTimer(withTimeInterval:3,repeats:true) { [weak self] _ in
                self?.checkRunning()
            }
        }
    }
    func go(_ p: Page) {
        selected.removeAll()
        focus = nil
        page = p
        updateStatusChecks()
    }
    func show(_ id: String) {
        modal = nil
        selected.removeAll()
        focus = id
    }
    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)])
    }
    func scan(_ confirmed: [Resource]? = nil, changed:Set<String>? = nil, automatic:Bool = false) {
        guard !busy else { return }
        live.beganScan(full:changed == nil || confirmed != nil)
        updating = automatic
        progress = 0
        scanning = true
        moving = confirmed != nil
        queue.async { [self] in
            var latest: Report
            if automatic, let changed, confirmed == nil {
                guard let report = engine.automatic(changed) else {
                    DispatchQueue.main.async { [self] in
                        scanning = false
                        updating = false
                        live.endedScan()
                    }
                    return
                }
                latest = report
            } else {
                latest = engine.scan { done,total in
                    if !automatic && (done % 3 == 0 || done == total) {
                        DispatchQueue.main.async { self.progress = Double(done) / Double(max(1,total)) }
                    }
                }
            }
            var result: MoveResult?
            if let confirmed {
                result = Safety.move(confirmed,fresh:latest,roots:engine.roots,running:{ codex_running() != 0 }) { url in
                    try fm.trashItem(at:url,resultingItemURL:nil)
                }
                latest = engine.scan()
            }
            let snapshot = latest, outcome = result
            DispatchQueue.main.async { [self] in
                let oldPicks = selected.isEmpty ? [] : picks
                let refreshedFolders = snapshot.supportAt != report.supportAt
                names = snapshot.names
                report = snapshot
                running = codex_running() != 0
                scanning = false
                moving = false
                ready = true
                updating = false
                live.track(snapshot)
                live.endedScan()
                if refreshedFolders { scheduleTrim() }
                // A rescan must never silently replace a checked item with new content.
                if let outcome {
                    selected.removeAll()
                    modal = .result(outcome)
                } else if !selected.isEmpty {
                    let current = Dictionary(uniqueKeysWithValues:snapshot.resources.map { ($0.id,$0) })
                    selected = Set(oldPicks.compactMap { previous in
                        guard let now = current[previous.id], now.allowed(running:running),
                              now.sameContents(as:previous), now.refs == previous.refs,
                              now.advice == previous.advice else { return nil }
                        return now.id
                    })
                }
            }
        }
    }
}
