import SwiftUI
import NeosDomain

/// The music on screen and the speakers it plays on, under one volume.
struct CurrentSpeakersCard: View {
    let state: AppState
    let playerVM: PlayerViewModel
    let speakerVM: SpeakerListViewModel
    let groupVM: GroupViewModel
    let set: SpeakerSet
    let isNarrow: Bool
    let isBare: Bool
    @Binding var renamingSetID: Int?
    let rows: Namespace.ID

    @State private var confirmsPairUngroup = false
    @State private var showsPairSpeakers = false

    /// Ahead of the rows, which wait for the devices.
    private var wanted: SpeakerSet { groupVM.currentSet ?? set }
    private var name: String { groupVM.name(of: wanted) }

    private var player: Player? { state.players.first { $0.pid == set.leaderPID } }

    /// A stereo pair the devices list as a group: one speaker to the listener.
    private var pair: SpeakerGroup? {
        state.groups.group(ledBy: set.leaderPID).flatMap { state.multiRoomGroupIDs.contains($0.gid) ? nil : $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            header
            VolumeControlView(state: state, viewModel: playerVM, style: .card)
            if set.isGroup {
                Divider().overlay(DS.Colors.border)
                VStack(spacing: isNarrow ? 0 : DS.Spacing.xxs) {
                    ForEach(set.pids, id: \.self) { pid in
                        speakerRow(pid)
                            .matchedGeometryEffect(id: pid, in: rows, properties: .position)
                    }
                }
            } else if let pair, showsPairSpeakers {
                pairRows(pair)
            }
            ReceiverControls(state: state, speakerVM: speakerVM)
        }
        .padding(DS.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if !isBare { ArtworkTint(colors: state.canvasDominantColors) }
        }
        .clipShape(RoundedRectangle(cornerRadius: isBare ? 0 : DS.Radius.xl))
        .tracksArtworkColors(state)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.Group.current)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: DS.Spacing.md) {
            artwork
            VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                if renamingSetID == set.id, let group = set.group ?? pair {
                    let given = groupVM.isNamed(set) || pair != nil ? name : ""
                    GroupNameField(name: given, accessibilityID: AccessibilityID.Group.nameField(group.gid)) { newName in
                        renamingSetID = nil
                        if let newName, newName != given { groupVM.renameGroup(group, to: newName) }
                    }
                } else {
                    title
                }
                Text(track)
                    .typography(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PowerButton(state: state, speakerVM: speakerVM)
            actions
        }
    }

    private var title: some View {
        ViewThatFits(in: .horizontal) {
            Text(name)
                .lineLimit(1)
            Text(groupVM.shortName(of: wanted))
                .lineLimit(1)
            Text(groupVM.shortName(of: wanted))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .typography(.sectionHeader)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue("selected")
        .accessibilityIdentifier(AccessibilityID.AmpSettings.playerRow(set.id))
    }

    private var track: String {
        let playing = state.nowPlaying
        let parts = [playing.displayedTitle, playing.displayedStation ?? playing.artist].filter { !$0.isEmpty }
        return parts.isEmpty ? "Nothing playing" : parts.joined(separator: " · ")
    }

    private var artwork: some View {
        CachedAsyncImage(url: state.artwork(forMID: state.nowPlaying.mid, originalURL: state.nowPlaying.imageURL).base) {
            Image(systemName: DS.Icons.speakerFill)
                .font(DS.IconFont.xxl)
                .foregroundStyle(DS.Colors.textTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DS.Colors.surfaceElevated)
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.artwork))
        .accessibilityHidden(true)
    }

    /// Nothing to offer a speaker on its own.
    @ViewBuilder
    private var actions: some View {
        if set.isGroup || pair != nil {
            Menu {
                if set.group != nil || pair != nil {
                    Button("Rename…", systemImage: DS.Icons.rename) { renamingSetID = set.id }
                }
                if pair != nil {
                    Toggle("Show Each Speaker", isOn: $showsPairSpeakers)
                    Button("Ungroup…", role: .destructive) { confirmsPairUngroup = true }
                } else {
                    Button("Ungroup") { groupVM.ungroup(leader: set.leaderPID) }
                        .accessibilityIdentifier(AccessibilityID.Group.ungroupButton(set.id))
                }
            } label: {
                Image(systemName: DS.Icons.more)
                    .font(DS.IconFont.lg)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .hitTarget()
            }
            // The glyph, and not its target, meets the card's edge.
            .padding(.trailing, (16 - DS.HitTarget.button) / 2)
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Group options")
            .confirmationDialog("Ungroup \(name)?", isPresented: $confirmsPairUngroup, titleVisibility: .visible) {
                Button("Ungroup", role: .destructive) { groupVM.ungroup(leader: set.leaderPID) }
            } message: {
                Text("Each speaker goes back to playing on its own.")
            }
        }
    }

    // MARK: - Speakers

    private func speakerRow(_ pid: Int) -> some View {
        let isLeader = pid == set.leaderPID
        let isStaying = groupVM.plays([pid], with: set.leaderPID)
        let name = groupVM.speakerName(pid)
        return SpeakerRow(
            isNarrow: isNarrow,
            level: SpeakerVolume(state: state, groupVM: groupVM).slider(for: pid)
        ) {
            SpeakerMark(
                role: isLeader ? .leader : isStaying ? .companion : .available, isChanging: groupVM.isChanging([pid]),
                hint: isLeader ? "The queue is on this speaker, so it stays" : isStaying ? "Take \(name) out" : "Keep \(name) in",
                label: name,
                accessibilityID: AccessibilityID.Group.memberToggle(pid)
            ) { groupVM.toggle([pid], with: set.leaderPID) }
        } name: {
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .typography(.bodyPrimary)
                    .lineLimit(1)
                if isLeader {
                    Text("Leads the group")
                        .typography(.footnote)
                        .accessibilityHidden(true)
                }
            }
        } trailing: {
            EmptyView()
        }
    }

    private func pairRows(_ pair: SpeakerGroup) -> some View {
        VStack(spacing: 0) {
            ForEach(pair.players, id: \.pid) { member in
                SpeakerRow(
                    isNarrow: isNarrow,
                    level: LevelSlider(
                        level: state.playerVolumes[member.pid], label: "\(member.name) volume",
                        maximum: state.playback.volumeLimit ?? 100,
                        onEditingChanged: { groupVM.setAdjustingVolume(of: [member.pid], $0) },
                        onChange: { groupVM.setVolume($0, of: member.pid) }
                    )
                ) {
                    EmptyView()
                } name: {
                    Text(member.name)
                        .typography(.bodyPrimary)
                        .lineLimit(1)
                } trailing: {
                    EmptyView()
                }
            }
        }
    }
}

