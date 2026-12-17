// Renders the Android launcher icon layers from the shared artwork master.
// Usage: swift scripts/generate-android-icon.swift
//
// The master (macos/Artwork/MeltoramaIcon.png) is the same picture the Mac
// and iPhone icons use. Android's adaptive icon needs three layers:
//   background  a blurred, slightly darkened wash of the photo that fills
//               the whole 108dp canvas, so the launcher's mask and any
//               parallax never reveal an edge
//   foreground  the sharp photo inside the 72dp the mask actually shows
//   monochrome  a single-colour silhouette for themed icons; the system
//               tints it, so only its alpha carries meaning
// The PNGs are checked in under app/src/main/res/mipmap-*/; rerun this
// script after changing the master or any constant below.
import AppKit
import ImageIO

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("!! \(message)\n".utf8))
    exit(1)
}

let repository = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent()
let artwork = repository.appendingPathComponent("macos/Artwork/MeltoramaIcon.png")
guard let source = CGImageSourceCreateWithURL(artwork as CFURL, nil),
      let master = CGImageSourceCreateImageAtIndex(source, 0, nil),
      master.width == master.height, master.width >= 1024 else {
    fail("The icon master must be a readable square PNG of at least 1024 pixels: \(artwork.path)")
}

/// The adaptive icon canvas, and the inner square a launcher's mask shows.
let canvas: CGFloat = 108
let visible: CGFloat = 72
/// The background is the photo drawn larger than the canvas before blurring,
/// so the ring around the visible square carries real colours.
let backgroundZoom: CGFloat = 1.5
let backgroundBlur: CGFloat = 12
let backgroundDarken: Float = 0.22
/// Themed-icon silhouette: fur, tongue and the curl's warm ribbons are
/// opaque, the green garden and the dark nose are not.
let matteLow: Float = 10
let matteHigh: Float = 46
let matteBlur: CGFloat = 0.6

