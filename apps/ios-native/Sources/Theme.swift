import SwiftUI
import Observation
import UIKit

// Every colour the app draws comes from a Theme. Views never hardcode colours:
// they read `ThemeStore.shared.palette(scheme)`, so presets and user overrides
// apply everywhere at once.
struct ColorToken: Codable, Equatable {
    var light: String
    var dark: String
    func resolve(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? dark : light) }
}

struct Theme: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var canvas: ColorToken
    var surface: ColorToken
    var accent: ColorToken
    var onAccent: ColorToken
    var blue: ColorToken
    var up: ColorToken
    var down: ColorToken
    var amber: ColorToken
    var purple: ColorToken
    // Blurred backdrop colours behind glass, for an up day and a down day.
    var ambientUp: [ColorToken]
    var ambientDown: [ColorToken]

    static let lagoon = Theme(
        id: "lagoon", name: "Lagoon",
        canvas: .init(light: "F5F9FA", dark: "111B20"), surface: .init(light: "FFFFFF", dark: "1C2A30"),
        accent: .init(light: "29756F", dark: "9EDBD4"), onAccent: .init(light: "FFFFFF", dark: "072522"),
        blue: .init(light: "2961A8", dark: "8CC2FF"), up: .init(light: "1F6E4A", dark: "7DD6A8"),
        down: .init(light: "A8402E", dark: "FFA891"), amber: .init(light: "875914", dark: "FCC76E"),
        purple: .init(light: "7352AD", dark: "C2ADF7"),
        ambientUp: [.init(light: "8FDCD2", dark: "1F8F86"), .init(light: "A9C9F5", dark: "2A5FA8"), .init(light: "BDECCB", dark: "3FBF9A")],
        ambientDown: [.init(light: "F5CBA4", dark: "B0683A"), .init(light: "E6C1DF", dark: "7A4A78"), .init(light: "F6DFAE", dark: "C9904A")])
    static let dusk = Theme(
        id: "dusk", name: "Dusk",
        canvas: .init(light: "F7F6FB", dark: "14131F"), surface: .init(light: "FFFFFF", dark: "201E30"),
        accent: .init(light: "5B4BB5", dark: "B9AEFF"), onAccent: .init(light: "FFFFFF", dark: "14102E"),
        blue: .init(light: "2961A8", dark: "8CC2FF"), up: .init(light: "1F6E4A", dark: "7DD6A8"),
        down: .init(light: "A8402E", dark: "FFA891"), amber: .init(light: "875914", dark: "FCC76E"),
        purple: .init(light: "8A3F9E", dark: "E3A8F2"),
        ambientUp: [.init(light: "C9C0F7", dark: "4B3FA8"), .init(light: "A9C9F5", dark: "2A5FA8"), .init(light: "E4C4F2", dark: "7A3F98")],
        ambientDown: [.init(light: "F5CBA4", dark: "9A5A3A"), .init(light: "E6C1DF", dark: "7A4A78"), .init(light: "F2C4C4", dark: "8A4450")])
    static let ember = Theme(
        id: "ember", name: "Ember",
        canvas: .init(light: "FBF7F3", dark: "1C1512"), surface: .init(light: "FFFFFF", dark: "2B211C"),
        accent: .init(light: "A3531F", dark: "F2B48A"), onAccent: .init(light: "FFFFFF", dark: "2E1505"),
        blue: .init(light: "2961A8", dark: "8CC2FF"), up: .init(light: "1F6E4A", dark: "7DD6A8"),
        down: .init(light: "A8402E", dark: "FFA891"), amber: .init(light: "875914", dark: "FCC76E"),
        purple: .init(light: "7352AD", dark: "C2ADF7"),
        ambientUp: [.init(light: "F6D3B0", dark: "A8602E"), .init(light: "F2E0A8", dark: "8A7A2A"), .init(light: "CDE8C0", dark: "4F8A4A")],
        ambientDown: [.init(light: "F2C4C4", dark: "8A4450"), .init(light: "E6C1DF", dark: "7A4A78"), .init(light: "F5CBA4", dark: "9A5A3A")])
    static let presets = [lagoon, dusk, ember]
}

// Non-colour tokens. Not user-editable yet, but kept here so layouts share them.
enum Metrics {
    static let page: CGFloat = 20
    static let section: CGFloat = 26
    static let cardPadding: CGFloat = 20
    static let cardRadius: CGFloat = 28
    static let rowRadius: CGFloat = 24
    static let tile: CGFloat = 40
    static let tileRadius: CGFloat = 12
}

struct ThemePalette {
    let canvas, surface, accent, onAccent, blue, up, down, amber, purple: Color
    let ambientUp, ambientDown: [Color]
    var row: Color { surface.opacity(0.6) }
}

