import Foundation
import Darwin

// Only the SQLite workspace membership changes. The plain and compressed
// transcript segments and the referenced project file stay byte-for-byte fixed.
@main struct HistoryBenchmark {
    static func main() throws {
        let root = fm.currentDirectoryPath + "/.build/history-" + UUID().uuidString
        let roots = Roots(home:root)
        let a = root + "/Documents/First", b = root + "/Documents/Second"
        let project = b + "/chart.pdf"
        let sessions = roots.codex + "/sessions"
        defer { try? fm.removeItem(atPath:root) }
        for dir in [a,b,sessions] { try fm.createDirectory(atPath:dir,withIntermediateDirectories:true) }
        try Data("test".utf8).write(to:URL(fileURLWithPath:project))
        var db: OpaquePointer?
        precondition(sqlite3_open(roots.codex+"/state_5.sqlite",&db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        func query(_ sql:String) { precondition(sqlite3_exec(db,sql,nil,nil,nil) == SQLITE_OK) }
        query("CREATE TABLE threads(id TEXT,title TEXT,cwd TEXT,updated_at INTEGER,archived INTEGER)")
        var block = Data(("{\"path\":\""+project+"\",\"body\":\"").utf8)
        block.append(Data(repeating:120,count:4*1024*1024-block.count-3))
        block.append(Data("\"}\n".utf8))
        var compressed = Data(count:ZSTD_compressBound(block.count))
        let bytes = block.withUnsafeBytes { src in compressed.withUnsafeMutableBytes { dest in
            ZSTD_compress(dest.baseAddress,dest.count,src.baseAddress,src.count,1)
        }}
        precondition(ZSTD_isError(bytes)==0)
        compressed.count = bytes
        for i in 0..<12 {
            let id = UUID().uuidString.lowercased()
            query("INSERT INTO threads VALUES ('\(id)','Test','\(a)',5,0)")
            let zipped = i.isMultiple(of:2)
            let file = sessions + "/rollout-" + id + ".jsonl" + (zipped ? ".zst" : "")
            try (zipped ? compressed : block).write(to:URL(fileURLWithPath:file))
        }
        let engine = ScanEngine(roots)
        let warm = engine.scan()
        precondition(warm.warnings.isEmpty && warm.records == 12 && warm.compressed == 6)
        var parsed:Int64 = 0
        var ns:UInt64 = 0
        for i in 0..<10 {
            let visible = i.isMultiple(of:2)
            query("UPDATE threads SET cwd='\(visible ? b : a)'")
            let start = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
            let next = engine.automatic([roots.codex+"/state_5.sqlite"])!
            ns += clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - start
            precondition(next.warnings.isEmpty && next.records == warm.records)
            let matched = next.resources.first(where:{$0.path == project})
            precondition((matched?.refs.count ?? 0) == (visible ? 12 : 0))
            parsed += engine.parsedBytes
        }
        print("workspaceChanges=10 records=12 compressed=6 matched=10 parsedBytes=\(parsed) cpuMS=\(Double(ns)/1e6)")
    }
}
