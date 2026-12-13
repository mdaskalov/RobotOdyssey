import CoreGraphics
import Foundation

/// The way a wire leaves a pin: out of the side of the sprite the pin is
/// on.  `.none`: a point on no pin we know (the pen's tip, an unknown
/// object), which takes whatever way the other end makes simplest.
nonisolated enum PinDirection: Equatable {
    case none, left, right, up, down

    /// The step it takes, in object coordinates (y up).
    var step: (dx: Int, dy: Int) {
        switch self {
        case .none: (0, 0)
        case .left: (-1, 0)
        case .right: (1, 0)
        case .up: (0, 1)
        case .down: (0, -1)
        }
    }

    var horizontal: Bool { self == .left || self == .right }
    var vertical: Bool { self == .up || self == .down }

    /// What a pin's sprite says: one way, or two (the side the pin is on
    /// decides); `.node`: up/down by the half, left/right by the side in the
    /// middle third (its input).
    enum Kind { case one(PinDirection), node, leftRight }

    /// The pins' sprites, by sprite number: the gates' outputs and inputs,
    /// the robots' pins, the flip-flops' halves and the node (in at the
    /// bottom or the middle, out at the top or the bottom), the chips (pins
    /// on both sides), the prototype's pins ($01 left, $02 right: in the
    /// education worlds also other things, but never wired in the game).
    static let sprites: [UInt8: Kind] = {
        var t: [UInt8: Kind] = [:]
        for s: UInt8 in [0x07, 0x09, 0x0B, 0x0D, 0x10, 0x12, 0x34] { t[s] = .one(.up) }
        for s: UInt8 in [0x06, 0x08, 0x0A, 0x0C, 0x0E, 0x0F, 0x11, 0x35] { t[s] = .one(.down) }
        for s: UInt8 in [0x01, 0x15, 0x17] { t[s] = .one(.left) }
        for s: UInt8 in [0x02, 0x16, 0x18] { t[s] = .one(.right) }
        for s: UInt8 in [0x13, 0x14, 0x19] { t[s] = .node }
        for s: UInt8 in 0x21 ... 0x28 { t[s] = .leftRight }
        return t
    }()

    /// The direction of a wire's end at (x, y) in `room`: that of the pin's
    /// sprite whose box (7 × 16, a unit around it) holds the point, nearest
    /// its edge in that direction (an object's pins sit on its edges; where
    /// two boxes overlap, the one whose edge the point is on, then the one
    /// it is more central on).  None if no pin's sprite is there.  A node's
    /// input leaves towards the wire's other end, at x `toward` (left if it
    /// is further left, right if further right; else by the side).
    static func at(x: Int, y: Int, toward: Int, room: Int, in mem: [UInt8]) -> PinDirection {
        pin(x: x, y: y, toward: toward, room: room, in: mem).direction
    }

    /// `at`'s direction, and whether the pin is a chip's (`.leftRight`):
    /// one screen line high, where the others are two.
    static func pin(x: Int, y: Int, toward: Int, room: Int, in mem: [UInt8]) -> (direction: PinDirection, chip: Bool) {
        var best: (direction: PinDirection, score: Int, chip: Bool)?
        var o = Int(mem[\.roomFirstObject, room]), count = 0
        while o != 0xFF && count < 0xFF {
            defer { o = Int(mem[\.objNext, o]); count += 1 }
            guard let kind = sprites[mem[\.objSprite, o]] else { continue }
            let dx = x - Int(mem[\.objX, o]), dy = y - Int(mem[\.objY, o])
            guard (-1 ... 7).contains(dx), (-1 ... 16).contains(dy) else { continue }
            let direction: PinDirection = switch kind {
            case .one(let d): d
            // The middle third of a node (its input): towards the other end, else by the side.
            case .node: dy >= 11 ? .up : dy <= 4 ? .down
                : toward < x ? .left : toward > x ? .right : dx >= 3 ? .right : .left
            case .leftRight: dx >= 3 ? .right : .left
            }
            // How far from the edge it leaves by, plus how far off the middle along it.
            let score = switch direction {
            case .up: abs(15 - dy) + abs(dx - 3)
            case .down: abs(dy) + abs(dx - 3)
            case .left: abs(dx) + abs(dy - 7)
            case .right: abs(6 - dx) + abs(dy - 7)
            case .none: abs(dy - 7) + abs(dx - 3)
            }
            if best.map({ score < $0.score }) ?? true {
                if case .leftRight = kind { best = (direction, score, true) } else { best = (direction, score, false) }
            }
        }
        return (best?.direction ?? .none, best?.chip ?? false)
    }
}

