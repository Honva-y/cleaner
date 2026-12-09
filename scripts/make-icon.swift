// 把原始 SVG 分别渲染到 macOS 图标的各个尺寸，保留 SVG 原有的透明留白。
// 用法：swift scripts/make-icon.swift <源图.svg> <输出.icns>
import AppKit
import ImageIO
import UniformTypeIdentifiers

func makeIcon(sourceURL: URL, outputURL: URL) throws {
    guard let source = NSImage(contentsOf: sourceURL) else {
        throw CocoaError(.fileReadCorruptFile, userInfo: [NSURLErrorKey: sourceURL])
    }

    let files = FileManager.default
    let temporaryDirectory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let iconset = temporaryDirectory.appendingPathComponent("AppIcon.iconset")
    try files.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: temporaryDirectory) }

    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let pixels = points * scale
            let bounds = CGRect(x: 0, y: 0, width: pixels, height: pixels)
            let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "")
            let url = iconset.appendingPathComponent(name + ".png")

            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                      bytesPerRow: 0, space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
            }
            context.clear(bounds)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            source.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()

            guard let image = context.makeImage(),
                  let png = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
            }
            CGImageDestinationAddImage(png, image, nil)
            guard CGImageDestinationFinalize(png) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
            }
        }
    }

    let result = temporaryDirectory.appendingPathComponent("AppIcon.icns")
    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["-c", "icns", iconset.path, "-o", result.path]
    try iconutil.run()
    iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: outputURL])
    }
    try Data(contentsOf: result).write(to: outputURL, options: .atomic)
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    fputs("用法：swift scripts/make-icon.swift <源图.svg> <输出.icns>\n", stderr)
    exit(1)
}
do {
    try makeIcon(sourceURL: URL(fileURLWithPath: arguments[1]), outputURL: URL(fileURLWithPath: arguments[2]))
} catch {
    fputs("图标生成失败：\(error)\n", stderr)
    exit(1)
}
