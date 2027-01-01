import SwiftUI

/// Whether a speaker plays along with the music on screen; a tap adds it or takes it out.
struct SpeakerMark: View {
    enum Role {
        /// Holds the queue, so it cannot leave.
        case leader
        case companion
        case available
    }

    let role: Role
    let isChanging: Bool
    /// Without its ring until hovered: under a group that has a mark of its own.
    var isQuiet = false
    /// Spoken, and the Mac's tooltip.
    let hint: String
    let label: String
    let accessibilityID: String
    let action: () -> Void

    @State private var isHovered = false

    static let size: CGFloat = 24

    var body: some View {
        Group {
            if role == .leader {
                // No disabled button: it would dim the mark of the one speaker that always plays.
                mark
                    .hitTarget(DS.HitTarget.glyph)
                    .accessibilityElement()
                    .accessibilityAddTraits(.isImage)
            } else {
                Button(action: action) {
                    mark
                        .hitTarget(DS.HitTarget.glyph)
                }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
            }
        }
        // A finger's target goes past the mark, which keeps its place in the column.
        .padding(.horizontal, min(0, (Self.size - DS.HitTarget.glyph) / 2))
        .help(hint)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityValue(isOn ? "on" : "off")
        .accessibilityIdentifier(accessibilityID)
    }

    private var isOn: Bool { role != .available }

    private var mark: some View {
        ZStack {
            Circle()
                .fill(fill)
            Circle()
                .strokeBorder(Color.white.opacity(ringOpacity), lineWidth: 1)
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(isOn ? .black : isHovered ? .white : DS.Colors.textSecondary)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: Self.size, height: Self.size)
        .overlay {
            if isChanging {
                Spinner(size: Self.size + 7, lineWidth: 1.5)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: DS.Animation.quick), value: isHovered)
    }

    private var ringOpacity: Double {
        if isOn { return 0 }
        return isHovered ? 0.5 : isQuiet ? 0 : 0.22
    }

    private var fill: Color {
        guard isOn else { return isHovered ? DS.Colors.surfaceElevated : .clear }
        return isHovered && role == .companion ? DS.Colors.accent.opacity(0.75) : DS.Colors.accent
    }

    private var icon: String {
        switch role {
        case .leader: DS.Icons.musicNote
        case .companion: isHovered ? DS.Icons.leave : DS.Icons.checkmark
        case .available: DS.Icons.join
        }
    }
}
