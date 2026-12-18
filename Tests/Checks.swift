import Foundation
import Darwin

@main struct Checks {
    static func main() throws {
        var checks = 0
        func check(_ value: Bool, _ label:String) {
            guard value else { fatalError(label) }
            checks += 1
            print("PASS",label)
        }
        let root = fm.currentDirectoryPath + "/.build/checks-" + UUID().uuidString
        let roots = Roots(home:root)
        let old = Date(timeIntervalSinceNow:-9*day)
        let workspace = root + "/Documents/Demo"
        let a = "019ae101-a354-40a9-a89b-aacb58afeaed"
        let b = "019ae102-a354-40a9-a89b-aacb58afeaed"
        let c = "019ae103-a354-40a9-a89b-aacb58afeaed"
        let codex = roots.codex
        func directory(_ value:String) throws { try fm.createDirectory(atPath:value,withIntermediateDirectories:true) }
        func aged(_ file:String) throws { try fm.setAttributes([.modificationDate:old],ofItemAtPath:file) }
        func write(_ path:String,_ content:String="abc", zipped:Bool = false, recent: Bool = false) throws {
            try directory(parent(path))
            var data = Data(content.utf8)
            if zipped {
                let size = ZSTD_compressBound(data.count)
                var result = Data(count:size)
                let length = data.withUnsafeBytes { source in
                    result.withUnsafeMutableBytes { dest in
                        ZSTD_compress(dest.baseAddress,size,source.baseAddress,source.count,3)
                    }
                }
                result.count = length
                data = result
            }
            try data.write(to:URL(fileURLWithPath:path))
            if !recent { try aged(path) }
        }
        try directory(codex)
        defer { try? fm.removeItem(atPath:root) }
        var db: OpaquePointer?
        check(sqlite3_open(codex+"/state_5.sqlite",&db) == 0,"isolated database")
        let setup = """
        CREATE TABLE threads(id TEXT, name TEXT, title TEXT,cwd TEXT,updated_at INTEGER,archived INTEGER,source TEXT,is_pinned INTEGER);
        INSERT INTO threads VALUES ('\(a)','课件','demo','\(workspace)',10,0,'cli',0), ('\(b)','归档','demo','\(workspace)',10,1,'cli',0);
        """
        check(sqlite3_exec(db,setup,nil,nil,nil) == 0,"metadata inserted")
        sqlite3_close(db)
        let image = codex + "/generated_images/" + a + "/a.png"
        let shared = codex + "/generated_images/" + a + "/b.png"
        let new = codex + "/generated_images/" + a + "/new.png"
        let project = workspace + "/Demo file.mp4"
        let attach = codex + "/attachments/" + c + "/input.txt"
        let visual = codex + "/visualizations/2026/08/20/" + a
        let log = roots.logs + "/2026/10/01/codex-desktop-sample-123.log"
        let cache = roots.browser + "/Default/Cache"
        let catalog = codex + "/cache/remote_plugin_catalog"
        let session = codex + "/sessions/rollout-2026-09-02T16-20-01-" + a + ".jsonl"
        let archived = codex + "/archived_sessions/rollout-2026-09-02T16-20-01-" + b + ".jsonl.zst"
        try write(cache + "/example")
        try write(catalog + "/12345.json")
        try write(log)
        try write(attach)
        try write(image)
        try write(shared)
        try write(new,recent:true)
        try write(project)
        try write(visual + "/index.html")
        try aged(visual)
        try write(session,"\(image)\n\(shared)\n\(attach)\n\(project.replacingOccurrences(of:" ",with:"%20"))\n")
        try write(codex + "/sessions/rollout-2026-09-03T12-34-00-" + a + "_" + c + ".jsonl","second")
        try write(archived,String(repeating:"a",count:262130)+shared+"\n",zipped:true)
        let engine = ScanEngine(roots)
        var r = engine.scan()
        func get(_ path:String) -> Resource { r.resources.first { $0.path == path }! }
        check(r.warnings.isEmpty,"complete scan")
        check(r.conversations.count == 2 && r.records == 3 && r.compressed == 1,"segment merge and zstd")
        check(r.conversations.first(where:{$0.id == b})!.archived,"archived status")
        check(get(shared).advice == .keep && get(shared).refs.count == 2,"cross-chunk reference protects shared image")
        check(get(image).advice == .review && get(image).refs == [a],"single-owner image requires review")
        check(get(attach).owner == a && get(attach).advice == .keep,"pasted attachment read only")
        check(get(project).external && get(project).advice == .keep,"encoded project path read only")
        check(get(new).advice == .keep,"recent file protected")
        check(get(visual).advice == .review,"visualization kept together")
        check(get(catalog).advice == .clear && get(log).advice == .clear,"known cache and stale log only")
        check(get(cache).advice == .clear && !get(cache).allowed(running:true),"active cache locked")
        let compact = get(cache)
        check(compact.fileCount == 1 && compact.nodes.count == 1 && compact.cacheSummary?.digest.count == 32,
              "browser cache keeps the root and a fixed-size digest")
        check(Safety.unchanged(compact,roots),"unchanged browser cache passes independent verification")
        func reject(_ selection: [Resource], running: Bool = false) -> Bool {
            let moved = Safety.move(selection,fresh:engine.scan(),roots:roots,running:{running}) { _ in fatalError("unexpected move") }
            return moved.moved == 0 && moved.errors.count == selection.count
        }
        check(reject([get(shared),get(project),get(attach),get(cache)],running:true),"safety rules rechecked")
        let cacheWriter = try FileHandle(forWritingTo:URL(fileURLWithPath:cache + "/example"))
        try cacheWriter.write(contentsOf:Data("xyz".utf8))
        try cacheWriter.close()
        check(Node(cache) == compact.nodes.first && !Safety.unchanged(compact,roots) && reject([compact]),
              "same-size in-place child write blocked even when folder metadata matches")
        try write(cache + "/.DS_Store")
        r = engine.scan()
        check(get(cache).fileCount == 1 && Safety.unchanged(get(cache),roots),"hidden Finder metadata included in check but not the displayed count")
        let withHidden = get(cache)
        try write(cache + "/.DS_Store","different")
        check(!Safety.unchanged(withHidden,roots),"hidden file changes detected")
        let state = codex + "/state_5.sqlite"
        check(engine.automatic([codex + "/queue_1.sqlite"]) == nil,"unrelated database ignored")
        check(sqlite3_open(state,&db) == 0,"test index reopens")
        check(sqlite3_exec(db,"CREATE TABLE unrelated(n INTEGER); INSERT INTO unrelated VALUES(5)",nil,nil,nil) == 0,"unrelated table write")
        check(engine.automatic([state]) == nil,"same thread projection skips unrelated state changes")
        check(sqlite3_exec(db,"UPDATE threads SET name='updated' WHERE id='\(a)'",nil,nil,nil) == 0,"rename thread")
        let renamed = engine.automatic([state+"-wal"])
        check(renamed?.conversations.first(where:{$0.id==a})?.name == "updated","dialogue rename triggers statistics")
        check(engine.automatic([state+"-wal"]) == nil,"duplicate WAL notification ignored")
        let counts = renamed!.totals
        check(sqlite3_exec(db,"UPDATE threads SET cwd=''",nil,nil,nil) == 0,"remove workspace from index")
        let disassociated = engine.automatic([state])!
        check(engine.parsedBytes == 0 && disassociated.totals.reused == counts.reused+3 &&
              !disassociated.resources.contains(where:{$0.path == project}),"removing workspace refilters without any parsing")
        check(sqlite3_exec(db,"UPDATE threads SET cwd='\(workspace)'",nil,nil,nil) == 0,"restore workspace")
        let reassociated = engine.automatic([state])!
        check(engine.parsedBytes == 0 && reassociated.totals.whole == counts.whole &&
              reassociated.resources.contains(where:{$0.path == project && $0.refs == [a]}),"workspace restored without re-reading compressed history")
        sqlite3_close(db)
        try fm.moveItem(atPath:state,toPath:root+"/saved-index")
        let noIndex = engine.automatic([state])!
        check(engine.parsedBytes == 0 && !noIndex.warnings.isEmpty && noIndex.review == 0,
              "temporary index outage preserves parsed references and disables material removal")
        try fm.moveItem(atPath:root+"/saved-index",toPath:state)
        r = engine.automatic([state])!
        check(engine.parsedBytes == 0 && r.warnings.isEmpty && get(project).refs == [a] && get(shared).shared,
              "index recovery reuses history and restores safety classifications")
        // Use a dedicated long-lived writer to simulate a live JSONL conversation.
        let live = codex + "/sessions/rollout-2026-09-03T14-00-00-" + b + ".jsonl"
        let padding = String(repeating:"x",count:2_097_151) + "\n"
        try write(live,padding,recent:true)
        var handle = try FileHandle(forWritingTo:URL(fileURLWithPath:live))
        func append(_ bytes:Data) throws {
            _ = try handle.seekToEnd()
            try handle.write(contentsOf:bytes)
        }
        func agrees(_ current:Report) -> Bool {
            let fresh = ScanEngine(roots).scan()
            func byPath(_ report:Report) -> [String:Set<String>] {
                Dictionary(uniqueKeysWithValues:report.resources.map { ($0.path,$0.refs) })
            }
            func advice(_ report:Report) -> [String:String] {
                Dictionary(uniqueKeysWithValues:report.resources.map { ($0.path,$0.advice.rawValue) })
            }
            return current.total == fresh.total && byPath(current) == byPath(fresh) &&
                   advice(current) == advice(fresh) && current.warnings == fresh.warnings
        }
        r = engine.automatic([live])!
        check(agrees(r) && engine.appendedFiles == 0,"new segment scanned from byte zero")
        let change = Data((image+"\n").utf8)
        try append(change)
        r = engine.automatic([live])!
        check(engine.appendedFiles == 1 && engine.parsedBytes == change.count && agrees(r),"2 MiB transcript parses just the appended path")
        check(r.totals.appended == 1 && r.totals.whole == 1,"runtime counts separate new records from append-only parsing")
        check(get(image).refs == [a,b] && get(image).advice == .keep && reject([get(image)]),"append protects a newly shared image")
        check(engine.appendedFiles == 0 && engine.parsedBytes == Node(live)!.length,"trash preflight rereads the whole incremental segment")
        let utfPath = workspace+"/图 项目.pdf"
        try write(utfPath)
        let encoded = Data((workspace+"/图%20项目.pdf").utf8)
        let split = workspace.utf8.count+2
        try append(encoded.prefix(split))
        r = engine.automatic([live])!
        check(engine.appendedFiles == 1 && agrees(r),"partial UTF-8 path remains provisional")
        try append(encoded.dropFirst(split))
        r = engine.automatic([live])!
        check(engine.appendedFiles == 1 && engine.parsedBytes == encoded.count && agrees(r) && get(utfPath).refs == [b],"split UTF-8 path resolves without rereading prefix")
        try append(Data(".tmp\n".utf8))
        r = engine.automatic([live])!
        check(agrees(r) && !r.resources.contains(where:{$0.path == utfPath}),"obsolete EOF match removed after extension")
        try append(Data((String(repeating:"q",count:262138)+visual+"/index.html\n").utf8))
        r = engine.automatic([live])!
        check(engine.appendedFiles == 1 && agrees(r) && get(visual).shared,"appended visual across scanner buffer boundary")
        try handle.seek(toOffset:0)
        try handle.write(contentsOf:Data((attach+"\n").utf8))
        try append(Data("extra\n".utf8))
        r = engine.automatic([live])!
        check(engine.appendedFiles == 0 && agrees(r) && get(attach).shared,"changed prefix and growth force full parsing")
        try handle.truncate(atOffset:0)
        try append(Data("short\n".utf8))
        r = engine.automatic([live])!
        check(engine.appendedFiles == 0 && agrees(r) && !get(image).shared,"truncation drops prior references")
        try handle.seek(toOffset:0)
        try handle.write(contentsOf:Data("other\n".utf8))
        r = engine.automatic([live])!
        check(engine.appendedFiles == 0 && engine.parsedBytes == 6 && agrees(r),"same-length edits invalidate the cursor")
        try handle.close()
        try Data((padding+visual+"/index.html\n").utf8).write(to:URL(fileURLWithPath:live),options:.atomic)
        r = engine.automatic([live])!
        check(engine.appendedFiles == 0 && agrees(r) && get(visual).shared,"replacement with a larger inode is read from the beginning")
        handle = try FileHandle(forWritingTo:URL(fileURLWithPath:live))
        let previousImage = get(image)
        try handle.seek(toOffset:103_111)
        try handle.write(contentsOf:change)
        try append(Data("\nnew\n".utf8))
        r = engine.automatic([live])!
        check(engine.appendedFiles == 1 && reject([previousImage]),"cleanup catches an in-place edit outside sampled ranges")
        try handle.close()
        try fm.removeItem(atPath:live)
        r = engine.automatic([live])!
        check(agrees(r) && !get(visual).shared && !get(image).shared,"removed segment purges previous references")
        let before = get(image)
        try write(image,"updated version")
        check(!Safety.unchanged(before,roots) && reject([before]),"file replaced after selection")
        let firstCache = get(cache)
        try write(cache + "/newfile")
        check(!Safety.unchanged(firstCache,roots) && reject([firstCache]),"folder contents changed")
        try fm.createSymbolicLink(atPath:cache + "/alias",withDestinationPath:workspace)
        try fm.linkItem(atPath:image,toPath:workspace + "/linked.png")
        r = engine.scan()
        check(get(cache).advice == .keep && get(image).advice == .keep,"symlinks and hard links rejected")
        let previous = get(visual)
        try write(archived,visual + "/index.html\n",zipped:true)
        check(reject([previous]),"new cross-thread reference blocks move")
        try write(archived,"bad zstd")
        r = engine.scan()
        check(!r.warnings.isEmpty && get(visual).advice == .keep,"corrupt segment fails closed")
        let current = get(log)
        var destination: NSURL?
        let result = Safety.move([current],fresh:r,roots:roots,running:{true}) { url in
            try fm.trashItem(at:url,resultingItemURL:&destination)
        }
        check(result.moved == 1 && !fm.fileExists(atPath:log) && destination != nil,"real Trash API on test log only")
        if let path = destination?.path { try fm.moveItem(atPath:path,toPath:log) }
        check(fm.fileExists(atPath:log),"recover original test fixture")
        print("\(checks) checks passed.")
    }
}
