import SwiftUI
import NeosDomain

/// Every speaker once: groups as blocks with their volumes, the rest one row each, the connection in the top row.
struct AmpSettingsView: View {
    let state: AppState
    @Bindable var speakerVM: SpeakerListViewModel
    @Bindable var groupVM: GroupViewModel

    @State private var renamingGroupID: Int?
    @State private var groupNameDraft = ""
    @FocusState private var isGroupNameFocused: Bool
    @State private var ungroupConfirmationID: Int?
    @State private var editorLeader: GroupEditorLeader?

    var body: some View {
        Form {
            connectionSection
            speakersSection
            ForEach(state.groups) { group in
                Section { groupRows(group) }
            }
        }
        .settingsForm()
        .pageHeading("Speakers")
        .accessibilityIdentifier(AccessibilityID.AmpSettings.view)
        .task {
            groupVM.loadGroups()
        }
        .sheet(item: $editorLeader) { leader in
            GroupEditorSheet(state: state, groupVM: groupVM, leaderPID: leader.pid)
        }
    }

    // MARK: - Connection

    private var connectionSection: some View {
        Section {
            HStack(spacing: DS.Spacing.md) {
                Image(systemName: DS.Icons.speakerFill)
                    .font(DS.IconFont.lg)
                    .foregroundStyle(state.connectedDevice == nil ? DS.Colors.textTertiary : DS.Colors.accent)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.connectedDevice.map(connectionDisplayName) ?? "Not connected")
                        .typography(.bodyPrimary)
                        .lineLimit(1)
                    if let host = state.connectedDevice?.host {
                        Text("\(connectionStatus) · \(host)")
                            .typography(.secondary)
                    }
                }
                Spacer()
                connectionMenu
            }
            .frame(minHeight: DS.HitTarget.button)
        }
    }

    private var connectionMenu: some View {
        Menu {
            Button("Refresh Speakers", systemImage: DS.Icons.refresh) { groupVM.refresh() }
                .disabled(groupVM.isLoadingGroups)
                .accessibilityIdentifier(AccessibilityID.Group.refreshButton)
            if state.connectedDevice != nil {
                Button("Disconnect", role: .destructive) { speakerVM.disconnect() }
                    .accessibilityIdentifier(AccessibilityID.Sidebar.disconnectButton)
            }
        } label: {
            Image(systemName: DS.Icons.more)
                .font(DS.IconFont.lg)
                .foregroundStyle(DS.Colors.textSecondary)
                .frame(width: DS.HitTarget.button, height: DS.HitTarget.button)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Connection")
        .accessibilityIdentifier(AccessibilityID.AmpSettings.connectionMenu)
    }

    // MARK: - Speakers outside a group

    private var ungroupedPlayers: [Player] {
        let grouped = Set(state.groups.flatMap { $0.players.map(\.pid) })
        return state.displayPlayers.filter { !grouped.contains($0.pid) }
    }

    @ViewBuilder
    private var speakersSection: some View {
        if state.players.isEmpty {
            Section {
                Text("No speakers found.")
                    .typography(.secondary)
            }
        } else if !ungroupedPlayers.isEmpty {
            Section {
                ForEach(ungroupedPlayers) { player in
                    playerRow(player)
                    zoneRows(for: player)
                }
            }
        }
    }

    private func playerRow(_ player: Player) -> some View {
        HStack(spacing: DS.Spacing.md) {
            Button {
                speakerVM.selectPlayer(player)
            } label: {
                HStack(spacing: DS.Spacing.md) {
                    Image(systemName: DS.Icons.speaker)
                        .font(DS.IconFont.lg)
                        .foregroundStyle(DS.Colors.textSecondary)
                        .frame(width: 24)

                    Text(state.displayName(for: player))
                        .typography(.bodyPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer()

                    if player.pid == state.selectedPlayerID {
                        selectedMark
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // On the name button alone: on the row it would cover the power and group buttons' own identifiers.
            .accessibilityIdentifier(AccessibilityID.AmpSettings.playerRow(player.pid))
            .accessibilityValue(player.pid == state.selectedPlayerID ? "selected" : "unselected")

            powerButton(for: player)

            if state.groupablePlayers.count >= 2 {
                HoverButton(
                    action: { editorLeader = GroupEditorLeader(pid: player.pid) },
                    accessibilityID: AccessibilityID.Group.groupButton(player.pid)
                ) { hovered in
                    Image(systemName: DS.Icons.groupWith)
                        .font(DS.IconFont.lg)
                        .foregroundStyle(hovered ? DS.Colors.accent : DS.Colors.textTertiary)
                }
                .help("Group with other speakers")
                .accessibilityLabel("Group \(state.displayName(for: player)) with other speakers")
            }
        }
        // As tall as the buttons' targets, so rows with and without them line up.
        .frame(minHeight: DS.HitTarget.button)
    }

    private var selectedMark: some View {
        Image(systemName: DS.Icons.checkmark)
            .font(DS.IconFont.bodyEmphasis)
            .foregroundStyle(DS.Colors.accent)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func powerButton(for player: Player) -> some View {
        if player.ip == state.powerControlHost {
            HoverButton(
                action: { speakerVM.togglePower() },
                accessibilityID: AccessibilityID.AmpSettings.powerButton
            ) { hovered in
                Image(systemName: DS.Icons.power)
                    .font(DS.IconFont.lg)
                    .foregroundStyle(hovered || state.isPoweredOn ? DS.Colors.accent : DS.Colors.textTertiary)
            }
            .help(powerHelp(for: player))
            .accessibilityLabel(powerHelp(for: player))
        }
    }

    private func powerHelp(for player: Player) -> String {
        guard state.isPoweredOn else { return "Turn On" }
        return zones(of: player)?.zone2On == nil ? "Turn Off" : "Turn All Zones Off"
    }

    // MARK: - Receiver zones

    private func zones(of player: Player) -> ReceiverZones? {
        player.ip == state.powerControlHost ? state.receiverZones : nil
    }

    /// Under the selected receiver, in line with its name: each zone's switch, Zone 2's volume under its own.
    @ViewBuilder
    private func zoneRows(for player: Player) -> some View {
        if let zones = zones(of: player), let zone2On = zones.zone2On {
            zoneToggle("Main Zone", isOn: zones.mainZoneOn, zone: .main, id: AccessibilityID.AmpSettings.mainZoneToggle)
            zoneToggle("Zone 2", isOn: zone2On, zone: .zone2, id: AccessibilityID.AmpSettings.zone2Toggle)
            if let level = zones.zone2Volume {
                LevelRow(
                    name: "Volume", icon: DS.Icons.speakerActive, iconColor: DS.Colors.textSecondary,
                    level: level, label: "Zone 2 volume", maximum: ReceiverZones.zone2ReferenceLevel,
                    muted: zones.zone2Muted, onMute: { speakerVM.setZone2Muted(zones.zone2Muted != true) },
                    muteID: AccessibilityID.AmpSettings.zone2Mute,
                    sliderID: AccessibilityID.AmpSettings.zone2Volume
                ) { speakerVM.setZone2Volume($0) }
                .padding(.leading, Self.zoneIndent)
                .disabled(!zone2On)
            }
        }
    }

    private static let zoneIndent = 24 + DS.Spacing.md

    private func zoneToggle(_ title: String, isOn: Bool, zone: ReceiverZone, id: String) -> some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { speakerVM.setZone(zone, on: $0) }))
            .typography(.bodyPrimary)
            .padding(.leading, Self.zoneIndent)
            .accessibilityIdentifier(id)
    }

    // MARK: - Groups

    /// The group's volume first, then each speaker with the leader starred; a member can still be chosen on its own.
    @ViewBuilder
    private func groupRows(_ group: SpeakerGroup) -> some View {
        groupTitle(group)
            .onAppear { groupVM.loadMemberVolumes(for: group) }

        LevelRow(
            name: "All Speakers", icon: DS.Icons.speakerActive, iconColor: DS.Colors.textSecondary,
            level: state.groupVolumes[group.gid], label: "Group volume", maximum: state.playback.volumeLimit ?? 100
        ) { groupVM.setGroupVolume(gid: group.gid, level: $0) }

        ForEach(group.players, id: \.pid) { member in
            LevelRow(
                name: memberName(member),
                icon: member.role == .leader ? DS.Icons.star : DS.Icons.speaker,
                iconColor: member.role == .leader ? DS.Colors.accent : DS.Colors.textSecondary,
                level: state.playerVolumes[member.pid],
                label: "Speaker volume",
                maximum: state.playback.volumeLimit ?? 100,
                isSelected: member.pid == state.selectedPlayerID,
                onSelect: state.players.first { $0.pid == member.pid }.map { player in { speakerVM.selectPlayer(player) } },
                onDragging: { groupVM.setAdjustingMemberVolume(pid: member.pid, $0) }
            ) { groupVM.setMemberVolume(pid: member.pid, level: $0) }
            .accessibilityIdentifier(AccessibilityID.AmpSettings.playerRow(member.pid))
            if let player = state.players.first(where: { $0.pid == member.pid }), player.pid == state.selectedPlayerID {
                memberControls(player)
            }
        }

        Button(role: .destructive) {
            ungroupConfirmationID = group.gid
        } label: {
            if groupVM.isUngrouping {
                Spinner(size: 16, lineWidth: 2)
            } else {
                Text("Ungroup")
            }
        }
        .disabled(groupVM.isUngrouping)
        .accessibilityIdentifier(AccessibilityID.Group.ungroupButton(group.gid))
        .confirmationDialog(
            "Ungroup \(state.displayName(for: group))?",
            isPresented: Binding(
                get: { ungroupConfirmationID == group.gid },
                set: { if !$0 { ungroupConfirmationID = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Ungroup", role: .destructive) { groupVM.ungroup(pid: group.gid) }
        } message: {
            Text("Each speaker goes back to playing on its own.")
        }
    }

    private func memberName(_ member: GroupPlayer) -> String {
        state.players.first { $0.pid == member.pid }.map { state.displayName(for: $0) } ?? member.name
    }

    /// The chosen member's power and zones, when it is the receiver Neos switches.
    @ViewBuilder
    private func memberControls(_ player: Player) -> some View {
        if player.ip == state.powerControlHost {
            HStack(spacing: DS.Spacing.md) {
                Text("Power")
                    .typography(.bodyPrimary)
                Spacer()
                powerButton(for: player)
            }
            .padding(.leading, Self.zoneIndent)
            zoneRows(for: player)
        }
    }

    private func finishRenaming(_ group: SpeakerGroup) {
        guard renamingGroupID == group.gid else { return }
        renamingGroupID = nil
        guard groupNameDraft != state.displayName(for: group) else { return }
        groupVM.renameGroup(group, to: groupNameDraft)
    }

    @ViewBuilder
    private func groupTitle(_ group: SpeakerGroup) -> some View {
        if renamingGroupID == group.gid {
            TextField("Group name", text: $groupNameDraft)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 240)
                .onChange(of: groupNameDraft) { _, draft in
                    groupNameDraft = String(draft.prefix(GroupViewModel.maxGroupNameLength))
                }
                .focused($isGroupNameFocused)
                .submitLabel(.done)
                .onSubmit { finishRenaming(group) }
                .onAppear { isGroupNameFocused = true }
                // Tapping elsewhere keeps the name typed, as Return does; Escape on the Mac drops it.
                .onChange(of: isGroupNameFocused) { _, isFocused in
                    if !isFocused { finishRenaming(group) }
                }
                #if os(macOS)
                .onExitCommand { renamingGroupID = nil }
                #endif
                .accessibilityIdentifier(AccessibilityID.Group.nameField(group.gid))
        } else {
            HStack(spacing: DS.Spacing.sm) {
                Image(systemName: DS.Icons.speakerGrouped)
                    .font(DS.IconFont.lg)
                    .foregroundStyle(DS.Colors.textSecondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(state.displayName(for: group))
                    .typography(.bodyMedium)
                    .lineLimit(1)
                HoverButton(action: {
                    groupNameDraft = state.displayName(for: group)
                    renamingGroupID = group.gid
                }) { hovered in
                    Image(systemName: DS.Icons.rename)
                        .font(DS.IconFont.sm)
                        .foregroundStyle(hovered ? .white : DS.Colors.textSecondary)
                }
                .help("Rename group")
                .accessibilityIdentifier(AccessibilityID.Group.renameButton(group.gid))
                Spacer()
                if let leader = group.players.first(where: { $0.role == .leader }) {
                    if state.multiRoomGroupIDs.contains(group.gid) {
                        Button("Edit") { editorLeader = GroupEditorLeader(pid: leader.pid) }
                            .accessibilityIdentifier(AccessibilityID.Group.groupButton(leader.pid))
                    } else if state.groupablePlayers.count >= 2 {
                        // A stereo pair plays as one speaker, so it can lead a group of its own.
                        HoverButton(
                            action: { editorLeader = GroupEditorLeader(pid: leader.pid) },
                            accessibilityID: AccessibilityID.Group.groupButton(leader.pid)
                        ) { hovered in
                            Image(systemName: DS.Icons.groupWith)
                                .font(DS.IconFont.lg)
                                .foregroundStyle(hovered ? DS.Colors.accent : DS.Colors.textTertiary)
                        }
                        .help("Group with other speakers")
                        .accessibilityLabel("Group \(state.displayName(for: group)) with other speakers")
                    }
                }
            }
            .frame(minHeight: DS.HitTarget.button)
        }
    }

    // MARK: - Helpers

    private var connectionStatus: String {
        switch state.connectionState {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .reconnecting: "Reconnecting"
        case .disconnected: "Disconnected"
        }
    }

    private func connectionDisplayName(_ device: DiscoveredDevice) -> String {
        if !device.friendlyName.isEmpty, device.friendlyName != device.host {
            return state.displayName(for: device)
        }
        return state.selectedPlayer.map { state.displayName(for: $0) } ?? device.host
    }
}

private struct GroupEditorLeader: Identifiable {
    let pid: Int
    var id: Int { pid }
}

/// The speakers that play along with one, as switches; a group it already leads starts with its members on.
private struct GroupEditorSheet: View {
    let state: AppState
    @Bindable var groupVM: GroupViewModel
    let leaderPID: Int
    @Environment(\.dismiss) private var dismiss

    private var leaderName: String {
        state.players.first { $0.pid == leaderPID }.map { state.displayName(for: $0) } ?? ""
    }

    private var isUpdate: Bool { groupVM.existingGroup(ledBy: leaderPID) != nil }

    private var canGroup: Bool { !groupVM.selectedMemberPIDs.subtracting([leaderPID]).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(state.groupablePlayers.filter { $0.pid != leaderPID }) { player in
                        Toggle(state.displayName(for: player), isOn: memberBinding(for: player.pid))
                            .tint(DS.Colors.accent)
                            .accessibilityIdentifier(AccessibilityID.Group.memberToggle(player.pid))
                    }
                } footer: {
                    Text("\(leaderName) plays, the speakers switched on play along.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isUpdate ? "Edit Group" : "Group with \(leaderName)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isUpdate ? "Update" : "Group") {
                        groupVM.createGroup(leaderPID: leaderPID)
                        dismiss()
                    }
                    .disabled(!canGroup || groupVM.isCreatingGroup)
                    .accessibilityIdentifier(AccessibilityID.Group.createButton)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 360)
        #endif
        .onAppear { groupVM.prepareForm(leaderPID: leaderPID) }
        .accessibilityIdentifier(AccessibilityID.Group.editor)
    }

    private func memberBinding(for pid: Int) -> Binding<Bool> {
        Binding(
            get: { groupVM.selectedMemberPIDs.contains(pid) },
            set: { isOn in
                if isOn {
                    groupVM.selectedMemberPIDs.insert(pid)
                } else {
                    groupVM.selectedMemberPIDs.remove(pid)
                }
            }
        )
    }
}

/// A speaker's or a group's volume as a form row. It follows the amp's `level` whenever the user is not dragging.
private struct LevelRow: View {
    let name: String
    let icon: String
    let iconColor: Color
    let level: Int?
    let label: String
    var maximum = 100
    /// Nil hides the mute button.
    var muted: Bool?
    var onMute: () -> Void = { /* only called by the mute button, which `muted` == nil hides */ }
    var muteID: String?
    var sliderID: String?
    /// Nil leaves the title a plain label; otherwise it chooses the speaker and shows when it is chosen.
    var isSelected = false
    var onSelect: (() -> Void)?
    var onDragging: (Bool) -> Void = { _ in }
    let onChange: (Int) -> Void

    @State private var value: Double = 0
    @State private var isDragging = false
    @Environment(\.isCompactLayout) private var isCompact

    var body: some View {
        Group {
            if isCompact {
                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    title
                    slider
                }
            } else {
                HStack(spacing: DS.Spacing.md) {
                    title
                        .frame(width: 160, alignment: .leading)
                    slider
                }
            }
        }
        .onAppear { sync() }
        .onChange(of: level) { sync() }
    }

    @ViewBuilder
    private var title: some View {
        if let onSelect {
            Button(action: onSelect) {
                HStack(spacing: DS.Spacing.xs) {
                    nameLabel
                    if isSelected {
                        Image(systemName: DS.Icons.checkmark)
                            .font(DS.IconFont.bodyEmphasis)
                            .foregroundStyle(DS.Colors.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isSelected ? "selected" : "unselected")
        } else {
            nameLabel
        }
    }

    private var nameLabel: some View {
        Label {
            Text(name)
                .lineLimit(1)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(iconColor)
        }
    }

    private var slider: some View {
        HStack(spacing: DS.Spacing.sm) {
            if let muted {
                Button(action: onMute) {
                    Image(systemName: muted ? DS.Icons.speakerMuted : DS.Icons.speakerActive)
                        .foregroundStyle(muted ? DS.Colors.accent : DS.Colors.textSecondary)
                        .frame(width: 20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(muted ? "Unmute \(name)" : "Mute \(name)")
                .accessibilityIdentifier(muteID ?? "")
            }
            Slider(
                value: Binding(get: { value }, set: { newValue in
                    value = newValue
                    onChange(Int(newValue.rounded()))
                }),
                in: 0...Double(maximum)
            ) {
                Text(label)
            } onEditingChanged: { editing in
                isDragging = editing
                onDragging(editing)
            }
            .labelsHidden()
            .tint(DS.Colors.accent)
            .accessibilityIdentifier(sliderID ?? "")

            Text("\(Int(value.rounded()))")
                .typography(.secondary)
                .monospacedDigit()
                .frame(width: 32, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    private func sync() {
        guard !isDragging, let level else { return }
        value = Double(level)
    }
}
