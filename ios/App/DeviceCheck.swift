#if DEBUG
import AVFoundation
import ImageIO
import MeltoramaCore
import SwiftUI

/// Explicit launch argument only. Use the real UI and bundled photos, with
/// an isolated project and outputs that never enter the user's photo library.
struct DeviceCheck: View {
    @StateObject private var editor = EditorSession()
    @State private var editing = false
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("DeviceCheck")

    var body: some View {
        Group {
            if editing { Editor(session: editor) {} }
            else { Home(testing: true) }
        }.task { await run() }
    }

    private func record(_ text: String) {
        print(text)
        try? text.write(to: directory.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    private func snapshot(_ name: String) async throws {
        try await Task.sleep(for: .milliseconds(500))
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first?.keyWindow else { throw WarpError.unavailable }
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let data = renderer.pngData { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try data.write(to: directory.appendingPathComponent(name + ".png"))
    }

    @MainActor
    private func portrait<V: View>(_ view: V, name: String, width: CGFloat = 393) async throws {
        let host = UIHostingController(rootView: view.environment(\.verticalSizeClass, .regular)
            .preferredColorScheme(.dark).tint(.ice))
        // The fixed size is the usable portrait area. The physical phone
        // may be in landscape, with its camera inset on the left.
        host.safeAreaRegions = []
        host.overrideUserInterfaceStyle = .dark
        host.view.frame = CGRect(x: 0, y: 0, width: width, height: width == 393 ? 768 : 590)
        guard let parent = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first?.keyWindow?.rootViewController else { throw WarpError.unavailable }
        parent.addChild(host)
        parent.view.addSubview(host.view)
        host.didMove(toParent: parent)
        defer {
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
        }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        let data = UIGraphicsImageRenderer(bounds: host.view.bounds).pngData { context in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try data.write(to: directory.appendingPathComponent(name + ".png"))
    }

    @MainActor
    private func run() async {
        let files = FileManager.default
        try? files.removeItem(at: directory)
        defer { editor.stopTimers() }
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            record("Home")
            try await snapshot("home")
            try await portrait(Home(testing: true), name: "portrait-home")
            editor.recoveryURL = directory.appendingPathComponent("sample.meltorama")
            editor.loadSample("goo-guy")
            editing = true
            for _ in 0..<100 where editor.image == nil && editor.error == nil {
                try await Task.sleep(for: .milliseconds(50))
            }
            guard let original = editor.image else { throw WarpError.renderingFailed }
            try await snapshot("editor")
            try await portrait(Editor(session: editor) {}, name: "portrait-editor")
            try await portrait(Editor(session: editor) {}.dynamicTypeSize(.accessibility3), name: "large", width: 320)
            record("Editing")
            editor.captureKeyframe()
            guard let url = Bundle.main.url(forResource: "candy-blobs", withExtension: "png") else {
                throw WarpError.invalidImage
            }
            editor.setFusion(try Data(contentsOf: url))
            editor.mirrored = true
            for tool in BrushTool.allCases {
                editor.tool = tool
                if tool == .echo { editor.echoAnchor = CGPoint(x: 0.3, y: 0.3) }
                if tool == .pins {
                    editor.beginStroke(CGPoint(x: 0.3, y: 0.3))
                    editor.finishStroke()
                }
                let previous = editor.currentRevision
                editor.beginStroke(CGPoint(x: 0.5, y: 0.5))
                editor.extendStroke(CGPoint(x: 0.58, y: 0.48))
                editor.finishStroke()
                guard previous != editor.currentRevision else {
                    record("Failed to commit " + tool.title)
                    return
                }
            }
            editor.edit("Effects") { document in
                document.globals.twirl = 0.4
                document.globals.lenses = [Lens()]
                document.wobble.levers[0] = LeverWobble(rate: 1, depth: 0.1)
            }
            editor.captureKeyframe()
            editor.moveHistory(redo: false)
            editor.moveHistory(redo: true)
            guard editor.saveProject() else { throw ProjectError.invalidPackage }
            editor.moveHistory(redo: false)
            guard editor.saveProject() else { throw ProjectError.invalidPackage }
            let checkpoint = try ProjectPackage.read(url: editor.recoveryURL)
            guard checkpoint.document.log.canRedo else { throw ProjectError.invalidHistory }
            editor.moveHistory(redo: true)
            guard editor.saveProject() else { throw ProjectError.invalidPackage }
            let saved = try ProjectPackage.read(url: editor.recoveryURL)
            guard saved.document.log == editor.state.log, saved.document.keyframes.count == 2,
                  saved.sourceData == editor.source, saved.fusionData == editor.fusion else { throw ProjectError.invalidPackage }
            for format in ExportFormat.allCases {
                record("Exporting " + format.title)
                let options = ExportOptions(format: format, speed: .quadruple, maxDimension: 320)
                let url = try await ExportService.export(document: saved.document, source: saved.sourceData,
                    fusion: saved.fusionData, options: options,
                    to: directory.appendingPathComponent("test." + format.fileExtension))
                if format == .mp4 {
                    let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)
                    guard !tracks.isEmpty else { throw WarpError.renderingFailed }
                } else {
                    guard let image = CGImageSourceCreateWithURL(url as CFURL, nil),
                          CGImageSourceCreateImageAtIndex(image, 0, nil) != nil,
                          format != .gif || CGImageSourceGetCount(image) > 1 else { throw WarpError.invalidImage }
                }
            }
            guard editor.error == nil, let edited = editor.image,
                  let before = original.dataProvider?.data, let after = edited.dataProvider?.data,
                  !CFEqual(before, after) else { throw WarpError.renderingFailed }
            try await snapshot("edited")
            editor.mode = .crop
            editor.beginStroke(CGPoint(x: 0.2, y: 0.2))
            editor.extendStroke(CGPoint(x: 0.7, y: 0.75))
            editor.finishStroke()
            editor.applyCrop()
            guard editor.state.crop != nil, editor.state.keyframes.isEmpty else { throw ProjectError.invalidCrop }
            editor.restoreFullPhoto()
            editor.mode = .lenses
            editor.beginStroke(CGPoint(x: 0.25, y: 0.25))
            editor.extendStroke(CGPoint(x: 0.6, y: 0.5))
            editor.finishStroke()
            guard editor.state.globals.lenses.first?.u == 0.6, editor.holds.isEmpty else {
                throw ProjectError.invalidGlobals
            }
            record("PASS: 20 tools, Fusion, undo/redo, projects, stills, GIF, MP4, crop and lens drag")
        } catch {
            record("FAIL: " + (editor.error ?? localizedError(error).localizedDescription))
        }
    }
}
#endif
