import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let artworkURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Packaging/Trademark.jpg")
guard let artwork = NSImage(contentsOf: artworkURL) else { fatalError("Missing application artwork") }
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let side = CGFloat(pixels)
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.imageInterpolation = .high
        let face = NSRect(x: side * 0.07, y: side * 0.07, width: side * 0.86, height: side * 0.86)
        let outline = NSBezierPath(roundedRect: face, xRadius: side * 0.19, yRadius: side * 0.19)
        outline.addClip()
        NSColor.white.setFill()
        outline.fill()
        let ratio = min(face.width / artwork.size.width, face.height / artwork.size.height)
        let width = artwork.size.width * ratio, height = artwork.size.height * ratio
        artwork.draw(in: NSRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(filename))
    }
}
