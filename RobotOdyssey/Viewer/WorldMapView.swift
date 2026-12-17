import Apple2Kit
import SwiftUI

/// The rooms as they connect (WorldMap), in the world panel: each island of
/// rooms side by side with their numbers, exits that lead elsewhere as badges
/// on the room's edge, then the rooms without exits as in the grid; wider
/// than the panel, it scrolls across.  It keeps the selected room in the
/// middle while the panel shows it (`follow`), so it follows the player;
/// near the map's edges it scrolls only up to the edge, and the room is
/// off the middle toward it.
///
/// Shared by all targets: on the Mac in the world panel, on iOS and tvOS full
/// screen (`WorldMapScreen`).  With `pick`, choosing a room calls it in
/// place of selecting the room.  On tvOS the rooms are focusable buttons
/// and the exit badges only labels (no buttons inside buttons).
struct WorldMapView: View {
    /// Scrolls the world panel to have `y` (a room's middle, in the panel's
    /// contents) in its middle, as far as it scrolls, if it shows the map
    /// (its frame in the panel's contents); false if it doesn't.
    typealias Follow = (_ y: CGFloat, _ map: CGRect) -> Bool

    var model: ViewerModel
    let world: World
    let map: WorldMap
    /// Tiles as a fraction of a full-size thumbnail (280 x 192).
    let zoom: Double
    /// The width to lay the islands out in (wider if an island is).
    let width: CGFloat
    let follow: Follow
    /// Called with the room chosen, in place of selecting it.
    var pick: ((Int) -> Void)?
    /// The room just clicked on the map: already in view.
    @State private var clicked: Int?
    @State private var placed = Placed()
    /// Where the map is scrolled across.
    @State private var position = ScrollPosition()
    #if os(tvOS)
    @FocusState private var focusedRoom: Int?
    #endif

    /// The coordinate space of the scroll view's contents the map is in
    /// (`follow` gets the map's frame in it).
    static let contents = "WorldMapView.contents"

    private static let gap: CGFloat = 2
    /// The map's contents' coordinate space, which scrolls with them.
    private static let space = "WorldMapView"

    var body: some View {
        let tile = CGSize(width: 280 * zoom, height: 192 * zoom)
        let widest = CGFloat(map.islands.map(\.columns).max() ?? 1) * (tile.width + Self.gap)
        let width = max(self.width, widest)
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 16) {
                FlowLayout(width: width, spacing: 24) {
                    ForEach(map.islands.indices, id: \.self) { i in
                        island(map.islands[i], tile: tile)
                    }
                }
                let others = map.unconnected.filter { world.isRoomUsed($0) || model.showEmptyRooms }
                if !others.isEmpty {
                    Text("Not connected").font(.subheadline).foregroundStyle(.secondary)
                    FlowLayout(width: width, spacing: 6) {
                        ForEach(others, id: \.self) { r in
                            place(RoomCell(model: model, world: world, room: r).frame(width: tile.width), r)
                        }
                    }
                }
            }
            .padding(.horizontal)
            .coordinateSpace(.named(Self.space))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { placed.across = $1 }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.contents)) } action: { placed.map = $0 }
        .task(id: world.id) {
            await Task.yield()                      // once laid out
            reveal(model.selectedRoom)
            #if os(tvOS)
            focusedRoom = model.selectedRoom
            #endif
        }
        .onChange(of: model.selectedRoom) { _, room in
            if room != clicked {
                withAnimation { reveal(room) }
            }
            clicked = nil
        }
    }

    /// Brings `room` to the middle, as far as the map scrolls: up or down in
    /// the panel (`follow`), and across in the map.
    private func reveal(_ room: Int) {
        guard let frame = placed.rooms[room], follow(placed.map.minY + frame.midY, placed.map) else { return }
        if let across = placed.across {
            position.scrollTo(x: across.offset(centering: frame.midX, axis: .horizontal))
        }
    }

    /// A room of the map: click it to select it; notes where it is (`placed`).
    private func place(_ view: some View, _ room: Int) -> some View {
        #if os(tvOS)
        Button { click(room) } label: { view }
            .buttonStyle(.card)
            .focused($focusedRoom, equals: room)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { placed.rooms[room] = $0 }
        #else
        view
            .onTapGesture { click(room) }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { placed.rooms[room] = $0 }
        #endif
    }

    private func island(_ island: WorldMap.Island, tile: CGSize) -> some View {
        Grid(horizontalSpacing: Self.gap, verticalSpacing: Self.gap) {
            ForEach(0 ..< island.rows, id: \.self) { row in
                GridRow {
                    ForEach(0 ..< island.columns, id: \.self) { column in
                        if let r = island.rooms[WorldMap.Cell(column: column, row: row)] {
                            place(MapRoom(model: model, world: world, room: r, exits: map.exits[r] ?? [])
                                .frame(width: tile.width, height: tile.height), r)
                        } else {
                            Color.clear.frame(width: tile.width, height: tile.height)
                        }
                    }
                }
            }
        }
    }

    private func click(_ room: Int) {
        if let pick { return pick(room) }
        clicked = room
        model.selectedRoom = room
    }
}

/// Where the map is in the world panel's contents, its rooms in the map's
/// contents, and how it is scrolled across: not observed, as they are asked
/// only when a room is to be shown.
private final class Placed {
    var map = CGRect.zero
    var rooms: [Int: CGRect] = [:]
    var across: ScrollGeometry?
}

/// How a scroll view is scrolled, as it scrolls: not observed, so that
/// scrolling doesn't draw it again.
final class Scrolled {
    var geometry: ScrollGeometry?
}

