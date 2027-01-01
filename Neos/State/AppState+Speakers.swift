import NeosDomain

// MARK: - The speakers the music plays on

extension AppState {
    /// The multi-room group the chosen speaker plays in.
    var currentGroup: SpeakerGroup? {
        outputGroup.flatMap { multiRoomGroupIDs.contains($0.gid) ? $0 : nil }
    }

    /// The same, or the two halves of a pair the devices list as a group: what shares one volume.
    var outputGroup: SpeakerGroup? {
        guard let pid = selectedPlayerID else { return nil }
        return groups.first { group in group.players.contains { $0.pid == pid } }
    }

    /// The target's name where room is short: a group nobody named is its leader and how many play along.
    var shortPlaybackTargetName: String? {
        guard let group = currentGroup, let leader = group.leader else { return playbackTargetName }
        let name = displayName(for: group)
        let speakers = groupablePlayers.filter { player in group.players.contains { $0.pid == player.pid } }
        guard name.contains(" + "), speakers.count > 2 else { return name }
        return "\(displayName(for: leader)) + \(speakers.count - 1)"
    }

    /// What the volume controls show and move: the whole group's volume, or the chosen speaker's.
    var outputVolume: Int {
        outputGroup.flatMap(volume(of:)) ?? volume
    }

    /// The connected speaker's own limit says nothing of the others, so a group only minds the one set in Neos.
    var maxOutputVolume: Int {
        (outputGroup == nil ? maxVolume : playback.volumeLimit) ?? 100
    }

    var isOutputMuted: Bool {
        outputGroup.flatMap { groupMutes[$0.gid] } ?? isMuted
    }

    /// Nil until every speaker's level is known.
    func volumes(of group: SpeakerGroup) -> [Int: Int]? {
        let known = group.players.compactMap { member in playerVolumes[member.pid].map { (member.pid, $0) } }
        return known.count == group.players.count ? Dictionary(known) { first, _ in first } : nil
    }

    func volume(of group: SpeakerGroup) -> Int? {
        volumes(of: group).map { VolumeBalance(levels: $0).loudest } ?? groupVolumes[group.gid]
    }

    /// Ahead of the speaker, which confirms it.
    func showVolume(_ level: Int, of pid: Int) {
        playerVolumes[pid] = level
        if pid == selectedPlayerID { playback.volume = level }
    }
}
