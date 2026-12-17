import AppKit

let vector = NSImage(data: FileHandle.standardInput.readDataToEndOfFile())!
var rect = NSRect(x: 0, y: 0, width: 1024, height: 1024)
let image = vector.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.draw(image, in: rect)
let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
