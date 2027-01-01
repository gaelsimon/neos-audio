import SwiftUI
import NeosDomain

struct VolumeControlView: View {
    enum Style {
        case full      // MenuBar: mute button, flexible slider, dB label
        case compact   // Panel: dynamic icon, flexible slider, dB label
        case card      // Speakers: thicker, in line with the speakers' own sliders under it
        case bottomBar // Main window bottom bar: icon and a short slider
        case bottomBarButton // Narrow bottom bar: icon opening the slider in a popover
    }

    let state: AppState
    let viewModel: PlayerViewModel
    var style: Style = .full

    @State private var sliderVolume: Double = 0
    @State private var isDragging = false
    @State private var showsPopover = false

    private var effectiveMax: Double { Double(state.maxOutputVolume) }

    var body: some View {
        Group {
            switch style {
            case .full:
                fullLayout
            case .compact:
                compactLayout
            case .card:
                cardLayout
            case .bottomBar:
                bottomBarLayout
            case .bottomBarButton:
                bottomBarButtonLayout
            }
        }
        .onChange(of: state.outputVolume) { _, newValue in
            if !isDragging {
                sliderVolume = Double(newValue)
            }
        }
        .onAppear {
            sliderVolume = Double(state.outputVolume)
        }
    }

    // MARK: - Full Layout (MenuBar)

    private var fullLayout: some View {
        HStack(spacing: DS.Spacing.sm) {
            muteButton
            slider
            dBLabel
        }
        .padding(.horizontal, DS.Spacing.lg)
    }

    // MARK: - Compact Layout (Panel)

    private var compactLayout: some View {
        HStack(spacing: DS.Spacing.sm) {
            muteButton
            slider
            dBLabel
        }
    }

    // MARK: - Card Layout (Speakers)

    private var cardLayout: some View {
        HStack(spacing: DS.Spacing.md) {
            muteButton
                .frame(width: SpeakerMark.size)
            HStack(spacing: DS.Spacing.sm) {
                slider
                figure
                    .frame(width: LevelSlider.figureWidth, alignment: .trailing)
            }
        }
    }

    // MARK: - Bottom Bar Layout

    private var bottomBarLayout: some View {
        HStack(spacing: DS.Spacing.xs) {
            muteButton
            slider
                .frame(minWidth: 56, idealWidth: 96, maxWidth: 96)
            levelLabel
        }
    }

    private var bottomBarButtonLayout: some View {
        Button { showsPopover = true } label: {
            Image(systemName: volumeIcon)
                .font(DS.IconFont.xl)
                .foregroundStyle(state.isOutputMuted ? .red : DS.Colors.textSecondary)
                .frame(width: 28, height: 28)
                .hitTarget(DS.HitTarget.glyph)
        }
        .buttonStyle(.plain)
        .help("Volume")
        .accessibilityLabel("Volume")
        .accessibilityIdentifier(AccessibilityID.Player.volumeMute)
        .popover(isPresented: $showsPopover) {
            fullLayout
                .frame(width: 280)
                .padding(.vertical, DS.Spacing.lg)
        }
    }

    // MARK: - Shared Components

    @State private var isMuteHovered = false
    private var isLarge: Bool { style == .bottomBar || style == .card }

    private var muteButton: some View {
        Button(action: { viewModel.toggleMute() }) {
            Image(systemName: volumeIcon)
                .font(isLarge ? DS.IconFont.xl : DS.IconFont.body)
                .foregroundStyle(state.isOutputMuted ? .red : isMuteHovered ? .primary : DS.Colors.textSecondary)
                .frame(width: isLarge ? 28 : 20, height: isLarge ? 28 : 20)
                .hitTarget(DS.HitTarget.glyph)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.1)) {
                isMuteHovered = hovering
            }
        }
        .help(state.isOutputMuted ? "Unmute" : "Mute")
        .accessibilityIdentifier(AccessibilityID.Player.volumeMute)
    }

    // MARK: - Slider

    private var slider: some View {
        AccentSlider(
            value: sliderVolume,
            bounds: 0...max(effectiveMax, 1),
            label: "Volume",
            trackHeight: style == .card ? 6 : 4,
            onEditingChanged: { editing in
                isDragging = editing
                viewModel.setAdjustingVolume(editing)
            },
            onChange: { level in
                sliderVolume = level
                viewModel.setVolume(Int(level))
            }
        )
        .help(reach)
        .accessibilityIdentifier(AccessibilityID.Player.volumeSlider)
    }

    private var reach: String {
        if state.currentGroup != nil { return "Volume of every speaker in the group" }
        let hasZone2On = state.selectedPlayer?.ip == state.powerControlHost && state.receiverZones?.zone2On == true
        return hasZone2On ? "Volume of the main zone: Zone 2 has its own" : "Volume"
    }

    /// The HEOS level as the device reports it; a dB figure would only hold for one amp model.
    private var dBLabel: some View {
        Text(state.isOutputMuted ? "Muted" : "\(Int(sliderVolume))")
            .typography(.secondary)
            .frame(width: 52, alignment: .trailing)
            .monospacedDigit()
    }

    /// Room for "100"; the mute icon already says muted, so the level only dims.
    private var levelLabel: some View {
        figure
            .fixedSize()
            .frame(minWidth: 24, alignment: .leading)
    }

    private var figure: some View {
        Text("\(Int(sliderVolume))")
            .typography(.secondary)
            .monospacedDigit()
            .opacity(state.isOutputMuted ? 0.4 : 1)
            .accessibilityHidden(true)
    }

    // MARK: - Volume Icon

    private var volumeIcon: String {
        let level = Int(sliderVolume)
        let max = Int(effectiveMax)
        if state.isOutputMuted || level == 0 {
            return "speaker.slash.fill"
        } else if level < max / 3 {
            return "speaker.wave.1.fill"
        } else if level < max * 2 / 3 {
            return "speaker.wave.2.fill"
        } else {
            return "speaker.wave.3.fill"
        }
    }

}
