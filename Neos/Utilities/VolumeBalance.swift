/// How loud the speakers of a group are against each other. HEOS forgets it on the way down to 0; kept here, it comes back.
struct VolumeBalance: Equatable {
    let levels: [Int: Int]

    /// The group's own volume, as HEOS counts it.
    var loudest: Int { levels.values.max() ?? 0 }

    /// Every speaker's level once the group is at `target`. Going down they keep their proportions, going up they close in on 100.
    func levels(at target: Int) -> [Int: Int] {
        let top = loudest
        if target > top {
            return levels.mapValues { $0 + Self.share(target - top, of: 100 - $0, over: 100 - top) }
        }
        return levels.mapValues { Self.share(target, of: $0, over: top) }
    }

    /// Whether `current` is this balance at some volume, give or take the rounding.
    func holds(for current: [Int: Int]) -> Bool {
        let expected = levels(at: Self(levels: current).loudest)
        return expected.count == current.count
            && expected.allSatisfy { pid, level in current[pid].map { abs($0 - level) <= 1 } ?? false }
    }

    private static func share(_ amount: Int, of level: Int, over whole: Int) -> Int {
        guard whole > 0 else { return 0 }
        return (2 * amount * level + whole) / (2 * whole)
    }
}
