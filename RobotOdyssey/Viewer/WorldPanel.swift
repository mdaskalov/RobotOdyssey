import Apple2Kit
import SwiftUI

/// How the world panel shows the rooms.
enum RoomsLayout: String, CaseIterable, Identifiable {
    /// Room n at column n % 8, row n / 8.
    case grid = "Grid"
    /// As they connect (WorldMap).
    case map = "Map"
    var id: String { rawValue }
}

/// Below the canvas, the list chosen in the sidebar (`ViewerModel.detail`):
/// the current room's objects, carried objects, other sprites drawn, wires
/// and texts, or the world's rooms (in an 8x8 grid or on the map of how they
/// connect), wall types, sprites, objects, robots, wires, sounds (to play)
/// and texts, as the running loop last drew the selected room
/// (`ViewerModel.contents`).  Click one to go to its room or select it.
struct WorldPanel: View {
    var model: ViewerModel
    let world: World
    @State private var scrolled = Scrolled()
    @State private var position = ScrollPosition()

    /// The coordinate space of the panel's contents, which scroll with them.
    static let contents = WorldMapView.contents

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    pane(width: geo.size.width - 32)
                }
                .coordinateSpace(.named(Self.contents))
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { scrolled.geometry = $1 }
        }
    }

    @ViewBuilder
    private func pane(width: CGFloat) -> some View {
        switch model.detail {
        case .roomObjects: RoomObjectsSection(model: model, world: world)
        case .carried: CarriedSection(model: model, world: world)
        case .otherSprites: OtherSpritesSection(model: model, world: world)
        case .roomWires: RoomWiresSection(model: model, world: world)
        case .roomTexts: RoomTextsSection(model: model, world: world)
        case .rooms:
            RoomsSection(model: model, world: world, width: width) { y, map in follow(y, map: map) }
        case .wallTypes: WallTypesSection(model: model, world: world)
        case .sprites: SpritesSection(model: model, world: world)
        case .objects: ObjectsSection(model: model, world: world)
        case .robots: RobotsSection(model: model, world: world)
        case .chips: ChipsSection(model: model, world: world)
        case .wires: WiresSection(model: model, world: world)
        case .sounds: SoundsSection(model: model, world: world)
        case .texts: TextsSection(model: model, world: world)
        }
    }

    /// If the map (`map`, its frame in the contents) is what the panel shows
    /// – it covers the middle – scrolls the panel to have `y` (the selected
    /// room's middle) in the middle, as far as it scrolls, and is true;
    /// scrolled elsewhere, the panel stays there.
    private func follow(_ y: CGFloat, map: CGRect) -> Bool {
        guard let g = scrolled.geometry, map.height > 0, (map.minY ... map.maxY).contains(g.visibleRect.midY) else {
            return false
        }
        position.scrollTo(y: g.offset(centering: y, axis: .vertical))
        return true
    }

    /// A pane's line in the sidebar: how many there are of it.
    static func summary(_ pane: DetailPane, model: ViewerModel, world: World) -> String {
        let contents = model.contents(world)
        let live = contents.world
        switch pane {
        case .roomObjects:
            return "\(contents.objects.count)" + (contents.live ? "" : " · as the world starts")
        case .carried:
            return "\(contents.carried.count)"
        case .otherSprites:
            return !contents.live ? "room not drawn" : contents.recorded ? "\(contents.others.count)" : ""
        case .roomWires:
            return "\(contents.wires.count) · \(contents.wires.count { $0.wire.hot }) hot"
        case .roomTexts:
            return "\(live.textsInRoom(contents.room).count)"
        case .rooms:
            return "\((0 ..< World.roomCount).count { world.isRoomUsed($0) && world.codeRooms[$0] == nil }) used"
        case .wallTypes:
            return "\(WallType.all(in: world).count)"
        case .sprites:
            return "64 · \(Set(placedObjects(live).map(\.sprite)).count) shown by objects"
        case .objects:
            let objects = placedObjects(live).count
            return "\(objects) in rooms · \(World.objectCount - objects) nowhere"
        case .robots:
            return "\(live.robots.count { live.object(Int($0.body)).room != World.nowhere }) in rooms"
        case .chips:
            guard let chips = ChipSlot.all(in: live) else { return ChipsSection.unmapped(world) }
            let wired = chips.count { $0.program.map { !$0.isEmpty } ?? false }
            return "\(wired) wired · \(chips.count { $0.isEmpty }) empty" + (chips.contains { $0.error != nil } ? " · unreadable" : "")
        case .wires:
            let wires = placedObjects(live).compactMap { live.wire($0.id) }
            return "\(wires.count) · \(wires.count { $0.hot }) hot"
        case .sounds:
            return world.sounds.map { "\($0.count)" } ?? "no sound table found"
        case .texts:
            return "\(allTexts(live).count)"
        }
    }

    /// A pane's line's help in the sidebar.
    static func help(_ pane: DetailPane) -> String? {
        switch pane {
        case .carried: "HELD_OBJECT and the objects that follow it or the player (OBJ_LINK); those in another room with its number"
        case .otherSprites: "Robots and the world's own code: while shown, the room is drawn once more each tick to record them"
        case .chips: "The 8 chips' programs as the game runs them; choose one to see inside it in place of the room"
        default: nil
        }
    }
}

