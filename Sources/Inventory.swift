import Foundation
import Darwin

// Never follow symbolic links. Include hidden files and disqualify unknown entries.
func walk(_ root: Node, issue: () -> Void, visit: (Node) -> Void) {
    visit(root)
    guard root.folder else { return }
    guard let names = try? fm.contentsOfDirectory(atPath:root.path) else { issue(); return }
    for name in names.sorted() {
        guard let child = Node(root.path + "/" + name), child.device == root.device else { issue(); continue }
        if child.folder { walk(child,issue:issue,visit:visit) }
        else { visit(child) }
    }
}

// Browser caches can contain tens of thousands of paths. The UI needs only
// counts, dates and totals. Hash all metadata in the same order at each check.
func cacheSnapshot(_ root:Node, visit:(Node)->Void = { _ in }) -> (CacheSummary,Bool) {
    var context = CC_SHA256_CTX()
    var failed = CC_SHA256_Init(&context) != 1 || !root.folder
    var summary = CacheSummary(digest:[UInt8](repeating:0,count:32),files:0,newest:root.modified)
    walk(root,issue:{failed = true}) { n in
        visit(n)
        if !n.folder && (!n.regular || n.links != 1) { failed = true }
        if n.regular && !n.path.hasSuffix("/.DS_Store") { summary.files += 1 }
        summary.newest = max(summary.newest,n.modified)
        if cache_entry(&context,n.path,n.device,n.inode,n.length,n.allocated,
                       n.modified,n.changed,n.links,n.type) != 1 { failed = true }
    }
    if CC_SHA256_Final(&summary.digest,&context) != 1 { failed = true }
    return (summary,!failed)
}

/// Keep only summaries and already-collected cleanup metadata for unchanged trees.
/// Explicit scans and all trash checks discard every entry before enumerating.
final class FolderCache {
    struct Piece {
        var sizes: [SectionSize]
        var items: [Resource]
    }
    struct Support {
        var sections: [String:SectionSize]
        var resources: [Resource]
        var inodes: Set<String>
        var nextReview: Date?
        var updated: Date
    }
    fileprivate var support: Support?
    fileprivate var saved: [String:Piece] = [:]
    fileprivate var verifiedProjects = [String:Node]()
    func invalidate(_ changed: Set<String>?) {
        guard let changed, changed.count <= 512 else {
            saved.removeAll()
            verifiedProjects.removeAll()
            return
        }
        saved = saved.filter { path,_ in
            !changed.contains { $0 == path || $0.hasPrefix(path+"/") || path.hasPrefix($0+"/") }
        }
    }
}

final class Inventory {
    let roots: Roots
    var threads: [String:Conversation]
    private let indexed: Set<String>
    private var report = Report()
    private var sections: [String:SectionSize] = [:]
    private var inodes = Set<String>()
    private var risk = false
    private let now = Date()

    private let cache: FolderCache
    private var issues = 0
    private var links = 0