@MainActor @Observable final class ThemeStore {
    static let shared = ThemeStore()
    private let defaults = UserDefaults.standard
    var presetID: String { didSet { defaults.set(presetID, forKey: "theme.preset") } }
    // User override of the accent, as light/dark hex. Nil means the preset's accent.
    var customAccent: ColorToken? { didSet { defaults.set(customAccent.flatMap { try? JSONEncoder().encode($0) }, forKey: "theme.accent") } }
    var appearance: String { didSet { defaults.set(appearance, forKey: "theme.appearance") } }

    private init() {
        presetID = defaults.string(forKey: "theme.preset") ?? Theme.lagoon.id
        customAccent = defaults.data(forKey: "theme.accent").flatMap { try? JSONDecoder().decode(ColorToken.self, from: $0) }
        appearance = defaults.string(forKey: "theme.appearance") ?? "system"
    }
    var theme: Theme {
        var theme = Theme.presets.first { $0.id == presetID } ?? .lagoon
        if let customAccent { theme.accent = customAccent }
        return theme
    }
    var preferredScheme: ColorScheme? { appearance == "light" ? .light : appearance == "dark" ? .dark : nil }
    func palette(_ scheme: ColorScheme) -> ThemePalette {
        let t = theme
        return ThemePalette(
            canvas: t.canvas.resolve(scheme), surface: t.surface.resolve(scheme), accent: t.accent.resolve(scheme),
            onAccent: t.onAccent.resolve(scheme), blue: t.blue.resolve(scheme), up: t.up.resolve(scheme),
            down: t.down.resolve(scheme), amber: t.amber.resolve(scheme), purple: t.purple.resolve(scheme),
            ambientUp: t.ambientUp.map { $0.resolve(scheme) }, ambientDown: t.ambientDown.map { $0.resolve(scheme) })
    }
}

extension Color {
    init(hex: String) {
        let value = UInt64(hex, radix: 16) ?? 0
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}

// Colour field behind glass. Liquid Glass needs something to refract; the mood
// follows the day so the app feels different when you come back. Colour pools at
// the top and settles into the canvas lower down, so lists stay easy to read.
struct AmbientBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var down = false
    var body: some View {
        let palette = ThemeStore.shared.palette(scheme)
        let tones = down ? palette.ambientDown : palette.ambientUp
        let canvas = palette.canvas
        // A wash, not a poster: tones sit close to the canvas, gather near the top and are gone by mid-screen,
        // so figures and lists read against a near-plain ground while glass still has colour to pick up.
        let glow = tones.map { $0.mix(with: canvas, by: scheme == .dark ? 0.68 : 0.5) }
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate / 14
            let drift = Float(sin(t)) * 0.04, sway = Float(cos(t * 0.8)) * 0.03
            MeshGradient(width: 3, height: 4, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.22 + sway], [0.5 + drift, 0.26 - sway], [1, 0.2 + drift],
                [0, 0.52 - drift], [0.5 - sway, 0.55 + drift], [1, 0.5 + sway],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: [
                glow[0], glow[0].mix(with: glow[1], by: 0.5), glow[1],
                canvas.mix(with: glow[2], by: 0.55), canvas.mix(with: glow[0], by: 0.35), canvas.mix(with: glow[1], by: 0.5),
                canvas.mix(with: glow[2], by: 0.12), canvas, canvas.mix(with: glow[1], by: 0.1),
                canvas, canvas, canvas,
            ], smoothsColors: true)
        }
        .ignoresSafeArea().animation(.smooth(duration: 0.8), value: down).accessibilityHidden(true)
    }
}

extension View {
    func glassCard(padding: CGFloat = Metrics.cardPadding) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: Metrics.cardRadius))
    }
    func sectionHeader() -> some View {
        font(.footnote.weight(.semibold)).textCase(.uppercase).kerning(0.5).foregroundStyle(.secondary).padding(.horizontal, 6)
    }
}

// Search field that lives in the content. Pages inside a swipeable container cannot own the navigation bar's search.
struct InlineSearchField: View {
    @Binding var text: String
    let prompt: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).autocorrectionDisabled().submitLabel(.search)
            if !text.isEmpty { Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }.labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.plain) }
        }.padding(.horizontal, 14).frame(minHeight: 44).glassEffect(.regular, in: .capsule)
    }
}

extension View {
    @ViewBuilder func unless<Changed: View>(_ skip: Bool, _ change: (Self) -> Changed) -> some View { if skip { self } else { change(self) } }
}

struct RowGroup<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(ThemeStore.shared.palette(scheme).row, in: .rect(cornerRadius: Metrics.rowRadius))
            .overlay(RoundedRectangle(cornerRadius: Metrics.rowRadius).strokeBorder(Color.primary.opacity(0.06)))
    }
}
