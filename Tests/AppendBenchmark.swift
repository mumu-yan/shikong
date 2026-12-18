import Foundation
import Darwin

// Same parser, same underlying file. Alternate the order of the two modes
// so neither mode is always first to touch freshly appended pages.
@main struct AppendBenchmark {
    static func main() throws {
        let directory = URL(fileURLWithPath:fm.currentDirectoryPath)
            .appendingPathComponent(".build/benchmark-"+UUID().uuidString)
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:directory) }
        let file = directory.appendingPathComponent("test.jsonl")
        let roots = Roots(home:directory.path)
        func chunk(_ name:String, _ bytes:Int) -> Data {
            let prefix = "{\"path\":\"/generated_images/019ae102-a354-40a9-a89b-aacb58afeaed/"+name+".png\",\"text\":\""
            let suffix = "\"}\n"
            var data = Data(prefix.utf8)
            data.append(Data(repeating:120,count:bytes-prefix.utf8.count-suffix.utf8.count))
            data.append(contentsOf:suffix.utf8)
            return data
        }
        let original = chunk("base",65536)
        try original.write(to:file)
        let writer = try FileHandle(forWritingTo:file)
        defer { try? writer.close() }
        _ = try writer.seekToEnd()
        for _ in 1..<512 { try writer.write(contentsOf:original) }
        let baseline = Node(file.path)!
        let seed = References(roots:roots)
        precondition(seed.read(baseline))
        var cached = ScanEngine.Cached(node:baseline,hits:seed)
        var cpu = [0.0,0.0], parsed:[Int64] = [0,0]
        let iterations=30
        for i in 1...iterations {
            try writer.write(contentsOf:chunk("asset-\(i)",10240))
            let n = Node(file.path)!
            let hits = (0..<2).map { _ in References(roots:roots) }
            for mode in i.isMultiple(of:2) ? [0,1] : [1,0] {
                let t = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
                let ok = hits[mode].read(n,after:mode==0 ? nil : cached)
                cpu[mode] += Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - t)/1e6
                precondition(ok)
                parsed[mode] += n.length - hits[mode].start
            }
            precondition(hits[1].start == cached.node.length)
            precondition(hits[0].matches == hits[1].matches && hits[1].matches.codex.count == i+1)
            cached = ScanEngine.Cached(node:n,hits:hits[1])
        }
        let stats:[String:Any] = ["baseline_bytes":baseline.length,"appended_bytes_per_step":10240,
            "matching_steps":iterations, "full_parsed_bytes":parsed[0],"incremental_parsed_bytes":parsed[1],
            "full_cpu_ms":cpu[0],"incremental_cpu_ms":cpu[1]]
        let data = try JSONSerialization.data(withJSONObject:stats,options:[.prettyPrinted,.sortedKeys])
        print(String(decoding:data,as:UTF8.self))
    }
}
