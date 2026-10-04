// Draws the Mnemo app icon and writes every size the asset catalog needs.
// Usage: swift Tools/make_icon.swift Mnemo/Assets.xcassets/AppIcon.appiconset
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

/// The icon on a 1024-point canvas: three clipboard cards, each with its kind's coloured edge.
func draw(in context: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // macOS icon grid: an 824-point rounded square centred on the canvas, with a soft shadow.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.3))
    context.addPath(shape)
    context.setFillColor(color(0.33, 0.30, 0.86))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(0.50, 0.49, 1.0), color(0.27, 0.22, 0.76)] as CFArray,
                              locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    context.restoreGState()

    let stripes = [color(0.04, 0.52, 1.0), color(1.0, 0.22, 0.37), color(1.0, 0.62, 0.04)]  // text, image, files
    let card = CGSize(width: 540, height: 150)
    let gap: CGFloat = 36
    let top = 512 + (card.height * 3 + gap * 2) / 2
    for (index, stripe) in stripes.enumerated() {
        let rect = CGRect(x: 512 - card.width / 2, y: top - CGFloat(index + 1) * card.height - CGFloat(index) * gap,
                          width: card.width, height: card.height)
        let path = CGPath(roundedRect: rect, cornerWidth: 38, cornerHeight: 38, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: color(0.1, 0.05, 0.4, 0.35))
        context.addPath(path)
        context.setFillColor(color(1, 1, 1, index == 0 ? 1 : 0.94 - CGFloat(index) * 0.06))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.clip()
        context.setFillColor(stripe)
        context.fill(CGRect(x: rect.minX, y: rect.minY, width: 26, height: rect.height))
        // Placeholder lines of text.
        context.setFillColor(color(0.27, 0.22, 0.76, 0.28))
        for (line, width) in [(0, 330.0), (1, 220.0)] {
            let lineRect = CGRect(x: rect.minX + 70, y: rect.maxY - 58 - CGFloat(line) * 44, width: width, height: 20)
            context.addPath(CGPath(roundedRect: lineRect, cornerWidth: 10, cornerHeight: 10, transform: nil))
            context.fillPath()
        }
        context.restoreGState()
    }
}

func png(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(in: context)
    return rep.representation(using: .png, properties: [:])!
}

var images = [String]()
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try png(pixels: points * scale).write(to: output.appendingPathComponent(name))
    images.append(#"    { "filename" : "\#(name)", "idiom" : "mac", "scale" : "\#(scale)x", "size" : "\#(points)x\#(points)" }"#)
}
let contents = "{\n  \"images\" : [\n" + images.joined(separator: ",\n") + "\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
try contents.write(to: output.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("wrote \(images.count) sizes to \(output.path)")
