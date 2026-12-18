import Foundation

/// Routing is shared by notification delivery and the serialized scan engine.
enum EventTier {
    case conversation, index, maintenance, ignore

    static func route(_ path:String, roots:Roots) -> Self {
        let prefix = roots.codex + "/"
        if path.hasPrefix(prefix) {
            let relative = path.dropFirst(prefix.count)
            let name = relative.prefix { $0 != "/" }
            switch name {
            case "sessions","archived_sessions","session_index.jsonl",
                 "generated_images","visualizations","attachments":
                return .conversation
            default: break
            }
            if name == "sqlite" || name.contains(".sqlite") {
                if name.hasSuffix(".sqlite-shm") { return .ignore }
                if name.hasPrefix("logs_") { return .maintenance }
                if name.hasPrefix("state_") || name.hasPrefix("thread_history_") {
                    return name.hasSuffix(".sqlite") || name.hasSuffix(".sqlite-wal") ? .index : .ignore
                }
                return .ignore
            }
            return .maintenance
        }
        if path == roots.codex || path == roots.browser || path.hasPrefix(roots.browser+"/") ||
            path == roots.logs || path.hasPrefix(roots.logs+"/") ||
            roots.support.contains(where:{ path == $0 || path.hasPrefix($0+"/") }) {
            return .maintenance
        }
        // The project stream has already filtered out unrelated paths.
        return .conversation
    }

    static func maintenanceRoot(_ path:String, roots:Roots) -> String {
        if path.hasPrefix(roots.logs+"/") { return roots.logs }
        for root in [roots.codex] + roots.support where path.hasPrefix(root+"/") {
            return root + "/" + path.dropFirst(root.count+1).prefix { $0 != "/" }
        }
        if path.hasPrefix(roots.browser+"/") {
            // Bound the dirty set even when Chromium rewrites thousands of files.
            for part in ["/Cache/","/Code Cache/"] {
                if let range = path.range(of:part) { return String(path[..<range.upperBound].dropLast()) }
            }
            return roots.browser
        }
        return path
    }
}

/// Two independent deadlines. A live refresh must neither flush nor postpone
/// a pending five-minute batch. No timer runs while the queues are empty.
struct RefreshPolicy {
    static let interval: TimeInterval = 300
    let roots: Roots
    private(set) var fast = Set<String>()
    private(set) var deferred = Set<String>()
    private(set) var full = false
    private var firstFast: TimeInterval?
    private var quietUntil: TimeInterval = 0
    private var lastStart: TimeInterval = -.infinity
    private var anchor: TimeInterval
    private(set) var batchDue: TimeInterval?
    private var fastDue: TimeInterval? {
        guard let firstFast else { return nil }
        return max(lastStart+3,min(firstFast+4,quietUntil))
    }
    var deadline: TimeInterval? { [fastDue,batchDue].compactMap { $0 }.min() }

    init(roots:Roots,now:TimeInterval) { self.roots = roots; anchor = now }

    mutating func ingest(_ paths:[String],at time:TimeInterval) {
        var immediate = false
        for path in paths {
            switch EventTier.route(path,roots:roots) {
            case .ignore: continue
            case .index,.conversation:
                immediate = true
                if !full { fast.insert(path) }
                if fast.count > 2048 { force(at:time); return }
            case .maintenance:
                if batchDue == nil {
                    let slot = max(1,floor((time-anchor)/Self.interval)+1)
                    batchDue = anchor + slot * Self.interval
                }
                if deferred.count <= 512 {
                    deferred.insert(EventTier.maintenanceRoot(path,roots:roots))
                }
            }
        }
        if immediate {
            firstFast = firstFast ?? time
            quietUntil = time+0.75
        }
    }

    mutating func force(at time:TimeInterval) {
        full = true
        firstFast = firstFast ?? time
        quietUntil = time+0.75
    }

    mutating func reset(at time:TimeInterval) {
        self = RefreshPolicy(roots:roots,now:time)
        lastStart = time
    }

    /// Call only at or after deadline. nil denotes a full refresh.
    mutating func take(at time:TimeInterval) -> Set<String>? {
        if full {
            reset(at:time)
            return nil
        }
        var result = Set<String>()
        if let due = fastDue, due <= time {
            result = fast
            fast.removeAll()
            firstFast = nil
        }
        if let due = batchDue, due <= time {
            result.formUnion(deferred)
            deferred.removeAll()
            batchDue = nil
        }
        lastStart = time
        return result
    }
}
