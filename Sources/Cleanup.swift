import SwiftUI

struct Cleanup: View {
    @ObservedObject var store: Store
    var filter: Int { store.cleanupFilter }
    var rows: [Resource] { store.report.resources.filter { $0.advice == (filter == 0 ? .clear : .review) } }
    private func selection(_ id: String) -> Binding<Bool> {
        Binding(get:{ store.selected.contains(id) },set:{ checked in
            if checked { store.selected.insert(id) } else { store.selected.remove(id) }
        })
    }
    var body: some View {
        let candidates = rows
        let available = candidates.filter { $0.allowed(running:store.running) }
        let locked = candidates.count - available.count
        let picks = store.picks
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Tabs(options:["缓存与旧日志","需确认的素材"],current:$store.cleanupFilter)
                Spacer()
                if filter == 0 {
                    Text("缓存与日志更新于 " + clockStyle.string(from:store.report.supportAt)).captioned()
                        .help("每 5 分钟合并一次变更，也可按 ⌘R 立即重新扫描。")
                }
                Text("\(candidates.count) 项  ·  \(sizeText(candidates.sum))").captioned()
            }
            if filter == 0 {
                if store.running {
                    Note(message:"检测到 ChatGPT 或 Codex 正在运行。请用 ⌘Q 退出相关应用并结束 Codex 命令行会话，缓存会自动解锁。旧日志可以单独处理。",warning:true)
                } else {
                    Note(message:"缓存会按需重新生成。旧日志用于排查问题，清理后将失去这些历史诊断信息。")
                }
            } else {
                Note(message:"这些素材可能是唯一副本。仅检查本地路径引用，无法验证外部使用情况。请逐项打开检查，确认已另存后再移除。",warning:true)
            }
            // Drive the native mixed-state checkbox from the same bindings as the visible rows.
            // A later scan can add candidates without silently selecting them.
            HStack(spacing:12) {
                let label = filter == 0 ? "全选可清理项" : "全选本页素材"
                if available.isEmpty {
                    Toggle(label,isOn:.constant(false)).disabled(true)
                } else {
                    Toggle(label,sources:available.map { selection($0.id) },isOn:\.self)
                        .help("仅选择当前分类中未锁定的项目，再点一次取消全选。")
                }
                Spacer()
                if locked > 0 {
                    Label("\(locked) 项已锁定",systemImage:"lock").captioned()
                }
                Text("可选 \(available.count) 项  ·  \(sizeText(available.sum))").captioned().monospacedDigit()
            }.toggleStyle(.checkbox).font(.system(size:13,weight:.medium))
                .padding(.horizontal,8).frame(height:34)
                .background(Color.panel,in:RoundedRectangle(cornerRadius:8))
            ScrollView {
                LazyVStack(spacing:0) {
                    if candidates.isEmpty { Blank(message:"没有符合条件的项目") }
                    ForEach(candidates) { item in
                        let enabled = item.allowed(running:store.running)
                        HStack(spacing:12) {
                            if !enabled {
                                Image(systemName:"lock").foregroundStyle(Color.quiet).frame(width:19)
                            } else {
                                Toggle("",isOn:selection(item.id)).labelsHidden().toggleStyle(.checkbox).frame(width:19)
                                    .accessibilityLabel("选择" + item.title)
                            }
                            RowButton(action:{ store.modal = .info(item) }) {
                                HStack(spacing:12) {
                                    Thumbnail(item:item)
                                    VStack(alignment:.leading,spacing:6) {
                                        Text(item.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                        let name = store.names[item.owner ?? ""] ?? item.kind.rawValue
                                        Text(item.kind.cache ? item.reason : name + "  ·  " + dateText(item.date))
                                            .lineLimit(1).captioned()
                                    }.frame(maxWidth:.infinity,alignment:.leading)
                                    Pill(enabled ? item.advice.rawValue : "退出后可清理",enabled ? item.advice.tint : .secondaryInk)
                                    Text(sizeText(item.bytes)).fontWeight(.semibold).monospacedDigit().frame(width:90,alignment:.trailing)
                                    Image(systemName:"chevron.right").foregroundStyle(Color.quiet).font(.system(size:11))
                                }.frame(height:71)
                            }.help("查看范围与具体路径")
                        }.padding(.horizontal,6)
                        Color.line.frame(height:1)
                    }
                }
            }.id(filter)
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:4) {
                    Text("已选 \(picks.count) 项  ·  \(sizeText(picks.sum))").fontWeight(.semibold).monospacedDigit()
                    Text("只移到废纸篓，清空后才会释放空间。").captioned()
                }
                Spacer()
                if !picks.isEmpty {
                    Button("取消选择") { store.selected.removeAll() }.buttonStyle(.plain).foregroundStyle(Color.secondaryInk)
                }
                Button { store.modal = .confirm(picks) } label:{ Label("移到废纸篓…",systemImage:"trash") }
                    .buttonStyle(ActionStyle(filled:true)).disabled(store.busy || picks.isEmpty || picks.contains { !$0.allowed(running:store.running) })
            }.padding(16).panel(12,.panel)
        }.padding(.horizontal,30).padding(.bottom,20).onChange(of:filter) { _,_ in store.selected.removeAll() }
    }
}

struct Breakdown: View {
    @ObservedObject var store: Store
    var body: some View {
        let r = store.report
        ScrollView {
            VStack(alignment:.leading,spacing:17) {
                HStack {
                    Text("本机合计").heading()
                    Text(sizeText(r.total)).font(.system(size:18,weight:.bold,design:.rounded)).foregroundStyle(Color.brand)
                    Spacer()
                    Text("\(r.records) 份对话记录，含 \(r.compressed) 份压缩记录").captioned()
                }
                Note(message:"按文件分配的磁盘空间汇总，硬链接只计算一次。系统快照、克隆文件和缓存重建会影响实际释放量。对话记录、数据库、工作树和应用数据仅供查看。")
                ForEach(Group.allCases,id:\.rawValue) { g in
                    VStack(spacing:0) {
                        HStack(spacing:9) {
                            Circle().fill(g.color).frame(width:9,height:9)
                            Text(g.name).fontWeight(.semibold)
                            Spacer()
                            Text(sizeText(r.size(g))).fontWeight(.semibold).monospacedDigit()
                        }.padding(.horizontal,16).frame(height:38).background(Color.panel)
                        ForEach(r.sections.filter { $0.group == g }) { s in
                            Color.line.frame(height:1)
                            HStack(spacing:14) {
                                Text(s.title).frame(width:130,alignment:.leading)
                                Text(shortPath(s.path)).lineLimit(1).truncationMode(.middle).captioned().textSelection(.enabled)
                                Spacer()
                                Text(sizeText(s.bytes)).monospacedDigit()
                                Button { store.reveal(s.path) } label:{ Image(systemName:"folder").foregroundStyle(Color.brand) }
                                    .buttonStyle(.plain).help("在访达中显示")
                            }.padding(.horizontal,16).frame(height:41)
                        }
                    }.clipShape(RoundedRectangle(cornerRadius:12)).panel(12)
                }
            }.padding(.horizontal,30).padding(.bottom,24)
        }
    }
}
