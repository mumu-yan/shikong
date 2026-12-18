import Foundation

@main struct MonitorChecks {
    static func main() throws {
        let root = fm.currentDirectoryPath + "/.build/events-" + UUID().uuidString
        let roots = Roots(home:root)
        let imageDir = roots.codex + "/generated_images/" + UUID().uuidString.lowercased()
        let cache = roots.browser + "/Default/Cache"
        let project = root + "/Documents/Demo"
        let file = project + "/report.pdf"
        for folder in [imageDir,cache,project,roots.logs] + roots.support {
            try fm.createDirectory(atPath:folder,withIntermediateDirectories:true)
        }
        defer { try? fm.removeItem(atPath:root) }
        func external(_ path:String) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath:"/usr/bin/touch")
            process.arguments = [path]
            try process.run()
            process.waitUntilExit()
            precondition(process.terminationStatus==0)
        }
        func expect(_ ok:Bool,_ test:String) {
            if !ok { print("FAILED",test); fflush(stdout); exit(1) }
            print("PASS",test); fflush(stdout)
        }
        func loop(_ seconds:TimeInterval, until:()->Bool = {false}) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end && !until() { RunLoop.current.run(until:Date().addingTimeInterval(0.05)) }
        }
        let img = imageDir + "/test.png"
        let wal = roots.codex + "/state_5.sqlite-wal"
        var plan = RefreshPolicy(roots:roots,now:0)
        plan.ingest([roots.codex+"/queue_1.sqlite",roots.codex+"/state_5.sqlite-shm"],at:10)
        expect(plan.deadline==nil,"unrelated DB writes and SHM have no deadline")
        plan.ingest([cache+"/one",roots.logs+"/diag.log",roots.support[0]+"/sentry/event"],at:11)
        expect(plan.deadline==300 && plan.deferred.count==3,"cache, logs and diagnostics share the five-minute window")
        plan.ingest([img,wal],at:44)
        expect(plan.deadline==44.75,"conversation notification bypasses deferred queue")
        expect(plan.take(at:45)==[img,wal] && plan.deadline==300,"live refresh leaves queued maintenance intact")
        plan.ingest([cache+"/another"],at:299.9)
        expect(plan.deadline==300 && plan.deferred.count==3,"continuous cache changes do not postpone or multiply the batch")
        expect(plan.take(at:300)?.count==3 && plan.deadline==nil,"idle after batch does not trigger extra updates")
        plan.ingest([roots.codex+"/logs_2.sqlite-wal"],at:307)
        expect(plan.deadline==600,"diagnostic database uses the next fixed slot")
        plan.ingest([roots.codex+"/sessions/log.jsonl"],at:599.8)
        expect(plan.take(at:600)?.count==1 && plan.fast.count==1,"concurrent live changes remain queued at a batch boundary")
        expect(plan.take(at:603)?.count==1 && plan.deadline==nil,"delayed live changes are delivered")
        plan.ingest([cache+"/two"],at:1250)
        expect(plan.deadline==1500,"skip empty windows")
        plan.force(at:1260)
        expect(plan.take(at:1261)==nil && plan.deadline==nil,"full reconciliation supersedes both queues")
        try Data(repeating:123,count:2000).write(to:URL(fileURLWithPath:cache+"/item"))
        try external(file)
        let engine = ScanEngine(roots)
        let baseline = engine.scan()
        let live = LiveMonitor(roots:roots)
        var batches = [Set<String>?]()
        var okay = false
        live.status = { okay = $0 }
        live.refresh = { changes in batches.append(changes) }
        live.start()
        expect(okay,"file event stream starts")
        var r = baseline
        r.resources.append(Resource(path:file,title:"test",kind:.project,owner:nil,nodes:[Node(file)!],bytes:0))
        live.track(r)
        expect(okay,"project stream starts")
        loop(1.4)
        expect(batches.isEmpty,"idle window causes no scan")
        for _ in 0..<6 { try external(img) }
        loop(5) { !batches.isEmpty }
        loop(0.6)
        expect(batches.count==1 && batches[0]?.contains(img)==true,"rapid image edits coalesce")
        let fresh = engine.scan(changed:batches[0])
        expect(fresh.resources.contains { $0.path == img } && fresh.size(.cache) == baseline.size(.cache),"changed asset appears, cache summary reused")
        live.setBlocked(true)
        try external(file)
        loop(1.7)
        expect(batches.count==1,"defer during confirmation")
        live.setBlocked(false)
        loop(4) { batches.count>1 }
        expect(batches.count==2 && batches[1]?.contains(file)==true,"resume pending project change")
        try external(project+"/unrelated.txt")
        loop(1.7)
        expect(batches.count==2,"ignore unrelated project edits")
        live.beganScan()
        try external(img)
        loop(1.8)
        expect(batches.count==2,"no parallel rescan")
        live.endedScan()
        loop(4) { batches.count>2 }
        expect(batches.count==3 && batches[2]?.contains(img)==true,"edits during scan replayed")
        live.stop()
        try external(imageDir + "/while-stopped.png")
        loop(1.7)
        expect(batches.count==3,"no notifications after stop")
        let resumed = ScanEngine(roots).scan()
        expect(resumed.resources.count == fresh.resources.count+1,"fresh launch sees offline changes")
        try Data(repeating:1,count:25000).write(to:URL(fileURLWithPath:cache+"/other"))
        let fast = engine.automatic([img])!
        expect(fast.size(.cache)==baseline.size(.cache) && fast.supportAt==baseline.supportAt,"live update keeps cache snapshot until its own deadline")
        let changed = engine.automatic([cache+"/other"])!
        let full = engine.scan()
        expect(changed.total == full.total && changed.size(.cache) > baseline.size(.cache),"changed cache matches full scan")
        live.start()
        live.requestFull()
        loop(4) { batches.count>3 }
        expect(batches.count==4 && batches[3]==nil,"wake or notification loss requests full scan")
        live.stop()
        let journal = roots.codex + "/sessions/held-open.jsonl"
        try fm.createDirectory(atPath:parent(journal),withIntermediateDirectories:true)
        try external(journal)
        let handle = try FileHandle(forWritingTo:URL(fileURLWithPath:journal))
        var sample = Conversation(id:"demo",name:"demo",cwd:project,updated:Date(),archived:false)
        sample.sessions = [Node(journal)!]
        var active = Report()
        active.conversations=[sample]
        live.start()
        live.track(active)
        try handle.write(contentsOf:Data("test".utf8))
        loop(5) { batches.count>4 }
        expect(batches.count==5 && batches[4]?.contains(journal)==true,"open transcript append arrives without close")
        live.stop()
        try handle.close()
    }
}