/// Orthogonal wiring between two ends, each leaving its pin a way
/// (`PinDirection`): the room's wires (`DrawnWire`, Apple units) and the
/// chip view's (`ChipSchematic`, points), y up.
nonisolated struct WireRouter {
    /// How far a wire goes straight out of a pin before it may turn, where
    /// it has to turn back past it.
    let stubX: CGFloat
    let stubY: CGFloat
    /// What a unit of x costs against one of y (the room's x unit is two
    /// screen pixels, its y unit one line).
    var xCost: CGFloat = 1
    /// What a bend costs, in units of y.
    let bendCost: CGFloat
    /// How far a segment moves off another wire's (`Occupancy`), per step.
    var gapX: CGFloat = 1
    var gapY: CGFloat = 1
    /// What crossing another net's wire costs: two bends.
    var crossingCost: CGFloat { 2 * bendCost }

    /// The segments of the wires already routed, by the line they are on,
    /// with their nets (wires of one net may share a line).
    struct Occupancy {
        private struct Run { let net: Int; let low: CGFloat; let high: CGFloat }
        private var horizontal: [CGFloat: [Run]] = [:]
        private var vertical: [CGFloat: [Run]] = [:]
        /// How close a parallel segment may come before it counts as on
        /// another (less than this apart; 0: only on the same line): the
        /// router's gaps, so that wires a line apart don't pass as clear.
        var nearX: CGFloat = 0
        var nearY: CGFloat = 0

        /// How much of p–q lies on (or nearer than the gap to) other nets' segments.
        func overlap(_ p: CGPoint, _ q: CGPoint, net: Int) -> CGFloat {
            let flat = p.y == q.y
            let line = flat ? p.y : p.x, near = flat ? nearY : nearX
            let lines = flat ? horizontal : vertical
            let runs = near > 0 ? lines.filter { abs($0.key - line) < near }.flatMap(\.value) : lines[line] ?? []
            let low = flat ? min(p.x, q.x) : min(p.y, q.y), high = flat ? max(p.x, q.x) : max(p.y, q.y)
            return runs.reduce(0) { $1.net == net ? $0 : $0 + max(0, min(high, $1.high) - max(low, $1.low)) }
        }

        /// How many times p–q crosses other nets' segments (through their
        /// insides: not where one ends on the other).
        func crossings(_ p: CGPoint, _ q: CGPoint, net: Int) -> Int {
            let flat = p.y == q.y
            let line = flat ? p.y : p.x
            let low = flat ? min(p.x, q.x) : min(p.y, q.y), high = flat ? max(p.x, q.x) : max(p.y, q.y)
            var n = 0
            for (at, runs) in flat ? vertical : horizontal where at > low && at < high {
                for r in runs where r.net != net && r.low < line && line < r.high { n += 1 }
            }
            return n
        }

        /// How many times `path` crosses other nets' segments.
        func crossings(_ path: [CGPoint], net: Int) -> Int {
            zip(path, path.dropFirst()).reduce(0) { $0 + crossings($1.0, $1.1, net: net) }
        }

        /// How much of `path` lies on other nets' segments.
        func overlap(_ path: [CGPoint], net: Int) -> CGFloat {
            zip(path, path.dropFirst()).reduce(0) { $0 + overlap($1.0, $1.1, net: net) }
        }

        mutating func add(_ path: [CGPoint], net: Int) {
            for (p, q) in zip(path, path.dropFirst()) {
                if p.y == q.y {
                    horizontal[p.y, default: []].append(Run(net: net, low: min(p.x, q.x), high: max(p.x, q.x)))
                } else {
                    vertical[p.x, default: []].append(Run(net: net, low: min(p.y, q.y), high: max(p.y, q.y)))
                }
            }
        }
    }

    /// A wire to route among others (`routeAll`): wires of one `net` may
    /// share their segments.
    struct Ends {
        let a: CGPoint
        let da: PinDirection
        let b: CGPoint
        let db: PinDirection
        let net: Int
    }

    /// An empty `Occupancy` that counts segments nearer than the gaps.
    func occupancy() -> Occupancy {
        var o = Occupancy()
        o.nearX = gapX
        o.nearY = gapY
        return o
    }

    /// The paths of `wires`, in their order, each clear of the others' as
    /// far as it goes (`route` with `Occupancy`): routed shortest first, so
    /// that a longer one goes round a shorter one's stubs.  Then, while
    /// some still lie on others (a wire routed early can't see those
    /// after it), each of those – the one in the way as well as the one
    /// lying on it – is routed again among all the rest, and kept if it
    /// overlaps less; at most `passes` times round.
    func routeAll(_ wires: [Ends], middle: (CGFloat) -> CGFloat = { $0 }, passes: Int = 4) -> [[CGPoint]] {
        let span = wires.map { xCost * abs($0.b.x - $0.a.x) + abs($0.b.y - $0.a.y) }
        let order = wires.indices.sorted(by: { (span[$0], $0) < (span[$1], $1) })
        var occupied = occupancy(), paths = [[CGPoint]](repeating: [], count: wires.count)
        for i in order {
            let w = wires[i]
            paths[i] = route(w.a, w.da, w.b, w.db, middle: middle, avoiding: occupied, net: w.net)
            occupied.add(paths[i], net: w.net)
        }
        // The others' segments, without wire `i`'s.
        func others(_ i: Int) -> Occupancy {
            var o = occupancy()
            for j in wires.indices where j != i { o.add(paths[j], net: wires[j].net) }
            return o
        }
        for _ in 0 ..< passes {
            var changed = false
            for i in order {
                let w = wires[i], rest = others(i)
                let before = rest.overlap(paths[i], net: w.net)
                guard before > 0 else { continue }
                let path = route(w.a, w.da, w.b, w.db, middle: middle, avoiding: rest, net: w.net)
                if rest.overlap(path, net: w.net) < before {
                    paths[i] = path
                    changed = true
                }
            }
            if !changed { break }
        }
        // Then fewer crossings: each wire that crosses others is routed
        // again among the rest, and kept if it overlaps no more and costs
        // less (a crossing costs `crossingCost`).
        for _ in 0 ..< passes {
            var changed = false
            for i in order {
                let w = wires[i], rest = others(i)
                guard rest.crossings(paths[i], net: w.net) > 0 else { continue }
                let path = route(w.a, w.da, w.b, w.db, middle: middle, avoiding: rest, net: w.net)
                if rest.overlap(path, net: w.net) <= rest.overlap(paths[i], net: w.net),
                   cost(path, rest, net: w.net) < cost(paths[i], rest, net: w.net) {
                    paths[i] = path
                    changed = true
                }
            }
            if !changed { break }
        }
        return paths
    }

    /// What `path` costs among `occupied`: its length, its bends, what
    /// lies on other nets' wires and its crossings with them.
    func cost(_ path: [CGPoint], _ occupied: Occupancy, net: Int) -> CGFloat {
        let length = zip(path, path.dropFirst()).reduce(0) { $0 + xCost * abs($1.1.x - $1.0.x) + abs($1.1.y - $1.0.y) }
        return length + bendCost * CGFloat(max(path.count - 2, 0))
            + WireRouter.overlapCost * occupied.overlap(path, net: net)
            + crossingCost * CGFloat(occupied.crossings(path, net: net))
    }

    /// The path from `a` to `b`, horizontal and vertical segments, leaving
    /// `a` in `da` and `b` in `db` (a pin's direction: the wire goes out of
    /// the sprite, not across it; `.none`: any way): of the candidates – an
    /// L either way round, a Z with its middle halfway, and the same from
    /// the ends of stubs out of the pins (with a U round the far side) –
    /// those that leave each end its way and never turn back on themselves,
    /// the shortest with a bend counted as `bendCost`; the first of equals
    /// (two free ends: an L horizontal at A's y, then vertical at B's x, the
    /// original's).  `middle` rounds the halfway lines (the room's units).
    /// Clear of `occupied` (other nets' wires): each candidate's inner
    /// segments that lie on another's move off it by steps of the gap
    /// (either way, the stubs out of the pins never shorter), and what still
    /// overlaps costs a lot.
    func route(_ a: CGPoint, _ da: PinDirection, _ b: CGPoint, _ db: PinDirection,
               middle: (CGFloat) -> CGFloat = { $0 }, avoiding occupied: Occupancy = Occupancy(), net: Int = 0) -> [CGPoint] {
        func out(_ p: CGPoint, _ d: PinDirection) -> CGPoint {
            let s = d.step
            return CGPoint(x: p.x + CGFloat(s.dx) * stubX, y: p.y + CGFloat(s.dy) * stubY)
        }
        // The ways between p and q: two Ls, two Zs through the middle, and,
        // for stubs, the Zs through either end's line and Us past both.
        func links(_ p: CGPoint, _ q: CGPoint, wide: Bool) -> [[CGPoint]] {
            var xs = [middle((p.x + q.x) / 2)], ys = [middle((p.y + q.y) / 2)]
            if wide {
                xs += [p.x, q.x, max(p.x, q.x) + stubX, min(p.x, q.x) - stubX]
                ys += [p.y, q.y, max(p.y, q.y) + stubY, min(p.y, q.y) - stubY]
            }
            return [[p, CGPoint(x: q.x, y: p.y), q], [p, CGPoint(x: p.x, y: q.y), q]]
                + xs.map { [p, CGPoint(x: $0, y: p.y), CGPoint(x: $0, y: q.y), q] }
                + ys.map { [p, CGPoint(x: p.x, y: $0), CGPoint(x: q.x, y: $0), q] }
        }
        let a1 = da == .none ? a : out(a, da), b1 = db == .none ? b : out(b, db)
        var candidates = links(a, b, wide: false)
        if a1 != a || b1 != b {
            candidates += links(a1, b1, wide: true).map { [a] + $0 + [b] }
        }
        // A full stub out of each pin (`strict`): the wire goes straight
        // out before it turns, even where it then has to cross itself round.
        var strict = true
        func stubbed(_ path: [CGPoint], _ d: PinDirection) -> Bool {
            guard strict, d != .none, path.count >= 3 else { return true }
            let length = abs(path[1].x - path[0].x) + abs(path[1].y - path[0].y)
            return length >= (d.horizontal ? stubX : stubY)
        }
        func valid(_ candidate: [CGPoint]) -> [CGPoint]? {
            guard let path = WireRouter.simplified(candidate),
                  WireRouter.leaves(path, da), WireRouter.leaves(Array(path.reversed()), db),
                  stubbed(path, da), stubbed(Array(path.reversed()), db) else { return nil }
            return path
        }
        func cost(_ path: [CGPoint]) -> CGFloat { self.cost(path, occupied, net: net) }
        // The stubs out of the pins: not shorter than the candidate's, nor
        // than a stub where it has one.
        func ends(_ path: [CGPoint], within original: [CGPoint]) -> Bool {
            func length(_ p: CGPoint, _ q: CGPoint) -> CGFloat { abs(q.x - p.x) + abs(q.y - p.y) }
            func least(_ d: PinDirection, _ p: CGPoint, _ q: CGPoint) -> CGFloat {
                d == .none ? 0 : min(length(p, q), d.horizontal ? stubX : stubY)
            }
            let n = path.count, m = original.count
            return length(path[0], path[1]) >= least(da, original[0], original[1])
                && length(path[n - 1], path[n - 2]) >= least(db, original[m - 1], original[m - 2])
        }
        // `path` with each inner segment on another wire's moved off it:
        // the step that clears it, overlaps less in all and costs least
        // (fewest crossings, then nearest; either way).
        func cleared(_ original: [CGPoint]) -> [CGPoint] {
            var path = original, i = 1
            while i + 2 < path.count {
                defer { i += 1 }
                let p = path[i], q = path[i + 1], flat = p.y == q.y
                guard occupied.overlap(p, q, net: net) > 0 else { continue }
                let before = occupied.overlap(path, net: net)
                var found: [CGPoint]?
                for k in 1 ... WireRouter.maxSteps {
                    for sign: CGFloat in [1, -1] {
                        let d = sign * CGFloat(k) * (flat ? gapY : gapX)
                        var moved = path
                        moved[i] = flat ? CGPoint(x: p.x, y: p.y + d) : CGPoint(x: p.x + d, y: p.y)
                        moved[i + 1] = flat ? CGPoint(x: q.x, y: q.y + d) : CGPoint(x: q.x + d, y: q.y)
                        guard occupied.overlap(moved[i], moved[i + 1], net: net) == 0,
                              let shifted = valid(moved), shifted.count == path.count,
                              ends(shifted, within: original),
                              occupied.overlap(shifted, net: net) < before else { continue }
                        if found.map({ cost(shifted) < cost($0) }) ?? true { found = shifted }
                    }
                }
                if let found { path = found }
            }
            return path
        }
        var best: (path: [CGPoint], cost: CGFloat)?
        for pass in [true, false] where best == nil {
            strict = pass
            for candidate in candidates {
                guard let plain = valid(candidate) else { continue }
                for path in occupied.overlap(plain, net: net) > 0 ? [plain, cleared(plain)] : [plain] {
                    let c = cost(path)
                    if best.map({ c < $0.cost }) ?? true { best = (path, c) }
                }
            }
        }
        return best?.path ?? WireRouter.simplified([a, CGPoint(x: b.x, y: a.y), b]) ?? [a, b]
    }

    /// What a unit of overlap with another wire costs, against one of length.
    private static let overlapCost: CGFloat = 20
    /// The most steps of the gap a segment moves off another wire.
    private static let maxSteps = 8

    /// `path`'s first segment goes `d`'s way (any way for `.none`).
    private static func leaves(_ path: [CGPoint], _ d: PinDirection) -> Bool {
        guard d != .none, path.count >= 2 else { return true }
        let s = d.step, p = path[0], q = path[1]
        return s.dx != 0 ? q.y == p.y && (q.x - p.x) * CGFloat(s.dx) > 0 : q.x == p.x && (q.y - p.y) * CGFloat(s.dy) > 0
    }

    /// `path` without repeated points and the corners of straight runs; nil
    /// if it turns back on itself or isn't made of horizontal and vertical
    /// segments.
    private static func simplified(_ path: [CGPoint]) -> [CGPoint]? {
        var result: [CGPoint] = []
        for p in path {
            if result.last == p { continue }
            if let c = result.last, c.x != p.x && c.y != p.y { return nil }
            if result.count >= 2 {
                let o = result[result.count - 2], c = result[result.count - 1]
                if o.x == c.x && c.x == p.x {
                    if (c.y - o.y).sign != (p.y - c.y).sign { return nil }
                    result.removeLast()
                } else if o.y == c.y && c.y == p.y {
                    if (c.x - o.x).sign != (p.x - c.x).sign { return nil }
                    result.removeLast()
                }
            }
            result.append(p)
        }
        return result
    }
}

