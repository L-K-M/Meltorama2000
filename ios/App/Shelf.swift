import MeltoramaCore
import UIKit

struct Shelf {
    struct Item: Identifiable {
        let id: URL
        let date: Date
        let size: Int64
        var thumbnail: URL { id.appendingPathComponent("preview.jpg") }
    }

    static let directory = EditorSession.recoveryDirectory
    private static let files = FileManager.default

    static func prepare() throws {
        var folder = directory
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try folder.setResourceValues(attributes)
    }

    static func list() throws -> [Item] {
        try prepare()
        let urls = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                options: .skipsHiddenFiles)
        return try urls.filter { $0.pathExtension == "meltorama" }.map { folder in
            let contents = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
            let size = try contents.reduce(Int64(0)) { total, file in
                total + Int64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
            }
            let date = try folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return Item(id: folder, date: date ?? .distantPast, size: size)
        }.sorted { $0.date > $1.date }
    }

    static func remove(_ items: [Item]) throws {
        for item in items { try files.removeItem(at: item.id) }
    }

    static func save(_ package: ProjectPackage, preview: CGImage?, at url: URL, reuseAssets: Bool) throws {
        try prepare()
        var copy = package
        copy.document.updatedAtMillis = Int64(Date().timeIntervalSince1970 * 1000)
        // Original photos are immutable within a session. Commit new assets
        // and metadata together. Subsequent checkpoints only replace JSON.
        if reuseAssets && files.fileExists(atPath: url.path) {
            try copy.document.encoded().write(to: url.appendingPathComponent("project.json"), options: .atomic)
        } else {
            try copy.write(to: url)
        }
        // A failed thumbnail must never prevent a document checkpoint.
        guard let preview else { return }
        let scale = 320 / CGFloat(max(preview.width, preview.height))
        let size = CGSize(width: CGFloat(preview.width) * scale, height: CGFloat(preview.height) * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in
            UIImage(cgImage: preview).draw(in: CGRect(origin: .zero, size: size))
        }
        try? data.write(to: url.appendingPathComponent("preview.jpg"), options: .atomic)
    }
}