    init(_ roots: Roots, cache: FolderCache = FolderCache(), index:ThreadIndex? = nil) {
        self.cache = cache
        self.roots = roots
        let db = index ?? ThreadIndex(roots)
        threads = db.items
        indexed = Set(db.items.keys)
        if !db.valid { warn("未能读取本地对话索引。已从记录目录补充，素材仅供查看。") }
    }
    func warn(_ message: String) {
        issues += 1
        risk = true
        if !report.warnings.contains(message) { report.warnings.append(message) }
    }
    private func children(_ path: String) -> [Node] {
        guard let root = Node(path) else {
            if errno != ENOENT { warn("无法访问 " + shortPath(path)) }
            return []
        }
        guard root.folder, literalPath(path), let list = try? fm.contentsOfDirectory(atPath:path) else {
            warn("已跳过不可读取或重定向的目录 " + shortPath(path))
            return []
        }
        return list.sorted().compactMap { Node(path + "/" + $0) }
    }
    private func count(_ node: Node, _ group: Group, _ section: String, _ path: String) -> Bytes {
        guard node.regular else { return 0 }
        if node.links > 1 { links += 1 }
        if node.links > 1 && !inodes.insert("\(node.device):\(node.inode)").inserted { return 0 }
        if sections[section] == nil { sections[section] = SectionSize(group:group,title:section,path:path,bytes:0) }
        sections[section]?.bytes += node.allocated
        return node.allocated
    }
    private func reuse(_ path:String, _ body:() -> Void) {
        if let piece = cache.saved[path] {
            for size in piece.sizes {
                if sections[size.id] == nil { sections[size.id] = size }
                else { sections[size.id]?.bytes += size.bytes }
            }
            report.resources.append(contentsOf:piece.items)
            return
        }
        let old = sections, start = report.resources.count, before = issues, hardlinks = links
        body()
        guard issues == before, hardlinks == links else { return }
        let delta = sections.values.compactMap { section -> SectionSize? in
            var out = section
            out.bytes -= old[section.id]?.bytes ?? 0
            return out.bytes > 0 ? out : nil
        }
        cache.saved[path] = FolderCache.Piece(sizes:delta,items:Array(report.resources.dropFirst(start)))
    }
    private func review(at date:Date) {
        if date > now { report.nextReview = min(report.nextReview ?? date, date) }
    }
    private func account(_ root: Node, _ group: Group, _ title: String, _ location: String? = nil) {
        walk(root,issue:{ self.warn("部分文件无法统计 · " + shortPath(root.path)) }) { file in
            _ = count(file,group,title,location ?? root.path)
        }
    }
    private func record(_ root: Node, archived: Bool) {
        let label = archived ? "已归档记录" : "本地对话记录"
        walk(root,issue:{ self.warn("部分对话记录无法读取") }) { node in
            let bytes = count(node,.history,label,root.path)
            let name = base(node.path)
            guard node.regular, name != ".DS_Store" else {
                if !node.regular && !node.folder { warn("记录目录存在链接，已跳过。") }
                return
            }
            guard name.hasPrefix("rollout-"), name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zst"),
                  let range = name.range(of:#"[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}"#,options:.regularExpression)
            else { warn("发现无法识别的对话记录，已计入总量。"); return }
            let id = name[range].lowercased()
            if threads[id] == nil {
                threads[id] = Conversation(id:id,name:"本地对话 " + id.prefix(8),cwd:"",updated:node.date,archived:archived)
            }
            if !indexed.contains(id) { threads[id]?.archived = archived }
            threads[id]?.sessions.append(node)
            threads[id]?.history += bytes
            report.records += 1
            if name.hasSuffix(".zst") { report.compressed += 1 }
        }
    }
    private func resource(_ root: Node, _ kind: Kind, _ title: String, _ section: String, _ location: String, owner: String? = nil) {
        var nodes: [Node] = []
        var failed = false
        var bytes: Bytes = 0
        var summary: CacheSummary?
        if kind == .web || kind == .code {
            let (snapshot,valid) = cacheSnapshot(root) { file in
                bytes += count(file,.cache,section,location)
            }
            guard snapshot.files > 0 else { return }
            nodes = [root]
            summary = snapshot
            failed = !valid
        } else {
            walk(root,issue:{ failed = true }) { file in
                nodes.append(file)
                bytes += count(file,kind.cache ? .cache : .assets,section,location)
            }
            guard nodes.contains(where: { $0.regular && base($0.path) != ".DS_Store" }) else { return }
        }
        var item = Resource(path:root.path,title:title,kind:kind,owner:owner,nodes:nodes,bytes:bytes,cacheSummary:summary)
        if failed || nodes.contains(where: { !$0.folder && (!$0.regular || $0.links != 1) }) ||
           !literalPath(root.path) {
            item.reason = "目录不完整、包含链接或特殊文件，仅供查看。"
        }
        report.resources.append(item)
    }
    private func managed(_ root: Node, _ kind: Kind) {
        let section = kind.rawValue
        let level = kind == .visual ? 4 : 1
        func descend(_ folder: Node, _ remaining: Int) {
            if remaining > 0 {
                for child in children(folder.path) {
                    if child.folder { descend(child,remaining - 1) }
                    else { account(child,.assets,section,root.path) }
                }
                return
            }
            let id = base(folder.path).lowercased()
            if kind == .visual {
                resource(folder,kind,"可视化作品",section,root.path,owner:isID(id) ? id : nil)
            } else {
                for file in children(folder.path) {
                    if !file.regular || base(file.path) == ".DS_Store" { account(file,.assets,section,root.path); continue }
                    resource(file,kind,base(file.path),section,root.path,owner:kind == .image && isID(id) ? id : nil)
                }
            }
        }
        descend(root,level)
    }
    private func browser(_ path: String, _ name: String, allowPartitions: Bool) {
        for n in children(path) {
            let label = base(n.path)
            if n.folder && (label == "Cache" || label == "Code Cache") {
                let kind: Kind = label == "Cache" ? .web : .code
                reuse(n.path) { resource(n,kind,name + " · " + kind.rawValue,"桌面端缓存",roots.browser) }
            } else if n.folder && label == "Partitions" && allowPartitions {
                for p in children(n.path) {
                    if p.folder {
                        let title = base(p.path) == "codex-browser-app" ? "内置浏览器" : base(p.path).replacingOccurrences(of:"codex-mcp-app-sandbox%3Ashared",with:"应用沙盒")
                        browser(p.path,title,allowPartitions:false)
                    } else { account(p,.cache,"桌面端缓存",roots.browser) }
                }
            } else { account(n,.cache,"桌面端缓存",roots.browser) }
        }
    }
    private func logs() {
        for n in children(roots.logs) {
            walk(n,issue:{ self.warn("部分桌面日志不可读") }) { file in
                let bytes = count(file,.cache,"桌面端日志",roots.logs)
                if file.regular && file.links == 1 && bytes > 0 &&
                    base(file.path).hasPrefix("codex-desktop-") && file.path.hasSuffix(".log") {
                    if now.timeIntervalSince(file.date) < 7 * day {
                        review(at:file.date.addingTimeInterval(7 * day))
                        return
                    }
                    report.resources.append(Resource(path:file.path,title:"桌面端诊断日志 · " + String(file.path.dropFirst(roots.logs.count + 1).prefix(10)) + " · " + String(base(file.path).dropLast(4).suffix(8)),kind:.log,owner:nil,nodes:[file],bytes:bytes))
                }
            }
        }
    }
    func collect(refreshSupport:Bool = true) {
        let top = children(roots.codex)
        // Background snapshots remain independent from conversation refreshes.
        // A full scan, including every trash preflight, always rebuilds both.
        if !refreshSupport, let old = cache.support {
            sections = old.sections
            report.resources = old.resources
            inodes = old.inodes
            report.nextReview = old.nextReview
            report.supportAt = old.updated
        } else {
            let before = issues
            collectSupport(top)
            report.supportAt = now
            cache.support = issues == before ? FolderCache.Support(
                sections:sections,resources:report.resources,inodes:inodes,
                nextReview:report.nextReview,updated:now
            ) : nil
        }
        for root in top {
            let name = base(root.path)
            if !root.folder && !root.regular {
                if ["sessions","archived_sessions"].contains(name) { warn("对话记录目录为链接，已跳过。") }
                continue
            }
            switch name {
            case "sessions","archived_sessions": record(root,archived:name == "archived_sessions")
            case "generated_images": reuse(root.path) { managed(root,.image) }
            case "visualizations": reuse(root.path) { managed(root,.visual) }
            case "attachments": reuse(root.path) { managed(root,.attached) }
            default:
                if EventTier.route(root.path,roots:roots) == .index {
                    account(root,.system,"索引与数据库",roots.codex)
                }
            }
        }
    }

    private func collectSupport(_ top:[Node]) {
        for root in top where root.folder || root.regular {
            let name = base(root.path)
            let tier = EventTier.route(root.path,roots:roots)
            if tier == .index || (tier == .conversation && name != "session_index.jsonl") { continue }
            switch name {
            case "cache":
                reuse(root.path) {
                    for c in children(root.path) {
                        if base(c.path) == "remote_plugin_catalog" && c.folder {
                            resource(c,.catalog,"插件市场目录","工具缓存",root.path)
                        } else { account(c,.cache,"工具缓存",root.path) }
                    }
                }
            case "worktrees": reuse(root.path) { account(root,.system,"Git 工作树") }
            case "backups": reuse(root.path) { account(root,.system,"本地备份") }
            case "plugins": reuse(root.path) { account(root,.system,"已安装插件") }
            case ".tmp","tmp": reuse(root.path) { account(root,.system,"临时工作目录",roots.codex) }
            default:
                let database = name.contains(".sqlite") || name == "sqlite"
                let label = database ? "索引与数据库" : "配置与运行环境"
                if root.folder { reuse(root.path) { account(root,.system,label,roots.codex) } }
                else { account(root,.system,label,roots.codex) }
            }
        }
        for root in children(roots.browser) {
            let name = base(root.path)
            if root.folder && (name == "Default" || name == "codex-browser-app") {
                browser(root.path,name == "Default" ? "桌面端" : "浏览器配置",allowPartitions:name == "Default")
            } else { account(root,.cache,"桌面端缓存",roots.browser) }
        }
        logs()
        for (i,path) in roots.support.enumerated() {
            // Frequent small diagnostic writes should not walk the artifact runtime tree.
            let title = ["桌面端应用数据","更新数据","系统网络缓存"][i]
            let group: Group = i == 2 ? .cache : .system
            for child in children(path) {
                if child.folder { reuse(child.path) { account(child,group,title,path) } }
                else { account(child,group,title,path) }
            }
        }
    }
    private func assess(_ item: inout Resource) {
        guard item.reason.isEmpty else { return }
        if item.kind.cache {
            if item.bytes == 0 { item.reason = "没有可回收的空间。"; return }
            guard Safety.validLocation(item,roots) else { item.reason = "不在已知的缓存或日志目录。"; return }
            item.advice = .clear
            switch item.kind {
            case .log: item.reason = "超过 7 天的诊断日志，移除后无法再用它排查旧问题。"
            case .catalog: item.reason = "可重新下载的插件列表，移除后首次加载需要联网。"
            default: item.reason = "可重建的浏览缓存。清理后首次加载可能变慢。"
            }
            return
        }
        guard item.kind != .attached else { item.reason = "上传或粘贴的原始附件，可能是唯一副本。"; return }
        guard let owner = item.owner, let thread = threads[owner], indexed.contains(owner), !thread.sessions.isEmpty,
              Safety.validLocation(item,roots) else { item.reason = "无法确认来源或文件类型，未列入清理范围。"; return }
        if item.shared { item.reason = "多个对话关联此素材，移除会影响其他对话。"; return }
        if risk { item.reason = "本轮扫描不完整，暂不允许移除素材。"; return }
        if thread.pinned { item.reason = "来自置顶对话，建议保留。"; return }
        let eligible = max(item.date,thread.updated).addingTimeInterval(day)
        if now < eligible {
            review(at:eligible)
            item.reason = "素材或对话在过去 24 小时内有更新，暂时保护。"; return
        }
        item.advice = .review
        item.reason = (item.refs.isEmpty ? "仅匹配到所属目录。" : "所属对话中发现路径引用。") +
            (item.kind == .visual ? "整个作品目录将一起移走，可能导致预览失效。" : "移除可能导致原对话图片失效。") + "请先确认已另存。"
    }

    func finish(_ refs: RefIndex) -> Report {
        for i in report.resources.indices {
            var r = report.resources[i]
            let folder = r.owner ?? base(parent(r.path)).lowercased()
            r.refs = refs.folders[folder] ?? []
            if r.kind == .image { r.refs.formUnion(refs.generated[folder + "/" + base(r.path).lowercased()] ?? []) }
            if r.kind == .attached && r.refs.count == 1 {
                r = Resource(path:r.path,title:r.title,kind:r.kind,owner:r.refs.first,refs:r.refs,nodes:r.nodes,bytes:r.bytes,reason:r.reason)
            }
            assess(&r)
            if let id = r.owner {
                threads[id]?.material += r.bytes
                threads[id]?.count += r.files.count
            }
            report.resources[i] = r
        }
        var accessLimited = false
        var verified = [String:Node]()
        for (path,ids) in refs.projects {
            guard let n = Node(path) else {
                if errno == EACCES || errno == EPERM { accessLimited = true }
                continue
            }
            guard n.regular, cache.verifiedProjects[path] == n || literalPath(path) else { continue }
            verified[path] = n
            report.resources.append(Resource(path:path,title:base(path),kind:.project,owner:nil,refs:ids,nodes:[n],bytes:n.allocated,
                reason:"对话中提到的项目文件，可能是原件。仅查看，不计入 Codex 占用。"))
        }
        cache.verifiedProjects = verified
        if accessLimited {
            report.warnings.append("部分项目文件无访问权限，未计入项目统计。可在系统设置的「隐私与安全性」中检查「文件与文件夹」权限。")
        }
        report.resources.sort { $0.bytes == $1.bytes ? $0.path < $1.path : $0.bytes > $1.bytes }
        report.sections = sections.values.sorted { $0.bytes > $1.bytes }
        report.conversations = threads.values.sorted { $0.total == $1.total ? $0.updated > $1.updated : $0.total > $1.total }
        if let disk = try? fm.attributesOfFileSystem(forPath:roots.home) {
            report.totalDisk = (disk[.systemSize] as? NSNumber)?.int64Value ?? 0
            report.freeDisk = (disk[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        }
        report.scannedAt = Date()
        return report
    }
}
