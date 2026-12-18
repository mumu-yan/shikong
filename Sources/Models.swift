import Foundation
import Darwin

typealias Bytes = Int64
let fm = FileManager.default
let day: TimeInterval = 86_400

struct Roots {
    let home: String
    var codex: String { home + "/.codex" }
    var library: String { home + "/Library" }
    var browser: String { library + "/Caches/Codex" }
    var logs: String { library + "/Logs/com.openai.codex" }
    var support: [String] { [library + "/Application Support/Codex", library + "/Application Support/com.openai.codex", library + "/Caches/com.openai.codex"] }
    static let local = Roots(home: fm.homeDirectoryForCurrentUser.path)
}

func base(_ path: String) -> String { (path as NSString).lastPathComponent }
func parent(_ path: String) -> String { (path as NSString).deletingLastPathComponent }
func shortPath(_ path: String) -> String {
    let home = Roots.local.home
    return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
}
func isID(_ s: String) -> Bool { s.utf8.count == 36 && UUID(uuidString: s) != nil }
func literalPath(_ path: String) -> Bool {
    URL(fileURLWithPath: path, isDirectory: false).resolvingSymlinksInPath().path == path
}
func sizeText(_ b: Bytes) -> String {
    let u = ["B","KB","MB","GB","TB"]
    var k = 0, v = Double(b)
    while v >= 1000 && k < u.count-1 { v /= 1000; k += 1 }
    let format = k == 0 || v >= 100 ? "%.0f" : (v >= 10 ? "%.1f" : "%.2f")
    return String(format: format, v) + " " + u[k]
}

struct Node: Equatable {
    let path: String
    let device: Int32
    let inode: UInt64
    let length: Int64
    let allocated: Int64
    let modified: Int64
    let changed: Int64
    let links: UInt16
    let type: mode_t
    var folder: Bool { type == S_IFDIR }
    var regular: Bool { type == S_IFREG }
    var date: Date { Date(timeIntervalSince1970: Double(modified) / 1e9) }
    init?(_ path: String) {
        var s = stat()
        guard lstat(path, &s) == 0 else { return nil }
        self.path = path
        device = s.st_dev
        inode = s.st_ino
        length = s.st_size
        allocated = s.st_blocks * 512
        modified = Int64(s.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(s.st_mtimespec.tv_nsec)
        changed = Int64(s.st_ctimespec.tv_sec) * 1_000_000_000 + Int64(s.st_ctimespec.tv_nsec)
        links = s.st_nlink
        type = s.st_mode & S_IFMT
    }
}

enum Group: Int, CaseIterable {
    case history, assets, cache, system
    var name: String { ["对话记录","对话素材","缓存与日志","应用与索引"][rawValue] }
}

enum Kind: String, CaseIterable {
    case image = "生成图片", visual = "可视化作品", attached = "上传附件", project = "项目文件"
    case web = "网页缓存", code = "代码缓存", catalog = "插件目录缓存", log = "旧日志"
    var cache: Bool { [.web,.code,.catalog,.log].contains(self) }
    var needsQuit: Bool { cache && self != .log }
    var icon: String {
        switch self {
        case .image: "photo"
        case .visual: "square.on.square.dashed"
        case .attached: "paperclip"
        case .project: "folder"
        case .web: "globe"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .catalog: "puzzlepiece.extension"
        case .log: "doc.plaintext"
        }
    }
}
enum Advice: String {
    case clear = "可清理", review = "需确认", keep = "建议保留"
}
struct CacheSummary: Equatable {
    var digest: [UInt8]
    var files: Int
    var newest: Int64
}
struct Resource: Identifiable {
    let path: String
    let title: String
    let kind: Kind
    let owner: String?
    var refs: Set<String> = []
    var nodes: [Node]
    var bytes: Bytes
    var cacheSummary: CacheSummary?
    var advice: Advice = .keep
    var reason = ""
    var id: String { path }
    var files: [Node] { nodes.filter { $0.regular && base($0.path) != ".DS_Store" } }
    var fileCount: Int { cacheSummary?.files ?? files.count }
    var date: Date {
        if let cacheSummary { return Date(timeIntervalSince1970:Double(cacheSummary.newest)/1e9) }
        return nodes.map(\.date).max() ?? .distantPast
    }
    func sameContents(as other:Resource) -> Bool {
        nodes == other.nodes && cacheSummary == other.cacheSummary && bytes == other.bytes
    }
    var related: Set<String> { owner.map { refs.union([$0]) } ?? refs }
    var shared: Bool { related.count > 1 }
    var external: Bool { kind == .project }
    var searchable: String { title + " " + path + " " + kind.rawValue }
    func allowed(running: Bool) -> Bool { advice != .keep && !(kind.needsQuit && running) }
}

struct Conversation: Identifiable, Equatable {
    let id: String
    var name: String
    var cwd: String
    var updated: Date
    var archived: Bool
    var agent = false
    var pinned = false
    var sessions: [Node] = []
    var history: Bytes = 0
    var material: Bytes = 0
    var count = 0
    var total: Bytes { history + material }
    var project: String { cwd.isEmpty ? "未标记项目" : base(cwd) }
    var searchable: String { name + " " + cwd + " " + id }
}

struct SectionSize: Identifiable {
    var group: Group
    var title: String
    var path: String
    var bytes: Bytes
    var id: String { title }
}
struct ScanTotals {
    var initialized = false
    var reused = 0
    var appended = 0
    var whole = 0
}
struct Report {
    var totals = ScanTotals()
    var conversations: [Conversation] = []
    var resources: [Resource] = []
    var sections: [SectionSize] = []
    var warnings: [String] = []
    var totalDisk: Bytes = 0
    var freeDisk: Bytes = 0
    var scannedAt = Date()
    var supportAt = Date()
    var needsSettling = false
    var nextReview: Date?
    var records = 0
    var compressed = 0
    var total: Bytes { sections.reduce(0) { $0 + $1.bytes } }
    func size(_ group: Group) -> Bytes { sections.filter { $0.group == group }.reduce(0) { $0 + $1.bytes } }
    var clear: Bytes { resources.filter { $0.advice == .clear }.sum }
    var review: Bytes { resources.filter { $0.advice == .review }.sum }
    var names: [String:String] { Dictionary(uniqueKeysWithValues: conversations.map { ($0.id,$0.name) }) }
    func forThread(_ id: String) -> [Resource] { resources.filter { $0.owner == id || $0.refs.contains(id) } }
}
extension Array where Element == Resource {
    var sum: Bytes { reduce(0) { $0 + $1.bytes } }
}
