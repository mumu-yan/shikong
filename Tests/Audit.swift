import Foundation

@main struct Audit {
    static func main() {
        let engine = ScanEngine()
        for _ in 1...2 {
            let start = Date()
            let report = engine.scan()
            print("threads",report.conversations.count,"archive",report.conversations.filter(\.archived).count,
                  "records",report.records,"zstd",report.compressed,"seconds",Date().timeIntervalSince(start))
            print("total",sizeText(report.total), "clear",sizeText(report.clear),"review",sizeText(report.review),"free",sizeText(report.freeDisk))
            print("warnings",report.warnings, "Codex running",codex_running())
            for k in Kind.allCases {
                let entries = report.resources.filter { $0.kind == k }
                print(k.rawValue, entries.count, entries.reduce(0){$0+$1.fileCount}, sizeText(entries.sum),
                      "linked", entries.filter { !$0.refs.isEmpty }.count,"shared",entries.filter(\.shared).count,
                      "eligible",entries.filter { $0.advice != .keep }.count)
            }
            for s in report.sections { print(s.title, sizeText(s.bytes)) }
            fflush(stdout)
        }
    }
}
