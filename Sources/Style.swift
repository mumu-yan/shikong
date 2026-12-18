import SwiftUI
import AppKit

extension Color {
    init(rgb: Int) { self.init(red:Double(rgb >> 16 & 255)/255,green:Double(rgb >> 8 & 255)/255,blue:Double(rgb & 255)/255) }
    static let ink = Color(rgb:0x192337)
    static let secondaryInk = Color(rgb:0x5C6980)
    static let quiet = Color(rgb:0x748096)
    static let brand = Color(rgb:0x345FE5)
    static let aqua = Color(rgb:0x10AB98)
    static let violet = Color(rgb:0x936FEE)
    static let amber = Color(rgb:0xB86B10)
    static let line = Color(rgb:0xE4E9F1)
    static let panel = Color(rgb:0xF5F7FB)
    static let active = Color(rgb:0xE5ECFF)
}
extension Group {
    var color: Color { [.brand,.violet,.aqua,Color(rgb:0xAAB9CF)][rawValue] }
}
extension Kind {
    var tint: Color {
        switch self {
        case .project,.code: .brand
        case .visual,.catalog: .violet
        case .image,.web: .aqua
        case .attached,.log: .amber
        }
    }
}
extension Advice {
    var tint: Color {
        switch self {
        case .keep: .secondaryInk
        case .review: .amber
        case .clear: Color(rgb:0x008674)
        }
    }
}
let dayStyle: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy.MM.dd"
    return f
}()
let clockStyle: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    return f
}()
func dateText(_ date: Date) -> String {
    date == .distantPast ? "未知日期" : dayStyle.string(from:date)
}

struct Panel: ViewModifier {
    var radius: CGFloat
    var fill: Color
    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius:radius,style:.continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).stroke(Color.line,lineWidth:1))
    }
}
extension View {
    func panel(_ radius: CGFloat = 14, _ fill: Color = .white) -> some View { modifier(Panel(radius:radius,fill:fill)) }
    func heading() -> some View { font(.system(size:17,weight:.semibold)).foregroundStyle(Color.ink) }
    func captioned() -> some View { font(.system(size:12)).foregroundStyle(Color.quiet) }
}
struct Pill: View {
    let text: String
    var color: Color = .secondaryInk
    init(_ text:String, _ color:Color = .secondaryInk) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.system(size:11,weight:.medium)).lineLimit(1).fixedSize()
            .padding(.horizontal,8).padding(.vertical,4)
            .background(color.opacity(0.09),in:RoundedRectangle(cornerRadius:6)).foregroundStyle(color)
    }
}
struct ActionStyle: ButtonStyle {
    var filled = false
    var color: Color = .brand
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.medium)).lineLimit(1).fixedSize()
            .padding(.horizontal,14).frame(height:34)
            .foregroundStyle(filled ? .white : Color.ink)
            .background(filled ? color : .white,in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(filled ? Color.clear : Color.line,lineWidth:1))
            .opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.45)
    }
}
struct Mark: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 36
    var body: some View {
        Image(systemName:symbol).font(.system(size:size * 0.45,weight:.medium)).foregroundStyle(tint)
            .frame(width:size,height:size).background(tint.opacity(0.10),in:RoundedRectangle(cornerRadius:size * 0.27))
    }
}
struct RowButton<LabelView: View>: View {
    var action: () -> Void
    @ViewBuilder var label: () -> LabelView
    @State private var hover = false
    var body: some View {
        Button(action:action) {
            label().contentShape(Rectangle())
        }.buttonStyle(.plain).background(hover ? Color.brand.opacity(0.045) : .clear)
            .onHover { hover = $0 }
    }
}
struct FindField: View {
    @Binding var query: String
    let prompt: String
    var body: some View {
        HStack(spacing:8) {
            Image(systemName:"magnifyingglass").foregroundStyle(Color.quiet)
            TextField(prompt,text:$query).textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label:{ Image(systemName:"xmark.circle.fill").foregroundStyle(Color.quiet) }.buttonStyle(.plain)
            }
        }.padding(.horizontal,11).frame(height:34).panel(8,.panel)
    }
}
struct Tabs: View {
    let options: [String]
    @Binding var current: Int
    var body: some View {
        HStack(spacing:1) {
            ForEach(options.indices,id:\.self) { idx in
                Button { current = idx } label:{
                    Text(options[idx]).font(.system(size:12,weight: current == idx ? .semibold : .regular))
                        .foregroundStyle(current == idx ? Color.brand : Color.secondaryInk)
                        .padding(.horizontal,12).frame(height:28)
                        .background(current == idx ? Color.white : .clear,in:RoundedRectangle(cornerRadius:6))
                        .shadow(color:.black.opacity(current == idx ? 0.06 : 0),radius:2,y:1)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).fixedSize()
            }
        }.padding(3).background(Color(rgb:0xEFF2F7),in:RoundedRectangle(cornerRadius:9))
    }
}
struct Blank: View {
    let message: String
    var body: some View {
        VStack(spacing:12) {
            Image(systemName:"tray").font(.system(size:30)).foregroundStyle(Color.quiet)
            Text(message).foregroundStyle(Color.secondaryInk)
        }.frame(maxWidth:.infinity).padding(.vertical,56)
    }
}
struct Note: View {
    let message: String
    var warning = false
    var body: some View {
        HStack(alignment:.top,spacing:8) {
            Image(systemName:warning ? "exclamationmark.circle" : "info.circle").padding(.top,1)
            Text(message).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
        }.font(.system(size:12)).lineSpacing(3).padding(12)
            .foregroundStyle(warning ? Color.amber : .secondaryInk)
            .background(warning ? Color.amber.opacity(0.075) : .panel,in:RoundedRectangle(cornerRadius:9))
    }
}
