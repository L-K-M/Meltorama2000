import MeltoramaCore
import SwiftUI

struct Brushes: View {
    @ObservedObject var session: EditorSession
    @Binding var preview: Bool
    @State private var help = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private let counts = [1, 2, 3, 4, 6, 8, 12]
    private static let rows: [[BrushTool]] = [
        [.smear, .move, .smudge, .nudge, .comb, .fault, .echo, .whip],
        [.grow, .shrink, .smooth, .ungoo, .vortex, .unwind, .melt, .rewind],
        [.fuse, .pond, .freeze, .pins]
    ]
    private static let symbols = [
        "scribble.variable", "arrow.up.and.down.and.arrow.left.and.right", "circle.grid.3x3.fill",
        "hand.tap.fill", "line.3.horizontal", "arrow.left.arrow.right", "square.on.square", "bolt.fill",
        "plus.magnifyingglass", "minus.magnifyingglass", "water.waves", "wand.and.stars",
        "arrow.clockwise", "arrow.counterclockwise", "arrow.down.right", "backward.end.fill",
        "photo.on.rectangle", "smallcircle.filled.circle", "snowflake", "pin.fill"
    ]
    private static let tints: [Color] = [.candy, .ice, .violet, .lime, .orangeGoo]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Self.rows.indices, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(Self.rows[row].indices, id: \.self) { col in
                                tool(row: row, column: col)
                            }
                        }
                    }
                }
            }.frame(maxWidth: 352).scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            if typeSize.isAccessibilitySize {
                Text(title(session.tool)).font(.headline).foregroundStyle(Color.candy)
            }
            HStack(spacing: 0) {
                if !typeSize.isAccessibilitySize {
                    Text(title(session.tool)).foregroundStyle(Color.candy).font(.subheadline.bold())
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Button { help = true } label: { Image(systemName: "info.circle").frame(width: 44, height: 44) }
                    .accessibilityLabel(L("dock_tool_info"))
                Spacer(minLength: 0)
                if session.tool != .pins {
                    Bead(L("tool_mirror"), "rectangle.split.2x1", .violet, active: session.mirrored) {
                        session.mirrored.toggle()
                    }
                    Bead(L("tool_sectors"), session.sectors == 1 ? "triangle" : "\(session.sectors).circle", .orangeGoo,
                         active: session.sectors > 1) {
                        let index = counts.firstIndex(of: session.sectors) ?? 0
                        session.sectors = counts[(index + 1) % counts.count]
                    }.accessibilityValue(LF("%d sectors", session.sectors))
                    Bead(L("tool_portals"), "arrow.left.arrow.right.circle", .candy, active: session.portalsEnabled) {
                        session.portalsEnabled.toggle()
                        session.portalPoints = []
                    }
                }
                Bead(L("goovie_capture"), "camera.badge.ellipsis", .lime) {
                    session.captureKeyframe()
                    session.showTimeline = false
                }.disabled(session.state.keyframes.count >= 64)
            }
            if session.tool == .pins {
                lever("Reach", $session.pinReach, 0.5...3)
                lever("Rubber", $session.pinRubber, 0...1)
                Button(L("Clear Hold Pins")) { session.holds = [] }.frame(minHeight: 44)
            } else {
                if session.portalsEnabled && session.portalPoints.count < 2 {
                    Text(L(session.portalPoints.isEmpty ? "tool_portals_place_a" : "tool_portals_place_b"))
                }
                if session.tool == .fuse {
                    HStack {
                        Button(L("fusion_change_photo")) { session.importFusion() }
                        if session.fusion != nil {
                            Button(L("fusion_remove_photo"), role: .destructive) {
                                session.setFusion(nil)
                                session.tool = .smear
                            }
                        }
                    }.frame(minHeight: 44)
                } else if session.tool == .echo && session.echoAnchor != nil {
                    Button(L("Choose New Echo Source")) { session.echoAnchor = nil }.frame(minHeight: 44)
                } else if session.tool == .rewind {
                    Menu(L("Show Captured Frames")) {
                        ForEach(session.state.keyframes.indices, id: \.self) { i in
                            Button(LF("Frame %d", i + 1)) { session.selectedKeyframe = i }
                        }
                    }.frame(minHeight: 44)
                }
                lever("Size", $session.radius, 0.04...0.28)
                lever("Strength", $session.strength, 0.05...1)
            }
        }.padding(.horizontal, 8)
            .sensoryFeedback(.selection, trigger: session.tool)
            .alert(title(session.tool), isPresented: $help) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text(([L("tool_info_" + session.tool.rawValue.lowercased())] +
                      (session.tool == .pins ? [] : ["info_mirror", "info_sectors", "info_portals", "info_punch"].map(L)))
                    .joined(separator: "\n\n"))
            }
    }

    private func title(_ tool: BrushTool) -> String { L("tool_" + tool.rawValue.lowercased()) }

    private func tool(row: Int, column: Int) -> some View {
        let tool = Self.rows[row][column]
        return Bead(title(tool), Self.symbols[row * 8 + column], Self.tints[(row * 8 + column) % Self.tints.count],
                    active: session.tool == tool) {
            session.finishStroke()
            session.echoAnchor = nil
            session.holds = []
            session.tool = tool
            session.compareOriginal = false
            session.requestRender()
            if tool == .fuse && session.fusion == nil { session.importFusion() }
            if tool == .rewind && session.selectedKeyframe == nil { session.selectedKeyframe = session.state.keyframes.indices.last }
        }.disabled(tool == .rewind && session.state.keyframes.isEmpty)
            .accessibilityHint(L("tool_info_" + tool.rawValue.lowercased()))
    }

    private func lever(_ name: String, _ value: Binding<Float>, _ range: ClosedRange<Float>) -> some View {
        HStack {
            Text(L(name)).font(.subheadline).foregroundStyle(Color.dim).frame(minWidth: 76, alignment: .leading)
            Slider(value: value, in: range, onEditingChanged: { preview = $0 })
                .tint(.candy).accessibilityLabel(L(name))
                .accessibilityValue(Text(Double(value.wrappedValue), format: .percent))
        }.frame(minHeight: 44).padding(.horizontal, 8)
    }
}

