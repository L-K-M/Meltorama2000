import SwiftUI
import MeltoramaCore

/// SwiftUI can read retained bindings after their inspector has disappeared.
/// Validate the captured selection at every read and write, rather than only
/// in the view's conditional branch, so delete/crop/undo cannot index stale UI.
enum EditorBindings {
    static func keyframeEasing(session: EditorSession, index: Int) -> Binding<Easing> {
        Binding(get: {
            guard session.selectedKeyframe == index, session.state.keyframes.indices.contains(index) else { return .linear }
            return session.state.keyframes[index].easing
        }, set: { value in
            guard session.selectedKeyframe == index, session.state.keyframes.indices.contains(index) else { return }
            session.edit("Change Easing") { state in
                guard state.keyframes.indices.contains(index) else { return }
                state.keyframes[index].easing = value
            }
        })
    }

    static func lens<Value>(session: EditorSession, index: Int, keyPath: WritableKeyPath<Lens, Value>,
                            fallback: Value, name: String) -> Binding<Value> {
        Binding(get: {
            guard session.selectedLens == index, session.state.globals.lenses.indices.contains(index) else { return fallback }
            return session.state.globals.lenses[index][keyPath: keyPath]
        }, set: { value in
            guard session.selectedLens == index, session.state.globals.lenses.indices.contains(index) else { return }
            session.edit(name) { state in
                guard state.globals.lenses.indices.contains(index) else { return }
                state.globals.lenses[index][keyPath: keyPath] = value
            }
        })
    }
}
