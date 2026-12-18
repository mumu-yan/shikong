import AppKit

func rgba(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat(hex>>16&255)/255,green:CGFloat(hex>>8&255)/255,blue:CGFloat(hex&255)/255,alpha:a)
}
func icon(_ size:Int) -> Data {
    let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let graphics = NSGraphicsContext(bitmapImageRep:image)!
    NSGraphicsContext.current = graphics
    let s = CGFloat(size)/1024
    graphics.cgContext.scaleBy(x:s,y:s)
    let tile = NSBezierPath(roundedRect:NSRect(x:95,y:95,width:834,height:834),xRadius:194,yRadius:194)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius=27*s
    shadow.shadowOffset=NSSize(width:0,height:-12*s)
    shadow.shadowColor=rgba(0x13224a,0.31)
    shadow.set()
    rgba(0x345FE5).setFill(); tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors:[rgba(0x53afff),rgba(0x3b6df8),rgba(0x2948d6)])!.draw(in:tile,angle:-62)
    tile.lineWidth=5
    rgba(0xffffff,0.27).setStroke(); tile.stroke()
    func layer(_ center: CGFloat,_ top:Int,_ bottom:Int) {
        let p = NSBezierPath()
        p.move(to:NSPoint(x:467,y:center+136))
        p.curve(to:NSPoint(x:557,y:center+136),controlPoint1:NSPoint(x:495,y:center+150),controlPoint2:NSPoint(x:529,y:center+150))
        p.line(to:NSPoint(x:778,y:center+36))
        p.curve(to:NSPoint(x:778,y:center-36),controlPoint1:NSPoint(x:817,y:center+17),controlPoint2:NSPoint(x:817,y:center-17))
        p.line(to:NSPoint(x:557,y:center-136))
        p.curve(to:NSPoint(x:467,y:center-136),controlPoint1:NSPoint(x:529,y:center-150),controlPoint2:NSPoint(x:495,y:center-150))
        p.line(to:NSPoint(x:246,y:center-36))
        p.curve(to:NSPoint(x:246,y:center+36),controlPoint1:NSPoint(x:207,y:center-17),controlPoint2:NSPoint(x:207,y:center+17))
        p.close()
        NSGraphicsContext.saveGraphicsState()
        let cast = NSShadow()
        cast.shadowBlurRadius = 24*s
        cast.shadowOffset = NSSize(width:0,height:-15*s)
        cast.shadowColor = rgba(0x042569,0.36); cast.set()
        rgba(bottom).setFill(); p.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting:rgba(bottom),ending:rgba(top))!.draw(in:p,angle:82)
    }
    layer(375,0x59c6ff,0x5b99fb)
    layer(510,0xaff8ff,0x75e8e1)
    layer(645,0xffffff,0xe4f3ff)
    let star = NSBezierPath()
    star.move(to:NSPoint(x:512,y:737))
    for i in 0..<4 {
        let a = CGFloat(i)*CGFloat.pi/2
        func point(_ x:CGFloat, _ y:CGFloat) -> NSPoint {
            NSPoint(x:512 + (cos(a)*x + sin(a)*y)*1.35, y:645 + cos(a)*y-sin(a)*x)
        }
        star.curve(to:point(92,0),controlPoint1:point(14,25),controlPoint2:point(25,14))
    }
    rgba(0x3D76F4).setFill(); star.fill()
    NSGraphicsContext.restoreGraphicsState()
    return image.representation(using:.png,properties:[:])!
}
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let name = ".build/AppIcon.iconset/icon_\(size)x\(size)" + (scale==1 ? "" : "@2x") + ".png"
        try icon(size*scale).write(to:URL(fileURLWithPath:name))
    }
}
