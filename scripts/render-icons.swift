import AppKit

@main
@MainActor
enum RenderIcons {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else {
            throw RenderError("Usage: render-icons AppIcon.png output-directory")
        }
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let artwork = CGImageSourceCreateImageAtIndex(imageSource, 0, nil),
              artwork.width == 1024, artwork.height == 1024 else {
            throw RenderError("Expected a 1024 × 1024 icon at \(source.path)")
        }
        let destination = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let manager = FileManager.default
        try manager.createDirectory(at: destination, withIntermediateDirectories: true)
        let iconset = destination.appendingPathComponent("AppIcon.iconset", isDirectory: true)
        try manager.createDirectory(at: iconset, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                let file = iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
                let pixels = size * scale
                if pixels == artwork.width {
                    try Data(contentsOf: source).write(to: file)
                } else {
                    try scaledPNG(artwork, pixels: pixels).write(to: file)
                }
            }
        }
        var bounds = CGRect(x: 0, y: 0, width: 24, height: 28)
        let url = destination.appendingPathComponent("MenuBar.pdf") as CFURL
        let context = CGContext(url, mediaBox: &bounds, nil)!
        context.beginPDFPage(nil)
        BrandArtwork.drawGlyph(context, color: .black)
        context.endPDFPage(); context.closePDF()
    }

    // Always resample the original, including for the smallest Finder icons.
    private static func scaledPNG(_ artwork: CGImage, pixels: Int) throws -> Data {
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw RenderError("Cannot allocate \(pixels) px icon")
        }
        context.interpolationQuality = .high
        context.draw(artwork, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let image = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw RenderError("Cannot encode \(pixels) px icon")
        }
        return data
    }

    private struct RenderError: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }
}
