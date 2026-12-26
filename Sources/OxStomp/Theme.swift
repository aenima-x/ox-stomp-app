import SwiftUI

// All artwork in this app is drawn in code.

enum Theme {
    static let amber = Color(red: 1.0, green: 0.66, blue: 0.26)
    static let red = Color(red: 1.0, green: 0.23, blue: 0.18) // lamps of switches that are on
    static let cream = Color(red: 0.93, green: 0.89, blue: 0.81)
    static let dim = Color(red: 0.62, green: 0.58, blue: 0.52)
    static let background = LinearGradient(colors: [Color(red: 0.13, green: 0.115, blue: 0.105), Color(red: 0.07, green: 0.062, blue: 0.058)], startPoint: .top, endPoint: .bottom)
    static let well = Color(red: 0.05, green: 0.045, blue: 0.042)
    static func label(_ size: CGFloat = 10) -> Font { .system(size: size, weight: .semibold, design: .rounded) }
}

struct Panel<Content: View, Trailing: View>: View {
    let title: String, trailing: Trailing, content: Content
    init(_ title: String, trailing: Trailing, @ViewBuilder content: () -> Content) { self.title = title; self.trailing = trailing; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(title.uppercased()).font(Theme.label(11)).tracking(1.4).foregroundStyle(Theme.cream).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                trailing
            }.frame(height: 22)
            content.frame(maxWidth: .infinity)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [Color(red: 0.205, green: 0.185, blue: 0.17), Color(red: 0.135, green: 0.122, blue: 0.113)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom)))
                .shadow(color: .black.opacity(0.45), radius: 7, y: 4)
        }
    }
}
extension Panel where Trailing == EmptyView {
    init(_ title: String, @ViewBuilder content: () -> Content) { self.init(title, trailing: EmptyView(), content: content) }
}

struct Lamp: View {
    let on: Bool
    var size: CGFloat = 8
    var color = Theme.amber
    var body: some View {
        Circle().fill(on ? color : Color(red: 0.25, green: 0.17, blue: 0.1)).frame(width: size, height: size)
            .overlay(Circle().fill(.white.opacity(on ? 0.55 : 0.1)).frame(width: size * 0.35).offset(x: -size * 0.13, y: -size * 0.15))
            .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 0.5))
            .shadow(color: on ? color.opacity(0.9) : .clear, radius: size * 0.6)
    }
}

/// A small push button with its own lamp, for on/off controls.
struct LampButton: View {
    @ObservedObject var model: OxModel
    let label: String, keys: [String]
    var inverted = false, wide = false
    var body: some View {
        if let c = model.controls[keys[0]] {
            let on = c.isOn != inverted
            LampToggle(label: label, on: on, wide: wide) { model.set(keys, !on != inverted ? 1 : 0) }
        }
    }
}

struct LampToggle: View {
    let label: String, on: Bool
    var wide = false
    var name: String? = nil // for accessibility, where the label is short
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { Lamp(on: on, color: Theme.red); Text(label).font(Theme.label(11)).foregroundStyle(on ? Theme.cream : Theme.dim).fixedSize() }
                .padding(.horizontal, wide ? 6 : 9).padding(.vertical, 5).frame(maxWidth: wide ? .infinity : nil, alignment: .leading)
                .background(Key(pressed: on, edge: Theme.red)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name ?? label).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle)
    }
}

struct Key: View {
    let pressed: Bool
    var edge = Theme.amber
    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(LinearGradient(colors: pressed ? [Color.black.opacity(0.55), Color.black.opacity(0.3)] : [Color.white.opacity(0.13), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(pressed ? edge.opacity(0.35) : Color.white.opacity(0.1)))
    }
}

/// A row of keys, one lit, for controls with a few positions.
struct KeyRow: View {
    let options: [String], index: Int, choose: (Int) -> Void
    var body: some View {
        HStack(spacing: 5) {
            ForEach(options.indices, id: \.self) { i in
                Button { choose(i) } label: {
                    Text(options[i]).font(Theme.label(11)).foregroundStyle(i == index ? Theme.amber : Theme.dim).lineLimit(1).fixedSize()
                        .padding(.vertical, 6).padding(.horizontal, 8).frame(maxWidth: .infinity).background(Key(pressed: i == index)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(i == index ? .isSelected : [])
            }
        }
    }
}

/// Previous / menu / next, on a dark display.
struct Chooser: View {
    let label: String, options: [String], index: Int
    var scale: CGFloat = 1
    let choose: (Int) -> Void
    private func step(_ by: Int) -> some View {
        Button { choose((index + by + options.count) % max(options.count, 1)) } label: {
            Image(systemName: by < 0 ? "chevron.left" : "chevron.right").font(.system(size: 11 * scale, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 24 * scale, height: 28 * scale).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(by < 0 ? "Previous \(label)" : "Next \(label)")
    }
    var body: some View {
        HStack(spacing: 0) {
            step(-1)
            Menu {
                ForEach(options.indices, id: \.self) { i in Button { choose(i) } label: { if i == index { Label(options[i], systemImage: "checkmark") } else { Text(options[i]) } } }
            } label: {
                Text(options.indices.contains(index) ? options[index] : "–").font(.system(size: 13 * scale, weight: .semibold, design: .rounded)).foregroundStyle(Theme.amber).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, minHeight: 28 * scale).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(label)
            step(1)
        }
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.well).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.09))))
    }
}