/// The pane shown: a header with its title, summary, while shown controls of
/// its own and a button that closes the panel; it stays at the top while
/// its contents scroll by.
private struct DetailSection<Content: View, Controls: View>: View {
    let pane: DetailPane
    let model: ViewerModel
    let world: World
    let content: () -> Content
    let controls: () -> Controls

    init(_ pane: DetailPane, model: ViewerModel, world: World,
         @ViewBuilder content: @escaping () -> Content, @ViewBuilder controls: @escaping () -> Controls) {
        self.pane = pane
        self.model = model
        self.world = world
        self.content = content
        self.controls = controls
    }

    var body: some View {
        Section {
            content().padding(.vertical, 8)
        } header: {
            header
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text(DetailPane.room.contains(pane) ? "Current Room" : "World").foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                Text(pane.title).fontWeight(.semibold)
                Text(WorldPanel.summary(pane, model: model, world: world))
                    .foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 0)
            controls()
            Button("Close", systemImage: "xmark") { model.showDetails = false }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Hide the details")
        }
        .frame(minHeight: 22)
        .padding(.horizontal)
        .padding(.vertical, 5)
        .background(.windowBackground)
        .overlay(alignment: .bottom) { Divider() }
    }
}

private extension DetailSection where Controls == EmptyView {
    init(_ pane: DetailPane, model: ViewerModel, world: World, @ViewBuilder content: @escaping () -> Content) {
        self.init(pane, model: model, world: world, content: content) { EmptyView() }
    }
}

// MARK: the current room

/// The room's objects, as drawn; click one to select it.
private struct RoomObjectsSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let contents = model.contents(world)
        DetailSection(.roomObjects, model: model, world: world) {
            LazyVGrid(columns: cells(260), alignment: .leading, spacing: 4) {
                ForEach(contents.objects) { s in
                    SpriteRow(world: contents.world, sprite: s, drawn: contents.recorded)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .selected(model.selection == s.id)
                        .onTapGesture { model.selection = s.id }
                }
            }
            .padding(.horizontal)
        }
    }
}

/// What the player carries, with their room where it is another; click one
/// in this room to select it, in another to go there.
private struct CarriedSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let contents = model.contents(world)
        DetailSection(.carried, model: model, world: world) {
            LazyVGrid(columns: cells(260), alignment: .leading, spacing: 4) {
                ForEach(contents.carried) { s in
                    let here = s.object?.room == contents.room
                    SpriteRow(world: contents.world, sprite: s, drawn: here && contents.recorded,
                              room: here ? nil : s.object?.room)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .selected(model.selection == s.id)
                        .onTapGesture {
                            if here { model.selection = s.id } else if let r = s.object?.room { model.show(room: r, item: s.id) }
                        }
                }
            }
            .padding(.horizontal)
        }
    }
}

/// The sprites drawn that are no object (robots, the world's own code):
/// recorded while shown (`ViewerModel.showSprites`).
private struct OtherSpritesSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let contents = model.contents(world)
        DetailSection(.otherSprites, model: model, world: world) {
            LazyVGrid(columns: cells(260), alignment: .leading, spacing: 4) {
                ForEach(contents.others) { s in
                    SpriteRow(world: contents.world, sprite: s, drawn: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .selected(model.selection == s.id)
                        .onTapGesture { model.selection = s.id }
                }
            }
            .padding(.horizontal)
        }
    }
}

