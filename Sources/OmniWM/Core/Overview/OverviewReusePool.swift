// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

/// A bounded stack of spare objects: cards that left the layout wait here for the next window that needs one, so a
/// session reuses card layers instead of building them. Pure, so the policy is testable.
///
/// The most recently returned spare is reused first (its layers are the likeliest to still be resident). Past
/// `capacity`, a returned spare is refused and the caller lets it go.
struct OverviewReusePool<Element> {
    let capacity: Int
    private(set) var spares: [Element] = []

    init(capacity: Int) {
        self.capacity = max(0, capacity)
        spares.reserveCapacity(self.capacity)
    }

    var count: Int {
        spares.count
    }

    /// A spare to reuse, or nil when there is none and the caller must build one.
    mutating func take() -> Element? {
        spares.popLast()
    }

    /// Keeps `element` for reuse. Returns false, keeping nothing, when the pool is full.
    @discardableResult
    mutating func put(_ element: Element) -> Bool {
        guard spares.count < capacity else { return false }
        spares.append(element)
        return true
    }

    /// How many spares to build ahead of time to have `wanted` available, never past the capacity.
    func shortfall(for wanted: Int) -> Int {
        max(0, min(wanted, capacity) - spares.count)
    }
}
