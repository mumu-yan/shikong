import Foundation

// Strictly read-only. Some versions store rollover paths with a different suffix,
// so disk discovery is independent of SQLite and covers all session segments.
struct ThreadIndex: Equatable {
    private(set) var items: [String:Conversation] = [:]
    private(set) var valid = false
    init(_ roots: Roots) {
        let candidates = ((try? fm.contentsOfDirectory(atPath: roots.codex)) ?? [])
            .filter { $0.range(of: #"^state_[0-9]+\.sqlite$"#, options: .regularExpression) != nil }
            .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
        for name in candidates {
            let dbPath = roots.codex + "/" + name
            guard Node(dbPath)?.regular == true, literalPath(dbPath) else { continue }
            var db: OpaquePointer?
            let rc = sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
            defer { sqlite3_close(db) }
            guard rc == SQLITE_OK else { continue }
            sqlite3_busy_timeout(db, 600)
            sqlite3_exec(db,"PRAGMA query_only = ON; PRAGMA trusted_schema = OFF",nil,nil,nil)
            let statements = [
                "SELECT id,substr(COALESCE(NULLIF(name,''),title),1,96),cwd,updated_at,archived,source LIKE '%subagent%',is_pinned FROM threads",
                "SELECT id,substr(title,1,96),cwd,updated_at,archived,0,0 FROM threads"
            ]
            for sql in statements {
                var stmt: OpaquePointer?
                defer { sqlite3_finalize(stmt) }
                guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { continue }
                func string(_ i: Int32) -> String { sqlite3_column_text(stmt,i).map { String(cString: $0) } ?? "" }
                var status = sqlite3_step(stmt)
                while status == SQLITE_ROW {
                    let id = string(0).lowercased()
                    if isID(id) {
                        let title = string(1).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
                        items[id] = Conversation(id: id, name: title.isEmpty ? "对话 " + String(id.prefix(8)) : title,
                            cwd: string(2), updated: Date(timeIntervalSince1970: sqlite3_column_double(stmt,3)),
                            archived: sqlite3_column_int(stmt,4) != 0, agent: sqlite3_column_int(stmt,5) != 0,
                            pinned: sqlite3_column_int(stmt,6) != 0)
                    }
                    status = sqlite3_step(stmt)
                }
                valid = status == SQLITE_DONE
                if valid { break }
            }
            if valid { break }
        }
        let path = roots.codex + "/session_index.jsonl"
        if let n = Node(path), n.regular, n.length < 32_000_000, literalPath(path),
           let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
            for line in data.split(separator: 10) {
                guard let json = try? JSONSerialization.jsonObject(with: Data(line)) as? [String:Any],
                      let id = json["id"] as? String, isID(id), items[id] == nil,
                      let title = json["thread_name"] as? String else { continue }
                items[id] = Conversation(id:id,name:String(title.prefix(96)),cwd:"",updated:.distantPast,archived:false)
            }
        }
    }
}

final class References {
    // Value semantics keep the previous scan intact if the file changes mid-read.
    struct Paths: Equatable {
        var codex: Set<String> = []
        var projects: Set<String> = []
    }
    private(set) var matches = Paths()
    private var stable: Paths?
    private var stamp: ReferenceStamp?
    private(set) var start: Int64 = 0
    var truncated = false
    private let roots: Roots
    static let file = try! NSRegularExpression(pattern:
        #"(?i)\.(png|jpe?g|gif|webp|svg|heic|tiff?|bmp|avif|psd|ai|fig|sketch|pdf|mov|mp4|mkv|m4v|avi|webm|mp3|wav|aac|m4a|flac|ogg|pptx?|docx?|xlsx?|key|pages|numbers|csv|zip|usdz|glb|blend|html?)(?=$|[\s'\x60)\],:;#?!，。）」】])"#)
    init(roots: Roots) { self.roots = roots }

    // Keep only the lookup key. A link to an attachment or a visualization
    // needs the owning directory UUID, not the rest of the URL or message.
    private static func materialKey(_ path:String) -> String? {
        let parts = path.split(separator:"/",maxSplits:6)
        guard parts.count > 1 else { return nil }
        if parts[0] == "visualizations" {
            guard parts.count > 4 else { return nil }
            let folder = String(parts[4].prefix(36)).lowercased()
            return isID(folder) ? folder : nil
        }
        let folder = String(parts[1].prefix(36)).lowercased()
        guard isID(folder) else { return nil }
        if parts[0] == "attachments" { return folder }
        guard parts[0] == "generated_images", parts.count > 2 else { return nil }
        let name = String(parts[2]).lowercased()
        for ext in [".png",".jpg",".jpeg",".webp",".gif",".heic",".avif"] {
            if let r = name.range(of:ext) { return folder + "/" + name[..<r.upperBound] }
        }
        return nil
    }
    func add(_ raw: String) {
        guard matches.codex.count + matches.projects.count < 25_000 else { truncated = true; return }
        var path = raw.utf8.contains(37) ? (raw.removingPercentEncoding ?? raw) : raw
        if path.hasPrefix("/.codex/") { path.removeFirst(7) }
        if path.hasPrefix("/generated_images/") || path.hasPrefix("/attachments/") || path.hasPrefix("/visualizations/") {
            if let key = Self.materialKey(path) { matches.codex.insert(key) }
        } else if path.hasPrefix(roots.home + "/"), !path.hasPrefix(roots.codex + "/"),
                  !path.hasPrefix(roots.library + "/"),
                  let match = Self.file.firstMatch(in: path, range: NSRange(path.startIndex...,in:path)),
                  let r = Range(match.range, in:path) {
            let value = String(path[..<r.upperBound])
            if !value.contains("/../") && !value.contains("/./") { matches.projects.insert(value) }
        }
    }
    func read(_ node: Node, after previous: ScanEngine.Cached? = nil) -> Bool {
        let fd = open(node.path,O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard node.regular, fstat(fd,&info) == 0, info.st_dev == node.device,
              info.st_ino == node.inode, info.st_size == node.length else { return false }
        if node.path.hasSuffix(".jsonl"), node.links == 1, node.length > 0 {
            var current = ReferenceStamp()
            guard reference_stamp(fd,node.length,&current) == 1 else { return false }
            stamp = current
            if let old = previous, old.node.path == node.path,
               old.node.device == node.device, old.node.inode == node.inode,
               old.node.length < node.length, old.node.modified <= node.modified,
               old.node.changed <= node.changed, var original = old.hits.stamp,
               original.resume > 0 {
                var check = ReferenceStamp()
                if reference_stamp(fd,old.node.length,&check) == 1, same_stamp(&original,&check) == 1 {
                    matches = old.hits.stable ?? old.hits.matches
                    start = original.resume
                }
            }
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = scan_references(fd,node.path.hasSuffix(".zst") ? 1 : 0,start,node.length,context) { ptr, bytes, count, offset in
            guard let ptr, let bytes else { return }
            let hits = Unmanaged<References>.fromOpaque(ptr).takeUnretainedValue()
            // EOF is a valid display boundary, but the next write may extend
            // the path. Roll back any provisional matches before replaying it.
            if let stamp = hits.stamp, offset >= stamp.resume, hits.stable == nil {
                hits.stable = hits.matches
            }
            let slice = UnsafeRawBufferPointer(start:bytes,count:Int(count))
            hits.add(String(decoding:slice,as:UTF8.self))
        }
        return status == 1 && !truncated && Node(node.path) == node
    }
}

struct RefIndex {
    var generated: [String:Set<String>] = [:]
    var folders: [String:Set<String>] = [:]
    var projects: [String:Set<String>] = [:]
    mutating func integrate(_ refs: References, id: String, prefixes: [String]) {
        for key in refs.matches.codex {
            if key.contains("/") { generated[key,default:[]].insert(id) }
            else { folders[key,default:[]].insert(id) }
        }
        // Never access a project path on disk until it passes the *current*
        // workspace allowlist. Changing the list needs no transcript I/O.
        for path in refs.matches.projects where prefixes.contains(where:{path.hasPrefix($0)}) {
            projects[path,default:[]].insert(id)
        }
    }
}

final class ScanEngine {
    // Access is serialized on a private queue. Cache keys include inode and both timestamps.
    struct Cached { let node: Node; let hits: References }
    private var memo: [String:Cached] = [:]
    private var spaces: [String] = []
    let roots: Roots
    init(_ roots: Roots = .local) { self.roots = roots }
    private let cache = FolderCache()
    private var previousIndex: ThreadIndex?
    private var previousSessions = [Node]()
    private var sessionReadFailed = false
    private var merged: RefIndex?
    private var totals = ScanTotals()
    private(set) var appendedFiles = 0
    private(set) var parsedBytes: Int64 = 0

    // A database file being written does not mean a thread changed. Match only
    // fields shown in the app plus record identity, including open WAL updates.
    func automatic(_ changed:Set<String>) -> Report? {
        let tiers = Set(changed.map { EventTier.route($0,roots:roots) }).subtracting([.ignore])
        if tiers.isEmpty { return nil }
        let index = ThreadIndex(roots)
        if tiers == [.index], !sessionReadFailed, index.valid, previousIndex == index,
           previousSessions.allSatisfy({ Node($0.path) == $0 }) { return nil }
        return scan(changed:changed,index:index)
    }

    func scan(changed: Set<String>? = nil, index:ThreadIndex? = nil, progress: (Int,Int) -> Void = { _,_ in }) -> Report {
        appendedFiles = 0
        parsedBytes = 0
        cache.invalidate(changed)
        let currentIndex = index ?? ThreadIndex(roots)
        previousIndex = currentIndex
        let inventory = Inventory(roots,cache:cache,index:currentIndex)
        let refreshSupport = changed?.contains { EventTier.route($0,roots:roots) == .maintenance } ?? true
        inventory.collect(refreshSupport:refreshSupport)
        let workspaces = Set(inventory.threads.values.map(\.cwd).filter {
            $0.hasPrefix(roots.home + "/") && !$0.hasPrefix(roots.codex + "/") &&
            !$0.hasPrefix(roots.library + "/") && $0.split(separator:"/").count >= 4
        }).sorted()
        if spaces != workspaces { merged = nil; spaces = workspaces }
        // Read actively appended sessions first, reducing the window for concurrent writes.
        let sessions = inventory.threads.flatMap { item in item.value.sessions.map { (item.key,$0) } }
            .sorted { $0.1.modified > $1.1.modified }
        previousSessions = sessions.map { $0.1 }
        let live = Set(sessions.map { $0.1.path })
        if Set(memo.keys) != live {
            memo = memo.filter { live.contains($0.key) }
            merged = nil
        }
        // A manual refresh, a missed event or a trash preflight must never
        // trust a prefix that was only sampled during live monitoring.
        let allowAppend = changed != nil
        var errors = 0
        for (index,record) in sessions.enumerated() {
            let (_,node) = record
            progress(index,sessions.count)
            let saved = memo[node.path]
            if let saved, saved.node == node, allowAppend || saved.hits.start == 0 {
                totals.reused += 1
                continue
            }
            let hits = References(roots:roots)
            let read = autoreleasepool { hits.read(node,after:allowAppend ? saved : nil) }
            if totals.initialized {
                if hits.start > 0 { totals.appended += 1 }
                else { totals.whole += 1 }
            }
            if read {
                if hits.start > 0 { appendedFiles += 1 }
                parsedBytes += node.length - hits.start
                if saved?.hits.matches != hits.matches { merged = nil }
                memo[node.path] = Cached(node:node,hits:hits)
            } else {
                memo[node.path] = nil
                errors += 1
                merged = nil
            }
        }
        var refs = merged ?? RefIndex()
        if merged == nil {
            let prefixes = workspaces.map { $0 + "/" }
            for (id,node) in sessions {
                if let entry = memo[node.path] { refs.integrate(entry.hits,id:id,prefixes:prefixes) }
            }
            if errors == 0 { merged = refs }
        }
        sessionReadFailed = errors > 0
        if errors > 0 { inventory.warn("\(errors) 份记录正在变化或未完整读取，暂时保护对话素材。") }
        progress(sessions.count,sessions.count)
        var report = inventory.finish(refs)
        totals.initialized = true
        report.totals = totals
        report.needsSettling = errors > 0
        return report
    }
}
