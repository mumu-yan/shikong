import SwiftUI
import AppKit

struct ModalBody: View {
    @ObservedObject var store: Store
    var modal: Modal
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            switch modal {
            case .help: helpView
            case .info(let item): InfoView(store:store,item:item)
            case .confirm(let items): ConfirmView(store:store,items:items)
            case .result(let result):
                Text(result.moved > 0 ? "已移到废纸篓" : "未移动任何项目").heading()
                Text("成功 \(result.moved) 项，共 \(sizeText(result.bytes))。跳过 \(result.errors.count) 项。")
                if !result.errors.isEmpty { warningList(result.errors) }
                Note(message:"请先检查废纸篓中的内容，需要恢复时可在访达中选择「放回原处」。清空废纸篓后才会释放空间。")
                done
            case .warning:
                Text("扫描提示").heading()
                warningList(store.report.warnings)
                done
            }
        }.frame(width:530,alignment:.leading).padding(24).foregroundStyle(Color.ink).background(Color.white).tint(.brand)
    }
    func warningList(_ list: [String]) -> some View {
        ScrollView {
            VStack(alignment:.leading,spacing:8) {
                ForEach(list.indices,id:\.self) { i in Text(list[i]).font(.system(size:12)).textSelection(.enabled) }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxHeight:150)
    }
    var done: some View {
        HStack {
            Spacer()
            Button("完成") { store.modal = nil }.buttonStyle(ActionStyle(filled:true)).keyboardShortcut(.cancelAction)
        }
    }
    var helpView: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("设置与说明").heading()
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("分级实时监测").fontWeight(.medium)
                    Text("复用未变的记录，只解析追加内容。缓存和日志每 5 分钟合并更新。").captioned()
                    Text("关窗后继续监测，⌘Q 退出，下次启动重算。").captioned()
                    let counts = store.report.totals
                    Text("初扫后按文件计 · 复用 \(counts.reused) 次 · 增量 \(counts.appended) 次 · 整份解析 \(counts.whole) 次")
                        .captioned().monospacedDigit()
                }
                Spacer()
                Toggle("分级实时监测",isOn:$store.monitor).labelsHidden().toggleStyle(.switch)
            }.padding(14).panel(10,.panel)
            helpText("扫描范围","本机 ~/.codex，以及资源库中 Codex 的缓存、桌面日志与应用支持目录。收录未归档对话、已归档对话与子任务。云端未落盘的内容不在范围内。")
            helpText("素材归属","按目录中的对话 ID 和本地记录中的路径关联。可视化作品按整个目录展示。内嵌图片计入记录。项目文件仅统计项目内可定位的常见媒体和文档绝对路径。")
            helpText("判断依据","路径出现可能只是被提及。相对路径、编码内容、其他应用的引用等可能无法识别。多对话关联、最近 24 小时更新、来源不明的素材和原始附件受到保护。")
            helpText("隐私与清理","扫描在本机完成，不上传对话或保存正文。所有移除操作都需要确认。建议先另存重要素材，再检查废纸篓。")
            done
        }
    }
    func helpText(_ title:String,_ description:String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title).fontWeight(.semibold)
            Text(description).font(.system(size:13)).lineSpacing(3).foregroundStyle(Color.secondaryInk).fixedSize(horizontal:false,vertical:true)
        }
    }
}
struct InfoView: View {
    @ObservedObject var store: Store
    var item: Resource
    @State private var preview: NSImage?
    var body: some View {
        HStack {
            Mark(symbol:item.kind.icon,tint:item.kind.tint)
            Text(item.title).heading().lineLimit(1).truncationMode(.middle)
            Spacer()
            Pill(item.advice.rawValue,item.advice.tint)
        }
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                if let preview {
                    Image(nsImage:preview).resizable().scaledToFit().frame(maxWidth:.infinity).frame(height:166)
                        .background(Color.panel,in:RoundedRectangle(cornerRadius:10))
                }
                HStack {
                    Text(item.kind.rawValue)
                    Text("·")
                    Text(sizeText(item.bytes)).monospacedDigit().fontWeight(.medium)
                    if item.nodes.first?.folder == true { Text("·  \(item.fileCount) 个文件") }
                    Spacer()
                    Text(dateText(item.date)).captioned()
                }
                Text(shortPath(item.path)).font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                    .lineSpacing(3).foregroundStyle(Color.secondaryInk).fixedSize(horizontal:false,vertical:true)
                Note(message:item.reason,warning:item.advice == .review)
                if item.kind.needsQuit && store.running {
                    Note(message:"退出 ChatGPT 和 Codex 后才可清理这项缓存。",warning:true)
                }
                if !item.kind.cache {
                    Text("关联对话").fontWeight(.semibold)
                    if item.related.isEmpty { Text("没有匹配到本地对话").captioned() }
                    ForEach(item.related.sorted(),id:\.self) { id in
                        Button { store.show(id) } label:{
                            HStack {
                                Text(item.owner == id ? "所属" : "提及").captioned()
                                Text(store.names[id] ?? id).foregroundStyle(Color.brand).lineLimit(1)
                                Spacer()
                                Image(systemName:"chevron.right").font(.system(size:11))
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(store.names[id] == nil)
                    }
                }
                if item.kind == .visual {
                    Text("目录中的文件").fontWeight(.semibold)
                    LazyVStack(spacing:4) {
                        ForEach(item.files,id:\.path) { n in FileLine(store:store,node:n) }
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,2)
        }.frame(height:item.kind == .visual || item.kind == .image ? 368 : 235)
        .task {
            if item.kind == .image || item.kind == .project {
                let path = item.path
                if ["jpg","jpeg","png","webp","gif","heic","avif","bmp"].contains((path as NSString).pathExtension.lowercased()) {
                    let cg = await Task.detached(priority:.utility) { imagePreview(path,max:950) }.value
                    preview = cg.map { NSImage(cgImage:$0,size:.zero) }
                }
            }
        }
        HStack {
            Button { store.reveal(item.path) } label:{ Label("在访达中显示",systemImage:"folder") }.buttonStyle(ActionStyle())
            Spacer()
            Button("关闭") { store.modal = nil }.buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
            if item.advice != .keep {
                Button("移到废纸篓…") { store.modal = .confirm([item]) }
                    .buttonStyle(ActionStyle(filled:true)).disabled(store.busy || !item.allowed(running:store.running))
            }
        }
    }
}
struct ConfirmView: View {
    @ObservedObject var store: Store
    let items: [Resource]
    @State private var backedUp = false
    var sensitive: Bool { items.contains { $0.advice == .review } }
    var blocked: Bool { items.contains { !$0.allowed(running:store.running) } }
    var body: some View {
        Text("将 \(items.count) 项移到废纸篓？").heading()
        Text("合计 \(sizeText(items.sum))。执行前会再次核对文件和对话引用，状态变化的项目会跳过。")
            .lineSpacing(3).fixedSize(horizontal:false,vertical:true)
        ScrollView {
            LazyVStack(alignment:.leading,spacing:12) {
                ForEach(items) { r in
                    VStack(alignment:.leading,spacing:4) {
                        HStack {
                            Text(r.title).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text(sizeText(r.bytes)).fontWeight(.medium)
                        }
                        Text(shortPath(r.path)).font(.system(size:11,design:.monospaced)).foregroundStyle(Color.secondaryInk).textSelection(.enabled)
                        if r.nodes.first?.folder == true { Text("包括目录内全部 \(r.fileCount) 个文件").captioned() }
                    }
                }
            }.padding(12)
        }.frame(height:items.count > 2 ? 208 : 136).panel(9,.panel)
        if sensitive {
            Toggle("我已核对素材，了解移除后原对话的图片或作品可能无法打开。",isOn:$backedUp)
                .toggleStyle(.checkbox)
        }
        if blocked { Note(message:"部分项目已锁定，请取消后重新选择。",warning:true) }
        HStack {
            Text("不会自动清空废纸篓").captioned()
            Spacer()
            Button("取消") { store.modal = nil }.buttonStyle(ActionStyle()).keyboardShortcut(.cancelAction)
            Button("确认移到废纸篓") {
                store.modal = nil
                store.scan(items)
            }.buttonStyle(ActionStyle(filled:true,color:Color(rgb:0xD44242)))
                .disabled(store.busy || items.isEmpty || blocked || (sensitive && !backedUp))
        }
    }
}
