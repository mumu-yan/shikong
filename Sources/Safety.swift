import Foundation

enum Safety {
    // Independent allowlist, also checked immediately before moving a selection.
    static func validLocation(_ item: Resource, _ roots: Roots) -> Bool {
        let path = item.path
        guard let top = item.nodes.first, top.path == path,
              path.hasPrefix(roots.home + "/"), !path.contains("/../"),
              !path.contains("/./"), !path.contains("//") else { return false }
        let codex = roots.codex
        switch item.kind {
        case .attached,.project: return false
        case .image:
            guard let id = item.owner, isID(id), top.regular, parent(path) == codex + "/generated_images/" + id else { return false }
            return ["png","jpg","jpeg","webp","gif","heic","avif"].contains((path as NSString).pathExtension.lowercased())
        case .visual:
            guard let id = item.owner, top.folder, isID(id), base(path) == id, path.hasPrefix(codex + "/visualizations/") else { return false }
            let prefix = String(path.dropFirst(codex.count))
            return prefix.range(of:#"^/visualizations/[0-9]{4}/[0-9]{2}/[0-9]{2}/[0-9a-f-]{36}$"#,options:.regularExpression) != nil
        case .log:
            guard top.regular, path.hasPrefix(roots.logs + "/"), Date().timeIntervalSince(top.date) > 7 * day else { return false }
            return String(path.dropFirst(roots.logs.count)).range(of:#"^/[0-9]{4}/[0-9]{2}/[0-9]{2}/codex-desktop-[a-zA-Z0-9_-]+\.log$"#,options:.regularExpression) != nil
        case .catalog:
            return top.folder && path == codex + "/cache/remote_plugin_catalog" &&
                item.nodes.dropFirst().allSatisfy { $0.regular && (base($0.path) == ".DS_Store" || $0.path.hasSuffix(".json")) }
        case .code,.web:
            guard item.cacheSummary != nil, top.folder, path.hasPrefix(roots.browser + "/"),
                  base(path) == (item.kind == .web ? "Cache" : "Code Cache") else { return false }
            let p = parent(path)
            return p == roots.browser + "/Default" || p == roots.browser + "/codex-browser-app" ||
                parent(p) == roots.browser + "/Default/Partitions"
        }
    }
    static func unchanged(_ item: Resource, _ roots: Roots) -> Bool {
        guard item.advice != .keep, validLocation(item,roots), literalPath(item.path),
              let node = Node(item.path), node == item.nodes.first else { return false }
        if item.kind == .web || item.kind == .code {
            let (summary,valid) = cacheSnapshot(node)
            return valid && summary == item.cacheSummary
        }
        var actual = [Node]()
        var failed = false
        walk(node,issue:{failed=true}) { current in
            actual.append(current)
            if !current.folder && (!current.regular || current.links != 1) { failed = true }
        }
        return !failed && item.nodes == actual
    }

    // Only the UI's confirmation sheet invokes this operation. No unlink or fallback deletion.
    static func move(_ selections: [Resource], fresh: Report, roots: Roots, running: () -> Bool,
                     action: (URL) throws -> Void) -> MoveResult {
        var result = MoveResult()
        var available = Dictionary(uniqueKeysWithValues:fresh.resources.map { ($0.id,$0) })
        for before in selections {
            guard let current = available.removeValue(forKey:before.id), current.kind == before.kind,
                  current.advice == before.advice, current.sameContents(as:before), current.refs == before.refs,
                  current.owner == before.owner, unchanged(current,roots),
                  current.allowed(running: current.kind.needsQuit && running()) else {
                result.errors.append(before.title + " · 状态已变化、文件受保护或 Codex 仍在运行。")
                continue
            }
            do {
                try action(URL(fileURLWithPath:current.path))
                result.moved += 1
                result.bytes += current.bytes
            } catch { result.errors.append(before.title + " · " + error.localizedDescription) }
        }
        return result
    }
}
struct MoveResult {
    var moved = 0
    var bytes: Bytes = 0
    var errors: [String] = []
}
