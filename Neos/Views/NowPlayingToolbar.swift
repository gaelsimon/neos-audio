import SwiftUI
import NeosDomain

struct NowPlayingToolbar: View {
    let state: AppState
    let playerVM: PlayerViewModel
    let browseVM: BrowseViewModel
    let searchVM: SearchViewModel
    let speakerVM: SpeakerListViewModel
    let groupVM: GroupViewModel
    /// The iPad opens its sheet; without it the speakers show over the bar.
    var showSpeakers: (() -> Void)?

    @State private var isArtworkHovered = false
    @State private var showsSpeakersPopover = false

    // MARK: - Cross-Link Navigation

    private var canBrowseAlbum: Bool { state.canOpen(.album) }

    private var canBrowseArtist: Bool { state.canOpen(.artist) }

    private func navigateToAlbum() { browseVM.open(.album) }

    private func navigateToArtist() { browseVM.open(.artist) }

    // MARK: - External Link

    private var externalLink: ExternalLinkMenu? {
        ExternalLinkMenu.make(for: state.nowPlaying, sources: state.musicSources)
    }

    // MARK: - Service Options

    @ViewBuilder private var serviceOptionButtons: some View {
        let options = state.nowPlayingOptions
        let thumbsUp = options.first { $0.id == ServiceOption.thumbsUpID }
        let thumbsDown = options.first { $0.id == ServiceOption.thumbsDownID }
        let addFav = options.first { $0.id == ServiceOption.addToFavoritesID }

        if thumbsUp != nil || thumbsDown != nil || addFav != nil {
            HStack(spacing: DS.Spacing.sm) {
                if let thumbsUp {
                    HoverButton(action: { playerVM.executeServiceOption(thumbsUp) }) { hovered in
                        Image(systemName: "hand.thumbsup")
                            .font(DS.IconFont.md)
                            .foregroundStyle(hovered ? .white : DS.Colors.textSecondary)
                    }
                    .help(thumbsUp.name)
                }
                if let thumbsDown {
                    HoverButton(action: { playerVM.executeServiceOption(thumbsDown) }) { hovered in
                        Image(systemName: "hand.thumbsdown")
                            .font(DS.IconFont.md)
                            .foregroundStyle(hovered ? .white : DS.Colors.textSecondary)
                    }
                    .help(thumbsDown.name)
                }
                if let addFav {
                    HoverButton(action: { playerVM.executeServiceOption(addFav) }) { hovered in
                        Image(systemName: "heart")
                            .font(DS.IconFont.md)
                            .foregroundStyle(hovered ? .white : DS.Colors.textSecondary)
                    }
                    .help(addFav.name)
                }
            }
        }
    }

    // MARK: - Artwork