/// The wires of the room's objects, hot or off; click one to select it.
private struct RoomWiresSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let contents = model.contents(world)
        DetailSection(.roomWires, model: model, world: world) {
            LazyVGrid(columns: cells(320), alignment: .leading, spacing: 4) {
                ForEach(contents.wires) { w in
                    WireRow(wire: w)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .selected(model.selection == w.id)
                        .onTapGesture { model.selection = w.id }
                }
            }
            .padding(.horizontal)
        }
    }
}

/// The room's texts.
private struct RoomTextsSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let live = model.contents(world).world
        DetailSection(.roomTexts, model: model, world: world) {
            LazyVStack(alignment: .leading, spacing: 6) {
                ForEach(live.textsInRoom(model.selectedRoom).map(live.text)) { t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "#%02X at ($%02X,$%02X) style %d colour %d", t.id, t.x, t.y, t.style, t.color))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Text(t.string).font(.caption.monospaced())
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}

/// A grid of cells at least `minimum` wide, as many as fit across.
private func cells(_ minimum: CGFloat) -> [GridItem] {
    [GridItem(.adaptive(minimum: minimum), spacing: 8, alignment: .topLeading)]
}

/// The one after `current` in `items`, round, else the first.
private func next<T: Equatable>(after current: T?, in items: [T]) -> T? {
    guard let i = current.flatMap(items.firstIndex) else { return items.first }
    return items[(i + 1) % items.count]
}

/// Highlights what is selected, as a list does.
private extension View {
    func selected(_ isSelected: Bool) -> some View {
        padding(4)
            .background(isSelected ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
    }
}

// MARK: rooms

/// All rooms, in an 8x8 grid or on the map of how they connect; click one to
/// select it.  The map keeps the selected room in view while it is what the
/// panel shows (`follow`), so it follows the player.
private struct RoomsSection: View {
    var model: ViewerModel
    let world: World
    /// The width the map lays its islands out in.
    let width: CGFloat
    let follow: WorldMapView.Follow
    @AppStorage("roomsLayout") private var layout = RoomsLayout.grid
    /// Map tiles as a fraction of a full-size thumbnail.
    @AppStorage("mapZoom") private var zoom = 0.5

    var body: some View {
        DetailSection(.rooms, model: model, world: world) {
            // The grid, or the map once laid out: their size stays while the
            // rooms are drawn (again), which they show once there.
            Group {
                if layout == .grid {
                    RoomGrid(model: model, world: world).padding(.horizontal)
                } else if let map = model.map(world) {
                    WorldMapView(model: model, world: world, map: map, zoom: zoom, width: width, follow: follow)
                } else {
                    loading("Laying out the map…")
                }
            }
            .task(id: "\(model.roomsKey ?? world.id)#\(layout.rawValue)") {
                await model.prepareRooms(world: world, withMap: layout == .map)
            }
        } controls: {
            if !model.thumbnailsReady {
                ProgressView()
                    .controlSize(.small)
                    .help("Drawing the rooms…")
            }
            if layout == .map {
                Slider(value: $zoom, in: 0.35 ... 1) { Text("Zoom") }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 160)
                    .help("Zoom")
            }
            Picker("Rooms", selection: $layout) {
                ForEach(RoomsLayout.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            .help("Grid: room n at column n % 8, row n / 8. Map: the rooms as they connect.")
        }
    }

    /// In place of the map while `prepareRooms` lays it out.
    private func loading(_ title: String) -> some View {
        ProgressView(title)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }
}

/// All 64 rooms as thumbnails; room n is at column n % 8, row n / 8.
private struct RoomGrid: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
            ForEach(0 ..< World.roomCount, id: \.self) { r in
                RoomCell(model: model, world: world, room: r)
                    .onTapGesture { model.selectedRoom = r }
            }
        }
    }
}

// MARK: wall types

/// A colour the world's rooms draw their walls or floor in (the engine's
/// colour table: 0-7 plain, 8-$13 dithered, $14 not drawn), with those rooms.
private struct WallType: Identifiable {
    let id: Int
    let pattern: [UInt8]
    var walls: [Int] = []
    var floors: [Int] = []

