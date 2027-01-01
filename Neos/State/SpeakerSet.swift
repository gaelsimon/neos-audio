import NeosDomain

/// A speaker on its own, or a leader and the speakers that play along with it.
struct SpeakerSet: Identifiable, Equatable {
    let leaderPID: Int
    /// In the order the devices list their players.
    let companionPIDs: [Int]
    /// Asked to join or leave, and not confirmed by the devices yet.
    let changingPIDs: Set<Int>
    /// The group as the devices report it; nil for a speaker on its own, and while the set is changing.
    let group: SpeakerGroup?

    var id: Int { leaderPID }
    var pids: [Int] { [leaderPID] + companionPIDs }
    var isGroup: Bool { !companionPIDs.isEmpty }

    /// Splits `players` into sets, with what was asked for (`requests`, companions by leader) already in place.
    static func all(players: [Int], groups: [SpeakerGroup], requests: [Int: Set<Int>]) -> [Self] {
        var reported: [Int: Set<Int>] = [:]
        for group in groups {
            guard let leader = group.leader?.pid else { continue }
            reported[leader] = group.companions(of: leader, among: Set(players))
        }

        var wanted = reported
        for (leader, companions) in requests {
            let moving = companions.union([leader])
            // A leader that joins another set leaves its own speakers to themselves.
            moving.forEach { wanted[$0] = nil }
            wanted = wanted.mapValues { $0.subtracting(moving) }
            wanted[leader] = companions
        }

        let before = leaders(reported)
        let after = leaders(wanted)
        let changing = Set(players.filter { before[$0] != after[$0] })
        return players.filter { after[$0] == nil }.map { leader in
            let companions = wanted[leader] ?? []
            let isSettled = companions == reported[leader]
            return Self(
                leaderPID: leader,
                companionPIDs: players.filter(companions.contains),
                changingPIDs: changing.intersection(companions.union([leader])),
                group: isSettled && !companions.isEmpty ? groups.first { $0.leader?.pid == leader } : nil
            )
        }
    }

    private static func leaders(_ sets: [Int: Set<Int>]) -> [Int: Int] {
        var leaders: [Int: Int] = [:]
        for (leader, companions) in sets {
            companions.forEach { leaders[$0] = leader }
        }
        return leaders
    }
}

extension SpeakerGroup {
    func companions(of leader: Int, among pids: Set<Int>) -> Set<Int> {
        Set(players.map(\.pid)).intersection(pids).subtracting([leader])
    }
}