let densities: [(folder: String, scale: CGFloat)] = [
    ("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)
]

func makeContext(_ pixels: Int, opaque: Bool) -> CGContext {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    guard let context = CGContext(data: nil, width: pixels, height: pixels,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: alpha.rawValue) else {
        fail("Could not create a \(pixels)px sRGB context")
    }
    context.interpolationQuality = .high
    return context
}

/// Draws `image` into `rect`, halving in between while the reduction is large
/// enough that a single resample would alias the fur.
func draw(_ image: CGImage, in rect: CGRect, on context: CGContext) {
    var current = image
    var steps: [CGContext] = []
    while max(current.width, 1) / Int(max(rect.width, 1)) > 3 {
        let half = makeContext(max(current.width / 2, 1), opaque: false)
        half.draw(current, in: CGRect(x: 0, y: 0, width: half.width, height: half.height))
        guard let stepped = half.makeImage() else { break }
        steps.append(half)
        current = stepped
    }
    context.draw(current, in: rect)
}

func visibleRect(_ pixels: Int) -> CGRect {
    let scale = CGFloat(pixels) / canvas
    let side = visible * scale
    return CGRect(x: (CGFloat(pixels) - side) / 2, y: (CGFloat(pixels) - side) / 2,
                  width: side, height: side)
}

/// Three box passes approximate a Gaussian of about `radius`; edges clamp, so
/// a blurred layer keeps the colours at its border instead of fading to black.
func blur(_ values: [Float], width: Int, height: Int, radius: Int) -> [Float] {
    guard radius > 0 else { return values }
    var current = values
    for _ in 0..<3 {
        current = boxPass(current, width: width, height: height, radius: radius)
    }
    return current
}

func boxPass(_ values: [Float], width: Int, height: Int, radius: Int) -> [Float] {
    let window = Float(2 * radius + 1)
    var horizontal = [Float](repeating: 0, count: values.count)
    for y in 0..<height {
        let row = y * width
        var sum: Float = 0
        for x in -radius...radius { sum += values[row + min(max(x, 0), width - 1)] }
        for x in 0..<width {
            horizontal[row + x] = sum / window
            sum += values[row + min(x + radius + 1, width - 1)] - values[row + max(x - radius, 0)]
        }
    }
    var vertical = [Float](repeating: 0, count: values.count)
    for x in 0..<width {
        var sum: Float = 0
        for y in -radius...radius { sum += horizontal[min(max(y, 0), height - 1) * width + x] }
        for y in 0..<height {
            vertical[y * width + x] = sum / window
            sum += horizontal[min(y + radius + 1, height - 1) * width + x]
                - horizontal[max(y - radius, 0) * width + x]
        }
    }
    return vertical
}

func renderBackground(_ pixels: Int) -> CGImage {
    let context = makeContext(pixels, opaque: true)
    let side = CGFloat(pixels) * backgroundZoom
    draw(master, in: CGRect(x: (CGFloat(pixels) - side) / 2, y: (CGFloat(pixels) - side) / 2,
                            width: side, height: side), on: context)
    guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else {
        fail("Could not read the background layer")
    }
    let scale = CGFloat(pixels) / canvas
    let radius = max(Int((backgroundBlur * scale).rounded()), 1)
    var channels = (0..<3).map { channel -> [Float] in
        (0..<(pixels * pixels)).map { Float(bytes[$0 * 4 + channel]) }
    }
    channels = channels.map { blur($0, width: pixels, height: pixels, radius: radius) }
    for index in 0..<(pixels * pixels) {
        for channel in 0..<3 {
            bytes[index * 4 + channel] = UInt8(clamping: Int(channels[channel][index] * (1 - backgroundDarken)))
        }
        bytes[index * 4 + 3] = 255
    }
    guard let blurred = context.makeImage() else { fail("Could not finish the background layer") }
    return blurred
}

func renderForeground(_ pixels: Int) -> CGImage {
    let context = makeContext(pixels, opaque: false)
    draw(master, in: visibleRect(pixels), on: context)
    guard let image = context.makeImage() else { fail("Could not render the foreground layer") }
    return image
}

func renderMonochrome(_ pixels: Int) -> CGImage {
    let context = makeContext(pixels, opaque: false)
    draw(master, in: visibleRect(pixels), on: context)
    guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else {
        fail("Could not read the artwork for the monochrome layer")
    }
    var alpha = [Float](repeating: 0, count: pixels * pixels)
    for index in 0..<(pixels * pixels) where bytes[index * 4 + 3] > 0 {
        // Premultiplied, so un-premultiply before comparing the channels.
        let coverage = Float(bytes[index * 4 + 3]) / 255
        let warmth = (Float(bytes[index * 4]) - Float(bytes[index * 4 + 1])) / coverage
        let t = min(max((warmth - matteLow) / (matteHigh - matteLow), 0), 1)
        alpha[index] = t * t * (3 - 2 * t) * 255
    }
    let scale = CGFloat(pixels) / canvas
    alpha = blur(alpha, width: pixels, height: pixels, radius: max(Int((matteBlur * scale).rounded()), 1))
    var pixelsOut = [UInt8](repeating: 0, count: pixels * pixels * 4)
    for index in 0..<(pixels * pixels) {
        let value = UInt8(clamping: Int(alpha[index].rounded()))
        pixelsOut[index * 4] = value
        pixelsOut[index * 4 + 1] = value
        pixelsOut[index * 4 + 2] = value
        pixelsOut[index * 4 + 3] = value
    }
    let data = pixelsOut.withUnsafeBytes { Data($0) } as CFData
    guard let provider = CGDataProvider(data: data),
          let image = CGImage(width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32,
                              bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                              provider: provider, decode: nil,
                              shouldInterpolate: false, intent: .defaultIntent) else {
        fail("Could not render the monochrome layer")
    }
    return image
}

func write(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        fail("Could not create \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("Could not write \(url.path)") }
}

let resources = repository.appendingPathComponent("app/src/main/res")
for density in densities {
    let pixels = Int((canvas * density.scale).rounded())
    let folder = resources.appendingPathComponent("mipmap-\(density.folder)")
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    } catch {
        fail("Could not create \(folder.path): \(error.localizedDescription)")
    }
    write(renderBackground(pixels), to: folder.appendingPathComponent("ic_launcher_background.png"))
    write(renderForeground(pixels), to: folder.appendingPathComponent("ic_launcher_foreground.png"))
    write(renderMonochrome(pixels), to: folder.appendingPathComponent("ic_launcher_monochrome.png"))
    print("==> \(density.folder): \(pixels)px")
}