    /// The colours of the used rooms' walls and floors (but code rooms'), in order.
    static func all(in world: World) -> [WallType] {
        var types: [Int: WallType] = [:]
        let base = GameSymbols.address(\.roomWalls)
        for r in 0 ..< World.roomCount where world.codeRooms[r] == nil && world.isRoomUsed(r) {
            let bytes = world.mem[base + r * 30 ..< base + r * 30 + 30]
            if bytes.contains(where: { $0 != 0 }) {
                let c = Int(world.mem[\.roomWallColour, r])
                types[c, default: WallType(id: c, pattern: world.colourPattern(c))].walls.append(r)
            }
            if bytes.contains(where: { $0 != 0xFF }) {
                let c = Int(world.mem[\.roomFloorColour, r])
                types[c, default: WallType(id: c, pattern: world.colourPattern(c))].floors.append(r)
            }
        }
        return types.values.sorted { $0.id < $1.id }
    }

    var drawn: Bool { TileSwatch.drawn(pattern) }

    var rooms: [Int] { Array(Set(walls + floors)).sorted() }
}

/// The tile patterns of the world's walls and floors as it starts, each with
/// the rooms that use it; click one to go to these rooms one after the other.
private struct WallTypesSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let types = WallType.all(in: world)
        DetailSection(.wallTypes, model: model, world: world) {
            LazyVGrid(columns: cells(110), alignment: .leading, spacing: 8) {
                ForEach(types) { type in
                    let rooms = type.rooms
                    VStack(alignment: .leading, spacing: 3) {
                        TileSwatch(pattern: type.pattern, mode: model.mode)
                        Text(hex(type.id)).font(.caption.monospaced())
                        Text(usage(type)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .selected(rooms.contains(model.selectedRoom))
                    .onTapGesture {
                        if let r = next(after: model.selectedRoom, in: rooms) { model.show(room: r) }
                    }
                    .help(help(type))
                }
            }
            .padding(.horizontal)
        }
    }

    private func usage(_ type: WallType) -> String {
        [type.walls.isEmpty ? nil : "walls \(type.walls.count)", type.floors.isEmpty ? nil : "floor \(type.floors.count)"]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func help(_ type: WallType) -> String {
        let pattern = type.pattern.map { String(format: "%02X", $0) }.joined(separator: " ")
        var s = "Colour \(hex(type.id)): pattern \(pattern)" + (type.drawn ? "" : " (not drawn: the tile is left as it is)")
        if !type.walls.isEmpty { s += "\nThe walls of " + type.walls.map(hex).joined(separator: " ") }
        if !type.floors.isEmpty { s += "\nThe floor of " + type.floors.map(hex).joined(separator: " ") }
        return s + "\nClick to go to these rooms one after the other"
    }
}

/// Two by two tiles in a wall type's pattern (a colour's 4 bytes), as the
/// engine draws them (DRAW_ROOM_TILES: pattern[b % 4] on even lines,
/// [(b + 2) % 4] on odd); in the world panel and the current room's colours.
struct TileSwatch: View {
    let pattern: [UInt8]
    let mode: Screen.Style
    /// A tile's size on screen: 28 x 32, the canvas's at 560 wide; half that
    /// is the Apple's pixels at 2x.
    var tile = CGSize(width: 28, height: 32)

    /// The swatches made so far, by pattern and mode: the panels ask every tick.
    private static var made: [String: CGImage] = [:]

    /// Colour $14 ($F0): the tile is left as it is.
    static func drawn(_ pattern: [UInt8]) -> Bool { pattern.first != 0xF0 }

    var body: some View {
        if Self.drawn(pattern), let image = Self.image(pattern, mode: mode) {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .frame(width: tile.width * 2, height: tile.height * 2)
        } else {
            Rectangle()
                .fill(.quaternary)
                .frame(width: tile.width * 2, height: tile.height * 2)
                .overlay {
                    if tile.width >= 28 {
                        Text("not drawn").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "nosign").font(.caption2).foregroundStyle(.secondary)
                    }
                }
        }
    }

    /// The whole screen in the pattern, then two tiles each way from its
    /// middle: the colours as next to other tiles of the pattern.
    private static func image(_ pattern: [UInt8], mode: Screen.Style) -> CGImage? {
        let key = pattern.map { String(format: "%02X", $0) }.joined() + mode.rawValue
        if let image = made[key] { return image }
        var screen = HiresScreen()
        for line in 0 ..< HiresScreen.height {
            for b in 0 ..< HiresScreen.bytesPerLine {
                screen.bytes[line * 40 + b] = pattern[(b + (line & 1 == 1 ? 2 : 0)) % 4]
            }
        }
        // Scale 2: a tile is 28 x 32.
        let image = Screen.image(screen, style: mode)?.cropping(to: CGRect(x: 4 * 28, y: 4 * 32, width: 56, height: 64))
        made[key] = image
        return image
    }
}

