import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// App/Finder: approved Concept G artwork. Menu bar: original vector template.
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
func render(pixels: Int, logicalSize: CGFloat = 1024, draw: (CGContext) -> Void) throws -> CGImage {
    guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw NSError(domain: "Icons", code: 1)
    }
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(pixels) / logicalSize, y: CGFloat(pixels) / logicalSize)
    context.translateBy(x: 0, y: logicalSize)
    context.scaleBy(x: 1, y: -1)
    draw(context)
    return context.makeImage()!
}
func save(_ image: CGImage, to url: URL) throws {
    guard let writer = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw NSError(domain: "Icons", code: 2) }
    let origin = url.lastPathComponent.hasPrefix("MenuBarTemplate")
        ? "Origin: original MiaoRight cat-mouse menu-bar vector artwork in Packaging/Icons/GenerateIcons.swift. Rendered with CoreGraphics; no sourced or AI-generated imagery."
        : "Origin: MiaoRight Concept G app artwork generated with OpenAI image generation and approved by the user; menu-bar template rendered from original CoreGraphics vectors. Sources in Packaging/Icons/."
    let metadata: [CFString: Any] = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: origin]]
    CGImageDestinationAddImage(writer, image, metadata as CFDictionary)
    guard CGImageDestinationFinalize(writer) else { throw NSError(domain: "Icons", code: 3) }
    // PNG 中保留来源信息；与设计工具的 provenance 扫描使用同一 tEXt 字段。
    var png = try Data(contentsOf: url)
    let body = Data("impeccable:prompt".utf8) + Data([0]) + Data(origin.utf8)
    let type = Data("tEXt".utf8)
    var crc: UInt32 = 0xffffffff
    for byte in type + body {
        crc ^= UInt32(byte)
        for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xedb88320 : 0) }
    }
    func bigEndian(_ value: UInt32) -> Data {
        var value = value.bigEndian
        return withUnsafeBytes(of: &value) { Data($0) }
    }
    let chunk = bigEndian(UInt32(body.count)) + type + body + bigEndian(~crc)
    png.insert(contentsOf: chunk, at: png.count - 12)
    try png.write(to: url, options: .atomic)
}
// Approved artwork with a transparent exterior, preserved in the repository.
let artworkURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Artwork/AppIcon.png")
guard let source = CGImageSourceCreateWithURL(artworkURL as CFURL, nil),
      let normalizedArtwork = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fatalError("Missing approved Concept G artwork")
}
func drawApp(_ context: CGContext) {
    // The master already includes the macOS icon safe area.
    context.saveGState()
    context.translateBy(x: 0, y: 1024); context.scaleBy(x: 1, y: -1)
    context.draw(normalizedArtwork, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.restoreGState()
}
func drawTemplate(_ context: CGContext) {
    // Optical simplification of Concept G for an 18 pt macOS template image.
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.setStrokeColor(CGColor(gray: 0, alpha: 1))
    context.setLineJoin(.round); context.setLineCap(.round)
    let body = CGMutablePath()
    body.move(to: CGPoint(x: 3, y: 8.5))
    body.addLine(to: CGPoint(x: 15, y: 8.5))
    body.addLine(to: CGPoint(x: 15, y: 11))
    body.addCurve(to: CGPoint(x: 9, y: 17), control1: CGPoint(x: 15, y: 14.5), control2: CGPoint(x: 12.5, y: 17))
    body.addCurve(to: CGPoint(x: 3, y: 11), control1: CGPoint(x: 5.5, y: 17), control2: CGPoint(x: 3, y: 14.5))
    body.closeSubpath(); context.addPath(body); context.fillPath()
    let left = CGMutablePath()
    left.move(to: CGPoint(x: 3, y: 7))
    left.addLine(to: CGPoint(x: 3.5, y: 1.5))
    left.addQuadCurve(to: CGPoint(x: 4.4, y: 1.1), control: CGPoint(x: 3.6, y: 0.5))
    left.addLine(to: CGPoint(x: 7, y: 3))
    left.addLine(to: CGPoint(x: 8.25, y: 3))
    left.addLine(to: CGPoint(x: 8.25, y: 7))
    left.closeSubpath(); context.addPath(left); context.fillPath()
    let right = CGMutablePath()
    right.move(to: CGPoint(x: 9.75, y: 5))
    right.addLine(to: CGPoint(x: 9.75, y: 3))
    right.addLine(to: CGPoint(x: 11, y: 3))
    right.addLine(to: CGPoint(x: 13.6, y: 1.1))
    right.addQuadCurve(to: CGPoint(x: 14.5, y: 1.5), control: CGPoint(x: 14.4, y: 0.5))
    right.addLine(to: CGPoint(x: 15, y: 7))
    right.addLine(to: CGPoint(x: 11, y: 7))
    context.setLineWidth(1.3); context.addPath(right); context.strokePath()
    // Clear surround keeps the scroll wheel legible at native menu-bar size.
    context.setBlendMode(.clear)
    context.addPath(rounded(CGRect(x: 7, y: 5, width: 4, height: 6), 2)); context.fillPath()
    context.setBlendMode(.normal)
    context.addPath(rounded(CGRect(x: 8.25, y: 6, width: 1.5, height: 4), 0.75)); context.fillPath()
}
for name in ["AppIcon", "FinderIcon"] {
    let iconset = destination.appendingPathComponent(name + ".iconset", isDirectory: true)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let image = try render(pixels: size * scale, draw: drawApp)
            try save(image, to: iconset.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
        }
    }
    try save(try render(pixels: 1024, draw: drawApp), to: destination.appendingPathComponent(name + ".png"))
}
for scale in [1, 2] {
    try save(try render(pixels: 18 * scale, logicalSize: 18, draw: drawTemplate),
             to: destination.appendingPathComponent("MenuBarTemplate\(scale == 2 ? "@2x" : "").png"))
}
print("Exported approved Concept G AppIcon/FinderIcon sizes and 18/36 px menu bar templates.")
