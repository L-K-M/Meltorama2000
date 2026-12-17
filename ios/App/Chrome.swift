import SwiftUI

extension Color {
    init(rgb value: Int) {
        self.init(red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255,
                  blue: Double(value & 255) / 255)
    }
    static let deck = Color(rgb: 0x0B0E1C)
    static let ice = Color(rgb: 0x35E3F2)
    static let candy = Color(rgb: 0xFF3D9E)
    static let lime = Color(rgb: 0xA6F03F)
    static let violet = Color(rgb: 0xB86BFF)
    static let orangeGoo = Color(rgb: 0xFF9A2E)
    static let dim = Color(rgb: 0xA7B7D8)
    static let steel = Color(rgb: 0x8494B8)
    static let rim = AngularGradient(colors: [.steel, .white, Color(rgb: 0x39456B), .steel,
                                                .white, Color(rgb: 0x39456B), .steel], center: .center)
}

struct Plate: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(LinearGradient(colors: [Color(rgb: 0x2C3757), Color(rgb: 0x161C33), .deck],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(
                LinearGradient(colors: [.steel, .deck], startPoint: .top, endPoint: .bottom)))
            .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
    }
}

struct Dome: View {
    let tint: Color
    var active = false
    var body: some View {
        Capsule().fill(Color.rim)
            .overlay(Capsule().fill(Color.deck).padding(2))
            .overlay(Capsule().fill(RadialGradient(colors: [
                tint.opacity(active ? 1 : 0.62), tint.opacity(active ? 0.86 : 0.20)],
                center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: 48)).padding(3))
            .overlay(Capsule().fill(LinearGradient(colors: [.white.opacity(0.32), .clear],
                startPoint: .topLeading, endPoint: .center)).padding(4))
            .shadow(color: .black.opacity(0.65), radius: 2, y: 2)
    }
}

struct Bead: View {
    let label: String
    let symbol: String
    var color: Color = .ice
    var active = false
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ label: String, _ symbol: String, _ color: Color = .ice, active: Bool = false,
         action: @escaping () -> Void) {
        self.label = label
        self.symbol = symbol
        self.color = color
        self.active = active
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color.deck : Color.white)
                .frame(width: 38, height: 38)
                .background(Dome(tint: color, active: active))
                .overlay(alignment: .bottomTrailing) {
                    if active {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white, Color.deck)
                    }
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).opacity(enabled ? 1 : 0.38)
            .accessibilityLabel(label).accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct Horizon: View {
    var body: some View {
        Canvas { context, size in
            let y = size.height * 0.47
            var lines = Path()
            for i in -10...10 {
                let offset = CGFloat(i) * size.width / 8
                lines.move(to: CGPoint(x: size.width / 2 + offset * 0.16, y: y))
                lines.addLine(to: CGPoint(x: size.width / 2 + offset, y: size.height))
            }
            for i in 0...14 {
                let row = y + pow(CGFloat(i) / 14, 2) * (size.height - y)
                lines.move(to: CGPoint(x: 0, y: row))
                lines.addLine(to: CGPoint(x: size.width, y: row))
            }
            context.stroke(lines, with: .color(Color(rgb: 0x2A3B77).opacity(0.64)), lineWidth: 0.8)
        }.background(LinearGradient(colors: [.deck, Color(rgb: 0x101630), .black],
                                    startPoint: .top, endPoint: .bottom)).ignoresSafeArea()
    }
}
