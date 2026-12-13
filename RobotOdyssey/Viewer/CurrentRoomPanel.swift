import Apple2Kit
import SwiftUI

/// What can be chosen in the sidebar: a world, or a list the details below
/// the canvas show.
enum SidebarItem: Hashable {
    case world(World.ID)
    case detail(DetailPane)
}

/// The sidebar, one list: the selected room's properties with its contents
/// as lines, the running game (tick, what is under the pointer or the keys,
/// how the room is drawn), the selected world's contents as lines, the
/// disks' worlds, and the native routines.  A line (the room's objects,
/// the world's rooms, sprites…) shows its list below the canvas
/// (`WorldPanel`), as the loop last drew the room (`ViewerModel.contents`).
struct Sidebar: View {
    @Bindable var model: ViewerModel
  
    var body: some View {
        List(selection: selection) {
            if let world = model.selectedWorld {
                currentRoom(world)
                game(world)
            }
            if let world = model.selectedWorld {
                Section("World · " + world.name) {
                    ForEach(DetailPane.world) { detailLine($0, world) }
                }
            }
            ForEach(model.groups) { group in
                Section(group.title) {
                    ForEach(group.worlds) { world in
                        worldLine(world)
                    }
                }
                #if os(macOS)
                .contextMenu {
                    if let disk = group.storageDisk {
                        Button("Show \(disk) in Finder") { StorageDisks.show(disk) }
                    }
                }
                #endif
            }
            if !model.messages.isEmpty {
                Section("Notes") {
                    ForEach(model.messages, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                }
            }
            if !model.disks.isEmpty {
                Button("Close All Disks", role: .destructive) { model.closeAll() }
            }
            if let world = model.selectedWorld {
                // The Preview has no natives: nothing on its layers (`Native.all`).
                if world.engine != .preview { Section("Layers") { layers } }
                Section("Native routines") { natives(world) }
            }
        }
    }

    /// The selected world and the details shown are selected; choosing a
    /// world or a line selects it, leaving the other (the details close with
    /// their ✕ or View ▸ Details).
    private var selection: Binding<Set<SidebarItem>> {
        Binding {
            var items = Set<SidebarItem>()
            if let id = model.selectedWorldID { items.insert(.world(id)) }
            if model.showDetails { items.insert(.detail(model.detail)) }
            return items
        } set: { items in
            for item in items {
                switch item {
                case .world(let id): if id != model.selectedWorldID { model.selectedWorldID = id }
                case .detail(let pane): if !model.showDetails || pane != model.detail { model.showDetail(pane) }
                }
            }
        }
    }

    /// A world as a line; a game's marked: the world Play is in, one per version.
    private func worldLine(_ world: World) -> some View {
        HStack {
            Label(world.name, systemImage: world.kind.systemImage)
            if model.isGameWorld(world.id) {
                Spacer()
                Image(systemName: "gamecontroller")
                    .foregroundStyle(.secondary)
                    .help("The version's game: Play is in this world. Its other worlds chosen here are only shown; "
                          + "the game goes on as it was left when this one is chosen again")
            }
        }
        .tag(SidebarItem.world(world.id))
    }

    /// A list as a line: its name and how many there are; it shows the list below the canvas.
    private func detailLine(_ pane: DetailPane, _ world: World) -> some View {
        LabeledContent(pane.title) {
            Text(WorldPanel.summary(pane, model: model, world: world)).monospacedDigit()
        }
        .tag(SidebarItem.detail(pane))
        .help(WorldPanel.help(pane) ?? "Show the \(pane.title.lowercased()) below the game")
    }

    /// The selected room's properties, then its contents as lines.
    private func currentRoom(_ world: World) -> some View {
        let live = model.contents(world).world
        let room = live.room(model.selectedRoom)
        return Section("Current Room · " + roomTitle(room.id)) {
            if let code = world.codeRooms[room.id] {
                let walls = GameSymbols.address(\.roomWalls) + room.id * 30
                row("Walls", String(format: "6502 code $%04X–$%04X", walls, walls + 29))
                row("Routine", String(format: "$%04X, called from $%04X", code.entry, code.caller))
            }
            colourRow(world, "Floor colour", room.floorColor)
            colourRow(world, "Wall colour", room.wallColor)
            row("Exits ↑ ↓ ← →", [room.up, room.down, room.left, room.right]
                .map { $0 == room.id ? "–" : hex($0) }.joined(separator: " "))
            firstObjectRow(live, room.firstObject)
            if let robot = live.robots.first(where: { Int($0.interiorRoom) == room.id }) {
                row("Inside robot", "\(robot) (object \(hex(Int(robot.body))))")
            }
            if let sound = model.lastSound {
                lastSoundRow(world, sound, room: room.id)
            }
            ForEach(DetailPane.room) { detailLine($0, world) }
        }
    }

    /// The running game: its status, joystick, drive, the pointer and how the room is drawn.
    private func game(_ world: World) -> some View {
        Section("Game") {
            if !model.loopStatus.isEmpty {
                Text(model.loopStatus).monospacedDigit()
            }
            if let controller = model.controllerName {
                LabeledContent("Joystick", value: controller)
                    .help("The game controller is the Apple's joystick with Play: the left stick or the d-pad, "
                          + "A or X button 0, B or Y button 1. The further the stick is pushed, the faster the player moves")
            }
            if !model.driveChoices.isEmpty {
                Picker("Drive", selection: Binding<Int?> { model.driveDisk } set: { if let d = $0 { model.insert(d) } }) {
                    ForEach(model.driveChoices, id: \.index) { (choice: (index: Int, name: String)) in
                        Text(choice.name).tag(Int?.some(choice.index))
                    }
                }
                .help("The disk in the Apple's drive. Where the loader waits for a disk it takes the one asked for; "
                      + "insert another for a prompt that takes any (chips from a storage disk)")
            }
            PointerReadout(model: model, world: world)
            Text(model.renderNote(world: world, room: model.selectedRoom))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label) { Text(value).monospaced() }
    }

    /// A floor or wall colour with its tiles, as the world panel's wall types show them.
    private func colourRow(_ world: World, _ label: String, _ colour: Int) -> some View {
        let pattern = world.colourPattern(colour)
        return LabeledContent(label) {
            HStack(spacing: 8) {
                Text(hex(colour)).monospaced()
                TileSwatch(pattern: pattern, mode: model.mode, tile: CGSize(width: 14, height: 16))
            }
        }
        .help("Pattern " + pattern.map { String(format: "%02X", $0) }.joined(separator: " ")
              + (TileSwatch.drawn(pattern) ? "" : " (not drawn: the tile is left as it is)"))
    }

    /// The last sound the game played: its number in the world's sound table
    /// (none: a pitch the world's code computed), its name in the map (? a
    /// guess), its parameters and the room it was heard in if not this one;
    /// ▶ plays it again, so it can be told and named.
    private func lastSoundRow(_ world: World, _ sound: (name: String?, parameters: Sound.Parameters?, room: Int), room: Int) -> some View {
        let number = sound.parameters.flatMap { world.sounds?.firstIndex(of: $0) }
        let guess = sound.name.map { n in GameSounds.named.first { $0.name == n }?.sound.guess == true } ?? false
        let name = sound.name.map { $0 + (guess ? " ?" : "") } ?? "not in the map"
        return LabeledContent("Last sound") {
            HStack(spacing: 8) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text((number.map { "\($0)  " } ?? "") + name).monospaced()
                    if let p = sound.parameters {
                        Text(String(format: "%@ $%02X $%02X $%02X", "\(p.kind)", p.length, p.sweep, p.pitch)
                             + (sound.room == room ? "" : " · room \(hex(sound.room))"))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                if let p = sound.parameters {
                    Button("Play", systemImage: "play.fill") { model.play(p, in: world) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Play it again as the game does (also when muted)")
                }
            }
        }
        .help("The last sound the game played, heard in the player's room: its number in the world's sound table, "
              + "its name in GameSounds (? a guess), kind, length, sweep and pitch")
    }

    /// The first object of the room's list, with its sprite in its colour.
    private func firstObjectRow(_ live: World, _ first: Int) -> some View {
        LabeledContent("First object") {
            HStack(spacing: 8) {
                Text(first == World.noObject ? "none" : hex(first)).monospaced()
                if first != World.noObject {
                    let o = live.object(first)
                    if let image = SpriteImage.make(rows: Array(live.sprite(o.sprite)), colour: o.color) {
                        Image(decorative: image, scale: 1)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 21, height: 24)
                            .background(Color(white: 0.15))
                    }
                }
            }
        }
    }

    /// The canvas's layers (`PageLayers.all`), each with an eye button: hidden, the canvas
    /// leaves it out (`ViewerModel.hiddenLayers`).
    private var layers: some View {
        ForEach(PageLayers.all, id: \.layer) { layer, name in
            let shown = !model.hiddenLayers.contains(layer)
            HStack {
                Button {
                    if shown { model.hiddenLayers.insert(layer) } else { model.hiddenLayers.remove(layer) }
                } label: {
                    Image(systemName: shown ? "eye" : "eye.slash")
                        .frame(width: 20)
                        .foregroundStyle(shown ? .primary : .secondary)
                }
                .buttonStyle(.borderless)
                .help(shown ? "Hide layer \(layer) on the canvas" : "Show layer \(layer) on the canvas")
                Text("\(layer)").monospacedDigit().foregroundStyle(.secondary)
                Text(name)
                Spacer()
                Text(PageLayers.contents(layer)).foregroundStyle(.secondary)
            }
            .font(.caption)
        }
    }

    /// The native routines with their entry points, each with a switch: under
    /// *Engine* the engine's (`Native.all`, as the loader's code check chose
    /// them; *All* switches them all), each with the layer it draws on, and
    /// those whose code differs (left out); under *Loader* the loader's.
    @ViewBuilder
    private func natives(_ world: World) -> some View {
        let natives = model.natives(world: world)
        let on = natives.count { !model.nativesOff.contains($0.native.name) }
        let summary = world.codeCheck.map { (on == natives.count ? "\(on)" : "\(on) of \(natives.count) on") + " · \($0.variant)" }
            ?? "none: unknown version"
        let differing = world.codeCheck?.differing ?? []
        LabeledContent("On · version") { Text(summary).monospacedDigit() }
        Group {
            if !natives.isEmpty || !differing.isEmpty {
                Text("Engine").font(.caption).foregroundStyle(.secondary)
            }
            if !natives.isEmpty {
                Toggle("All", sources: natives.map { isOn($0.native.name) }, isOn: \.self)
                    .help("Off: the engine draws on the page, the Apple's pixels")
            }
            ForEach(natives, id: \.native.name) { n in
                nativeSwitch(n.native.name, n.native.entries.map { String(format: "$%04X", $0) }.joined(separator: " "),
                             layer: n.native.layer)
            }
            ForEach(differing, id: \.self) { name in
                LabeledContent(name) { Text("code differs: 6502") }
                    .font(.caption.monospaced())
                    .foregroundStyle(.orange)
                    .help("Its code differs from the version's: it draws on the page")
            }
            // The burner's (v2.0's Innovation Lab), with the app's reverse burning.
            if world.codeCheck?.variant == ReverseBurn.variant, ReverseBurn.isInnovationLab(world.mem) {
                Text("Innovation Lab").font(.caption).foregroundStyle(.secondary)
                nativeSwitch(ReverseBurn.name, String(format: "$%04X", ReverseBurn.entry),
                             help: "The burner's button, also allowing a reverse burn: a chip with a program in the socket "
                                 + "and an empty prototype build the chip's circuit in the prototype, which then flashes. "
                                 + "Off: the 6502 code, the burner burns as in the original game")
                nativeSwitch(ReverseBurn.flashName, String(format: "$%04X", ReverseBurn.flashEntry),
                             help: "The burn's flashes in Swift: the chip in the socket, after a reverse burn the prototype's body. "
                                 + "Off: the 6502 code (after a reverse burn only the prototype's pin 1 flashes)")
            }
            Text("Loader").font(.caption).foregroundStyle(.secondary)
            // v2.0's loader has its own addresses, and no menu natives.
            let v20 = world.version == .v2_0
            nativeSwitch(Loader.skipIntro, String(format: "$%04X", v20 ? Loader20Symbols.address(\.playIntro) : LoaderSymbols.address(\.playIntro)),
                         help: "Skips Robotropolis' intro. Off: it plays (about 25 s)")
            // Its letters go among the texts (its cells black in memory).
            nativeSwitch(Loader.charOutName, String(format: "$%04X", v20 ? Loader.charOutEntry20 : Loader.charOutEntry), layer: PageLayers.textLayer)
            if !v20 {
                ForEach(Loader.menuNatives, id: \.name) { native in
                    nativeSwitch(native.name, String(format: "$%04X", native.entry),
                                 help: "Draws the menu and the intro in Swift, at once. Off: the 6502 code draws")
                }
            }
        }
    }

    /// A native's switch: its name, the layer it draws on (none: the page,
    /// layer 0), and its entry point; `help` for one that draws on the page.
    private func nativeSwitch(_ name: String, _ entry: String, layer: UInt8 = 0, help: String = "") -> some View {
        let layerName = PageLayers.all.first { $0.layer == layer }?.name ?? "\(layer)"
        return Toggle(isOn: isOn(name)) {
            HStack(spacing: 4) {
                Text(name)
                if layer != 0 {
                    Image(systemName: "square.3.layers.3d.top.filled").foregroundStyle(.secondary)
                    Text("\(layer)").foregroundStyle(.secondary)
                }
                Spacer()
                Text(entry).foregroundStyle(.secondary)
            }
        }
        .font(.caption.monospaced())
        .help(layer == 0 ? help : "Draws on layer \(layer), \(layerName). Off: on the page, the Apple's pixels")
    }

    /// On: the native runs in place of the original code (`ViewerModel.nativesOff`).
    private func isOn(_ name: String) -> Binding<Bool> {
        Binding { !model.nativesOff.contains(name) } set: { on in
            if on { model.nativesOff.remove(name) } else { model.nativesOff.insert(name) }
        }
    }
}

/// What is under the pointer on the canvas: the place, the tile and the
/// sprite or wire there; else the keys.  A view of its own, so that moving
/// the pointer redraws only this line.
private struct PointerReadout: View {
    var model: ViewerModel
    let world: World

