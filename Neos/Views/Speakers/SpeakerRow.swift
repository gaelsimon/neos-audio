import SwiftUI
import NeosDomain

/// One speaker's line: its mark, its name, its volume. On a narrow panel the volume goes under the name.
struct SpeakerRow<Mark: View, Name: View, Trailing: View>: View {
    let isNarrow: Bool
    /// Off where the volume would only repeat another one, or says nothing of the music on screen.
    var showsLevel = true
    /// How far the row is set in; the sliders still line up.
    var indent: CGFloat = 0
    let level: LevelSlider
    @ViewBuilder let mark: Mark
    @ViewBuilder let name: Name
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: DS.Spacing.md) {
            mark
            if isNarrow {
                // A touch slider is taller than it looks: the name sits in its margin.
                VStack(alignment: .leading, spacing: showsLevel && !DS.revealsControlsOnHover ? -DS.Spacing.sm : 0) {
                    name
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if showsLevel { level }
                }
            } else if showsLevel {
                name
                    .frame(width: 188 - indent, alignment: .leading)
                level
            } else {
                name
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            trailing
        }
        .padding(.leading, indent)
        .padding(.vertical, isNarrow && showsLevel ? DS.Spacing.xs : 0)
        .frame(minHeight: DS.HitTarget.button)
    }
}

/// A speaker the music does not reach yet. Its mark brings it in; its name turns the app to it.
struct OtherSpeakerRow: View {
    let state: AppState
    let speakerVM: SpeakerListViewModel
    let groupVM: GroupViewModel
    let pid: Int
    /// Nil when no speaker is chosen, so there is nothing to join.
    let currentLeader: Int?
    let isNarrow: Bool
    /// Within a group of its own, the group's name is what turns the app to it.
    var isMember = false

    private var player: Player? { state.players.first { $0.pid == pid } }

    var body: some View {
        let name = groupVM.speakerName(pid)
        SpeakerRow(
            isNarrow: isNarrow,
            showsLevel: !isNarrow && !isMember,
            indent: isMember ? SpeakerMark.size + DS.Spacing.md : 0,
            level: SpeakerVolume(state: state, groupVM: groupVM).slider(for: pid)
        ) {
            if let currentLeader {
                let isComing = groupVM.plays([pid], with: currentLeader)
                SpeakerMark(
                    role: isComing ? .companion : .available, isChanging: groupVM.isChanging([pid]), isQuiet: isMember,
                    hint: isComing ? "Take \(name) out" : "Play along with \(groupVM.speakerName(currentLeader))", label: name,
                    accessibilityID: AccessibilityID.Group.memberToggle(pid)
                ) { groupVM.toggle([pid], with: currentLeader) }
            }
        } name: {
            if isMember {
                Text(name)
                    .typography(.bodyPrimary, color: DS.Colors.textSecondary)
                    .lineLimit(1)
            } else {
                SpeakerNameButton(name: name, isLoose: true, accessibilityID: AccessibilityID.AmpSettings.playerRow(pid)) {
                    if let player { speakerVM.selectPlayer(player) }
                }
            }
        } trailing: {
            EmptyView()
        }
        .environment(\.sliderFill, DS.Colors.textTertiary)
    }
}

/// Another group: its name and volume, then its speakers, each free to be taken into the music on screen.
struct OtherGroupRows: View {
    let state: AppState
    let speakerVM: SpeakerListViewModel
    let groupVM: GroupViewModel
    let set: SpeakerSet
    let currentLeader: Int?
    let isNarrow: Bool
    let rows: Namespace.ID

    private var name: String { groupVM.shortName(of: set) }

    var body: some View {
        SpeakerRow(
            isNarrow: isNarrow,
            level: LevelSlider(
                level: set.group.flatMap(state.volume(of:)), label: "\(name) volume", maximum: state.playback.volumeLimit ?? 100,
                onEditingChanged: { groupVM.setAdjustingVolume(of: set.pids, $0) },
                onChange: { level in set.group.map { groupVM.setVolume(level, of: $0) } }
            )
        ) {
            if let currentLeader {
                SpeakerMark(
                    role: groupVM.plays(set.pids, with: currentLeader) ? .companion : .available, isChanging: groupVM.isChanging(set.pids),
                    hint: "All play along with \(groupVM.speakerName(currentLeader))", label: name,
                    accessibilityID: AccessibilityID.Group.memberToggle(set.id) + ".all"
                ) { groupVM.toggle(set.pids, with: currentLeader) }
            }
        } name: {
            SpeakerNameButton(
                name: name, isLoose: !isNarrow,
                accessibilityID: AccessibilityID.AmpSettings.playerRow(set.id)
            ) {
                if let leader = state.players.first(where: { $0.pid == set.leaderPID }) { speakerVM.selectPlayer(leader) }
            }
        } trailing: {
            EmptyView()
        }
        .environment(\.sliderFill, DS.Colors.textTertiary)

        ForEach(set.pids, id: \.self) { pid in
            OtherSpeakerRow(
                state: state, speakerVM: speakerVM, groupVM: groupVM, pid: pid,
                currentLeader: currentLeader, isNarrow: isNarrow, isMember: true
            )
            .matchedGeometryEffect(id: pid, in: rows, properties: .position)
        }
    }
}

/// A name that turns the app to its speaker.
private struct SpeakerNameButton: View {
    let name: String
    /// As tall as its row; off above a slider, which takes the rest of the height.
    let isLoose: Bool
    let accessibilityID: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.xs) {
                Text(name)
                    .typography(.bodyPrimary)
                    .lineLimit(1)
                Image(systemName: DS.Icons.forward)
                    .font(DS.IconFont.xs)
                    .foregroundStyle(DS.Colors.textTertiary)
                    .opacity(isHovered || !DS.revealsControlsOnHover ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: isLoose ? DS.HitTarget.button : 24, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Show what plays on \(name)")
        .accessibilityLabel(name)
        .accessibilityValue("unselected")
        .accessibilityIdentifier(accessibilityID)
    }
}

/// The slider of one speaker, whichever block it is listed in.
@MainActor
struct SpeakerVolume {
    let state: AppState
    let groupVM: GroupViewModel

    /// A pair listed as a group moves both its speakers.
    func slider(for pid: Int) -> LevelSlider {
        let pair = state.groups.group(ledBy: pid).flatMap { state.multiRoomGroupIDs.contains($0.gid) ? nil : $0 }
        let pids = pair?.players.map(\.pid) ?? [pid]
        return LevelSlider(
            level: pair.flatMap(state.volume(of:)) ?? state.playerVolumes[pid],
            label: "\(groupVM.speakerName(pid)) volume",
            maximum: state.playback.volumeLimit ?? 100,
            accessibilityID: AccessibilityID.Group.speakerVolume(pid),
            onEditingChanged: { groupVM.setAdjustingVolume(of: pids, $0) },
            onChange: { level in
                if let pair {
                    groupVM.setVolume(level, of: pair)
                } else {
                    groupVM.setVolume(level, of: pid)
                }
            }
        )
    }
}