extension ScrollGeometry {
    /// The offset along `axis` that puts `point` (in the contents) in the
    /// middle of what is seen, kept within how far the contents scroll: near
    /// an edge, scrolled to the edge with `point` off the middle toward it.
    func offset(centering point: CGFloat, axis: Axis) -> CGFloat {
        let (lead, trail, seen, content) = axis == .horizontal
            ? (contentInsets.leading, contentInsets.trailing, containerSize.width, contentSize.width)
            : (contentInsets.top, contentInsets.bottom, containerSize.height, contentSize.height)
        let middle = lead + (seen - lead - trail) / 2
        let last = max(content - seen + trail, -lead)
        return min(max(point - middle, -lead), last)
    }
}

/// A room on the map: its number in the corner, and a badge on each edge
/// whose exit leads to a room that isn't next to it (click to go there).
private struct MapRoom: View {
    var model: ViewerModel
    let world: World
    let room: Int
    let exits: [WorldMap.Exit]

    var body: some View {
        RoomImage(model: model, world: world, room: room, showEmpty: true)
            .overlay(alignment: .topLeading) {
                Text(hex(room))
                    .font(.caption.monospaced().bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 3)
                    .background(.black.opacity(0.6))
            }
            .overlay {
                ForEach(exits, id: \.self) { exit in
                    #if os(tvOS)
                    badge(exit)
                        .padding(2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: exit.direction.edge)
                    #else
                    Button {
                        model.selectedRoom = exit.room
                    } label: {
                        badge(exit)
                    }
                    .buttonStyle(.plain)
                    .help("Exit \(exit.direction.arrow) leads to \(roomTitle(exit.room))")
                    .padding(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: exit.direction.edge)
                    #endif
                }
            }
            .overlay {
                if room == model.selectedRoom { Rectangle().stroke(Color.accentColor, lineWidth: 3) }
            }
            .contentShape(Rectangle())
            .help(roomTitle(room))
    }

    private func badge(_ exit: WorldMap.Exit) -> some View {
        Text(exit.direction.arrow + hex(exit.room))
            .font(.caption2.monospaced().bold())
            .foregroundStyle(.black)
            .padding(.horizontal, 3)
            .background(.yellow.opacity(0.85), in: Capsule())
    }
}

/// The selected world's map filling the screen (iOS, tvOS), tiles at full
/// thumbnail size (on iOS pinched to zoom, kept), scrolling both ways; it
/// lays out the map first, then draws the rooms.  A room chosen goes to `pick`.
struct WorldMapScreen: View {
    var model: ViewerModel
    let pick: (Int) -> Void
    /// The tiles' size (`WorldMapView.zoom`) once the last pinch ended.
    @AppStorage("mapZoom") private var zoom = 1.0
    /// The pinch going on (its magnification).
    @State private var pinch = 1.0
    @State private var position = ScrollPosition()
    @State private var scrolled = Scrolled()

    private static let zooms = 0.25 ... 2.0

    private var scale: Double {
        min(max(zoom * pinch, Self.zooms.lowerBound), Self.zooms.upperBound)
    }

    /// Scrolls to have `y` (in the contents) in the middle, as far as it scrolls.
    private func follow(_ y: CGFloat) -> Bool {
        if let g = scrolled.geometry { position.scrollTo(y: g.offset(centering: y, axis: .vertical)) }
        return true
    }

    var body: some View {
        if let world = model.selectedWorld {
            Group {
                if let map = model.map(world) {
                    GeometryReader { geo in
                        ScrollView(.vertical) {
                            WorldMapView(model: model, world: world, map: map, zoom: scale,
                                         width: geo.size.width - 32,
                                         follow: { y, _ in follow(y) },
                                         pick: pick)
                                .padding(.vertical)
                                .coordinateSpace(.named(WorldMapView.contents))
                        }
                        .scrollPosition($position)
                        .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { scrolled.geometry = $1 }
                        #if os(iOS)
                        .simultaneousGesture(
                            MagnifyGesture()
                                .onChanged { pinch = $0.magnification }
                                .onEnded { _ in
                                    zoom = scale
                                    pinch = 1
                                }
                        )
                        #endif
                    }
                    .overlay(alignment: .topTrailing) {
                        if !model.thumbnailsReady { ProgressView().padding() }
                    }
                } else {
                    ProgressView("Laying out the map…")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .task(id: model.roomsKey) {
                await model.prepareRooms(world: world, withMap: true)
            }
        }
    }
}

private extension Room.Direction {
    var arrow: String {
        switch self {
        case .up: "↑"
        case .down: "↓"
        case .left: "←"
        case .right: "→"
        }
    }

    var edge: Alignment {
        switch self {
        case .up: .top
        case .down: .bottom
        case .left: .leading
        case .right: .trailing
        }
    }
}

/// Places its subviews left to right at their ideal size, starting a new row
/// where the next one would pass `width`.
private struct FlowLayout: Layout {
    let width: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, origin) in zip(subviews, arrange(subviews).origins) {
            view.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, right: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            right = max(right, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (origins, CGSize(width: right, height: y + rowHeight))
    }
}

#Preview {
    @Previewable @State var model: ViewerModel = .preview()
    Group {
        if let world = model.selectedWorld {
            if let map = model.map(world) {
                WorldMapView(model: model, world: world, map: map, zoom: 0.5, width: 900) { _, _ in false }
            } else {
                ProgressView("Laying out the map…")
            }
        } else {
            Text("No program disks in the resources")
        }
    }
    .task(id: model.roomsKey) {
        if let world = model.selectedWorld {
            await model.prepareRooms(world: world, withMap: true)
        }
    }
    .frame(width: 900, height: 900)
}
