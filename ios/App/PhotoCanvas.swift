import MeltoramaCore
import SwiftUI

struct PhotoCanvas: UIViewRepresentable {
    @ObservedObject var session: EditorSession
    @Binding var collapsed: Bool
    var preview: Bool
    var reserved: CGSize

    func makeUIView(context: Context) -> Surface {
        Surface(session: session) { collapsed = true }
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.preview = preview
        view.reserved = reserved
        view.accessibilityLabel = L("Photo canvas")
        view.accessibilityValue = L(session.mode == .brush ? session.tool.title : session.mode.rawValue)
        view.setNeedsDisplay()
    }
}

final class Surface: UIView {
    private let session: EditorSession
    private let collapse: () -> Void
    private var first: UITouch?
    private var pending: (point: CGPoint, work: DispatchWorkItem)?
    private var cursor: CGPoint?
    private var navigating = false
    private var pair: (a: UITouch, b: UITouch, center: CGPoint, angle: CGFloat, distance: CGFloat)?
    var preview = false
    var reserved = CGSize.zero
    private var drawingRect: CGRect?
    private var viewport: CGRect {
        CGRect(x: 0, y: 0, width: max(1, bounds.width - reserved.width),
               height: max(1, bounds.height - reserved.height))
    }

    init(session: EditorSession, collapse: @escaping () -> Void) {
        self.session = session
        self.collapse = collapse
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = UIColor(Color.deck)
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = [.image, .allowsDirectInteraction]
    }

    required init?(coder: NSCoder) { nil }