struct Frames: View {
    @ObservedObject var session: EditorSession
    private var count: Int { session.state.keyframes.count }

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Bead(L("goovie_capture"), "camera.fill", .lime) { session.captureKeyframe() }.disabled(count >= 64)
                Text("\(count) / 64").font(.caption.monospacedDigit())
                Spacer()
                Button(L("Live")) {
                    if session.playing { session.togglePlayback() }
                    session.live = true
                    session.requestRender()
                }.disabled(session.live).frame(minHeight: 44)
                Bead(L(session.playing ? "Pause" : "Play"), session.playing ? "pause.fill" : "play.fill", .candy) {
                    session.togglePlayback()
                }.disabled(count < 2)
            }
            if count == 0 { Text(L("goovie_empty_hint")).foregroundStyle(Color.dim) }
            else {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        LazyHStack {
                            ForEach(0..<count, id: \.self) { i in
                                Button { session.selectFrame(i) } label: {
                                    VStack {
                                        FrameThumbnail(session: session, index: i)
                                        Text("\(i + 1)").font(.caption.monospacedDigit())
                                    }.padding(3).background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(
                                            session.selectedKeyframe == i ? Color.candy : .clear, lineWidth: 2))
                                }.id(i).accessibilityLabel(LF("Frame %d", i + 1))
                                    .accessibilityAddTraits(session.selectedKeyframe == i ? .isSelected : [])
                            }
                        }.padding(2)
                    }.onChange(of: session.selectedKeyframe) { _, i in if let i { reader.scrollTo(i) } }
                }
                if count == 1 { Text(L("goovie_hint_needs_second")).font(.caption) }
                else {
                    Slider(value: Binding(get: { session.scrub }, set: {
                        if session.playing { session.togglePlayback() }
                        session.live = false
                        session.scrub = $0
                        session.requestRender()
                    }), in: 0...Double(max(1, count - 1))).accessibilityLabel(L("Animation position"))
                }
            }
            if let i = session.selectedKeyframe, session.state.keyframes.indices.contains(i) {
                HStack(spacing: 0) {
                    Bead(L("goovie_move_earlier"), "arrow.left") { session.moveFrame(-1) }.disabled(i == 0)
                    Bead(L("goovie_move_later"), "arrow.right") { session.moveFrame(1) }.disabled(i + 1 >= count)
                    Spacer()
                    Button(L("Update Frame")) { session.updateKeyframe() }
                        .frame(minHeight: 44)
                        .disabled(!session.live || (session.currentRevision == session.state.keyframes[i].revision
                            && session.state.globals == session.state.keyframes[i].globals))
                    Spacer()
                    Bead(L("goovie_delete"), "trash", .orangeGoo) { session.deleteFrame() }
                }
                Picker(L("Change Easing"), selection: EditorBindings.keyframeEasing(session: session, index: i)) {
                    ForEach(Easing.allCases) { Text(L($0.title)).tag($0) }
                }.pickerStyle(.segmented)
                if !session.live {
                    Text(L("Tap Live or edit the photo before updating this frame."))
                        .font(.footnote).foregroundStyle(Color.dim)
                }
            }
        }
    }
}
