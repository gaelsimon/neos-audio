import SwiftUI
import NeosDomain

/// The Speakers page: what plays together and how loud, then the connection.
struct AmpSettingsView: View {
    let state: AppState
    let playerVM: PlayerViewModel
    let speakerVM: SpeakerListViewModel
    let groupVM: GroupViewModel

    @Environment(\.isCompactLayout) private var isCompactLayout

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.xl) {
                if state.players.isEmpty {
                    Text("No speakers found.")
                        .typography(.secondary)
                        .padding(.horizontal, DS.Spacing.lg)
                } else {
                    SpeakersPanel(state: state, playerVM: playerVM, speakerVM: speakerVM, groupVM: groupVM)
                }
                connection
            }
            .padding(.horizontal, isCompactLayout ? DS.Spacing.lg : DS.Layout.formInset)
            .padding(.vertical, DS.Spacing.lg)
            .frame(maxWidth: DS.Layout.formWidth)
            .frame(maxWidth: .infinity)
        }
        .pageHeading("Speakers")
        .background(DS.Colors.background)
        .accessibilityIdentifier(AccessibilityID.AmpSettings.view)
        .task { groupVM.refresh() }
    }

    // MARK: - Connection

    private var connection: some View {
        HStack(spacing: DS.Spacing.sm) {
            Circle()
                .fill(state.isConnected ? .green : DS.Colors.textTertiary)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                if let host = state.connectedDevice?.host { Text("\(connectionLine) · \(host)") }
                Text(connectionLine)
            }
            .typography(.secondary, color: DS.Colors.textTertiary)
            .lineLimit(1)
            Spacer()
            connectionMenu
        }
        .padding(.horizontal, DS.Spacing.lg)
    }

    private var connectionLine: String {
        guard let device = state.connectedDevice else { return "Not connected" }
        return "\(connectionStatus) \(connectionDisplayName(device))"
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
                .hitTarget()
        }
        .padding(.trailing, (16 - DS.HitTarget.button) / 2)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Connection")
        .accessibilityIdentifier(AccessibilityID.AmpSettings.connectionMenu)
    }

    private var connectionStatus: String {
        switch state.connectionState {
        case .connected: "Connected to"
        case .connecting: "Connecting to"
        case .reconnecting: "Reconnecting to"
        case .disconnected: "Disconnected from"
        }
    }

    private func connectionDisplayName(_ device: DiscoveredDevice) -> String {
        if !device.friendlyName.isEmpty, device.friendlyName != device.host {
            return state.displayName(for: device)
        }
        return state.selectedPlayer.map { state.displayName(for: $0) } ?? "speaker"
    }
}