/// A wire as the Mac draws it (`PageLayers.wires`): the corners of its
/// path in object coordinates (x 0-139, y 0-191 from the bottom), each
/// segment horizontal or vertical, in its engine colour (`hot`: it carries
/// current) and that colour's patterns (`colourPattern0/1`).
nonisolated struct DrawnWire: Equatable {
    struct Point: Equatable {
        var x: Int
        var y: Int
    }

    /// Its ends, each leaving its pin a way (`PinDirection`).
    let a: Point
    let from: PinDirection
    let b: Point
    let to: PinDirection
    /// Whether an end is on a chip's pin (one line high: the wire through
    /// the middle of the line, not on the edge between two).
    var fromChip = false
    var toChip = false
    /// Its path, by itself (`init`) or among the page's wires (`routed`).
    private(set) var points: [Point]
    /// The engine's colour (LINE_COLOUR).
    let colour: Int
    let patternEven: UInt8
    let patternOdd: UInt8

    /// The engine's colour of a wire carrying current: orange.
    static let hot = 5

    /// The room's routing: stubs of 3 units (6 dots) and 6 lines, an x
    /// unit two dots, a bend as 8 lines; off other wires by 2 units (4
    /// dots) or 4 lines.
    static let router = WireRouter(stubX: 3, stubY: 6, xCost: 2, bendCost: 8, gapX: 2, gapY: 4)

    /// The wire from `a`, leaving it `from`, to `b`, leaving it `to`
    /// (`router`; on the screen, x 0-139, y 0-191), in engine colour
    /// `colour` with its patterns.
    init(a: Point, from: PinDirection, b: Point, to: PinDirection, colour: Int, patternEven: UInt8, patternOdd: UInt8) {
        self.a = a
        self.from = from
        self.b = b
        self.to = to
        self.colour = colour
        self.patternEven = patternEven
        self.patternOdd = patternOdd
        points = []
        points = DrawnWire.points(DrawnWire.router.route(ends.a, from, ends.b, to, middle: DrawnWire.middle))
    }

    /// `wires` (a page's) routed together, each clear of the others
    /// (`WireRouter.routeAll`); wires that share an end are one net.
    static func routed(_ wires: [DrawnWire]) -> [DrawnWire] {
        // Nets: wires joined by a shared end.
        var net = Array(wires.indices)
        func root(_ i: Int) -> Int { net[i] == i ? i : root(net[i]) }
        for i in wires.indices {
            for j in wires.indices.prefix(i) {
                let e = [wires[j].a, wires[j].b]
                if e.contains(wires[i].a) || e.contains(wires[i].b) { net[root(i)] = root(j) }
            }
        }
        let paths = router.routeAll(wires.indices.map { i in
            let w = wires[i], e = w.ends
            return WireRouter.Ends(a: e.a, da: w.from, b: e.b, db: w.to, net: root(i))
        }, middle: middle)
        return zip(wires, paths).map { w, path in
            var w = w
            w.points = points(path)
            return w
        }
    }

    private var ends: (a: CGPoint, b: CGPoint) {
        (CGPoint(x: a.x, y: a.y), CGPoint(x: b.x, y: b.y))
    }

    private static func middle(_ v: CGFloat) -> CGFloat { v.rounded(.down) }

    /// A path on the screen (clamped, repeats gone).
    private static func points(_ path: [CGPoint]) -> [Point] {
        var points: [Point] = []
        for p in path {
            let q = Point(x: min(max(Int(p.x), 0), 139), y: min(max(Int(p.y), 0), 191))
            if points.last != q { points.append(q) }
        }
        return points
    }
}
