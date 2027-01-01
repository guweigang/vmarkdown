import AppKit
import SwiftUI
import Charts

// No labels, source addresses or document contents enter this bridge.
// The host owns typography and records the original Unicode for PDF export.
private struct Plot: Decodable, View {
    let kind: String
    let values: [Double]
    let xs: [Double]
    let colors: [Int]
    private func color(_ i: Int) -> Color {
        let rgb = colors[i % colors.count]
        return Color(.sRGB, red: Double(rgb >> 16 & 255)/255,
                     green: Double(rgb >> 8 & 255)/255, blue: Double(rgb & 255)/255)
    }
    private var symbolArea: CGFloat {
        let n = paired ? values.count / 2 : values.count
        return n > 80 ? 0 : (n > 32 ? 8 : (n > 16 ? 25 : 55))
    }
    private var paired: Bool { ["dual","combo","lines","grouped","percent"].contains(kind) }
    @ChartContentBuilder
    private func pair(_ i: Int) -> some ChartContent {
        let n = values.count / 2
        let s = i / n
        let x = Double(i % n) + 0.5
        let y = values[i]
        if kind == "lines" || (s == 1 && (kind == "dual" || kind == "combo")) {
            LineMark(x:.value("x",x),y:.value("y",y),series:.value("series",s))
                .foregroundStyle(color(s))
            PointMark(x:.value("x",x),y:.value("y",y)).symbolSize(symbolArea).foregroundStyle(color(s))
        } else {
            let base = kind == "percent" && s == 1 ? values[i-n] : 0.0
            let center = kind == "grouped" ? x + (s == 0 ? -0.175 : 0.175) : x
            let half = kind == "grouped" ? 0.15 : 0.31
            RectangleMark(xStart:.value("lo",center-half),xEnd:.value("hi",center+half),
                          yStart:.value("zero",base),yEnd:.value("value",base+y)).foregroundStyle(color(s))
        }
    }
    var body: some View {
        let count = Double(values.count)
        let maxY = max(values.max() ?? 0, 0.0001) * 1.1
        let horizontal = kind == "bar"
        let maxX = xs.isEmpty ? count : max(xs.max() ?? 0, 0.0001) * 1.1
        Chart {
            ForEach(Array(values.indices), id: \.self) { (i: Int) in
                let x = xs.isEmpty ? Double(i)+0.5 : xs[i]
                let y = values[i]
                switch kind {
                case "dual","combo","lines","grouped","percent": pair(i)
                case "pie","donut":
                    SectorMark(angle: .value("value", y), innerRadius: .ratio(kind == "donut" ? 0.55 : 0))
                        .foregroundStyle(color(i))
                case "bar":
                    RectangleMark(xStart:.value("zero",0.0), xEnd:.value("value",y),
                            yStart:.value("lo",count-x-0.31), yEnd:.value("hi",count-x+0.31))
                        .foregroundStyle(color(i))
                case "column":
                    RectangleMark(xStart:.value("lo",x-0.31), xEnd:.value("hi",x+0.31),
                            yStart:.value("zero",0.0), yEnd:.value("value",y))
                        .foregroundStyle(color(i))
                default:
                    if kind == "area" {
                        AreaMark(x:.value("x",x),y:.value("value",y)).foregroundStyle(color(0).opacity(0.2))
                    }
                    if kind != "scatter" {
                        LineMark(x:.value("x",x),y:.value("value",y)).foregroundStyle(color(0))
                    }
                    PointMark(x:.value("x",x),y:.value("value",y)).foregroundStyle(color(i)).symbolSize(symbolArea)
                }
            }
        }
        .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
        .chartXScale(domain: 0...(paired ? count/2 : (horizontal ? maxY : maxX)),range:.plotDimension(padding:0))
        .chartYScale(domain: 0...(paired ? 1.0 : (horizontal ? count : maxY)),range:.plotDimension(padding:0))
    }
}

@MainActor private var pictures: [String: NSImage] = [:]
@MainActor private var order: [String] = []

@_cdecl("mdx_swift_plot")
@MainActor public func renderPlot(_ spec: UnsafePointer<CChar>, _ w: Double, _ h: Double,
                                _ context: UnsafeMutableRawPointer?, _ x: Double, _ y: Double) -> UnsafeMutablePointer<CChar>? {
    guard Thread.isMainThread, w > 0, h > 0, w <= 4096, h <= 1024 else { return nil }
    let json = String(cString:spec)
    let key = "mdx-page:chart:\(w):\(h):"+json
    if context == nil, pictures[key] != nil { return strdup(key) }
    guard let plot = try? JSONDecoder().decode(Plot.self, from:Data(json.utf8)),
          !plot.values.isEmpty, !plot.colors.isEmpty,
          plot.xs.isEmpty || plot.xs.count == plot.values.count else { return nil }
    let renderer = ImageRenderer(content:plot.frame(width:w,height:h))
    guard !["dual","combo","lines","grouped","percent"].contains(plot.kind) || (plot.values.count >= 2 && plot.values.count % 2 == 0) else { return nil }
    if let context {
        let pdf = Unmanaged<CGContext>.fromOpaque(context).takeUnretainedValue()
        renderer.render { _, draw in
            pdf.saveGState()
            pdf.translateBy(x:x,y:-y-h)
            draw(pdf)
            pdf.restoreGState()
        }
        return nil
    }
    renderer.scale = 2
    guard let bitmap = renderer.cgImage else {return nil}
    let image = NSImage(cgImage:bitmap,size:NSSize(width:w,height:h))
    if order.count >= 96 { pictures.removeValue(forKey:order.removeFirst())?.setName(nil) }
    guard image.setName(key) else { return nil }
    pictures[key] = image
    order.append(key)
    return strdup(key)
}
