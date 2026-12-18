import Foundation
import CoreServices

/// All mutation and callback delivery take place on DispatchQueue.main.
private final class DirectoryEvents {
    private var stream: FSEventStreamRef?
    private final class Sink {
        var receive: (([String],Bool) -> Void)?
    }
    private let sink = Sink()

    init?(paths: [String], watchRoot: Bool = true, receive: @escaping ([String],Bool) -> Void) {
        guard !paths.isEmpty else { return nil }
        sink.receive = receive
        var context = FSEventStreamContext(version:0,info:Unmanaged.passUnretained(sink).toOpaque(),
            retain:{ raw in
                _ = Unmanaged<Sink>.fromOpaque(raw!).retain()
                return raw
            },release:{ raw in Unmanaged<Sink>.fromOpaque(raw!).release() },copyDescription:nil)
        var flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagIgnoreSelf)
        if watchRoot { flags |= FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot) }
        guard let ref = FSEventStreamCreate(nil, { _,info,count,pointers,flags,_ in
            guard let info, let receive = Unmanaged<Sink>.fromOpaque(info).takeUnretainedValue().receive else { return }
            let paths = pointers.assumingMemoryBound(to:UnsafePointer<CChar>.self)
            let lost = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs |
                kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagUserDropped |
                kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagEventIdsWrapped)
            var batch = [String]()
            for i in 0..<count {
                if flags[i] & lost != 0 { receive([],true); return }
                if flags[i] & FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone) == 0 {
                    batch.append(String(cString:paths[i]))
                    if batch.count == 1024 { receive(batch,false); batch.removeAll(keepingCapacity:true) }
                }
            }
            if !batch.isEmpty { receive(batch,false) }
        }, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.4, flags) else { return nil }
        FSEventStreamSetDispatchQueue(ref,.main)
        guard FSEventStreamStart(ref) else {
            FSEventStreamInvalidate(ref)
            FSEventStreamRelease(ref)
            return nil
        }
        stream = ref
    }
    deinit {
        sink.receive = nil
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}

final class LiveMonitor {
    private let roots: Roots
    private var mainStream: DirectoryEvents?
    private var projectStream: DirectoryEvents?
    private struct Journal {
        let inode: UInt64
        let source: DispatchSourceFileSystemObject
    }
    private var journals = [String:Journal]()
    private var trackedFiles = Set<String>()
    private var trackedFolders = Set<String>()
    private var policy: RefreshPolicy
    private var pending: DispatchWorkItem?
    private var scheduledFor: TimeInterval?
    private var enabled = false
    private var blocked = false
    private var busy = false
    private var expiry: Timer?
    private var retriedWriting = false
    var refresh: ((Set<String>?) -> Void)?
    var status: ((Bool) -> Void)?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(roots: Roots) {
        self.roots = roots
        policy = RefreshPolicy(roots:roots,now:ProcessInfo.processInfo.systemUptime)
    }
    func start() {
        guard !enabled else { return }
        enabled = true
        policy = RefreshPolicy(roots:roots,now:now)
        mainStream = DirectoryEvents(paths:[roots.codex,roots.browser,roots.logs] + roots.support) { [weak self] paths,lost in
            guard let self else { return }
            if lost { self.requestFull(); return }
            self.receive(paths,project:false)
        }
        status?(mainStream != nil)
    }
    func stop() {
        enabled = false
        mainStream = nil
        projectStream = nil
        for journal in journals.values { journal.source.cancel() }
        journals.removeAll()
        trackedFolders.removeAll()
        trackedFiles.removeAll()
        expiry?.invalidate()
        expiry = nil
        cancelDelay()
        policy.reset(at:now)
    }

    // FSEvents can delay notifications for files which stay open. Watch a
    // bounded set of recent append-only transcripts for writes between closes.
    private func watchJournals(_ report:Report) {
        let recent = report.conversations.flatMap(\.sessions).filter { $0.path.hasSuffix(".jsonl") }
            .sorted { $0.modified > $1.modified }.prefix(8)
        let paths = Dictionary(uniqueKeysWithValues:recent.map { ($0.path,$0.inode) })
        for (path,journal) in journals where paths[path] != journal.inode {
            journal.source.cancel()
            journals.removeValue(forKey:path)
        }
        for (path,inode) in paths where journals[path] == nil {
            let fd = open(path,O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,
                eventMask:[.extend,.write,.delete,.rename,.revoke],queue:.main)
            source.setEventHandler { [weak self] in self?.receive([path],project:false) }
            source.setCancelHandler { close(fd) }
            journals[path] = Journal(inode:inode,source:source)
            source.activate()
        }
    }

    // Only referenced project files are relevant. Do not watch the whole home directory.
    func track(_ report: Report) {
        guard enabled else { return }
        watchJournals(report)
        if report.needsSettling && !retriedWriting {
            // One bounded follow-up for the startup race; corrupt files never cause a polling loop.
            retriedWriting = true
            receive([roots.codex + "/sessions"],project:false)
        } else if !report.needsSettling { retriedWriting = false }
        let files = Set(report.resources.lazy.filter(\.external).map(\.path))
        let folders = files == trackedFiles ? trackedFolders : Set(files.map(parent))
        if files != trackedFiles { trackedFiles = files }
        if folders != trackedFolders || (projectStream == nil && !folders.isEmpty) {
            trackedFolders = folders
            // WatchRoot opens descriptors for each ancestor. Finder-launched apps
            // can run out of descriptors when a project has hundreds of folders.
            projectStream = DirectoryEvents(paths:Array(folders),watchRoot:false) { [weak self] paths,lost in
                guard let self else { return }
                if lost { self.requestFull(); return }
                self.receive(paths,project:true)
            }
        }
        status?(mainStream != nil && (folders.isEmpty || projectStream != nil))
        // Re-evaluate the 24-hour protection and seven-day log rules only when due.
        expiry?.invalidate()
        expiry = nil
        if let date = report.nextReview {
            expiry = Timer.scheduledTimer(withTimeInterval:max(1,date.timeIntervalSinceNow + 1),repeats:false) { [weak self] _ in
                self?.requestFull()
            }
        }
    }

    func setBlocked(_ value:Bool) {
        blocked = value
        if value { cancelDelay() } else { schedule() }
    }
    func beganScan(full:Bool = true) {
        busy = true
        cancelDelay()
        if full { policy.reset(at:now) }
    }
    func endedScan() {
        busy = false
        schedule()
    }
    func requestFull() {
        guard enabled else { return }
        policy.force(at:now)
        schedule()
    }
    private func receive(_ paths:[String],project:Bool) {
        guard enabled else { return }
        let relevant = project ? paths.filter { trackedFiles.contains($0) || trackedFolders.contains($0) } : paths
        policy.ingest(relevant,at:now)
        schedule()
    }
    private func cancelDelay() {
        pending?.cancel()
        pending = nil
        scheduledFor = nil
    }
    private func schedule() {
        guard enabled, !busy, !blocked, let due = policy.deadline else { return }
        if scheduledFor == due { return }
        cancelDelay()
        scheduledFor = due
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.enabled, !self.busy, !self.blocked, self.scheduledFor == due else { return }
            self.pending = nil
            self.scheduledFor = nil
            if self.now < due { self.schedule(); return }
            let changes = self.policy.take(at:self.now)
            self.refresh?(changes)
            self.schedule()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,due-now),execute:work)
    }
    deinit { stop() }
}
