import SwiftUI
import AppKit

// Test-only render harness. Redact thread titles, paths and previews before capture.
@main final class Render:NSObject, NSApplicationDelegate {
    let store = Store()
    var window: NSWindow!
    static func main() {
        let app = NSApplication.shared
        let delegate = Render()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ note:Notification) {
        NSApp.appearance = NSAppearance(named:.aqua)
        NSApp.applicationIconImage = NSImage(contentsOfFile:".build/AppIcon.iconset/icon_128x128.png")
        var result = ScanEngine().scan()
        let titles = ["设计移动端数据看板","整理课程资料与插图","制作产品演示视频","开发工作台组件","生成宣传页配图"]
        for i in result.conversations.indices {
            result.conversations[i].name = titles[i % titles.count]
            result.conversations[i].cwd = "/Demo/Design Studio"
        }
        store.names=result.names
        store.report=result
        store.ready=true
        let size = NSSize(width:1140,height:770)
        window = NSWindow(contentRect:NSRect(origin:.zero,size:size),
                          styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                          backing:.buffered,defer:false)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .white
        window.contentView = NSHostingView(rootView:RootView(store:store))
        window.setContentSize(size)
        window.setFrameOrigin(NSPoint(x:-4000,y:-4000))
        window.orderBack(nil)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.7) { self.capture(0) }
    }
    func capture(_ index:Int) {
        let view = window.contentView!
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:".build/sample\(index).png"))
        print("render",index,view.bounds)
        switch index {
        case 0: store.go(.cleanup)
        case 1: store.go(.details)
        case 2:
            window.setContentSize(NSSize(width:1010,height:680))
            store.go(.threads)
        case 3:
            store.show(store.report.conversations[0].id)
        case 4: store.go(.overview)
        default: NSApp.terminate(nil); return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45) { self.capture(index + 1) }
    }
}
