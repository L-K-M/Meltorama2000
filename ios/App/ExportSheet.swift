import MeltoramaCore
import Photos
import SwiftUI
import UIKit

struct ExportSheet: View {
    @ObservedObject var session: EditorSession

    @State private var format: ExportFormat = .jpeg
    @State private var quality = 0.95
    @State private var speed: MovieSpeed = .normal
    @State private var loop = true
    @State private var limit = 4096
    @State private var exporting = false
    @State private var progress = 0.0
    @State private var task: Task<Void, Never>?
    @State private var tempURL: URL?
    @State private var sharing = false
    @State private var message: String?
    @State private var errorMessage: String?

    private var options: ExportOptions {
        ExportOptions(format: format, jpegQuality: quality, speed: speed, loop: loop,
                      maxDimension: limit)
    }
    private var needsFrames: Bool { format.isMovie && session.state.keyframes.count < 2 }
    private var canStart: Bool { session.hasPhoto && !exporting && !needsFrames }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L("Format"), selection: $format) {
                        ForEach(ExportFormat.allCases) { Text(L($0.title)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(exporting)
                }

                if format == .jpeg {
                    Section(L("Quality")) {
                        HStack {
                            Slider(value: $quality, in: 0.5...1).disabled(exporting)
                            Text("\(Int((quality * 100).rounded()))%").monospacedDigit()
                        }
                    }
                }

                if format.isMovie {
                    Section {
                        Picker(L("Speed"), selection: $speed) {
                            ForEach(MovieSpeed.allCases) { Text(L($0.title)).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .disabled(exporting)
                        if format == .gif {
                            Toggle(L("Loop forever"), isOn: $loop).disabled(exporting)
                        }
                        Text(LF("%.1f seconds",
                                Double(ExportService.movieSpec(for: session.state, options: options).durationSeconds)))
                            .font(.caption).foregroundStyle(.secondary)
                        if needsFrames {
                            Text(L("Capture at least two frames to export a GOOvie."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Section {
                        Picker(L("Size"), selection: $limit) {
                            Text(L("Up to 4096 pixels")).tag(4096)
                            Text(L("Up to 2048 pixels")).tag(2048)
                        }
                        .pickerStyle(.segmented)
                        .disabled(exporting)
                        Text(LF("%d × %d source pixels. Export replays your edits against the original photo.",
                                Int(session.imageSize.width), Int(session.imageSize.height)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section {
                    if exporting {
                        ProgressView(value: progress)
                        if task != nil { Button(L("Cancel")) { task?.cancel() } }
                    } else {
                        if let message {
                            Text(message).font(.caption).foregroundStyle(.secondary)
                        }
                        Button(L("Save to Photos")) { startExport { saveToPhotos($0) } }
                            .disabled(!canStart)
                        Button(L("Share…")) { startExport { share($0) } }
                            .disabled(!canStart)
                    }
                }
            }
            .navigationTitle(L("Export"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close")) { session.showExport = false }.disabled(exporting)
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(exporting || sharing)
        .onDisappear { task?.cancel(); cleanupTemp() }
        .alert(L("Export failed"), isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    /// Renders to a temp file first so both destinations share one render
    /// and a failed encode never reaches Photos or the share sheet.
    private func startExport(_ deliver: @escaping (URL) -> Void) {
        guard canStart else { return }
        cleanupTemp()
        message = nil
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("meltorama-\(UUID().uuidString).\(options.format.fileExtension)")
        tempURL = url
        let snapshot = session.state
        let source = session.source
        let fusion = session.fusion
        let options = self.options
        exporting = true
        progress = 0
        task = Task { @MainActor in
            do {
                let result = try await ExportService.export(document: snapshot, source: source,
                                                            fusion: fusion, options: options, to: url) { value in
                    Task { @MainActor in self.progress = value }
                }
                self.exporting = false
                self.task = nil
                deliver(result)
            } catch is CancellationError {
                self.exporting = false
                self.task = nil
                self.cleanupTemp()
                self.message = L("Export cancelled")
            } catch {
                self.exporting = false
                self.task = nil
                self.cleanupTemp()
                self.errorMessage = error.localizedDescription
            }
        }
    }

    private func saveToPhotos(_ url: URL) {
        exporting = true
        let type: PHAssetResourceType = format == .mp4 ? .video : .photo
        Task { @MainActor in
            defer { exporting = false; cleanupTemp() }
            guard await authorizePhotos() else {
                errorMessage = L("Allow Meltorama to add photos in Settings to save exports.")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: type, fileURL: url, options: nil)
                }
                message = L("Saved to Photos")
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func authorizePhotos() async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .authorized || status == .limited { return true }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                continuation.resume(returning: status == .authorized || status == .limited)
            }
        }
    }

    private func share(_ url: URL) {
        guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }),
              var top = (scene.keyWindow ?? scene.windows.first)?.rootViewController else {
            cleanupTemp()
            errorMessage = L("The share sheet could not be opened.")
            return
        }
        while let presented = top.presentedViewController { top = presented }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = top.view
        activity.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        let temp = url
        activity.completionWithItemsHandler = { _, _, _, error in
            try? FileManager.default.removeItem(at: temp)
            Task { @MainActor in
                if self.tempURL == temp { self.tempURL = nil }
                self.sharing = false
                self.errorMessage = error?.localizedDescription
            }
        }
        sharing = true
        top.present(activity, animated: true)
    }

    /// Deletes the staged file unless a share sheet still owns it — the
    /// activity controller reads the file after this sheet may be gone.
    private func cleanupTemp() {
        guard !sharing, let tempURL else { return }
        try? FileManager.default.removeItem(at: tempURL)
        self.tempURL = nil
    }
}