    var body: some View {
        Text(text(model.contents(world)))
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .lineLimit(4, reservesSpace: true)
    }

    private func text(_ contents: RoomContents) -> String {
        // The pointer is hidden while the mouse is the game's: no place under it.
        if model.playing && model.mouseTaken {
            return "Playing with the mouse: it moves, a click picks up, drops\nkeys still work · ⌘ gives the mouse back"
        }
        guard let p = model.pointer, (0 ..< 140).contains(p.x), (0 ..< 192).contains(p.y) else {
            if model.playing {
                return "Playing: I J K M move (↑ ↓ too), Ctrl or Shift slowly\n⌘ mouse on/off · space picks up, drops · ? hints · Esc quits"
            }
            return "Hover for coordinates · Option-click selects a sprite or wire\narrow keys follow exits · space pauses"
        }
        let (x, y) = (p.x, p.y)
        var s = String(format: "x=$%02X y=$%02X · tile column %d row %d", x, y, x * 2 / 14, (191 - y) / 16)
        if let sprite = contents.sprite(atX: x, y: y) {
            let name = sprite.spriteName(in: contents.world)
            if case .object(let o) = sprite.id {
                s += String(format: "\nobject $%02X: %@ at ($%02X,$%02X)", o, name, sprite.x, sprite.y)
            } else {
                s += String(format: "\n%@ at ($%02X,$%02X) by %@", name, sprite.x, sprite.y, sprite.drawnBy(in: contents.world) ?? "?")
            }
        } else if let w = contents.wire(atX: x, y: y) {
            s += String(format: "\nwire $%02X → $%02X %@", w.object, w.wire.to, w.wire.hot ? "hot" : "off")
        }
        return s
    }
}

/// A wire: its object, the object at the other end, hot (orange) or off, and its ends.
struct WireRow: View {
    let wire: RoomWire

