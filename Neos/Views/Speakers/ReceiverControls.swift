import SwiftUI
import NeosDomain

/// Switches the chosen speaker on or off, when Neos can.
struct PowerButton: View {
    let state: AppState
    let speakerVM: SpeakerListViewModel

    private var isOffered: Bool {
        state.selectedPlayer.map { $0.ip == state.powerControlHost } ?? false
    }

    private var help: String {
        guard state.isPoweredOn else { return "Turn On" }
        return state.receiverZones?.zone2On == nil ? "Turn Off" : "Turn All Zones Off"
    }

    var body: some View {
        if isOffered {
            HoverButton(
                action: { speakerVM.togglePower() },
                accessibilityID: AccessibilityID.AmpSettings.powerButton
            ) { hovered in
                Image(systemName: DS.Icons.power)
                    .font(DS.IconFont.lg)
                    .foregroundStyle(hovered || state.isPoweredOn ? DS.Colors.accent : DS.Colors.textTertiary)
            }
            .help(help)
            .accessibilityLabel(help)
        }
    }
}

/// The chosen receiver's own zones, each with its switch, and Zone 2's volume.
struct ReceiverControls: View {
    let state: AppState
    let speakerVM: SpeakerListViewModel

    private var zones: ReceiverZones? {
        guard let player = state.selectedPlayer, player.ip == state.powerControlHost else { return nil }
        return state.receiverZones
    }

    var body: some View {
        if let zones, let zone2On = zones.zone2On {
            Divider().overlay(DS.Colors.border)
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
                    Text("Rooms wired to this receiver")
                        .typography(.sidebarSection)
                        .accessibilityAddTraits(.isHeader)
                    Text("Zone 2 is a second room, with its own switch and volume.")
                        .typography(.footnote)
                }
                toggle("Main Zone", isOn: zones.mainZoneOn, zone: .main, id: AccessibilityID.AmpSettings.mainZoneToggle)
                toggle("Zone 2", isOn: zone2On, zone: .zone2, id: AccessibilityID.AmpSettings.zone2Toggle)
                if let level = zones.zone2Volume {
                    zone2Volume(level, isMuted: zones.zone2Muted)
                        .disabled(!zone2On)
                        .opacity(zone2On ? 1 : 0.4)
                }
            }
        }
    }

    private func toggle(_ title: String, isOn: Bool, zone: ReceiverZone, id: String) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { speakerVM.setZone(zone, on: $0) })) {
            Text(title)
                .typography(.bodyPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .tint(DS.Colors.accent)
        .frame(minHeight: DS.HitTarget.button)
        .accessibilityIdentifier(id)
    }

    private func zone2Volume(_ level: Int, isMuted: Bool?) -> some View {
        HStack(spacing: DS.Spacing.md) {
            if let isMuted {
                Button { speakerVM.setZone2Muted(!isMuted) } label: {
                    Image(systemName: isMuted ? DS.Icons.speakerMuted : DS.Icons.speakerActive)
                        .foregroundStyle(isMuted ? .red : DS.Colors.textSecondary)
                        .hitTarget(DS.HitTarget.glyph)
                }
                .buttonStyle(.plain)
                .frame(width: SpeakerMark.size)
                .accessibilityLabel(isMuted ? "Unmute Zone 2" : "Mute Zone 2")
                .accessibilityIdentifier(AccessibilityID.AmpSettings.zone2Mute)
            }
            LevelSlider(
                level: level, label: "Zone 2 volume", maximum: ReceiverZones.zone2ReferenceLevel,
                accessibilityID: AccessibilityID.AmpSettings.zone2Volume
            ) { speakerVM.setZone2Volume($0) }
        }
    }
}
