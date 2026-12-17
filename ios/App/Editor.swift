import MeltoramaCore
import PhotosUI
import SwiftUI

enum Panel: String, CaseIterable {
    case brush = "Brush", effects = "Levers", lenses = "Lenses", frames = "GOOvies"
    var icon: String {
        switch self {
        case .brush: "paintbrush.fill"
        case .effects: "slider.horizontal.3"
        case .lenses: "circle.dotted"
        case .frames: "film"
        }
    }
}

struct Editor: View {
    @ObservedObject var session: EditorSession
    let leave: () -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("painted") private var painted = false
    @State private var panel = Panel.brush
    @State private var collapsed = false
    @State private var preview = false
    @State private var confirmReset = false
    @State private var cropAction: CropAction?
    @State private var secondPhoto: PhotosPickerItem?
    @State private var importing = false
    private enum CropAction { case crop, full }

    private var workspace: some View {
        VStack(spacing: 0) {
            toolbar
            GeometryReader { geo in
                let wide = geo.size.width > geo.size.height
                let width = wide ? min(380, geo.size.width * 0.56) : geo.size.width
                let height = min(wide ? geo.size.height : geo.size.height * 0.53, 330)
                let reserved = session.mode == .crop ? CGSize(width: 0, height: 100) :
                    (collapsed ? .zero : CGSize(width: wide ? width : 0, height: wide ? 0 : height))
                ZStack(alignment: .bottomTrailing) {
                    PhotoCanvas(session: session, collapsed: $collapsed, preview: preview, reserved: reserved)
                    if session.image == nil || importing {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if !painted && !collapsed && session.mode == .brush && !wide && session.state.log.cursor == 0 && panel == .brush {
                        Text(L("editor_hint_smear")).font(.callout.bold())
                            .padding(10).background(.black.opacity(0.7), in: Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .allowsHitTesting(false)
                    }
                    if session.mode == .crop {
                        cropBar
                    } else if collapsed {
                        Bead(L("dock_expand"), panel == .brush ? session.tool.symbol : panel.icon, .candy, active: true) {
                            collapsed = false
                        }.padding(12)
                    } else {
                        dock.frame(width: width, height: height)
                    }
                    if session.zoom != 1 || session.pan != .zero || session.rotation != 0 {
                        Bead(L("editor_reset_view"), "viewfinder") { session.resetView() }
                            .padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }.animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: collapsed)
            }
        }
        .background(Color.deck.ignoresSafeArea())
        .disabled(importing)
        .onChange(of: collapsed) { _, value in if value { painted = true } }
        .onChange(of: session.showTimeline) { _, shown in
            if shown { choose(.frames) }
        }
    }

    private var presentation: some View {
        workspace.onChange(of: phase) { _, value in
            if value == .active { session.requestRender() }
            else {
                if session.playing { session.togglePlayback() }
                _ = session.saveProject()
            }
        }
        .sheet(isPresented: $session.showExport) { ExportSheet(session: session) }
        .photosPicker(isPresented: $session.pickingFusion, selection: $secondPhoto,
                      matching: .images, preferredItemEncoding: .current)
        .onChange(of: secondPhoto) { _, item in
            guard let item else { return }
            secondPhoto = nil
            importing = true
            Task {
                defer { importing = false }
                do {
                    let data = try await item.bytes()
                    _ = try await Task.detached { try WarpEngine.decodedImage(data: data, maxDimension: 512) }.value
                    session.live = true
                    session.setFusion(data)
                } catch { session.error = localizedError(error).localizedDescription }
            }
        }
    }

    var body: some View {
        presentation.failureAlert($session.error)
        .confirmationDialog(L("editor_reset_title"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(L("editor_reset_confirm"), role: .destructive) { session.resetGoo() }
        } message: { Text(L("editor_reset_body")) }
        .confirmationDialog(L("crop_confirm_title"), isPresented: Binding(
            get: { cropAction != nil }, set: { if !$0 { cropAction = nil } }),
            titleVisibility: .visible, presenting: cropAction) { action in
            Button(L(action == .full ? "crop_full_frame" : "crop_apply"), role: .destructive) {
                if action == .full { session.restoreFullPhoto() } else { session.applyCrop() }
                choose(.brush)
            }
        } message: { _ in Text(L("crop_confirm_body")) }
    }

    private var toolbar: some View {
        HStack(spacing: 0) {
            Bead(L("editor_back"), "chevron.left") {
                if session.saveProject() { leave() }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    Bead(L("editor_undo"), "arrow.uturn.backward", .lime) { session.moveHistory(redo: false) }
                        .disabled(!session.state.log.canUndo)
                    Bead(L("editor_redo"), "arrow.uturn.forward", .lime) { session.moveHistory(redo: true) }
                        .disabled(!session.state.log.canRedo)
                    Bead(L("editor_reset"), "trash", .orangeGoo) { confirmReset = true }
                    Bead(L("editor_goo_me"), "die.face.5.fill", .candy) { session.dealGoo() }
                    Bead(L("editor_crop"), "crop", .violet, active: session.mode == .crop) {
                        choose(.brush)
                        session.resetView()
                        session.mode = .crop
                        session.cropRect = nil
                    }
                    Bead(L("editor_save"), "square.and.arrow.down", .ice) { _ = session.saveProject() }
                        .disabled(!session.needsSave)
                }
            }
            Bead(L("editor_export"), "square.and.arrow.up", .candy) {
                session.finishStroke()
                if session.playing { session.togglePlayback() }
                session.showExport = true
            }
        }.padding(.horizontal, 4).padding(.vertical, 4)
    }

    private var cropBar: some View {
        VStack(spacing: 6) {
            Text(L("Drag to frame the part you want to keep.")).font(.callout)
            HStack {
                Button(L("Cancel")) { session.cropRect = nil; choose(.brush) }
                Spacer()
                if session.state.crop != nil {
                    Button(L("crop_full_frame")) { cropAction = .full }
                }
                Spacer()
                Button(L("Crop")) { cropAction = .crop }
                    .disabled((session.cropRect?.width ?? 0) <= 0.02 || (session.cropRect?.height ?? 0) <= 0.02)
            }.frame(minHeight: 44)
        }.padding(12).background(Plate())
    }

    private func choose(_ tab: Panel) {
        session.finishStroke()
        if session.playing { session.togglePlayback() }
        preview = false
        session.live = true
        session.showTimeline = tab == .frames
        session.mode = tab == .lenses ? .lenses : .brush
        session.compareOriginal = false
        session.requestRender()
        panel = tab
        collapsed = false
    }

    private var dock: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Panel.allCases, id: \.self) { tab in
                    Button { choose(tab) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: tab.icon).font(.system(size: 17, weight: .semibold))
                            if tab == panel && !typeSize.isAccessibilitySize {
                                Text(L(tab.rawValue)).font(.subheadline.bold()).lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 7).frame(minWidth: 44, minHeight: 40)
                        .foregroundStyle(tab == panel ? Color.deck : .dim)
                        .background(tab == panel ? Color.candy : .clear, in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityLabel(L(tab.rawValue))
                        .accessibilityAddTraits(tab == panel ? .isSelected : [])
                    Spacer(minLength: 0)
                }
                Button { collapsed = true } label: {
                    Image(systemName: "chevron.down").font(.system(size: 17)).frame(width: 44, height: 44)
                }.accessibilityLabel(L("dock_collapse"))
            }.padding(.horizontal, 8)
            if typeSize.isAccessibilitySize { Text(L(panel.rawValue)).font(.headline) }
            ScrollView {
                switch panel {
                case .brush: Brushes(session: session, preview: $preview)
                case .effects: LeverPanel(session: session).padding(.horizontal)
                case .lenses: LensPanel(session: session).padding(.horizontal)
                case .frames: Frames(session: session).padding(.horizontal, 10)
                }
            }.scrollBounceBehavior(.basedOnSize).id(panel)
        }.padding(.vertical, 5).background(Plate())
            .sensoryFeedback(.selection, trigger: panel)
    }
}