    var body: some View {
        let w = wire.wire
        HStack(spacing: 6) {
            Circle()
                .fill(w.hot ? Color.orange : Color.secondary.opacity(0.4))
                .frame(width: 8, height: 8)
            Text(String(format: "$%02X → $%02X  %@  ($%02X,$%02X)–($%02X,$%02X)",
                        wire.object, w.to, w.hot ? "hot" : "off", w.ax, w.ay, w.bx, w.by))
                .font(.caption.monospaced())
        }
        .help(w.hot ? "Hot: carries a signal (orange, colour 5)" : "Off: colour \(w.colour)")
    }
}

/// A sprite as drawn: an object with its number, sprite, colour, place, flags,
/// link and whether the player holds it, or another sprite with the routine
/// that drew it.
struct SpriteRow: View {
    let world: World
    let sprite: RoomSprite
    /// The sprites drawn were recorded: an object without a draw was not on the page.
    let drawn: Bool
    /// The room of an object not in the one shown.
    var room: Int?

    var body: some View {
        HStack(spacing: 8) {
            if let img = SpriteImage.make(rows: sprite.rows(in: world), colour: sprite.colour) {
                Image(decorative: img, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 21, height: 24)
                    .background(Color(white: 0.15))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.monospaced())
                Text(details).font(.caption2.monospaced()).foregroundStyle(.secondary)
            }
        }
    }