/// The artwork's colour fading into the card.
private struct ArtworkTint: View {
    let colors: [Color]

    var body: some View {
        ZStack {
            DS.Colors.surface
            if colors != DominantColorExtractor.defaultColors, let color = colors.first {
                LinearGradient(colors: [color.opacity(0.75), color.opacity(0)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

/// In the title's place. Return or a tap elsewhere keeps the name typed; Escape on the Mac drops it.
private struct GroupNameField: View {
    let name: String
    let accessibilityID: String
    /// Nil when dropped.
    let onFinish: (String?) -> Void

    @State private var draft = ""
    @State private var isFinished = false
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Name this group", text: $draft)
            .textFieldStyle(.plain)
            .font(DS.Font.sectionHeader.font)
            .padding(.horizontal, DS.Spacing.sm)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: DS.Radius.small))
            // Typed where the title was, so the words do not move.
            .padding(.leading, -DS.Spacing.sm)
            .frame(maxWidth: 300)
            .onChange(of: draft) { _, typed in
                draft = String(typed.prefix(GroupViewModel.maxGroupNameLength))
            }
            .focused($isFocused)
            .submitLabel(.done)
            .onSubmit { finish(draft) }
            .onAppear {
                draft = name
                // The click that opened the field still holds the focus.
                DispatchQueue.main.async { isFocused = true }
            }
            .onChange(of: isFocused) { _, isFocused in
                if !isFocused { finish(draft) }
            }
            #if os(macOS)
            .onExitCommand { finish(nil) }
            #endif
            .accessibilityIdentifier(accessibilityID)
    }

    private func finish(_ name: String?) {
        guard !isFinished else { return }
        isFinished = true
        onFinish(name)
    }
}
