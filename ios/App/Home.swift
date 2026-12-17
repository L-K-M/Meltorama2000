import AVFoundation
import MeltoramaCore
import PhotosUI
import SwiftUI

@main
struct MeltoramaApp: App {
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if CommandLine.arguments.contains("--device-check") { DeviceCheck() }
                else { Home() }
                #else
                Home()
                #endif
            }.preferredColorScheme(.dark).tint(.ice)
        }
        .onChange(of: phase) { _, phase in
            ForegroundGPU.setPaused(phase != .active)
        }
    }
}

extension EditorSession: Identifiable {}

struct Home: View {
    var testing = false
    @State private var session: EditorSession?
    @State private var projects: [Shelf.Item] = []
    @State private var pendingDelete: [Shelf.Item] = []
    @State private var error: String?
    @State private var camera = false
    @State private var about = false
    @State private var photo: PhotosPickerItem?
    @State private var loading = false
    @State private var storage = ""
    @Environment(\.verticalSizeClass) private var heightClass
    private let columns = [GridItem(.adaptive(minimum: 142, maximum: 206), spacing: 14)]

    var body: some View {
        ZStack {
            Horizon()
            ScrollView {
                VStack(spacing: 24) {
                    console
                    if projects.isEmpty {
                        Text(L("New edits are saved here automatically."))
                            .foregroundStyle(Color.dim).multilineTextAlignment(.center).padding(.horizontal, 40)
                    } else {
                        shelf
                    }
                    Button(L("home_about")) { about = true }.frame(minHeight: 44)
                }.frame(maxWidth: 640).frame(maxWidth: .infinity)
            }
            .disabled(loading)
            if loading { ProgressView().padding(22).background(.regularMaterial, in: Circle()) }
        }
        .onAppear(perform: refresh)
        .sheet(isPresented: $about) { About() }
        .fullScreenCover(isPresented: $camera) {
            Camera { result in
                camera = false
                if let result { open { try ProjectPackage(sourceData: result.get()) } }
            }.ignoresSafeArea()
        }
        .fullScreenCover(item: $session, onDismiss: refresh) { editor in
            Editor(session: editor) {
                editor.stopTimers()
                session = nil
            }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            open { try await ProjectPackage(sourceData: item.bytes()) }
        }
        .failureAlert($error)
        .confirmationDialog(L(pendingDelete.count > 1 ? "project_delete_all_title" : "project_delete_title"),
                            isPresented: Binding(get: { !pendingDelete.isEmpty },
                                set: { if !$0 { pendingDelete = [] } }), titleVisibility: .visible,
                            presenting: pendingDelete) { items in
            Button(L("project_delete_confirm"), role: .destructive) {
                do { try Shelf.remove(items) }
                catch { self.error = localizedError(error).localizedDescription }
                refresh()
            }
            Button(L("project_delete_cancel"), role: .cancel) {}
        } message: { _ in Text(L("Deletion is permanent. Exports in Photos will stay.")) }
    }