    private var title: String {
        let name = sprite.spriteName(in: world)
        if let object = sprite.object {
            return String(format: "$%02X  %@  colour %d", object.id, name, object.color)
        }
        guard let d = sprite.drawn else { return name }
        return name + (d.colour.map { "  colour \($0)" } ?? String(format: "  patterns $%02X $%02X", d.patterns.even, d.patterns.odd))
    }

    private var details: String {
        var s = (room.map { "room \(hex($0)) " } ?? "") + String(format: "at ($%02X,$%02X)", sprite.x, sprite.y)
        guard let object = sprite.object else {
            return s + " · " + (sprite.drawnBy(in: world) ?? "?")
        }
        s += String(format: " flags $%02X", object.flags)
        if object.link != World.noObject {
            s += String(format: " · follows $%02X %+d,%+d", object.link, Int8(truncatingIfNeeded: object.dx),
                        Int8(truncatingIfNeeded: object.dy))
        }
        if object.id == Int(world.mem[\.heldObject]) { s += " · held" }
        if drawn && sprite.drawn == nil { s += " · not drawn" }
        return s
    }
}

/// A sprite as a tiny image, in the flat colour closest to the engine's colour.
enum SpriteImage {
    /// Approximate RGB of the engine's colours 0-7 (black, green, purple, white, black, orange, blue, white).
    private static let colours: [(UInt8, UInt8, UInt8)] = [(90, 90, 90), (20, 245, 60), (255, 68, 253), (255, 255, 255),
                                                          (90, 90, 90), (255, 106, 60), (20, 207, 253), (255, 255, 255)]

