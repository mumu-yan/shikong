import Foundation

// Read-only timing check with real filesystem notifications and no UI or cleanup calls.
@main struct LiveAudit {
    static func main() {
        let live = LiveMonitor(roots:.local)
        let engine = ScanEngine()
        var passes=0
        let base = Date()
        live.status = { print("Streams ready:", $0) }
        func scan(_ changed:Set<String>?) {
            passes += 1
            let t = Date()
            live.beganScan(full: changed == nil)
            let result:Report? = changed == nil ? engine.scan() : engine.automatic(changed!)
            guard let report = result else { live.endedScan(); print("Skipped unrelated write"); return }
            live.track(report)
            live.endedScan()
            print("elapsed",Int(Date().timeIntervalSince(base)),"pass",passes,"paths",changed?.count ?? -1,
                  "seconds",Date().timeIntervalSince(t),"threads",report.conversations.count,"storage",sizeText(report.total),
                  "alerts",report.warnings.count,"project files",report.resources.filter(\.external).count,
                  "appended",engine.appendedFiles,"bytes parsed",engine.parsedBytes)
            fflush(stdout)
        }
        live.refresh = { scan($0) }
        live.start()
        scan(nil)
        RunLoop.current.run(until:Date().addingTimeInterval(38))
        live.stop()
        let started = Date()
        let incremental = engine.scan(changed:[Roots.local.codex+"/logs_2.sqlite-wal"])
        print("incremental",Date().timeIntervalSince(started),"seconds",sizeText(incremental.total))
    }
}
