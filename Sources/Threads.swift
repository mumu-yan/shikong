import SwiftUI
import AppKit
import ImageIO

struct Threads: View {
    @ObservedObject var store: Store
    var rows: [Conversation] {
        var values = store.report.conversations.filter { row in
            (store.threadQuery.isEmpty || row.searchable.localizedCaseInsensitiveContains(store.threadQuery)) &&
            (store.threadFilter == 0 || (store.threadFilter == 1 && !row.archived) || (store.threadFilter == 2 && row.archived) || (store.threadFilter == 3 && row.agent))
        }
        if store.threadOrder == 1 { values.sort { $0.updated > $1.updated } }
        if store.threadOrder == 2 { values.sort { $0.material > $1.material } }
        return values
    }
    var body: some View {
        VStack(spacing:15) {
            HStack(spacing:12) {
                Tabs(options:["全部","未归档","已归档","子任务"],current:$store.threadFilter)
                FindField(query:$store.threadQuery,prompt:"搜索对话、项目或 ID")
                Picker("",selection:$store.threadOrder) {
                    Text("总占用最大").tag(0)
                    Text("最近更新").tag(1)
                    Text("素材最大").tag(2)
                }.labelsHidden().frame(width:119)
            }.padding(.horizontal,30)
            ScrollView {
                ThreadTable(store:store,rows:rows).padding(.horizontal,30).padding(.vertical,1).padding(.bottom,20)
            }.id("\(store.threadFilter) \(store.threadQuery) \(store.threadOrder)")
        }
    }
}
struct ThreadTable: View {
    @ObservedObject var store: Store
    let rows: [Conversation]
    var body: some View {
        LazyVStack(spacing:0) {
            HStack(spacing:12) {
                Text("对话 / 项目").frame(maxWidth:.infinity,alignment:.leading)
                Text("更新时间").frame(width:92)
                Text("素材占用").frame(width:95,alignment:.trailing)
                Text("总占用").frame(width:112,alignment:.trailing)
                Color.clear.frame(width:17,height:1)
            }.padding(.horizontal,17).frame(height:36).captioned().background(Color.panel)
            if rows.isEmpty { Blank(message:"没有匹配的本地对话") }
            ForEach(rows) { t in
                Color.line.frame(height:1)
                RowButton(action:{ store.show(t.id) }) {
                    HStack(spacing:12) {
                        HStack(spacing:11) {
                            Mark(symbol:t.archived ? "archivebox" : (t.agent ? "point.3.connected.trianglepath.dotted" : "bubble.left"),
                                 tint:t.archived ? .quiet : (t.agent ? .violet : .brand),size:34)
                            VStack(alignment:.leading,spacing:4) {
                                Text(t.name).font(.system(size:13,weight:.medium)).lineLimit(1)
                                HStack(spacing:5) {
                                    if t.pinned { Image(systemName:"pin.fill").font(.system(size:10)) }
                                    if t.archived { Text("已归档 ·") }
                                    if t.agent { Text("子任务 ·") }
                                    Text(t.project).lineLimit(1).truncationMode(.middle)
                                }.captioned()
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        Text(dateText(t.updated)).font(.system(size:12)).foregroundStyle(Color.secondaryInk).monospacedDigit().frame(width:92)
                        Text(t.material == 0 ? "—" : sizeText(t.material)).foregroundStyle(Color.secondaryInk).monospacedDigit().frame(width:95,alignment:.trailing)
                        VStack(alignment:.trailing,spacing:7) {
                            Text(sizeText(t.total)).font(.system(size:13,weight:.semibold)).monospacedDigit()
                            let ratio = CGFloat(t.total)/CGFloat(max(1,store.report.conversations.first?.total ?? 0))
                            Capsule().fill(Color.line).frame(width:95,height:4).overlay(alignment:.leading) {
                                Capsule().fill(Color.brand.opacity(0.83)).frame(width:95*min(1,ratio),height:4)
                            }
                        }.frame(width:112,alignment:.trailing)
                        Image(systemName:"chevron.right").font(.system(size:11,weight:.medium)).foregroundStyle(Color.quiet).frame(width:17)
                    }.padding(.horizontal,17).frame(height:59)
                }.help(t.name + "\n" + shortPath(t.cwd))
            }
        }.clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Color.line))
    }
}
struct ThreadView: View {
    @ObservedObject var store: Store
    let thread: Conversation
    @State var filter = 0
    @State var query = ""
    init(store: Store, thread: Conversation) {
        self.store = store
        self.thread = thread
        let related = store.report.forThread(thread.id)
        let start = related.contains { $0.owner == thread.id } ? 0 :
            (related.contains { !$0.external } ? 1 : (related.isEmpty ? 3 : 2))
        _filter = State(initialValue:start)
    }
    var body: some View {
        let items = store.report.forThread(thread.id)
        let project = items.filter(\.external)
        let own = items.filter { $0.owner == thread.id }
        let others = items.filter { !$0.external && $0.owner != thread.id }
        VStack(alignment:.leading,spacing:18) {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Text(thread.name).heading().lineLimit(1).help(thread.name).textSelection(.enabled)
                    if thread.archived { Pill("已归档") }
                    if thread.agent { Pill("子任务",.violet) }
                    Spacer()
                    if !thread.cwd.isEmpty {
                        Button { store.reveal(thread.cwd) } label:{ Label("项目位置",systemImage:"folder") }
                            .buttonStyle(.plain).foregroundStyle(Color.brand).help(shortPath(thread.cwd))
                    }
                }
                Text("\(dateText(thread.updated)) 更新    ·    \(thread.id)").captioned().textSelection(.enabled)
                HStack(spacing:0) {
                    metric("对话总占用",thread.total)
                    metric("本地记录 · \(thread.sessions.count) 份",thread.history)
                    metric("所属素材 · \(thread.count) 个文件",thread.material)
                    metric("项目文件 · 单独统计",project.sum)
                }
            }.padding(18).panel()
            HStack(spacing:14) {
                Tabs(options:["所属素材 \(own.count)","其他关联 \(others.count)","项目文件 \(project.count)","对话记录"],current:$filter)
                if filter != 3 { FindField(query:$query,prompt:"搜索文件") }
            }
            ScrollView {
                if filter == 3 {
                    VStack(spacing:12) {
                        Note(message:"记录可能包含内嵌的图片、工具输出与对话正文，移除会破坏历史。分段和压缩文件已合并统计，这里仅提供定位。")
                        ForEach(thread.sessions,id:\.path) { node in FileLine(store:store,node:node) }
                        if thread.sessions.isEmpty { Blank(message:"本机未发现对应的记录文件") }
                    }
                } else {
                    let values = [own,others,project][filter]
                    if filter == 2 { Note(message:"仅列出能从对话中的绝对路径定位的本地项目文件。路径出现不代表由 Codex 创建，不计入对话总占用。").padding(.bottom,8) }
                    if filter == 1 { Note(message:"记录中提到的其他素材，包括来自其他对话的素材。这里只展示关联，不重复计入占用。").padding(.bottom,8) }
                    let rows = values.filter { query.isEmpty || $0.searchable.localizedCaseInsensitiveContains(query) }
                    AssetList(store:store,rows:rows)
                }
            }.id("\(filter)\(query)")
        }.padding(.horizontal,30).padding(.bottom,18).onChange(of:filter) { _,_ in query = "" }
    }
    func metric(_ label:String, _ value:Bytes) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(label).captioned()
            Text(sizeText(value)).font(.system(size:18,weight:.semibold,design:.rounded))
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
struct LibraryView: View {
    @ObservedObject var store: Store
    var body: some View {
        let kinds: [Kind] = [.image,.visual,.attached,.project]
        let rows = store.report.resources.filter { r in
            guard !r.kind.cache, store.assetFilter == 0 ? !r.external : r.kind == kinds[store.assetFilter - 1] else { return false }
            return store.assetQuery.isEmpty || r.searchable.localizedCaseInsensitiveContains(store.assetQuery) ||
                r.related.contains { store.names[$0]?.localizedCaseInsensitiveContains(store.assetQuery) == true } ||
                (r.kind == .visual && r.files.contains { $0.path.localizedCaseInsensitiveContains(store.assetQuery) })
        }
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Tabs(options:["全部素材"] + kinds.map(\.rawValue),current:$store.assetFilter)
                Spacer()
                Picker("",selection:$store.assetOrder) {
                    Text("占用最大").tag(0); Text("最近修改").tag(1)
                }.labelsHidden().frame(width:115)
            }
            HStack(spacing:16) {
                FindField(query:$store.assetQuery,prompt:"搜索文件名、路径或对话")
                Text("\(rows.count) 项  ·  \(sizeText(rows.sum))").captioned().monospacedDigit()
            }
            if store.assetFilter == 4 { Note(message:"仅显示记录中可定位的项目素材绝对路径。可能包含已有文件或构建产物，仅供查看，不计入 Codex 占用。") }
            ScrollView {
                AssetList(store:store,rows:store.assetOrder == 0 ? rows : rows.sorted { $0.date > $1.date })
            }.id("\(store.assetFilter)\(store.assetQuery)\(store.assetOrder)")
        }.padding(.horizontal,30).padding(.bottom,16)
    }
}
struct AssetList: View {
    @ObservedObject var store: Store
    var rows: [Resource]
    var body: some View {
        LazyVStack(spacing:0) {
            if rows.isEmpty { Blank(message:"没有找到相关素材") }
            ForEach(rows) { r in
                RowButton(action:{ store.modal = .info(r) }) {
                    HStack(spacing:13) {
                        Thumbnail(item:r)
                        VStack(alignment:.leading,spacing:5) {
                            Text(r.kind == .visual ? "\(r.title) · \(r.files.count) 个文件" : r.title)
                                .fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                            let name = store.names[r.owner ?? r.refs.sorted().first ?? ""] ?? "未匹配对话"
                            Text(r.kind.rawValue + "  ·  " + name).captioned().lineLimit(1)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        if r.shared { Pill("\(r.related.count) 个对话",.violet) }
                        Text(dateText(r.date)).captioned().monospacedDigit().frame(width:90)
                        Pill(r.advice.rawValue,r.advice.tint)
                        Text(sizeText(r.bytes)).monospacedDigit().fontWeight(.medium).frame(width:92,alignment:.trailing)
                        Image(systemName:"chevron.right").foregroundStyle(Color.quiet).font(.system(size:11))
                    }.padding(.horizontal,9).frame(height:66)
                }.help(r.reason + "\n" + shortPath(r.path))
                Color.line.frame(height:1)
            }
        }
    }
}

struct Thumbnail: View {
    let item: Resource
    @State var thumb: NSImage?
    var body: some View {
        ZStack {
            if let thumb {
                Image(nsImage:thumb).resizable().scaledToFill().frame(width:42,height:42).clipShape(RoundedRectangle(cornerRadius:8))
            } else { Mark(symbol:item.kind.icon,tint:item.kind.tint,size:42) }
        }.task(id:item.nodes.first?.modified) {
            guard item.kind == .image else { return }
            let path = item.path
            let image = await Task.detached(priority:.utility) {
                imagePreview(path, max:120)
            }.value
            if !Task.isCancelled { thumb = image.map { NSImage(cgImage:$0,size:.zero) } }
        }
    }
}
func imagePreview(_ path:String, max:Int) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath:path) as CFURL,nil),
          let image = CGImageSourceCreateThumbnailAtIndex(src,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:max,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true
          ] as CFDictionary) else { return nil }
    return image
}

struct FileLine: View {
    @ObservedObject var store: Store
    let node: Node
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:"doc").foregroundStyle(Color.quiet)
            Text(base(node.path)).lineLimit(1).truncationMode(.middle).help(shortPath(node.path))
            Spacer()
            Text(sizeText(node.allocated)).captioned().monospacedDigit()
            Button { store.reveal(node.path) } label:{ Image(systemName:"folder").foregroundStyle(Color.brand) }
                .buttonStyle(.plain).help("在访达中显示")
        }.frame(height:27)
    }
}