    /// The images made so far, by rows and colour: the panels ask every tick.
    private static var made: [[UInt8]: CGImage] = [:]

    /// 16 rows, row 0 at the bottom; other colours than 0-7 (patterns) light grey.
    static func make(rows: [UInt8], colour: Int?) -> CGImage? {
        let key = rows + [UInt8(colour.map { min($0, 8) } ?? 8)]
        if let image = made[key] { return image }
        if made.count > 4096 { made = [:] }
        let image = draw(rows: rows, colour: colour)
        made[key] = image
        return image
    }

    private static func draw(rows: [UInt8], colour: Int?) -> CGImage? {
        let c = colour.flatMap { $0 < 8 ? colours[$0] : nil } ?? (200, 200, 200)
        var rgba = [UInt8](repeating: 0, count: 14 * 16 * 4)
        for (r, bits) in rows.enumerated() {
            let line = 15 - r                                  // row 0 is the bottom
            for i in 0 ..< 7 where bits & (0x40 >> i) != 0 {
                for dx in 0 ..< 2 {
                    let o = (line * 14 + i * 2 + dx) * 4
                    rgba[o] = c.0
                    rgba[o + 1] = c.1
                    rgba[o + 2] = c.2
                    rgba[o + 3] = 255
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(width: 14, height: 16, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 14 * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
