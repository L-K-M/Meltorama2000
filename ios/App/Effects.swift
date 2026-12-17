import MeltoramaCore
import SwiftUI

struct LeverPanel: View {
    @ObservedObject var session: EditorSession
    private let titles = ["Bulge", "Twirl", "Squeeze", "Stretch", "Spike", "Static"]
    private var maximumRate: Int {
        let spec = MovieSpec(keyframeCount: max(2, session.state.keyframes.count))
        return GlobalWobble.maxSafeRate(loopSeconds: spec.durationSeconds)
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(titles.indices, id: \.self) { i in
                let title = L(titles[i])
                let wobble = session.state.wobble.levers[i]
                HStack {
                    Text(title).font(.subheadline).frame(minWidth: 76, alignment: .leading)
                    Slider(value: Binding(get: { session.state.globals[i] }, set: { value in
                        session.edit("Adjust Effect") { $0.globals[i] = abs(value) < 0.025 ? 0 : value }
                    }), in: -1...1).accessibilityLabel(title)
                    Button {
                        session.edit("Adjust Effect") { $0.globals[i] = 0 }
                    } label: {
                        Text(Double(session.state.globals[i]), format: .percent).monospacedDigit()
                            .font(.caption).frame(minWidth: 44, minHeight: 44)
                    }.accessibilityLabel(LF("Reset %@", title))
                    Menu {
                        ForEach(0...maximumRate, id: \.self) { rate in
                            Button(rate == 0 ? L("Off") : "\(rate)×") {
                                session.edit("Change Wobble") {
                                    $0.wobble.levers[i] = LeverWobble(rate: rate, depth: wobble.depth > 0 ? wobble.depth : 0.35)
                                }
                            }
                        }
                    } label: {
                        if wobble.rate == 0 {
                            Image(systemName: "waveform.path").frame(width: 44, height: 44)
                        } else {
                            Text("\(min(wobble.rate, maximumRate))×").frame(width: 44, height: 44).foregroundStyle(Color.lime)
                        }
                    }.accessibilityLabel(LF("Animate %@", title))
                }
                if wobble.rate != 0 {
                    HStack {
                        Text(L("Depth")).font(.caption)
                        Slider(value: Binding(get: { session.state.wobble.levers[i].depth }, set: { value in
                            session.edit("Animation Depth") { $0.wobble.levers[i].depth = value }
                        })).accessibilityLabel(L("Animation Depth")).tint(.lime)
                    }.padding(.leading, 16).frame(minHeight: 44)
                }
            }
            Button(L("lever_zero_all")) {
                session.edit("Zero All") { state in
                    for i in titles.indices { state.globals[i] = 0 }
                    state.wobble = GlobalWobble()
                }
            }.frame(minHeight: 44)
        }
    }
}

struct LensPanel: View {
    @ObservedObject var session: EditorSession

    var body: some View {
        VStack(spacing: 8) {
            let lenses = session.state.globals.lenses
            HStack {
                ForEach(lenses.indices, id: \.self) { index in
                    Bead(LF("Lens %d", index + 1), "\(index + 1).circle", .ice, active: session.selectedLens == index) {
                        session.selectedLens = index
                    }
                }
                Spacer()
                Text("\(lenses.count) / 4").font(.caption)
            }
            if let i = session.selectedLens, lenses.indices.contains(i) {
                Picker(L("Type"), selection: EditorBindings.lens(session: session, index: i,
                        keyPath: \.type, fallback: .bulge, name: "Change Lens")) {
                    ForEach(LensType.allCases) { Text(L("Lens \($0.title)")).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    Text(L("Size")).frame(minWidth: 76, alignment: .leading)
                    Slider(value: EditorBindings.lens(session: session, index: i, keyPath: \.radius,
                        fallback: 0.18, name: "Resize Lens"), in: 0.06...0.45).accessibilityLabel(L("Size"))
                }.frame(minHeight: 44)
                HStack {
                    Text(L("Strength")).frame(minWidth: 76, alignment: .leading)
                    Slider(value: EditorBindings.lens(session: session, index: i, keyPath: \.strength,
                        fallback: 0, name: "Adjust Lens"), in: -1...1).accessibilityLabel(L("Strength"))
                }.frame(minHeight: 44)
                Button(L("Remove Lens"), role: .destructive) {
                    session.edit("Remove Lens") {
                        guard $0.globals.lenses.indices.contains(i) else { return }
                        $0.globals.lenses.remove(at: i)
                    }
                    session.selectedLens = nil
                }.frame(minHeight: 44)
            } else {
                Text(L(lenses.count == 4 ? "funhouse_full" : "funhouse_empty")).foregroundStyle(Color.dim)
            }
        }
    }
}