    private var console: some View {
        VStack(spacing: 12) {
            if let url = Bundle.main.url(forResource: "wordmark", withExtension: "webp"),
               let logo = UIImage(contentsOfFile: url.path) {
                Image(uiImage: logo).resizable().scaledToFit().frame(maxWidth: heightClass == .compact ? 242 : 385)
                    .padding(.horizontal, 32).accessibilityLabel(L("Meltorama 2000"))
            }
            Text(L("home_tagline")).font(.headline.bold()).tracking(1.6).foregroundStyle(Color.ice)
            if projects.isEmpty && heightClass != .compact {
                Text(L("home_subtagline")).multilineTextAlignment(.center).foregroundStyle(Color.dim)
            }
            HStack(spacing: 10) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Bead(L("home_take_photo"), "camera.fill") { requestCamera() }
                }
                PhotosPicker(selection: $photo, matching: .images, preferredItemEncoding: .current) {
                    Text("GOO!").font(.title.bold().italic()).foregroundStyle(Color.deck)
                        .frame(minWidth: 94, minHeight: 64).padding(.horizontal, 4)
                        .background(Dome(tint: .candy, active: true))
                }.accessibilityLabel(L("Open a photo"))
                sample("goo-guy", "Goo Guy")
                sample("candy-blobs", "Candy Blobs")
            }.padding(.vertical, 7)
        }.padding(.vertical, 22).frame(maxWidth: .infinity).background(Plate()).padding(.horizontal, 8)
    }

    private func sample(_ name: String, _ title: String) -> some View {
        Button {
            open {
                guard let url = Bundle.main.url(forResource: name, withExtension: "png") else {
                    throw WarpError.invalidImage
                }
                return try ProjectPackage(sourceData: Data(contentsOf: url))
            }
        } label: {
            if let url = Bundle.main.url(forResource: name, withExtension: "png"),
               let photo = UIImage(contentsOfFile: url.path) {
                Image(uiImage: photo).renderingMode(.original).resizable().scaledToFill()
                    .frame(width: 50, height: 50).clipShape(Circle())
                    .overlay(Circle().stroke(Color.rim, lineWidth: 3))
            }
        }.buttonStyle(.plain).accessibilityLabel(L(title))
    }

    private var shelf: some View {
        VStack(spacing: 14) {
            Text(storage).font(.subheadline).foregroundStyle(Color.dim)
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(projects) { item in
                    Button {
                        open(at: item.id) { try ProjectPackage.read(url: item.id) }
                    } label: {
                        VStack {
                            Color.deck.aspectRatio(1, contentMode: .fit).overlay {
                                if let preview = UIImage(contentsOfFile: item.thumbnail.path) {
                                    Image(uiImage: preview).resizable().scaledToFit()
                                } else {
                                    Image(systemName: "photo")
                                }
                            }.clipShape(RoundedRectangle(cornerRadius: 12))
                            Text(item.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(Color.white)
                        }
                    }.overlay(alignment: .topTrailing) {
                        Bead(L("project_delete_confirm"), "trash", .candy) { pendingDelete = [item] }
                    }
                }
            }
            Button(L("project_delete_all"), role: .destructive) { pendingDelete = projects }
                .frame(minHeight: 44)
        }.padding(.horizontal, 16)
    }

    private func refresh() {
        guard !testing else { return }
        do {
            projects = try Shelf.list()
            let used = projects.reduce(Int64(0)) { $0 + $1.size }
            let free = try Shelf.directory.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
            storage = LF(projects.count == 1 ? "%d project · %@ used · %@ free" : "%d projects · %@ used · %@ free", projects.count,
                         ByteCountFormatter.string(fromByteCount: used, countStyle: .file),
                         ByteCountFormatter.string(fromByteCount: Int64(free ?? 0), countStyle: .file))
        } catch { self.error = localizedError(error).localizedDescription }
    }

    private func open(at url: URL? = nil, load: @escaping @Sendable () async throws -> ProjectPackage) {
        guard !loading else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                let package = try await Task.detached(priority: .userInitiated) {
                    let package = try await load()
                    _ = try WarpEngine.decodedImage(data: package.sourceData, crop: package.document.crop, maxDimension: 256)
                    if let fusion = package.fusionData { _ = try WarpEngine.decodedImage(data: fusion, maxDimension: 256) }
                    return package
                }.value
                let editor = EditorSession()
                editor.strength = 0.85
                if let url { editor.recoveryURL = url }
                editor.replacePackage(package, name: "", markEdited: false)
                session = editor
            } catch { self.error = localizedError(error).localizedDescription }
        }
    }

    private func requestCamera() {
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { camera = true }
            else { error = L("Allow Camera access in Settings to take a photo.") }
        }
    }
}

extension PhotosPickerItem {
    func bytes() async throws -> Data {
        guard let data = try await loadTransferable(type: Data.self) else { throw WarpError.invalidImage }
        return data
    }
}

extension View {
    func failureAlert(_ message: Binding<String?>) -> some View {
        alert(L("editor_error_title"), isPresented: Binding(get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } })) {
            Button(L("OK"), role: .cancel) {}
        } message: { Text(message.wrappedValue ?? "") }
    }
}

private struct About: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    Text(L("Inspired by Kai’s Power Goo (1996). Unaffiliated with its rights holders. Built primarily by AI agents. Editing happens on your device."))
                    Text(L("Meltorama is public domain under the Unlicense. No third-party code is bundled."))
                    if let url = Bundle.main.url(forResource: "LICENSE", withExtension: nil),
                       let license = try? String(contentsOf: url, encoding: .utf8) {
                        Text(license).font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding()
            }.navigationTitle(L("Meltorama 2000")).toolbar {
                Button(L("Done")) { dismiss() }
            }
        }
    }
}

private struct Camera: UIViewControllerRepresentable {
    let finish: (Result<Data, Error>?) -> Void
    func makeCoordinator() -> Delegate { Delegate(finish) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    final class Delegate: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let finish: (Result<Data, Error>?) -> Void
        init(_ finish: @escaping (Result<Data, Error>?) -> Void) { self.finish = finish }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { finish(nil) }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let bytes = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.98) {
                finish(.success(bytes))
            } else { finish(.failure(WarpError.invalidImage)) }
        }
    }
}
