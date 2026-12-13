import CoreGraphics
import Foundation

/// Where the parts of a circuit go between its pins and which way each one
/// lies: one algorithm for the reverse burn's prototype (`ReverseBurn`, in
/// the room) and the chip view's schematic (`ChipLayout`).
///
/// The pins (anchors) are fixed; the parts (items) go on a grid of cells,
/// a big one over several.  Each item has its shapes, the ways it may lie
/// (a gate up or down, its inputs either way round; a node's outputs either
/// way), each with its ports where they are from its centre and the way a
/// wire leaves them.  A wire joins two ports; wires of one net (one value)
/// may cross.
///
/// Pass 1 positions: each part at the average of what its wires reach, the
/// pins pulling it towards them (repeated until it settles), then the parts
/// nearest the pins first, each into the free cell nearest where it wants
/// to be; three rounds, each starting from the last one's cells.  Pass 2
/// improves: each part turned to its other shapes, moved to a free cell
/// near it or swapped with a part near it, whenever the wires get shorter
/// or cross less (`Costs`), until nothing helps.
nonisolated struct CircuitPlacer {
    struct Port {
        /// From the item's centre.
        let offset: CGVector
        /// The way a wire leaves it (zero: any).
        let facing: CGVector
    }

    /// One way an item lies: its size and its ports, in the same order in
    /// all its shapes.
    struct Shape {
        let size: CGSize
        let ports: [Port]
    }

    struct Item {
        /// The first is the one preferred when nothing else decides.
        let shapes: [Shape]
    }

    struct Anchor {
        let point: CGPoint
        let facing: CGVector
    }

    enum Owner: Hashable {
        case item(Int), anchor(Int)
    }

    struct End: Hashable {
        let owner: Owner
        let port: Int

        static func item(_ i: Int, _ port: Int) -> End { End(owner: .item(i), port: port) }
        static func anchor(_ a: Int) -> End { End(owner: .anchor(a), port: 0) }
    }

    struct Wire {
        let a: End
        let b: End
        let net: Int
    }

    /// The cells: `columns` × `rows` of `cell`, from `origin` (their
    /// smallest x and y).
    struct Grid {
        let origin: CGPoint
        let cell: CGSize
        let columns: Int
        let rows: Int
    }

    /// What a wire costs besides its length (from stub to stub, x and y).
    struct Costs {
        /// How far a wire goes straight out of its port.
        let stub: CGFloat
        /// A port the wire has to turn back past.
        let back: CGFloat
        /// Crossing a wire of another net.
        let crossing: CGFloat
    }

    struct Placement {
        var centres: [CGPoint]
        var shapes: [Int]
    }

    let items: [Item]
    let anchors: [Anchor]
    let wires: [Wire]
    let grid: Grid
    let costs: Costs
    /// The wires at each item.
    private let wiresAt: [[Int]]
    /// Each item's cells across and up.
    private let spans: [(columns: Int, rows: Int)]

    init(items: [Item], anchors: [Anchor], wires: [Wire], grid: Grid, costs: Costs) {
        self.items = items
        self.anchors = anchors
        self.wires = wires
        self.grid = grid
        self.costs = costs
        var at = Array(repeating: [Int](), count: items.count)
        for (w, wire) in wires.enumerated() {
            for end in [wire.a, wire.b] {
                if case .item(let i) = end.owner, at[i].last != w { at[i].append(w) }
            }
        }
        wiresAt = at
        spans = items.map { item in
            let w = item.shapes.map(\.size.width).max() ?? 0, h = item.shapes.map(\.size.height).max() ?? 0
            return (max(1, Int((w / grid.cell.width - 0.05).rounded(.up))), max(1, Int((h / grid.cell.height - 0.05).rounded(.up))))
        }
    }

    // MARK: placing

    /// Both passes.  `start`: where some items are already (they keep it
    /// in pass 1 and pull the others), and their shapes.
    func place(start: [CGPoint?]? = nil, startShapes: [Int]? = nil) -> Placement {
        let n = items.count
        guard n > 0 else { return Placement(centres: [], shapes: []) }
        let fixed = (0 ..< n).map { start?[$0] != nil }
        var desired = (0 ..< n).map { start?[$0] ?? centre }
        let shapes = startShapes ?? Array(repeating: 0, count: n)
        settle(&desired, fixed: fixed)
        let order = self.order(fixed: fixed)
        var best: State?, bestCost = CGFloat.infinity
        for round in 0 ..< 3 {
            var state = legalize(desired, shapes: shapes, order: order)
            orient(&state)
            let cost = totalCost(state)
            if cost < bestCost {
                bestCost = cost
                best = state
            }
            guard round < 2 else { break }
            // Again from the cells: each free item where what it is wired to now is.
            desired = state.centres
            settle(&desired, fixed: fixed, rounds: 1)
        }
        var state = best!
        improve(&state)
        return Placement(centres: state.centres, shapes: state.shapes)
    }

    /// The items where they are, each turned to the shape its wires like
    /// best, starting from `shapes` (pass 2's turns alone).
    func orient(centres: [CGPoint], shapes: [Int]) -> [Int] {
        var state = State(centres: centres, shapes: shapes, cells: Array(repeating: -1, count: items.count), occupant: [])
        refresh(&state)
        orient(&state)
        return state.shapes
    }

    // MARK: pass 1

    private var centre: CGPoint {
        CGPoint(x: grid.origin.x + CGFloat(grid.columns) * grid.cell.width / 2,
                y: grid.origin.y + CGFloat(grid.rows) * grid.cell.height / 2)
    }

    /// The other ends of each item's wires.
    private var neighbours: [[Owner]] {
        var list = Array(repeating: [Owner](), count: items.count)
        for w in wires {
            if case .item(let i) = w.a.owner, w.b.owner != w.a.owner { list[i].append(w.b.owner) }
            if case .item(let i) = w.b.owner, w.a.owner != w.b.owner { list[i].append(w.a.owner) }
        }
        return list
    }

    /// Each free item moved to the average of its wires' other ends, again
    /// and again (the pins and the fixed items stay).
    private func settle(_ p: inout [CGPoint], fixed: [Bool], rounds: Int = 60) {
        let neighbours = self.neighbours
        for _ in 0 ..< rounds {
            for i in p.indices where !fixed[i] && !neighbours[i].isEmpty {
                var x: CGFloat = 0, y: CGFloat = 0
                for o in neighbours[i] {
                    let q = switch o {
                    case .anchor(let a): anchors[a].point
                    case .item(let j): p[j]
                    }
                    x += q.x
                    y += q.y
                }
                let k = CGFloat(neighbours[i].count)
                p[i] = CGPoint(x: x / k, y: y / k)
            }
        }
    }

    /// The order items take their cells: fixed ones first, then by how
    /// many wires away from a pin they are, then by number.
    private func order(fixed: [Bool]) -> [Int] {
        let neighbours = self.neighbours
        var hops = Array(repeating: Int.max, count: items.count), queue: [Int] = []
        for i in items.indices where neighbours[i].contains(where: { if case .anchor = $0 { true } else { false } }) {
            hops[i] = 1
            queue.append(i)
        }
        var k = 0
        while k < queue.count {
            let i = queue[k]
            k += 1
            for case .item(let j) in neighbours[i] where hops[j] == Int.max {
                hops[j] = hops[i] + 1
                queue.append(j)
            }
        }
        return items.indices.sorted { (fixed[$0] ? 0 : 1, hops[$0], $0) < (fixed[$1] ? 0 : 1, hops[$1], $1) }
    }

    /// The items on the grid: where they are, their shapes, their cells (a
    /// first cell, the corner nearest the origin; -1 none) and each cell's item.
    private struct State {
        var centres: [CGPoint]
        var shapes: [Int]
        var cells: [Int]
        var occupant: [Int]
        /// Each wire as costed (`segment`), as the items are.
        var segments: [Segment] = []
    }

    private struct Segment {
        let a: CGPoint
        let b: CGPoint
        let cost: CGFloat
    }

    /// The segments again: all, or those of item `i`'s wires.
    private func refresh(_ state: inout State, item i: Int? = nil) {
        guard let i else {
            state.segments = wires.indices.map { segment($0, state) }
            return
        }
        for w in wiresAt[i] { state.segments[w] = segment(w, state) }
    }

    private func blockCentre(_ cell: Int, _ i: Int) -> CGPoint {
        let c = cell % grid.columns, r = cell / grid.columns
        return CGPoint(x: grid.origin.x + (CGFloat(c) + CGFloat(spans[i].columns) / 2) * grid.cell.width,
                       y: grid.origin.y + (CGFloat(r) + CGFloat(spans[i].rows) / 2) * grid.cell.height)
    }

    /// The cells item `i` takes from `cell`; nil where it doesn't fit.
    private func block(_ cell: Int, _ i: Int) -> [Int]? {
        let c = cell % grid.columns, r = cell / grid.columns
        guard c + spans[i].columns <= grid.columns, r + spans[i].rows <= grid.rows else { return nil }
        return (0 ..< spans[i].rows).flatMap { dr in (0 ..< spans[i].columns).map { dc in (r + dr) * grid.columns + c + dc } }
    }

    private func isFree(_ cells: [Int], for i: Int, _ state: State) -> Bool {
        cells.allSatisfy { state.occupant[$0] == -1 || state.occupant[$0] == i }
    }

    private func put(_ i: Int, at cell: Int, _ state: inout State) {
        if state.cells[i] >= 0, let old = block(state.cells[i], i) {
            for c in old where state.occupant[c] == i { state.occupant[c] = -1 }
        }
        state.cells[i] = cell
        state.centres[i] = blockCentre(cell, i)
        for c in block(cell, i) ?? [] where state.occupant[c] == -1 { state.occupant[c] = i }
        if !state.segments.isEmpty { refresh(&state, item: i) }
    }

    /// Each item in `order` into the free cells nearest where it wants to
    /// be (all taken: the nearest anyway, overlapping).
    private func legalize(_ desired: [CGPoint], shapes: [Int], order: [Int]) -> State {
        var state = State(centres: desired, shapes: shapes, cells: Array(repeating: -1, count: items.count),
                          occupant: Array(repeating: -1, count: grid.columns * grid.rows))
        for i in order {
            var best = -1, bestFree = false, least = CGFloat.infinity
            for cell in 0 ..< grid.columns * grid.rows {
                guard let cells = block(cell, i) else { continue }
                let free = isFree(cells, for: i, state)
                if bestFree && !free { continue }
                let p = blockCentre(cell, i)
                let d = hypot(p.x - desired[i].x, p.y - desired[i].y)
                if (free && !bestFree) || d < least {
                    best = cell
                    bestFree = free
                    least = d
                }
            }
            if best >= 0 { put(i, at: best, &state) }
        }
        refresh(&state)
        return state
    }

    // MARK: pass 2

    /// Turns, moves and swaps while they make it better.
    private func improve(_ state: inout State) {
        let radius = 3
        for _ in 0 ..< 24 {
            var better = false
            for i in items.indices {
                if orient(i, &state) { better = true }
                guard state.cells[i] >= 0 else { continue }
                let c0 = state.cells[i] % grid.columns, r0 = state.cells[i] / grid.columns
                var bestMove: (cell: Int, swap: Int?)?, bestDelta: CGFloat = -0.01
                for r in max(0, r0 - radius) ... min(grid.rows - 1, r0 + radius) {
                    for c in max(0, c0 - radius) ... min(grid.columns - 1, c0 + radius) {
                        let cell = r * grid.columns + c
                        guard cell != state.cells[i], let cells = block(cell, i) else { continue }
                        if isFree(cells, for: i, state) {
                            let d = delta(moving: [(i, cell)], &state)
                            if d < bestDelta { bestDelta = d; bestMove = (cell, nil) }
                        } else if spans[i] == (1, 1), let j = Optional(state.occupant[cell]), j >= 0, j != i,
                                  state.cells[j] == cell, spans[j] == (1, 1) {
                            let d = delta(moving: [(i, cell), (j, state.cells[i])], &state)
                            if d < bestDelta { bestDelta = d; bestMove = (cell, j) }
                        }
                    }
                }
                if let move = bestMove {
                    let from = state.cells[i]
                    if let j = move.swap {
                        state.occupant[move.cell] = -1
                        state.occupant[from] = -1
                        state.cells[i] = -1
                        state.cells[j] = -1
                        put(i, at: move.cell, &state)
                        put(j, at: from, &state)
                    } else {
                        put(i, at: move.cell, &state)
                    }
                    better = true
                }
            }
            if !better { break }
        }
    }

    /// Every item to its best shape, a few rounds.
    private func orient(_ state: inout State) {
        for _ in 0 ..< 4 {
            var better = false
            for i in items.indices where orient(i, &state) { better = true }
            if !better { break }
        }
    }

    /// Item `i` to its best shape; true when it changed.
    private func orient(_ i: Int, _ state: inout State) -> Bool {
        guard items[i].shapes.count > 1 else { return false }
        let own = wiresAt[i]
        let current = state.shapes[i]
        let before = cost(of: own, state)
        var best = current, least = before - 0.01
        for s in items[i].shapes.indices where s != current {
            state.shapes[i] = s
            let c = cost(of: own, state)
            if c < least {
                least = c
                best = s
            }
        }
        state.shapes[i] = best
        refresh(&state, item: i)
        return best != current
    }

    /// What moving items to cells changes (the state as it was after).
    private func delta(moving moves: [(item: Int, cell: Int)], _ state: inout State) -> CGFloat {
        var touched: [Int] = []
        for m in moves { for w in wiresAt[m.item] where !touched.contains(w) { touched.append(w) } }
        let before = cost(of: touched, state)
        let kept = moves.map { state.centres[$0.item] }
        for m in moves { state.centres[m.item] = blockCentre(m.cell, m.item) }
        let after = cost(of: touched, state)
        for (m, p) in zip(moves, kept) { state.centres[m.item] = p }
        return after - before
    }

    // MARK: costs

    /// A wire as costed: from stub to stub, and what its ends add.
    private func segment(_ w: Int, _ state: State) -> Segment {
        let (p, f) = port(wires[w].a, state), (q, g) = port(wires[w].b, state)
        let s = costs.stub
        let a = CGPoint(x: p.x + f.dx * s, y: p.y + f.dy * s), b = CGPoint(x: q.x + g.dx * s, y: q.y + g.dy * s)
        var cost = abs(b.x - a.x) + abs(b.y - a.y)
        if f.dx * (b.x - a.x) + f.dy * (b.y - a.y) < 0 { cost += costs.back }
        if g.dx * (a.x - b.x) + g.dy * (a.y - b.y) < 0 { cost += costs.back }
        return Segment(a: a, b: b, cost: cost)
    }

    private func port(_ e: End, _ state: State) -> (CGPoint, CGVector) {
        switch e.owner {
        case .anchor(let a):
            return (anchors[a].point, anchors[a].facing)
        case .item(let i):
            let port = items[i].shapes[state.shapes[i]].ports[e.port], c = state.centres[i]
            return (CGPoint(x: c.x + port.offset.dx, y: c.y + port.offset.dy), port.facing)
        }
    }

    /// The wires `set` as the items are now (the others as `segments`
    /// has them): their lengths, their crossings with all others and among
    /// themselves.
    private func cost(of set: [Int], _ state: State) -> CGFloat {
        guard !set.isEmpty else { return 0 }
        let mine = set.map { segment($0, state) }
        var total = mine.reduce(0) { $0 + $1.cost }
        var crossings = 0
        var inSet = Array(repeating: -1, count: wires.count)
        for (k, w) in set.enumerated() { inSet[w] = k }
        for (k, w) in set.enumerated() {
            let s = mine[k], net = wires[w].net
            for v in wires.indices where wires[v].net != net {
                let j = inSet[v]
                if j >= 0 {
                    if j > k, Self.cross(s.a, s.b, mine[j].a, mine[j].b) { crossings += 1 }
                } else {
                    let o = state.segments[v]
                    if Self.cross(s.a, s.b, o.a, o.b) { crossings += 1 }
                }
            }
        }
        total += CGFloat(crossings) * costs.crossing
        return total
    }

    private func totalCost(_ state: State) -> CGFloat { cost(of: Array(wires.indices), state) }

    /// Segments ab and cd cross (touching doesn't count).
    private static func cross(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
        let d1 = side(c, d, a), d2 = side(c, d, b), d3 = side(a, b, c), d4 = side(a, b, d)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }
}