    private var rect: CGRect {
        if let drawingRect { return drawingRect }
        let image = session.imageSize
        let scale = min(viewport.width / max(image.width, 1), viewport.height / max(image.height, 1)) * session.zoom
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: viewport.midX + session.pan.x - size.width / 2,
                      y: viewport.midY + session.pan.y - size.height / 2, width: size.width, height: size.height)
    }

    private func normalized(_ point: CGPoint) -> CGPoint {
        CanvasGeometry.sourcePoint(point, imageRect: rect, rotation: session.rotation)
    }

    override func draw(_ box: CGRect) {
        guard let image = session.image, let context = UIGraphicsGetCurrentContext() else { return }
        let r = rect
        context.translateBy(x: r.midX, y: r.midY)
        context.rotate(by: session.rotation * .pi / 180)
        context.translateBy(x: -r.midX, y: -r.midY)
        UIImage(cgImage: image).draw(in: r)
        guard !session.compareOriginal else { return }

        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: r.minX + p.x * r.width, y: r.minY + p.y * r.height)
        }
        func ring(_ p: CGPoint, _ radius: CGFloat, _ tint: Color, fill: Bool = false) {
            let center = point(p)
            let circle = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
            if fill {
                context.setFillColor(UIColor(tint.opacity(0.25)).cgColor)
                context.fillEllipse(in: circle)
            }
            context.setStrokeColor(UIColor.black.cgColor)
            context.setLineWidth(3.5)
            context.strokeEllipse(in: circle)
            context.setStrokeColor(UIColor(tint).cgColor)
            context.setLineWidth(2)
            context.strokeEllipse(in: circle)
        }
        if session.mode == .crop, let crop = session.cropRect {
            let frame = CGRect(origin: point(crop.origin), size: CGSize(width: crop.width * r.width, height: crop.height * r.height))
            context.addRect(r)
            context.addRect(frame)
            context.setFillColor(UIColor.black.withAlphaComponent(0.6).cgColor)
            context.fillPath(using: .evenOdd)
            context.setStrokeColor(UIColor.white.cgColor)
            context.stroke(frame, width: 2)
        } else if session.mode == .lenses {
            for (i, lens) in session.state.globals.lenses.enumerated() {
                let center = CGPoint(x: CGFloat(lens.u), y: CGFloat(lens.v))
                let tint: Color = session.selectedLens == i ? .ice : .white
                ring(center, CGFloat(lens.radius) * r.height, tint)
                ring(center, 5, tint, fill: true)
            }
        } else if session.mode == .brush {
            if session.tool == .pins {
                for hold in session.holds { ring(hold, 9, .lime, fill: true) }
                if let cursor { ring(cursor, 10, .candy, fill: true) }
            } else {
                let radius = CGFloat(session.radius) * r.height
                if session.portalsEnabled {
                    for (i, p) in session.portalPoints.enumerated() { ring(p, radius, i == 0 ? .ice : .orangeGoo) }
                }
                if session.tool == .echo, let p = session.echoAnchor { ring(p, 10, .lime, fill: true) }
                if let p = cursor { ring(p, radius, .white) }
                if preview {
                    let center = normalized(CGPoint(x: viewport.midX, y: viewport.midY))
                    ring(center, radius, .candy)
                    ring(center, radius * CGFloat(session.strength), .ice, fill: true)
                }
            }
        }
    }

    // Defer a solitary down briefly. A second finger cancels it before a
    // held brush pumps or a placement tool leaves an anchor on the photo.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let active = event?.touches(for: self) ?? touches
        if active.count >= 2 {
            endDrawing(cancel: true)
            navigating = true
            let two = Array(active.prefix(2))
            setPair(two[0], two[1])
            return
        }
        guard !navigating, let touch = touches.first, rect.height > 0 else { return }
        let p = normalized(touch.location(in: self))
        guard (0...1).contains(p.x), (0...1).contains(p.y) else { return }
        first = touch
        let work = DispatchWorkItem { [weak self] in self?.beginDrawing() }
        pending = (p, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.075, execute: work)
    }

    private func beginDrawing() {
        guard let pending else { return }
        pending.work.cancel()
        self.pending = nil
        // Keep the mapping under the finger fixed while the dock hides.
        drawingRect = rect
        cursor = pending.point
        if session.mode == .brush { collapse() }
        session.beginStroke(pending.point, displayHeight: rect.height * contentScaleFactor)
        setNeedsDisplay()
    }

    private func setPair(_ a: UITouch, _ b: UITouch) {
        let p = a.location(in: self), q = b.location(in: self)
        pair = (a, b, CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2),
                atan2(q.y - p.y, q.x - p.x), max(1, hypot(q.x - p.x, q.y - p.y)))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if navigating {
            guard let old = pair else { return }
            setPair(old.a, old.b)
            guard let new = pair else { return }
            let delta = new.angle - old.angle
            let previous = session.zoom
            let dx = old.center.x - rect.midX, dy = old.center.y - rect.midY
            session.scaleZoom(by: new.distance / old.distance)
            let scale = session.zoom / previous
            session.rotation += delta * 180 / .pi
            session.pan = CGPoint(x: new.center.x - viewport.midX - scale * (dx * cos(delta) - dy * sin(delta)),
                                  y: new.center.y - viewport.midY - scale * (dx * sin(delta) + dy * cos(delta)))
        } else if let touch = first, touches.contains(touch) {
            if let pending {
                let p = normalized(touch.location(in: self))
                if hypot((p.x - pending.point.x) * rect.width, (p.y - pending.point.y) * rect.height) < 3 { return }
                beginDrawing()
            }
            for sample in event?.coalescedTouches(for: touch) ?? [touch] {
                let p = normalized(sample.location(in: self))
                session.extendStroke(p, displayHeight: rect.height * contentScaleFactor)
                cursor = p
            }
        }
        setNeedsDisplay()
    }

    private func endDrawing(cancel: Bool) {
        guard first != nil else { return }
        if !cancel { beginDrawing() }
        pending?.work.cancel()
        pending = nil
        if cursor != nil { session.finishStroke() }
        drawingRect = nil
        first = nil
        cursor = nil
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        endDrawing(cancel: false)
        pair = nil
        if event?.touches(for: self)?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) ?? true {
            navigating = false
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        endDrawing(cancel: true)
        pair = nil
        navigating = false
    }
}
