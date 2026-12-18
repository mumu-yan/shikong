import AppKit
import SwiftUI

@main final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let store = Store()
    private var unloaded = false
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named:.aqua)
        menu()
        let size = NSSize(width:1140,height:770)
        window = NSWindow(contentRect:NSRect(origin:.zero,size:size),
                          styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                          backing:.buffered,defer:false)
        window.title = "拾空 · Codex 空间管家"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = .white
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView:RootView(store:store))
        window.setContentSize(size)
        window.minSize = NSSize(width:1010,height:680)
        window.center()
        window.setFrameAutosaveName("SpaceMain")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        store.start()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        restoreView()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        return true
    }
    // Hold the model, watches and selections, not a full offscreen SwiftUI tree.
    // Keep sheets and thread detail views alive to preserve in-progress input.
    private func unloadView() {
        store.setBackground(true)
        guard !unloaded, store.modal == nil, store.focus == nil, !store.moving,
              let view = window.contentView else { return }
        unloaded = true
        window.contentView = NSView(frame:view.frame)
    }
    private func restoreView() {
        store.setBackground(false)
        guard unloaded else { return }
        unloaded = false
        window.contentView = NSHostingView(rootView:RootView(store:store))
    }
    func windowDidMiniaturize(_ notification:Notification) { unloadView() }
    func windowDidDeminiaturize(_ notification:Notification) { restoreView() }
    func windowWillClose(_ notification:Notification) { unloadView() }
    func applicationDidHide(_ notification:Notification) { unloadView() }
    func applicationWillUnhide(_ notification:Notification) {
        if !window.isMiniaturized && window.isVisible { restoreView() }
    }
    func windowDidBecomeKey(_ notification:Notification) {
        if !window.isMiniaturized { restoreView() }
        store.updateStatusChecks()
    }
    func windowDidResignKey(_ notification:Notification) { store.suspendStatusChecks() }
    func applicationDidBecomeActive(_ notification: Notification) { store.updateStatusChecks() }
    func applicationDidResignActive(_ notification: Notification) { store.suspendStatusChecks() }
    func applicationWillTerminate(_ notification: Notification) { store.stop() }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        store.moving ? .terminateCancel : .terminateNow
    }
    @objc func settings() {
        if window.isMiniaturized || !window.isVisible || unloaded {
            _ = applicationShouldHandleReopen(NSApp,hasVisibleWindows:false)
        }
        if store.modal == nil && !store.moving { store.modal = .help }
    }
    func menu() {
        let root = NSMenu()
        func submenu(_ title:String) -> NSMenu {
            let item = NSMenuItem()
            let menu = NSMenu(title:title)
            root.addItem(item)
            item.submenu = menu
            return menu
        }
        let app = submenu("拾空")
        app.addItem(withTitle:"关于拾空",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(withTitle:"设置与说明…",action:#selector(settings),keyEquivalent:",").target = self
        app.addItem(.separator())
        app.addItem(withTitle:"隐藏拾空",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"退出拾空",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = submenu("编辑")
        for (label,name,key) in [("撤销","undo:","z"),("重做","redo:","Z"),("剪切","cut:","x"),("拷贝","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            edit.addItem(withTitle:label,action:Selector(name),keyEquivalent:key)
        }
        let w = submenu("窗口")
        w.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        w.addItem(withTitle:"缩放",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        w.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        NSApp.mainMenu = root
    }
}
