// Resamples the artwork master piped on stdin into the opaque 1024 px square
// iOS requires for its launcher icon.
// Usage: swift ios/Icon.swift OUTPUT.png < macos/Artwork/MeltoramaIcon.png
import AppKit

let artwork = NSImage(data: FileHandle.standardInput.readDataToEndOfFile())!
var rect = NSRect(x: 0, y: 0, width: 1024, height: 1024)
let image = artwork.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.draw(image, in: rect)
let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