// MARK: sprites

/// The world's 64 sprites ($6A00) as it starts, each in the colour of the
/// first object that shows it then (white if none): the colours a wire or
/// a pin takes as it runs don't show here.  Click one to select the objects
/// that show it now, one after the other.
private struct SpritesSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let colours = Dictionary(placedObjects(world).map { ($0.sprite, $0.color) }) { first, _ in first }
        let users = Dictionary(grouping: placedObjects(model.contents(world).world), by: \.sprite)
        DetailSection(.sprites, model: model, world: world) {
            LazyVGrid(columns: cells(44), alignment: .leading, spacing: 8) {
                ForEach(0 ..< 64, id: \.self) { n in
                    let objects = users[n] ?? []
                    VStack(spacing: 2) {
                        if let image = SpriteImage.make(rows: Array(world.sprite(n)), colour: colours[n] ?? 3) {
                            Image(decorative: image, scale: 1)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 28, height: 32)
                                .background(Color(white: 0.15))
                        }
                        Text(hex(n)).font(.caption2.monospaced())
                            .foregroundStyle(objects.isEmpty ? .tertiary : .primary)
                    }
                    .selected(objects.contains { model.selection == .object($0.id) })
                    .onTapGesture { select(objects) }
                    .help(help(n, objects))
                }
            }
            .padding(.horizontal)
        }
    }

    /// The object after the one selected among `objects`, in its room.
    private func select(_ objects: [GameObject]) {
        let current = objects.first { model.selection == .object($0.id) }
        guard let o = next(after: current?.id, in: objects.map(\.id)), let object = objects.first(where: { $0.id == o })
        else { return }
        model.show(room: object.room, item: .object(object.id))
    }

    private func help(_ n: Int, _ objects: [GameObject]) -> String {
        let s = "Sprite \(hex(n)) at " + String(format: "$%04X", GameSymbols.address(\.sprites) + n * 16)
        guard !objects.isEmpty else { return s + ": no object in a room shows it" }
        return s + "\nObjects " + objects.map { "\(hex($0.id)) (room \(hex($0.room)))" }.joined(separator: ", ")
            + "\nClick to select them one after the other"
    }
}

/// The world's texts, by room (not $3F, nowhere).
private func allTexts(_ world: World) -> [RoomText] {
    (0 ..< World.roomCount).filter { $0 != World.nowhere }.flatMap(world.textsInRoom).map(world.text)
}

/// The objects in a room (not $3F, nowhere), by number.
private func placedObjects(_ world: World) -> [GameObject] {
    (0 ..< World.objectCount).map(world.object).filter { $0.room != World.nowhere }
}

// MARK: sounds

/// The world's sound table (WORLD_SOUND), each sound with its number, its
/// name in the map (GameSounds; ? a guess), its parameters and length; ▶
/// plays it as the game does.
private struct SoundsSection: View {
    var model: ViewerModel
    let world: World
    /// Each sound's length in seconds (nil: it could not be played), for `world`.
    @State private var lengths: (world: World.ID, seconds: [Double?])?

