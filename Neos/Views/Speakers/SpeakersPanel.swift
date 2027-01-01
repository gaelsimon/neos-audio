import SwiftUI
import NeosDomain

/// Where the music plays, then every other speaker, each one tap away from playing along.
struct SpeakersPanel: View {
    enum Style {
        case page
        /// From the Mac's player bar: narrow, with the names above their sliders.
        case popover
    }

    let state: AppState
    let playerVM: PlayerViewModel
    let speakerVM: SpeakerListViewModel
    let groupVM: GroupViewModel
    var style: Style = .page

    @State private var renamingSetID: Int?
    /// A finger already on its way would land on the row that took the place of the one it aimed at.
    @State private var areRowsMoving = false
    @Namespace private var rows
    @Environment(\.isCompactLayout) private var isCompactLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isNarrow: Bool { style == .popover || isCompactLayout }

    var body: some View {
        let sets = groupVM.layout
        let current = sets.first { set in state.selectedPlayerID.map(set.pids.contains) ?? false }
        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
            if let current {
                CurrentSpeakersCard(
                    state: state, playerVM: playerVM, speakerVM: speakerVM, groupVM: groupVM,
                    set: current, isNarrow: isNarrow, isBare: style == .popover, renamingSetID: $renamingSetID, rows: rows
                )
            }
            otherSpeakers(sets, current: current)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: sets)
        .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: current?.id)
        .allowsHitTesting(!areRowsMoving)
        .onChange(of: sets.map(\.pids)) { areRowsMoving = true }
        .task(id: sets.map(\.pids)) {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { areRowsMoving = false }
        }
        .onAppear { groupVM.loadVolumes() }
    }

    // MARK: - Shortcuts

    /// Every speaker at once, and the sets named before.
    @ViewBuilder
    private func shortcuts(for current: SpeakerSet, sets: [SpeakerSet]) -> some View {
        let everyone = sets.flatMap(\.pids)
        let isChanging = groupVM.isChanging(everyone)
        let showsEverywhere = everyone.count > 2 && current.pids.count < everyone.count
        let saved = groupVM.savedGroups(for: current)
        let canName = current.isGroup && !groupVM.isNamed(current)
        if showsEverywhere || !saved.isEmpty || canName {
            WrapLayout(spacing: DS.Spacing.sm) {
                if showsEverywhere {
                    SpeakerChip(
                        title: "Everywhere", icon: DS.Icons.speakerGroup, accessibilityID: AccessibilityID.Group.everywhere
                    ) { groupVM.groupEverySpeaker(with: current.leaderPID) }
                }
                ForEach(saved) { group in
                    SpeakerChip(
                        title: group.name, icon: DS.Icons.speakerGrouped, accessibilityID: AccessibilityID.Group.saved(group.name)
                    ) { groupVM.regroup(group, with: current.leaderPID) }
                        .contextMenu {
                            Button("Forget \(group.name)", role: .destructive) { groupVM.forget(group) }
                        }
                }
                if canName {
                    SpeakerChip(
                        title: "Save This Group", icon: DS.Icons.join, isOutlined: true,
                        accessibilityID: AccessibilityID.Group.renameButton(current.id)
                    ) { renamingSetID = current.id }
                        .disabled(isChanging)
                }
            }
            .padding(.horizontal, style == .popover ? DS.Spacing.lg : 0)
        }
    }

    // MARK: - The other speakers

    @ViewBuilder
    private func otherSpeakers(_ sets: [SpeakerSet], current: SpeakerSet?) -> some View {
        let others = sets.filter { $0.id != current?.id }
        if let current { shortcuts(for: current, sets: sets) }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text(current == nil ? "Speakers" : "Also play on")
                    .typography(.sidebarSection)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, DS.Spacing.lg)
                SpeakerCard(isBare: style == .popover) {
                    VStack(alignment: .leading, spacing: isNarrow ? 0 : DS.Spacing.xxs) {
                        ForEach(others) { set in
                            if set.isGroup {
                                OtherGroupRows(
                                    state: state, speakerVM: speakerVM, groupVM: groupVM,
                                    set: set, currentLeader: current?.leaderPID, isNarrow: isNarrow, rows: rows
                                )
                            } else {
                                OtherSpeakerRow(
                                    state: state, speakerVM: speakerVM, groupVM: groupVM,
                                    pid: set.leaderPID,
                                    currentLeader: current?.leaderPID, isNarrow: isNarrow
                                )
                                .matchedGeometryEffect(id: set.leaderPID, in: rows, properties: .position)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// The surface behind a block of speakers; the popover is a surface already.
struct SpeakerCard<Content: View>: View {
    let isBare: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, DS.Spacing.lg)
            .padding(.vertical, isBare ? 0 : DS.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if !isBare {
                    RoundedRectangle(cornerRadius: DS.Radius.xl).fill(DS.Colors.surface)
                }
            }
    }
}

private struct SpeakerChip: View {
    let title: String
    let icon: String
    var isOutlined = false
    let accessibilityID: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs + DS.Spacing.xxs) {
                Image(systemName: icon)
                    .font(DS.IconFont.smEmphasis)
                    .foregroundStyle(isOutlined ? DS.Colors.textTertiary : DS.Colors.accent)
                Text(title)
                    .typography(.secondaryEmphasis, color: isHovered ? .white : DS.Colors.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, DS.Spacing.md)
            .frame(height: 30)
            .background(isOutlined ? .clear : isHovered ? DS.Colors.surfaceElevated : DS.Colors.surface, in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    Color.white.opacity(isHovered ? 0.3 : 0.14),
                    style: StrokeStyle(lineWidth: 1, dash: isOutlined ? [4, 3] : [])
                )
            }
            .hitTarget(DS.HitTarget.glyph)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityIdentifier(accessibilityID)
    }
}