    @ViewBuilder private var artworkSection: some View {
        CachedAsyncImage(
            url: state.artwork(forMID: state.nowPlaying.mid, originalURL: state.nowPlaying.imageURL).base,
            highResURL: state.artwork(forMID: state.nowPlaying.mid, originalURL: state.nowPlaying.imageURL).highRes
        ) {
            Image(systemName: DS.Icons.musicNote)
                .typography(.bodyPrimary, color: DS.Colors.textTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DS.Colors.surfaceElevated)
        }
        .frame(width: 72, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.artwork))
        .accessibilityIdentifier(AccessibilityID.Player.albumArt)
        .accessibilityLabel("Full Screen Player")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { state.isNowPlayingCanvasOpen.toggle() }
        .overlay {
            if state.isWaitingForAmp {
                RoundedRectangle(cornerRadius: DS.Radius.artwork)
                    .fill(.black.opacity(0.5))
                Spinner(size: 16, lineWidth: 2, color: .white)
            }
        }
        .overlay {
            if isArtworkHovered {
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.artwork)
                        .fill(.black.opacity(0.35))
                    Image(systemName: DS.Icons.expandUp)
                        .font(DS.IconFont.bodyEmphasis)
                        .foregroundStyle(.white)
                }
            }
        }
        .onHover { isArtworkHovered = $0 }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - Track Info

    @ViewBuilder private var trackInfoSection: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xxs) {
            Text(state.nowPlaying.displayedTitle)
                .typography(.bodyMedium)
                .lineLimit(1)
                .accessibilityIdentifier(AccessibilityID.Player.songTitle)
            if let station = state.nowPlaying.displayedStation {
                followedByQuality {
                    Text(station)
                        .typography(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier(AccessibilityID.Player.artistName)
                }
            } else if !state.nowPlaying.artist.isEmpty {
                followedByQuality { artistLine }
            } else if let quality = state.trackMetadata?.qualityDescription {
                qualityText(quality)
            }
            if !state.nowPlaying.album.isEmpty, state.nowPlaying.station == nil {
                CrossLink(state.nowPlaying.album, action: canBrowseAlbum ? navigateToAlbum : nil)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: 220, alignment: .leading)
        // Optional form, like the rows: an unrecognised source must not open an empty menu.
        .contextMenu(externalLink.map { link in
            ContextMenu { ExternalLinkMenuItems(link: link, state: state) }
        })
    }

    @ViewBuilder private var artistLine: some View {
        if browseVM.isResolvingArtist {
            HStack(spacing: DS.Spacing.xs) {
                Spinner(size: 12, lineWidth: 1.5)
                Text(state.nowPlaying.artist)
                    .typography(.secondary)
                    .lineLimit(1)
            }
            .accessibilityIdentifier(AccessibilityID.Player.artistName)
        } else {
            CrossLink(state.nowPlaying.artist, action: canBrowseArtist ? navigateToArtist : nil)
                .lineLimit(1)
                .accessibilityIdentifier(AccessibilityID.Player.artistName)
        }
    }

    /// The quality shortens to its codec, then goes, when the name needs the room.
    @ViewBuilder private func followedByQuality<Line: View>(@ViewBuilder _ line: () -> Line) -> some View {
        if let quality = state.trackMetadata?.qualityDescription {
            ViewThatFits(in: .horizontal) {
                lineWithQuality(quality, line)
                if let codec = state.trackMetadata?.codec, codec != quality {
                    lineWithQuality(codec, line)
                }
                line()
            }
        } else {
            line()
        }
    }

    private func lineWithQuality<Line: View>(_ quality: String, _ line: () -> Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
            line()
            Text("·").typography(.footnote)
            qualityText(quality)
        }
    }

    private func qualityText(_ quality: String) -> some View {
        Text(quality)
            .typography(.footnote)
            .lineLimit(1)
            .accessibilityIdentifier(AccessibilityID.Player.qualityBadge)
    }

    @ViewBuilder
    private func speakerTarget(_ target: String, showsName: Bool) -> some View {
        let label = HStack(spacing: DS.Spacing.xs) {
            Image(systemName: state.currentGroup == nil ? DS.Icons.speaker : DS.Icons.speakerGrouped)
                .font(DS.IconFont.md)
            if showsName {
                Text(state.shortPlaybackTargetName ?? target)
                    .typography(.secondary)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(DS.Colors.textSecondary)
        .frame(maxWidth: showsName ? 240 : nil, alignment: .trailing)

        Button(action: showSpeakers ?? { showsSpeakersPopover.toggle() }) {
            label
                .hitTarget()
        }
        .buttonStyle(.plain)
        .help("Playing on \(target)")
        .accessibilityLabel("Playing on \(target)")
        .accessibilityHint("Shows the speakers")
        .accessibilityIdentifier(AccessibilityID.Player.speakerName)
        .popover(isPresented: $showsSpeakersPopover, arrowEdge: .top) { speakersPopover }
    }

    private var speakersPopover: some View {
        ScrollView {
            SpeakersPanel(state: state, playerVM: playerVM, speakerVM: speakerVM, groupVM: groupVM, style: .popover)
                .padding(.bottom, DS.Spacing.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 340)
        .frame(maxHeight: 620)
        .accessibilityIdentifier(AccessibilityID.Group.popover)
    }

    /// The Mac opens its panel; iPhone and iPad show the queue in the player.
    private func showQueue() {
        #if os(iOS)
        state.isQueuePanelOpen = true
        state.isNowPlayingCanvasOpen = true
        #else
        state.isQueuePanelOpen.toggle()
        #endif
    }

    private func trailingControls(showsSpeakerName: Bool, inlineVolume: Bool) -> some View {
        HStack(spacing: DS.Spacing.md) {
            serviceOptionButtons

            if let target = state.speakerNameIfChoice {
                speakerTarget(target, showsName: showsSpeakerName)
            }

            VolumeControlView(state: state, viewModel: playerVM, style: inlineVolume ? .bottomBar : .bottomBarButton)

            HoverButton(action: showQueue) { hovered in
                Image(systemName: DS.Icons.queue)
                    .font(DS.IconFont.lg)
                    .foregroundStyle(
                        state.isQueuePanelOpen ? DS.Colors.accent :
                        hovered ? .white : DS.Colors.textSecondary
                    )
            }
            .help("Queue")
            .accessibilityIdentifier(AccessibilityID.QueuePanel.toggleButton)
            .accessibilityLabel("Toggle queue panel")
        }
    }

    // MARK: - Background

    private static let scrimTop: Double = 0.18
    private static let scrimBottom: Double = 0.28

    @ViewBuilder private var toolbarBackground: some View {
        if state.isNowPlayingCanvasOpen {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.xl)
                    .fill(.black.opacity(0.45))
                RoundedRectangle(cornerRadius: DS.Radius.xl)
                    .fill(.ultraThinMaterial)
            }
            .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
        } else {
            ZStack(alignment: .top) {
                // `popover` smears the colour over 164pt against `ultraThinMaterial`'s 233pt, so it stays legible.
                BackdropBlur(material: .popover)

                // Black scales every channel, so hues stay intact; grey would flatten the bar into fog.
                LinearGradient(
                    colors: [Color.black.opacity(Self.scrimTop), Color.black.opacity(Self.scrimBottom)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Top border
                Rectangle()
                    .fill(Color.white.opacity(0.07))
                    .frame(height: 0.5)
            }
        }
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Left: artwork + info (equal flex column, content leading)
                HStack(spacing: DS.Spacing.md) {
                    if !state.isNowPlayingCanvasOpen {
                        artworkSection
                    }

                    trackInfoSection
                }
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture { state.isNowPlayingCanvasOpen.toggle() }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Center: controls stacked with progress below (fixed max width)
                VStack(spacing: DS.Spacing.sm) {
                    PlayerControlView(state: state, viewModel: playerVM, size: .bottomBar)

                    ToolbarProgressSection(state: state, playerVM: playerVM)
                }
                .frame(maxWidth: 550)

                // Right: what does not fit goes in this order: the speaker's name, the inline slider.
                ViewThatFits(in: .horizontal) {
                    trailingControls(showsSpeakerName: true, inlineVolume: true)
                    trailingControls(showsSpeakerName: false, inlineVolume: true)
                    trailingControls(showsSpeakerName: false, inlineVolume: false)
                }
                // Animated, a switch back to the first variant stays drawn where the previous one stood.
                .transaction(value: state.isNowPlayingCanvasOpen) { $0.animation = nil }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, state.isNowPlayingCanvasOpen ? DS.Spacing.xxl : DS.Spacing.xl)
            .padding(.vertical, state.isNowPlayingCanvasOpen ? DS.Spacing.xl : DS.Spacing.md)
        }
        // Down to the screen's edge on iPad, under the home indicator.
        .background { toolbarBackground.ignoresSafeArea(edges: .bottom) }
        .padding(.horizontal, state.isNowPlayingCanvasOpen ? DS.Spacing.md : 0)
        .padding(.bottom, state.isNowPlayingCanvasOpen ? DS.Spacing.sm : 0)
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.35), value: state.isNowPlayingCanvasOpen)
    }
}

// MARK: - Observation Island

/// Holds the frequent progress reads, so they re-render the bar and leave the toolbar alone.
private struct ToolbarProgressSection: View {
    let state: AppState
    let playerVM: PlayerViewModel

    var body: some View {
        ProgressBarView(
            playbackPosition: state.playbackPosition,
            playbackDuration: state.playbackDuration,
            lastProgressUpdate: state.lastProgressUpdate,
            isPlaying: state.isTimelineRunning,
            nowPlayingMID: state.nowPlaying.mid,
            onSeek: { position in playerVM.seek(to: position) },
            showTrack: true,
            inlineTimeLabels: true
        )
    }
}