    var body: some View {
        let sounds = world.sounds
        DetailSection(.sounds, model: model, world: world) {
            LazyVGrid(columns: cells(280), alignment: .leading, spacing: 4) {
                ForEach(Array((sounds ?? []).enumerated()), id: \.offset) { n, sound in
                    HStack(spacing: 8) {
                        Button("Play", systemImage: "play.fill") { model.play(sound, in: world) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Play it as the game does (also when muted)")
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(n)  " + name(sound)).font(.caption.monospaced())
                            Text(details(sound, seconds: lengths?.world == world.id ? lengths?.seconds[n] : nil))
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal)
            .task(id: world.id) {
                lengths = (world.id, await Self.lengths(world))
            }
        }
    }

    private func name(_ sound: Sound.Parameters) -> String {
        guard let name = GameSounds.name(for: sound) else { return "not in the map" }
        return name + (GameSounds.named.first { $0.name == name }?.sound.guess == true ? " ?" : "")
    }

    private func details(_ sound: Sound.Parameters, seconds: Double?) -> String {
        let s = String(format: "%@ $%02X $%02X $%02X", "\(sound.kind)", sound.length, sound.sweep, sound.pitch)
        return s + (seconds.map { String(format: " · %.0f ms", $0 * 1000) } ?? "")
    }

    /// Plays each sound off the main thread to see how long it takes.
    @concurrent
    private nonisolated static func lengths(_ world: World) async -> [Double?] {
        (world.sounds ?? []).map { p in (try? Sound.play(p, in: world)).map { Double($0.cycles) / Apple2Machine.clock } }
    }
}

// MARK: texts

/// The world's texts by room, with their place and style; click one to go to its room.
private struct TextsSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let live = model.contents(world).world
        let texts = allTexts(live)
        DetailSection(.texts, model: model, world: world) {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(texts) { t in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(String(format: "#%02X  room $%02X at ($%02X,$%02X)", t.id, t.room, t.x, t.y)
                             + (t.style == 2 ? " big, colour \(t.color)" : t.style == 0 ? "" : " style \(t.style)"))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                        Text(t.string.isEmpty ? "(empty)" : t.string).font(.caption.monospaced())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .selected(t.room == model.selectedRoom)
                    .onTapGesture { model.show(room: t.room) }
                }
            }
            .padding(.horizontal)
        }
    }
}

// MARK: objects

/// The objects in the world's rooms, by number; click one to select it in its room.
private struct ObjectsSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let live = model.contents(world).world
        let objects = placedObjects(live)
        let held = Int(live.mem[\.heldObject])
        DetailSection(.objects, model: model, world: world) {
            LazyVGrid(columns: cells(180), alignment: .leading, spacing: 4) {
                ForEach(objects) { o in
                    ObjectCell(world: live, object: o, note: o.id == held ? "held" : nil)
                        .selected(model.selection == .object(o.id))
                        .onTapGesture { model.show(room: o.room, item: .object(o.id)) }
                }
            }
            .padding(.horizontal)
        }
    }
}

/// An object: its sprite in its colour, number, sprite, room and place.
private struct ObjectCell: View {
    let world: World
    let object: GameObject
    var note: String?

    var body: some View {
        let o = object
        HStack(spacing: 6) {
            if let image = SpriteImage.make(rows: Array(world.sprite(o.sprite)), colour: o.color) {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 21, height: 24)
                    .background(Color(white: 0.15))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: "$%02X  sprite $%02X", o.id, o.sprite) + (note.map { " · \($0)" } ?? ""))
                    .font(.caption.monospaced())
                Text(String(format: "room $%02X at ($%02X,$%02X)", o.room, o.x, o.y))
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(String(format: "Object $%02X: sprite $%02X colour %d flags $%02X", o.id, o.sprite, o.color, o.flags)
              + (o.link == World.noObject ? "" : String(format: ", follows $%02X", o.link)))
    }
}

// MARK: robots

