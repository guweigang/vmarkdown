import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let logo = NSImage(contentsOfFile: "assets/markdocx.png")!
for (name, label, tint) in [("MarkdownDocument","MD",0x255AA7),("MDXDocument","MDX",0x7542AA),("MDocXDocument","MDOCX",0x314483)] {
    let dir = root.appendingPathComponent(name + ".iconset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for pt in [16,32,128,256,512] {
        for density in 1...2 {
            let n = pt * density
            let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            NSGraphicsContext.saveGraphicsState()
            let g = NSGraphicsContext(bitmapImageRep:rep)!
            NSGraphicsContext.current = g
            g.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
            let paper = NSBezierPath()
            paper.move(to:NSPoint(x:128,y:112))
            paper.curve(to:NSPoint(x:214,y:26),controlPoint1:NSPoint(x:128,y:56),controlPoint2:NSPoint(x:158,y:26))
            paper.line(to:NSPoint(x:810,y:26))
            paper.curve(to:NSPoint(x:896,y:112),controlPoint1:NSPoint(x:866,y:26),controlPoint2:NSPoint(x:896,y:56))
            paper.line(to:NSPoint(x:896,y:756))
            paper.line(to:NSPoint(x:654,y:998))
            paper.line(to:NSPoint(x:214,y:998))
            paper.curve(to:NSPoint(x:128,y:912),controlPoint1:NSPoint(x:158,y:998),controlPoint2:NSPoint(x:128,y:968))
            paper.close()
            NSGradient(starting:.white,ending:NSColor(white:0.92,alpha:1))!.draw(in:paper,angle:-90)
            NSColor(white:0.65,alpha:1).setStroke()
            paper.lineWidth = n <= 32 ? 22 : 5
            paper.stroke()
            let fold = NSBezierPath()
            fold.move(to:NSPoint(x:654,y:998))
            fold.line(to:NSPoint(x:654,y:824))
            fold.curve(to:NSPoint(x:722,y:756),controlPoint1:NSPoint(x:654,y:775),controlPoint2:NSPoint(x:674,y:756))
            fold.line(to:NSPoint(x:896,y:756))
            fold.close()
            NSColor(white:0.8,alpha:1).setFill()
            fold.fill()
            g.imageInterpolation = .high
            logo.draw(in:NSRect(x:212,y:215,width:600,height:600))
            let color = NSColor(srgbRed:CGFloat(tint >> 16)/255,green:CGFloat((tint >> 8)&255)/255,blue:CGFloat(tint&255)/255,alpha:1)
            let font = NSFont.systemFont(ofSize:label.count>3 ? 143 : 172, weight:.bold)
            let text = NSAttributedString(string:label,attributes:[.font:font,.foregroundColor:color])
            text.draw(at:NSPoint(x:(1024-text.size().width)/2,y:165-text.size().height/2))
            NSGraphicsContext.restoreGraphicsState()
            let suffix = density == 2 ? "@2x" : ""
            try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("icon_\(pt)x\(pt)\(suffix).png"))
        }
    }
}
