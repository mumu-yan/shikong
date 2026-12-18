import SwiftUI
import AppKit

struct RootView: View {
    @ObservedObject var store: Store
    var body: some View {
        HStack(spacing:0) {
            Sidebar(store:store).frame(width:208)
            Color.line.frame(width:1).ignoresSafeArea()
            VStack(spacing:0) {
                Header(store:store)
                if store.ready {
                    if !store.report.warnings.isEmpty {
                        Button { store.modal = .warning } label:{
                            Note(message:"本次扫描有 \(store.report.warnings.count) 项提示，点击查看详情",warning:true)
                        }.buttonStyle(.plain).padding(.horizontal,30).padding(.bottom,12)
                    }
                    if let thread = store.thread {
                        ThreadView(store:store,thread:thread).id(thread.id)
                    } else {
                        switch store.page {
                        case .overview: Overview(store:store)
                        case .threads: Threads(store:store)
                        case .materials: LibraryView(store:store)
                        case .cleanup: Cleanup(store:store)
                        case .details: Breakdown(store:store)
                        }
                    }
                } else {
                    Spacer()
                    VStack(spacing:16) {
                        Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:82,height:82)
                        Text("正在整理本机对话与素材").heading()
                        ProgressView(value:store.progress).frame(width:240).tint(.brand)
                        Text("只读分析路径引用，文件留在这台 Mac 上").captioned()
                    }
                    Spacer()
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top).background(Color.white)
        }.frame(minWidth:1010,minHeight:650)
        .foregroundStyle(Color.ink).tint(.brand)
        .sheet(item:$store.modal) { modal in ModalBody(store:store,modal:modal).preferredColorScheme(.light) }
        .overlay {
            if store.moving {
                ZStack {
                    Color.white.opacity(0.65)
                    HStack(spacing:12) { ProgressView().controlSize(.small); Text("正在复核所选项目…") }.padding(22).panel()
                }
            }
        }
        .preferredColorScheme(.light)
    }
}
struct Sidebar: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:9) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:47,height:47)
                VStack(alignment:.leading,spacing:2) {
                    Text("拾空").font(.system(size:21,weight:.bold))
                    Text("Codex 空间管家").font(.system(size:11,weight:.medium)).foregroundStyle(Color.quiet)
                }
            }.padding(.leading,18).padding(.top,15).padding(.bottom,30)
            VStack(spacing:6) {
                ForEach(Page.allCases) { p in
                    if p == .details { Color.line.frame(height:1).padding(.horizontal,10).padding(.vertical,10) }
                    NavButton(store:store,p:p)
                }
            }.padding(.horizontal,13)
            Spacer()
            if store.ready && store.report.totalDisk > 0 {
                let r = store.report
                let used = 1 - Double(r.freeDisk)/Double(r.totalDisk)
                VStack(alignment:.leading,spacing:10) {
                    HStack(spacing:7) {
                        Image(systemName:"internaldrive").foregroundStyle(Color.secondaryInk)
                        Text("本机磁盘").fontWeight(.medium)
                        Spacer()
                        Text(String(format:"%.0f%%",used*100)).foregroundStyle(Color.secondaryInk).monospacedDigit()
                    }
                    GeometryReader { g in
                        Capsule().fill(Color(rgb:0xDEE4EF))
                            .overlay(alignment:.leading) { Capsule().fill(used > 0.9 ? Color.amber : .brand).frame(width:g.size.width * used) }
                    }.frame(height:6)
                    Text("\(sizeText(r.freeDisk)) 可用 / \(sizeText(r.totalDisk))").font(.system(size:11)).foregroundStyle(Color.secondaryInk)
                }.font(.system(size:12)).padding(.horizontal,23).padding(.bottom,22)
            }
            Color.line.frame(height:1).padding(.horizontal,20)
            Button { store.modal = .help } label:{
                HStack(spacing:10) { Image(systemName:"gearshape").font(.system(size:15)); Text("设置与说明"); Spacer() }
                    .padding(.vertical,19).padding(.horizontal,23).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Color.secondaryInk)
        }.frame(maxHeight:.infinity,alignment:.top).background(Color.panel.ignoresSafeArea())
    }
}
struct NavButton: View {
    @ObservedObject var store: Store
    let p: Page
    @State private var hover = false
    var active: Bool { store.page == p }
    var body: some View {
        Button { store.go(p) } label:{
            HStack(spacing:11) {
                Image(systemName:p.symbol).font(.system(size:16,weight:.medium)).frame(width:20)
                Text(p.rawValue).font(.system(size:14,weight:active ? .semibold : .medium))
                Spacer()
                if p == .threads && store.ready { Text("\(store.report.conversations.count)").font(.system(size:12,weight:.medium)) }
                if p == .cleanup && store.report.clear > 0 { Circle().fill(Color.aqua).frame(width:7,height:7) }
            }.foregroundStyle(active ? Color.brand : Color.secondaryInk).padding(.horizontal,13).frame(height:40)
                .background(active ? Color.active : (hover ? Color.black.opacity(0.035) : .clear),in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}
struct Header: View {
    @ObservedObject var store: Store
    var body: some View {
        HStack(spacing:12) {
            if store.thread != nil {
                Button { store.focus = nil } label:{ Label("返回",systemImage:"chevron.left") }.buttonStyle(ActionStyle())
            }
            Text(store.thread == nil ? store.page.rawValue : "对话详情").font(.system(size:24,weight:.bold))
            Spacer()
            if store.scanning && !store.updating {
                ProgressView().controlSize(.small)
                Text("扫描中").captioned()
            } else {
                HStack(spacing:6) {
                    Circle().fill(!store.monitor ? Color.quiet : (store.monitorHealthy ? .aqua : .amber)).frame(width:7,height:7)
                    Text((!store.monitor ? "已暂停监测" : (store.monitorHealthy ? "增量监测中" : "监听受限")) + "  ·  " + clockStyle.string(from:store.report.scannedAt))
                        .captioned().monospacedDigit()
                }.help(store.monitorHealthy ? "上次统计时间。对话与素材实时更新，缓存与日志每 5 分钟合并更新。" : "部分系统文件通知不可用，请手动重新扫描或重启拾空。")
            }
            Button { store.scan() } label:{ Label("重新扫描",systemImage:"arrow.clockwise") }
                .buttonStyle(ActionStyle()).disabled(store.busy).keyboardShortcut("r",modifiers:.command)
        }.padding(.horizontal,30).padding(.top,20).padding(.bottom,22)
    }
}
struct Overview: View {
    @ObservedObject var store: Store
    var r: Report { store.report }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:16) {
                    HStack(spacing:22) {
                        Donut(report:r).frame(width:158,height:158)
                        VStack(spacing:15) {
                            ForEach(Group.allCases,id:\.rawValue) { g in
                                HStack(spacing:8) {
                                    Circle().fill(g.color).frame(width:9,height:9)
                                    Text(g.name).foregroundStyle(Color.secondaryInk)
                                    Spacer(minLength:6)
                                    Text(sizeText(r.size(g))).fontWeight(.semibold).monospacedDigit()
                                }.font(.system(size:13))
                            }
                        }.frame(maxWidth:310)
                    }.padding(.horizontal,22).frame(maxWidth:.infinity).frame(height:210).panel()
                    VStack(alignment:.leading,spacing:0) {
                        HStack {
                            Text("可清理空间").font(.system(size:14,weight:.semibold))
                            Spacer()
                            Image(systemName:"sparkles").font(.system(size:23,weight:.medium)).foregroundStyle(Color.brand)
                        }
                        Spacer()
                        Text(sizeText(r.clear)).font(.system(size:34,weight:.bold,design:.rounded)).monospacedDigit()
                        Text("缓存与旧日志，共 \(r.resources.filter { $0.advice == .clear }.count) 项")
                            .foregroundStyle(Color.secondaryInk).font(.system(size:12)).padding(.top,5)
                        Spacer()
                        Button { store.go(.cleanup) } label:{
                            HStack(spacing:20) { Text("查看清理建议"); Image(systemName:"arrow.right") }
                        }.buttonStyle(ActionStyle(filled:true))
                    }.padding(22).frame(width:250,height:210)
                        .background(LinearGradient(colors:[Color(rgb:0xF1F6FF),Color(rgb:0xE8EFFF)],startPoint:.topLeading,endPoint:.bottomTrailing),
                                    in:RoundedRectangle(cornerRadius:14))
                        .overlay(RoundedRectangle(cornerRadius:14).stroke(Color(rgb:0xD9E5FF)))
                }.padding(.top,1)
                HStack(alignment:.firstTextBaseline,spacing:10) {
                    Text("占用最多的对话").heading()
                    Text("共 \(r.conversations.count) 个，已归档 \(r.conversations.filter(\.archived).count) 个").captioned()
                    Spacer()
                    Button { store.go(.threads) } label:{
                        HStack(spacing:5) { Text("查看全部"); Image(systemName:"arrow.right").font(.system(size:11,weight:.medium)) }
                    }.buttonStyle(.plain).foregroundStyle(Color.brand)
                }.padding(.top,26).padding(.bottom,14)
                ThreadTable(store:store,rows:Array(r.conversations.prefix(5)))
                Text("对话占用包含本地记录与归属素材。项目文件和共享索引单独统计。")
                    .captioned().padding(.top,13)
            }.padding(.horizontal,30).padding(.bottom,22)
        }
    }
}
struct Donut: View {
    let report: Report
    var body: some View {
        ZStack {
            Canvas { context,size in
                let width = 16.0
                var pos = -90.0
                for g in Group.allCases {
                    let part = Double(report.size(g)) / Double(max(1,report.total)) * 360
                    let inset = min(part * 0.20,1.15)
                    var path = Path()
                    path.addArc(center:CGPoint(x:size.width/2,y:size.height/2),radius:(min(size.width,size.height) - width)/2,
                                startAngle:.degrees(pos+inset),endAngle:.degrees(pos+part-inset),clockwise:false)
                    context.stroke(path,with:.color(g.color),lineWidth:width)
                    pos += part
                }
            }
            VStack(spacing:4) {
                Text(sizeText(report.total)).font(.system(size:24,weight:.bold,design:.rounded)).minimumScaleFactor(0.7).lineLimit(1)
                Text("Codex 占用").captioned()
            }.frame(width:118)
        }.accessibilityElement(children:.combine)
    }
}
