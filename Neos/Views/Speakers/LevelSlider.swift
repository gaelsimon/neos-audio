import SwiftUI

/// A volume with its figure. It follows the speaker's `level` whenever it is not being dragged.
struct LevelSlider: View {
    /// Nil until the speaker has answered.
    let level: Int?
    let label: String
    var maximum = 100
    var accessibilityID: String?
    var onEditingChanged: (Bool) -> Void = { _ in /* most sliders have nothing to hold back */ }
    let onChange: (Int) -> Void

    /// Room for "100".
    static let figureWidth: CGFloat = 28

    @State private var dragged: Double?

    private var shown: Double { dragged ?? Double(level ?? 0) }

    var body: some View {
        HStack(spacing: DS.Spacing.sm) {
            AccentSlider(
                value: shown,
                bounds: 0...Double(max(maximum, 1)),
                label: label,
                onEditingChanged: { editing in
                    dragged = editing ? shown : nil
                    onEditingChanged(editing)
                },
                onChange: { value in
                    if dragged != nil { dragged = value }
                    onChange(Int(value.rounded()))
                }
            )
            .modifier(OptionalAccessibilityID(id: accessibilityID))

            Text(level == nil ? "–" : "\(Int(shown.rounded()))")
                .typography(.secondary)
                .monospacedDigit()
                .frame(width: Self.figureWidth, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .disabled(level == nil)
    }
}