/// The world's robots (`Robot`; 3, 4 in the levels): click one to select its
/// body, Go Inside to go to its interior.
private struct RobotsSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let live = model.contents(world).world
        let robots = Array(live.robots)
        DetailSection(.robots, model: model, world: world) {
            LazyVGrid(columns: cells(260), alignment: .leading, spacing: 4) {
                ForEach(robots, id: \.self) { robot in
                    let body = live.object(Int(robot.body)), interior = Int(robot.interiorRoom)
                    HStack(spacing: 8) {
                        ObjectCell(world: live, object: body, note: robot.description)
                            .selected(model.selection == .object(body.id))
                            .onTapGesture {
                                if body.room != World.nowhere { model.show(room: body.room, item: .object(body.id)) }
                            }
                        Button("Go Inside") { model.show(room: interior) }
                            .controlSize(.small)
                            .help("Go to its interior, \(roomTitle(interior))")
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}

// MARK: chips

/// The world's 8 chips (`ChipSlot`) as the game has them now, and in the
/// Innovation Lab the prototype as a burn of it would make it now
/// (`ChipSlot.prototype`): each with its pins as on the chip (1-4 left,
/// 8-5 right, lit while on), its program's parts and where its object is.
/// Click one to see inside it in place of the room (`ChipView`), again to
/// go back to the room.  Wipe empties the one chosen last.
private struct ChipsSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let live = model.contents(world).world
        DetailSection(.chips, model: model, world: world) {
            if let chips = ChipSlot.all(in: live) {
                LazyVGrid(columns: cells(230), alignment: .leading, spacing: 4) {
                    ForEach(chips + [ChipSlot.prototype(in: live)].compactMap { $0 }) { chip in
                        ChipCell(chip: chip, object: live.object(chip.object))
                            .selected(model.selectedChip == chip.id)
                            .onTapGesture { model.selectedChip = model.selectedChip == chip.id ? nil : chip.id }
                            .help(help(chip))
                    }
                }
                .padding(.horizontal)
            } else {
                Text(Self.unmapped(world).capitalized(with: nil))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            }
        } controls: {
            Button(wipeTitle, systemImage: "eraser") { model.wipeChip() }
                .buttonStyle(.borderless)
                .disabled(!model.canWipeChip(world))
                .help("In the Innovation Lab, by the lab's own code, the chip chosen last: a chip burnt empty "
                      + "(its wires stay); the prototype's wires cut and its gates, flip-flops and nodes "
                      + "put back in the toolbox, other objects in it staying")
        }
    }

    /// "Wipe Chip 3", "Wipe Prototype": the chip chosen last.
    private var wipeTitle: String {
        switch model.lastSelectedChip {
        case nil: "Wipe Chip"
        case ChipSlot.prototypeID: "Wipe Prototype"
        case let chip?: "Wipe Chip \(chip + 1)"
        }
    }

    /// Why a world shows no chips.
    static func unmapped(_ world: World) -> String {
        switch world.engine {
        case .kit, .preview: "none in this engine"
        default: "mapped in v2.0 only so far"
        }
    }

    private func help(_ chip: ChipSlot) -> String {
        var s = chip.isPrototype ? "The prototype: what a burn of it would make now (the burner's own compile, "
            + "parts that lead to no output pin left out)"
            : "Chip \(chip.number): its program at " + String(format: "$%04X", chip.address)
            + (chip.address < 0xE000 ? " (language card bank 1)" : "")
        if let p = chip.program { s += ", \(p.length) bytes" }
        if let e = chip.error { s += chip.isPrototype ? "; \(e)" : "; unreadable: \(e)" }
        let pins = chip.directionText
        if !pins.isEmpty { s += "\nPins " + pins }
        return s + "\nClick to see inside it in place of the room"
    }
}

/// A chip: its pins as a DIP package, its number and address, its parts,
/// where its object is.
private struct ChipCell: View {
    let chip: ChipSlot
    let object: GameObject

    var body: some View {
        HStack(spacing: 8) {
            ChipPackage(chip: chip).frame(width: 34, height: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(chip.isPrototype ? "Prototype  burnt now" : "Chip \(chip.number)  " + String(format: "$%04X", chip.address))
                    .font(.caption.monospaced())
                Text(parts).font(.caption2.monospaced()).foregroundStyle(chip.isEmpty ? .tertiary : .secondary)
                Text(object.room == World.nowhere ? "object \(hex(object.id)) nowhere"
                     : "object \(hex(object.id)) in room \(hex(object.room))")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var parts: String {
        if let e = chip.error { return chip.isPrototype ? "\(e)" : "unreadable: \(e)" }
        guard let p = chip.program, !p.isEmpty else { return "empty" }
        return p.census.map { $0.count == 1 ? $0.kind.rawValue : "\($0.count) \($0.kind.rawValue)" }.joined(separator: " · ")
            + " · \(p.length) bytes"
    }
}

// MARK: wires

/// The wires of the objects in the world's rooms, hot or off; click one to
/// select it in its room.
private struct WiresSection: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        let live = model.contents(world).world
        let wires = placedObjects(live).compactMap { o in live.wire(o.id).map { (object: o, wire: $0) } }
        DetailSection(.wires, model: model, world: world) {
            LazyVGrid(columns: cells(200), alignment: .leading, spacing: 4) {
                ForEach(wires, id: \.object.id) { o, w in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(w.hot ? Color.orange : Color.secondary.opacity(0.4))
                            .frame(width: 8, height: 8)
                        Text(String(format: "$%02X → $%02X  %@  room $%02X", o.id, w.to, w.hot ? "hot" : "off", o.room))
                            .font(.caption.monospaced())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .selected(model.selection == .wire(o.id))
                    .onTapGesture { model.show(room: o.room, item: .wire(o.id)) }
                    .help(String(format: "From ($%02X,$%02X) to ($%02X,$%02X)", w.ax, w.ay, w.bx, w.by))
                }
            }
            .padding(.horizontal)
        }
    }
}
