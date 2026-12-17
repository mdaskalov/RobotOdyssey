import Apple2Kit
import SwiftUI
import UniformTypeIdentifiers
import MOS6502

struct WorldGroup: Identifiable {
    let id: String
    /// The storage disk the group's saved games are on (nil: a program disk's worlds).
    var storageDisk: String? { id.hasPrefix("save:") ? String(id.dropFirst(5)) : nil }
    let title: String
    let worlds: [World]
    /// The program disk the worlds run with (saved games: the one they were read with).
    let disks: DiskSet
}

extension WorldKind {
    /// The symbol a world of this kind has in the lists of worlds.
    var systemImage: String {
        switch self {
        case .level: "building.2"
        case .tutorial: "graduationcap"
        case .lab: "flask"
        case .savedGame: "tray.and.arrow.down"
        }
    }
}

@Observable
final class ViewerModel {
    private(set) var disks: [DiskSectors] = []
    private(set) var groups: [WorldGroup] = []
    private(set) var messages: [String] = []

    var selectedWorldID: World.ID? {
        didSet {
            if oldValue != selectedWorldID {
                if !keepingGame {
                    // Chosen in the sidebar: a game stays where it is (`Game.loop`), without
                    // Play, and goes on as it was left once its world is chosen again –
                    // the Preview's too, so Play stays in its world as in the others'.
                    if let key = oldValue.flatMap(game(in:)) { leaveGame(key) }
                    let back = selectedWorldID.flatMap(game(in:)).flatMap { games[$0]?.left }
                    playing = back?.playing ?? false
                    session += 1
                    if let back { selectedRoom = back.room }
                }
                thumbnails.removeAll()
                selection = nil
                selectedChip = nil
                lastSelectedChip = nil
                chipMoves.removeAll()
                if let w = selectedWorld, !w.isRoomUsed(selectedRoom) {
                    selectedRoom = (0 ..< World.roomCount).first { w.isRoomUsed($0) } ?? 0
                }
            }
        }
    }
    var selectedRoom = 0 {
        didSet {
            if oldValue != selectedRoom {
                selection = nil
                showLive()
            }
        }
    }
    /// An object, another sprite drawn or a wire of the selected room (`contents`).
    var selection: RoomItem?
    /// Where the chip view's parts and pins were dragged: by the chip (a
    /// nested one too) whose schematic they are in, by part id or pin byte.
    var chipMoves: [ChipProgram: [Int: CGSize]] = [:]
    /// The chip chosen in the details' Chips (`ChipSlot.id`: 0-7, shown
    /// 1-8, or the Innovation Lab's prototype, `ChipSlot.prototypeID`):
    /// while they are shown, the canvas shows what is inside it
    /// (`shownChip`, `ChipView`).
    var selectedChip: Int? {
        didSet { if let selectedChip { lastSelectedChip = selectedChip } }
    }
    /// The chip chosen last, still when the room is shown again: the one the
    /// Chips pane's Wipe wipes.
    private(set) var lastSelectedChip: Int?
    /// The chip the canvas shows in place of the room, if any.
    var shownChip: Int? { showDetails && detail == .chips ? selectedChip : nil }

    /// The Chips pane's Wipe can be done: the game runs in `world`, the
    /// Innovation Lab, a chip was chosen and isn't empty – the prototype
    /// not empty by `ReverseBurn.prototypeIsEmpty` (a gate, flip-flop or
    /// node in it, or a wire on its inner pins), a chip with parts – and
    /// no wipe waits.
    func canWipeChip(_ world: World) -> Bool {
        guard let chip = lastSelectedChip, let loop, loop.world == world.id, loop.loop.wipeChip == nil else { return false }
        let contents = contents(world)
        let live = contents.world
        guard contents.live, ReverseBurn.isInnovationLab(live.mem) else { return false }
        if chip == ChipSlot.prototypeID { return !ReverseBurn.prototypeIsEmpty(live.mem) }
        return ChipSlot.slot(chip, in: live).map { !$0.isEmpty } ?? false
    }

    /// Wipes the chip chosen last at the burner's next tick, by the lab's
    /// own code (`ReverseBurn`): the prototype's wires cut and its parts
    /// back in the toolbox, a chip burnt empty.
    func wipeChip() {
        loop?.loop.wipeChip = lastSelectedChip
    }

    /// The chips shown of `world` are the running game's (`contents` live,
    /// the loop running there, not the loader): a pin of theirs can be set
    /// (`setChipPin`).
    func runsChips(_ world: World) -> Bool {
        guard let running = loop, running.world == world.id, !running.loop.inLoader else { return false }
        return contents(world).live
    }

    /// Sets chip `chip`'s (0-7) pin byte `index` (stored order: pins 1-4,
    /// then 8-5) on or off in the running game, shown at once
    /// (`GameLoop.setChipByte`).  Meant for an input pin with no wire: one
    /// with a wire gets its value again next tick.
    func setChipPin(_ chip: Int, index: Int, on: Bool, in world: World) {
        guard runsChips(world), let running = loop, (0 ..< ChipSlot.count).contains(chip), (0 ..< 8).contains(index),
              let map = world.symbols as? any ChipSymbols else { return }
        running.loop.setChipByte(chip, index, to: on ? 1 : 0, pages: map.chipPages.address)
        contentsSource = nil                        // the room's contents read again
        showLive()
    }
    /// How the Apple's pixels are coloured (the toolbar's Display), kept.
    var mode = UserDefaults.standard.string(forKey: "displayMode").flatMap(Screen.Style.init(rawValue:)) ?? .color {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: "displayMode")
            thumbnails.removeAll()
            showLive()
        }
    }
    var showEmptyRooms = false
    var showGrid = false
    /// The room's size (View ▸ Zoom): 1…5 times the Apple's 280x192 in
    /// points; 0 (Fit) as large as the canvas's space allows (`RoomCanvas`).
    /// Kept only as chosen (`chooseZoom`, `sizedByHand`): Fit for want of
    /// space (a panel shown, the screen) is not, the next launch has the zoom.
    var zoom = UserDefaults.standard.integer(forKey: "zoom")
    /// With Fit, the room's size as last set by hand (the window resized, the
    /// details' handle, Fit chosen), kept: the next launch sizes the window
    /// for it, the game alone, whatever panels were shown (`WindowSizer`).
    /// Panels shown or hidden leave it as it is.
    var keptRoom: CGSize? {
        get {
            let w = UserDefaults.standard.double(forKey: "roomWidth"), h = UserDefaults.standard.double(forKey: "roomHeight")
            return w > 0 && h > 0 ? CGSize(width: w, height: h) : nil
        }
        set {
            UserDefaults.standard.set(newValue?.width ?? 0, forKey: "roomWidth")
            UserDefaults.standard.set(newValue?.height ?? 0, forKey: "roomHeight")
        }
    }
    /// The canvas's sizes since the last resize by hand are the room's to keep
    /// (`keptRoom`); a panel shown or hidden, a zoom chosen end that.
    @ObservationIgnored private var keepsRoom = false
    /// Counts the times the window is to be sized for the zoom: a zoom chosen
    /// from the menu (`chooseZoom`, the same one again too), or with a zoom a
    /// panel shown or hidden.  On the Mac `WindowSizer` sizes it.
    private(set) var windowSizings = 0
    /// The sizing asked for shows the details: the window grows by
    /// `detailsHeight` for them.  Otherwise it keeps its height with the
    /// details shown, they taking what the room leaves.
    @ObservationIgnored private(set) var growsDetails = false
    /// The space the canvas has in the window (the Mac's `WorldView`).  Too
    /// small for the zoom (the window made smaller) the zoom becomes Fit.
    @ObservationIgnored var canvasSpace = CGSize.zero {
        didSet {
            checkZoom()
            if keepsRoom && !sizingWindow { keepRoom() }
        }
    }
    /// The space of the canvas and the details below it (the Mac's
    /// `WorldView`), for the window's size at a zoom.
    @ObservationIgnored var viewSpace = CGSize.zero
    /// The window is being sized for the zoom (`WindowSizer`): its sizes on
    /// the way leave the zoom as it is.  On the Mac true from the start
    /// until the window is sized at launch (`sizeWindowAtLaunch`): macOS
    /// restoring the window's frame is no resize by hand.
    #if os(macOS)
    @ObservationIgnored var sizingWindow = true
    #else
    @ObservationIgnored var sizingWindow = false
    #endif
    /// The details' height: with Fit as set by their handle; with a zoom the
    /// space the room leaves them, kept for when they are shown again.
    var detailsHeight = UserDefaults.standard.object(forKey: "worldHeight") as? Double ?? 320 {
        didSet { UserDefaults.standard.set(detailsHeight, forKey: "worldHeight") }
    }
    /// The details are never lower (with the line above them, 1 point).
    static let minDetailsHeight = 100.0

    /// The room at `zoom` fits in `space` (Fit always does).
    func zoomFits(_ space: CGSize) -> Bool {
        zoom == 0 || (280 * CGFloat(zoom) <= space.width + 0.5 && 192 * CGFloat(zoom) <= space.height + 0.5)
    }

    /// The zoom Fit if the canvas's space has no room for it.
    func checkZoom() {
        guard !sizingWindow, canvasSpace.width > 0, canvasSpace.height > 0, !zoomFits(canvasSpace) else { return }
        zoom = 0
    }

    /// View ▸ Zoom: `zoom` set and kept, the window sized to it; Fit keeps
    /// the room's size now.
    func chooseZoom(_ zoom: Int) {
        self.zoom = zoom
        UserDefaults.standard.set(zoom, forKey: "zoom")
        keepsRoom = false
        if zoom == 0 { keepRoom() }
        sizeWindow(growingDetails: false)
    }

    /// The window resized by hand, or the details' handle dragged: the zoom
    /// Fit, kept, and the room's size from now on too (`keptRoom`).
    func sizedByHand() {
        zoom = 0
        UserDefaults.standard.set(0, forKey: "zoom")
        keepsRoom = true
        keepRoom()
    }

    /// With Fit, the room's size in the canvas's space now kept (`keptRoom`).
    private func keepRoom() {
        guard zoom == 0, canvasSpace.width > 0, canvasSpace.height > 0 else { return }
        let fit = min(canvasSpace.width / 280, canvasSpace.height / 192)
        keptRoom = CGSize(width: (280 * fit).rounded(), height: (192 * fit).rounded())
    }

    /// At launch, with a zoom kept from before, the window sized for it (the
    /// game alone): the window as macOS restored it or its default size
    /// would not be the room's.  With Fit the window is sized for the room's
    /// kept size (`keptRoom`), or without one keeps its height and takes the
    /// room's width at it (`fitsWindow`): restored as it was with a panel
    /// shown it would be larger than the room.
    func sizeWindowAtLaunch() {
        if zoom == 0 {
            fitsWindow = true
            sizingWindow = true
            windowSizings += 1
        } else {
            sizeWindow(growingDetails: false)
        }
    }
    /// With Fit the window is to take the room's width (`sizeWindowAtLaunch`);
    /// cleared once it has (`WindowSizer`).
    @ObservationIgnored var fitsWindow = false

    /// With a zoom the window sized for it (the panels shown); the canvas's
    /// sizes until then leave the zoom as it is.
    private func sizeWindow(growingDetails: Bool) {
        guard zoom > 0 else { return }
        growsDetails = growingDetails
        sizingWindow = true
        windowSizings += 1
    }

    /// The panels (the Mac's View menu): the sidebar on the left (the current
    /// room, the game, the disks and the world, the native routines, each list
    /// a line), and below the canvas the details of the line chosen in it
    /// (`detail`).  The app starts with none of them, the game alone.
    /// With a zoom the window grows or shrinks for them (`sizeWindow`).
    var showSidebar = false {
        didSet {
            showLive()
            guard showSidebar != oldValue else { return }
            keepsRoom = false
            sizeWindow(growingDetails: false)
        }
    }
    var showDetails = false {
        didSet {
            showLive()
            guard showDetails != oldValue else { return }
            keepsRoom = false
            sizeWindow(growingDetails: showDetails)
        }
    }
    /// What the details below the canvas show, kept.
    var detail = UserDefaults.standard.string(forKey: "detailPane").flatMap(DetailPane.init(rawValue:)) ?? .rooms {
        didSet {
            UserDefaults.standard.set(detail.rawValue, forKey: "detailPane")
            showLive()
        }
    }
    /// Shows `pane` below the canvas.
    func showDetail(_ pane: DetailPane) {
        detail = pane
        showDetails = true
    }
    /// The disk images' file dialog is open (File ▸ Open Disk Images…, the toolbar).
    var choosingDisks = false
    /// Object coordinates under the pointer on the canvas (x 0-139, y 0-191
    /// from the bottom), for the current room's read-out.
    var pointer: RoomPoint?
    /// The current room's other sprites drawn are shown below the canvas:
    /// the selected room's sprites are recorded (`updateContents`).
    var showSprites: Bool { showDetails && detail == .otherSprites }

    /// Pauses the selected world's main loop (`runGame`).
    var paused = false {
        didSet { showLive() }
    }
    /// Play: the keyboard goes to the game and the view follows the player
    /// (set by the toggles through `play`, in the game's world only).
    var playing = false {
        didSet {
            if playing { paused = false } else {
                releaseKeys()
                releaseMouse()
            }
            showLive()
        }
    }
    /// Play as the toolbar and the menu turn it on and off: only in a
    /// game's world (`canPlay`).  The first Play in a version starts its
    /// game, in the selected world (Level 1 of the first version at launch).
    var play: Bool {
        get { playing }
        set {
            guard !newValue || canPlay else { return }
            if newValue, let id = selectedWorldID, game(in: id) == nil, let key = version(of: id) {
                games[key] = Game(world: id, start: id)
                session += 1                        // from the world's start-up state
            }
            playing = newValue
        }
    }
    /// Play is possible: the selected world is its version's game's, or,
    /// with no game in the version yet, a world the game starts in (Level 1,
    /// the tutorials, the lab: the menu's own worlds, not a later level or a
    /// saved game as the disk has them – those are reached in the game,
    /// through its menus).
    var canPlay: Bool {
        guard let world = selectedWorld else { return false }
        if game(in: world.id) != nil { return true }
        guard let key = version(of: world.id), games[key] == nil else { return false }
        return startsGame(world)
    }

    /// A game: where it is, where it started, its main loop.
    private struct Game {
        /// The world the game is in: where it started, then where the loader
        /// took it (the next level, the menu's worlds, a saved game restored).
        var world: World.ID
        /// The world it started in: Restart in the game's world starts it there again.
        let start: World.ID
        /// The game's main loop, also while another world is shown (nil: to start).
        var loop: GameLoop?
        /// The game as it was left for another world: the room shown, Play,
        /// the rooms' thumbnails as last seen.
        /// `settings`: the thumbnails' (`thumbnailSettings`), drawn again
        /// on coming back if they changed since.
        var left: (room: Int, playing: Bool, thumbnails: [Int: RoomPicture], settings: String)?
    }
    /// The games, one per version, by the version's group (`WorldGroup.id`):
    /// each version's disks have a game of their own.  Choosing another
    /// world in the sidebar leaves a game as it is, to go on when its world
    /// is chosen again.
    private var games: [String: Game] = [:]
    /// The selected world changes with the game: the loader took it on, or Restart.
    @ObservationIgnored private var keepingGame = false

    /// The version (its group) of the game in `world`; nil: no game is there.
    private func game(in world: World.ID) -> String? {
        games.first { $0.value.world == world }?.key
    }

    /// `world` is a game's: the sidebar marks it.
    func isGameWorld(_ world: World.ID) -> Bool { game(in: world) != nil }

    /// The version (its group) whose game a game started in `world` is: the
    /// program disk's group of the world.
    private func version(of world: World.ID) -> String? {
        groups.first { $0.storageDisk == nil && $0.worlds.contains { $0.id == world } }?.id
    }

    /// `world` is one of the menu's worlds as the loader starts it: not a
    /// level after the first (its state as the disk has it, not as the
    /// game would arrive there) and not a saved game.
    private func startsGame(_ world: World) -> Bool {
        groups.contains { group in
            guard group.storageDisk == nil else { return false }
            let defs = group.disks.version == .v2_0 ? Catalog20.worlds.map(\.def) : GameCatalog.worlds
            return defs.contains { $0.base == nil && world.id == "\(group.id)/\($0.id)" }
        }
    }

    /// `world` is Robotropolis Preview.  Its demo is one sequence through
    /// its rooms, so they're not shown running on their own: without its game the
    /// rooms are drawn as it starts (no loop runs), and its game runs in
    /// Play only (`loopStopped`).  Like any game it stays when another world
    /// is chosen, going on as it was left (Restart starts it again).
    private func isPreview(_ world: World.ID) -> Bool {
        groups.lazy.flatMap(\.worlds).first { $0.id == world }?.engine == .preview
    }

    /// The selected world's loop stands still outside Play: the Preview's (`isPreview`).
    private var loopStopped: Bool {
        !playing && selectedWorldID.map(isPreview) == true
    }

    /// A game's world is left for another: how it was shown, kept for coming back.
    private func leaveGame(_ key: String) {
        var pictures = thumbnails.pictures
        if let live = liveFrame, live.world == games[key]?.world { pictures[live.room] = live.picture }
        games[key]?.left = (selectedRoom, playing, pictures, thumbnailSettings(hidden: hiddenLayers, off: nativesOff))
    }

    /// The games whose world is gone (the disks closed or changed) end.
    private func endGames() {
        games = games.filter { _, game in groups.contains { $0.worlds.contains { $0.id == game.world } } }
    }
    /// In-between frames: what moves glides from one tick's page to the next
    /// (`GameLoop.inBetween`); off, the pages alone, as on the Apple.  Kept, on by default.
    var smooth = UserDefaults.standard.object(forKey: "smooth") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(smooth, forKey: "smooth")
            showLive()
        }
    }
    /// The game's sounds on the Mac's speaker (the game's own Ctrl-S turns them off too).
    var sound = UserDefaults.standard.object(forKey: "sound") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(sound, forKey: "sound")
            if !sound { soundPlayer.stop() }
        }
    }
    /// The speaker's loudness, 0 (silent) to 1 (the full swing of its
    /// clicks), kept; by default half of it, as Apple2Kit's (the full swing is harsh).
    var volume = UserDefaults.standard.object(forKey: "volume") as? Double ?? Apple2.defaultVolume {
        didSet {
            UserDefaults.standard.set(volume, forKey: "volume")
            applyVolume()
        }
    }

    init() {
        applyVolume()
    }

    private func applyVolume() {
        soundPlayer.volume = Float(volume)
        soundPreview.volume = Float(volume)
    }
    /// The native routines switched off, by name, and the loader's intro
    /// skip (`Apple2Machine.switchedOff`): the original 6502 code runs there,
    /// from the running game's next instruction on.  A native that draws on
    /// a layer (`Native.layer`) switched off: from the next page drawn, its
    /// drawing is on the page, the Apple's pixels.
    var nativesOff = Set(UserDefaults.standard.stringArray(forKey: "nativesOff") ?? []) {
        didSet {
            UserDefaults.standard.set(nativesOff.sorted(), forKey: "nativesOff")
            loop?.loop.switchedOff = nativesOff
            guard thumbnailSettings(hidden: hiddenLayers, off: oldValue) != thumbnailSettings(hidden: hiddenLayers, off: nativesOff)
            else { return showLive() }
            liveSource = nil                        // the frame made again
            showLive()
            redrawSeenRooms()
        }
    }
    /// The canvas's layers left out (the sidebar's eye buttons), to see what
    /// each holds; not kept.  From the next page drawn the natives of a
    /// hidden layer but 0 draw nowhere (`Machine.discardedLayers`): the
    /// page keeps what is under them, not the black their masks cleared,
    /// the thumbnails without them too; the game runs as ever.  Till then,
    /// and for layer 0, the frame shown leaves them out
    /// (`PageLayers.screen(_:hiding:)`).
    var hiddenLayers: Set<UInt8> = [] {
        didSet {
            if let loop = loop?.loop { discardLayers(loop) }
            liveSource = nil                        // the frame made again
            showLive()
            redrawSeenRooms()
        }
    }

    /// What the thumbnails depend on besides the world and the mode: the
    /// layers hidden and the engine's natives switched off (not the
    /// loader's, which draw no room), as a key.
    private func thumbnailSettings(hidden: Set<UInt8>, off: Set<String>) -> String {
        let engineOff = off.subtracting(Self.loaderNatives)
        return hidden.sorted().map(String.init).joined(separator: ",") + "#" + engineOff.sorted().joined(separator: ",")
    }

    /// The loader's natives' names (`nativesOff`).
    private static let loaderNatives = Set([Loader.skipIntro, Loader.charOutName] + Loader.menuNatives.map(\.name))

    /// The engine's natives switched off in the selected world: none in the
    /// Preview, which has none (`Native.all`).
    private var engineNativesOff: Set<String> {
        selectedWorldID.map(isPreview) == true ? [] : nativesOff.subtracting(Self.loaderNatives)
    }
    /// `hiddenLayers` in the selected world: none in the Preview, which has
    /// no layers to show (the sidebar leaves them out).
    private var layersHidden: Set<UInt8> {
        selectedWorldID.map(isPreview) == true ? [] : hiddenLayers
    }

    /// The natives of `loop`'s hidden layers but 0 draw nowhere (`hiddenLayers`).
    private func discardLayers(_ loop: GameLoop) {
        loop.discardedLayers = layersHidden.subtracting([0])
    }

    /// Counts the loops started (a world selected, Restart): the canvas's
    /// task runs one (`runGame`), from the world's start-up state, or in the
    /// game's world the game where it was left (`Game.loop`).  The loader
    /// taking the game to another world selects that world, the game going
    /// on (`followLoader`).
    private(set) var session = 0
    /// The loader's screen while it runs (menu, saving...), in place of the
    /// room: the image (the page) and the texts over it (CHAR_OUT's
    /// letters), as `liveFrame`.
    private(set) var loaderFrame: (image: CGImage, natives: NativeDrawing)?
    var loaderImage: CGImage? { loaderFrame?.image }
    /// The disk in the drive: its index on the drive's shelf (`DiskDrive.insertedIndex`).
    private(set) var driveDisk: Int?

    /// The canvas shows the loader's screen.
    var inLoader: Bool { loaderImage != nil }
    /// What the running loop shows of the selected room: the canvas's image
    /// (the page), the texts and the sprites' layer drawn over it (the
    /// natives' texts, their sprites and robots); the thumbnail shows it too.
    private(set) var liveFrame: (world: World.ID, room: Int, picture: RoomPicture)? {
        didSet {
            // A room keeps its last live frame as its thumbnail: the room as last seen.
            // It is drawn again once the player is out of it (`redrawCarriedRooms`).
            if let old = oldValue, old.world == selectedWorldID, old.room != liveFrame?.room {
                thumbnails[old.room] = old.picture
                carriedPages[old.room] = nil
                leftRooms.insert(old.room)
            }
        }
    }
    /// Tick count and speed of the running loop.
    private(set) var loopStatus = ""
    /// The game controller that is the Apple's joystick, by name (nil: none connected).
    private(set) var controllerName: String?
    /// The selected room as the loop last drew it (`updateContents`).
    private var liveContents: RoomContents?

    /// The selected world's rooms as it starts, for the thumbnails: made off
    /// the main thread (`prepareRooms`), `roomsKey` says for what.  Kept
    /// while they are drawn again (other settings), so the rooms views keep
    /// showing them till then.
    private var startThumbnails: (world: World.ID, key: String, pictures: [Int: RoomPicture])?
    /// Each world's map, laid out the first time it is shown and kept until
    /// the disks change: the rooms views take their size from it, whatever
    /// the thumbnails, the zoom, the layers or the natives.
    private var maps: [World.ID: WorldMap] = [:]
    /// The rooms as last seen live, in place of `startThumbnails`: each room
    /// observed on its own, so a room drawn again tick by tick redraws its
    /// cells only, not all the map's and the grid's.
    @ObservationIgnored private let thumbnails = RoomThumbnails()
    /// Render caches; not observed, so filling them while a view draws is fine.
    @ObservationIgnored private var roomImage: (key: String, image: CGImage?)?
    /// Each world after its start-up code ran (nil: it could not run).
    @ObservationIgnored private var gameScreens: [World.ID: GameScreen?] = [:]
    @ObservationIgnored private var loop: (world: World.ID, loop: GameLoop)?
    /// The cycle the running game should be at by the clock (`runGame`); nil while it doesn't run.
    @ObservationIgnored private var clockCycle: UInt64?
    @ObservationIgnored private let soundPlayer = SoundPlayer()
    /// Plays the sounds of the world panel's sound table (`play`).
    @ObservationIgnored private let soundPreview = SoundPlayer()
    /// The last sound the game played: its name in GameSounds (nil: not in
    /// the map), its parameters, to play it again (`play`), and the room it
    /// was heard in: the player's, where PLAY_SOUNDS plays.
    private(set) var lastSound: (name: String?, parameters: Sound.Parameters?, room: Int)?
    /// The worlds the loader started in this game so far (`followLoader`).
    @ObservationIgnored private var worldsLoaded = 0
    /// Storage disks loaded from the app's own copies (`StorageDisks`).
    @ObservationIgnored private var ownCopies: Set<String> = []
    /// The player and what it carries (`World.carried`) as the tick last
    /// looked at started: the rooms they are in, but the player's, are drawn
    /// again every tick, those they leave once more (`redrawCarriedRooms`).
    @ObservationIgnored private var carried: (world: World.ID, tick: Int, objects: [GameObject])?
    /// Source of `liveFrame`: room, display mode, on screen or preview, the
    /// native layers; and the page and layers 3 and 4 shown.
    @ObservationIgnored private var liveSource: (key: String, screen: HiresScreen, texts: [DrawnText], wires: [DrawnWire])?
    /// Source of `liveContents`: room and the draw on screen, or the preview.
    @ObservationIgnored private var contentsSource: String?
    @ObservationIgnored private var renderErrors: [String: String] = [:]
    /// `contents` of a room as the world starts, the last asked for.
    @ObservationIgnored private var startContents: RoomContents?
    /// The frames of the carried rooms' last thumbnails (`redrawCarriedRooms`):
    /// one is made again only when its page, texts or wires changed.
    @ObservationIgnored private var carriedPages: [Int: (bytes: [UInt8], texts: [DrawnText], wires: [DrawnWire])] = [:]
    /// The rooms whose thumbnail is their last live frame, maybe with the
    /// player at the exit: drawn again once it is out (`redrawCarriedRooms`).
    @ObservationIgnored private var leftRooms: Set<Int> = []

    static let diskTypes: [UTType] = [.folder] + DiskImage.fileExtensions.compactMap { UTType(filenameExtension: $0) } + [.data]

    var selectedWorld: World? {
        groups.lazy.flatMap(\.worlds).first { $0.id == selectedWorldID }
    }

    // MARK: loading

    func open(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls): open(urls: urls)
        case .failure(let error): messages = [error.localizedDescription]
        }
    }

    func open(urls: [URL]) {
        load(urls)
        Bookmarks.save(urls)
    }

    func closeAll() {
        disks = []
        groups = []
        startContents = nil
        messages = []
        ownCopies = []
        games = [:]
        selectedWorldID = nil
        Bookmarks.clear()
    }

    /// At launch: the storage disks the game wrote (`StorageDisks`), the disk
    /// images in the app's resources (not tracked in git), then `urls` – by
    /// default the last opened disks.
    func openAtLaunch(_ urls: [URL] = Bookmarks.load()) {
        let own = StorageDisks.folder.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        load([own, Bundle.main.resourceURL].compactMap { $0 } + urls)
    }

    /// Adds the disks in `urls` (files or folders), in order.  The first program
    /// disk side of a version wins: later ones of the same side and version are
    /// ignored; so are storage disks of a name already loaded (the app's copy
    /// of a disk the game wrote stands in for it).
    private func load(_ urls: [URL]) {
        var found: [(disk: DiskSectors, own: Bool)] = []
        var problems: [String] = []
        let own = StorageDisks.folder?.standardizedFileURL
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            for file in diskFiles(at: url) {
                do {
                    let disk = try DiskSectors(name: file.lastPathComponent, data: Data(contentsOf: file))
                    found.append((disk, file.deletingLastPathComponent().standardizedFileURL == own))
                } catch {
                    problems.append(error.localizedDescription)
                }
            }
        }
        var ignored: [String] = []
        for (d, isOwn) in found where !disks.contains(where: { $0.data == d.data }) {
            let role = d.role
            if case .programSide = role, let first = disks.first(where: { $0.role == role }) {
                ignored.append("\(d.name) (\(first.name) loaded first)")
            } else if role == .storage || role == .storage20, disks.contains(where: { $0.role == role && $0.name == d.name }) {
                if !ownCopies.contains(d.name) { ignored.append("\(d.name) (a storage disk of that name loaded first)") }
            } else {
                disks.append(d)
                if isOwn { ownCopies.insert(d.name) }
            }
        }
        if !ignored.isEmpty {
            problems.append("Ignored: " + ignored.joined(separator: ", ") + ".")
        }
        rebuild(extraMessages: problems)
    }

    /// What the loader's code check found: an unknown version runs on the
    /// original code alone, and so do routines whose code isn't the version's.
    private func codeNotes(_ set: DiskSet, _ worlds: [World]) -> [String] {
        guard set.version != nil else {
            return ["\(set.title): version not recognized – the engine runs as original 6502 code only."]
        }
        return worlds.compactMap { w in
            guard let differing = w.codeCheck?.differing, !differing.isEmpty else { return nil }
            return "\(w.name) (v\(set.versionName)): " + differing.joined(separator: ", ")
                + " differ from the original code (modified disk?) – they run as 6502 code."
        }
    }

    private func diskFiles(at url: URL) -> [URL] {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return [url] }
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        return items.filter { DiskImage.fileExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Pair the program disk sides of each version (`load` keeps one side A and
    /// one side B per version), build all worlds, then the saved games.
    private func rebuild(extraMessages: [String]) {
        var notes = extraMessages
        var sets: [String: DiskSet] = [:]
        var storage: [DiskSectors] = []
        var storage20: [DiskSectors] = []
        for d in disks {
            switch d.role {
            case .programSide(let side, let version):
                var set = sets[version?.rawValue ?? "1.x"] ?? DiskSet(version: version)
                switch side {
                case .a: set.sideA = d
                case .b: set.sideB = d
                case .c: set.sideC = d
                }
                sets[set.versionName] = set
            case .storage:
                storage.append(d)
            case .storage20:
                storage20.append(d)
            case .unknown:
                notes.append("\(d.name): not recognized (only Robot Odyssey I v1.0, v1.1 and v2.0 are supported so far).")
            }
        }
        var newGroups: [WorldGroup] = []
        // By version, the newest first (the world selected at launch is its
        // Level 1): 2.0, 1.1, 1.0, then disks of a version not recognized.
        let ordered = sets.sorted { ($0.value.version?.rawValue ?? "") > ($1.value.version?.rawValue ?? "") }
        for (key, set) in ordered {
            let (worlds, errors) = WorldBuilder(disks: set).buildAll(idPrefix: "\(key)/")
            notes += errors
            notes += codeNotes(set, worlds)
            if set.version == .v2_0 {
                if set.sideA == nil { notes.append("\(set.title): side A missing – its loader loads every world.") }
                if set.sideB == nil { notes.append("\(set.title): side B missing – the Preview, the Lab and Chip Design unavailable.") }
                if set.sideC == nil { notes.append("\(set.title): side C missing – the training worlds unavailable.") }
            } else {
                if set.sideA == nil { notes.append("\(set.title): side A missing – Robotropolis levels unavailable.") }
                if set.sideB == nil { notes.append("\(set.title): side B missing – tutorials and lab unavailable.") }
            }
            newGroups.append(WorldGroup(id: key, title: set.title, worlds: worlds, disks: set))
        }
        for (version, disksOfVersion) in [(Version.v1_1, storage), (.v2_0, storage20)] where !disksOfVersion.isEmpty {
            guard let set = savedGamesDisks(ordered.map(\.value), version: version) else {
                notes.append("Open the program disk (v\(version == .v2_0 ? "2.0" : "1.x")) too, to view saved games.")
                continue
            }
            for disk in disksOfVersion {
                let group = savedGames(on: disk, set)
                newGroups.append(group)
                if group.worlds.isEmpty { notes.append("\(disk.name): storage disk without saved games.") }
            }
        }
        gameScreens = [:]
        startThumbnails = nil
        maps = [:]
        renderErrors = [:]
        groups = newGroups
        startContents = nil
        messages = notes
        endGames()
        if selectedWorld == nil {
            selectedWorldID = groups.first?.worlds.first?.id
        }
    }

    /// The program disk the saved games of a storage disk for `version`
    /// (v1.x's or v2.0's format) are read with: both sides if a version has
    /// them (the lab's games need side B), else side A.
    private func savedGamesDisks(_ sets: [DiskSet], version: Version) -> DiskSet? {
        let of = sets.filter { version == .v2_0 ? $0.version == .v2_0 : $0.version?.isV1 ?? true }
        return of.first { $0.sideA != nil && $0.sideB != nil } ?? of.first { $0.sideA != nil }
    }

    private func savedGames(on disk: DiskSectors, _ set: DiskSet) -> WorldGroup {
        WorldGroup(id: "save:\(disk.name)", title: "Saved games – \(disk.name)",
                   worlds: WorldBuilder(disks: set).savedGames(on: disk), disks: set)
    }

    /// The storage disk the drive gets: save.dsk if loaded, else the first
    /// one loaded; nil: the drive makes save.dsk once the game asks for it.
    private func storageDisk(for version: Version?) -> DiskSectors? {
        let storage = disks.filter { $0.role == (version == .v2_0 ? .storage20 : .storage) }
        return storage.first { $0.name.lowercased() == DiskDrive.storageName(for: version) } ?? storage.first
    }

    // MARK: navigation

    func go(_ direction: Room.Direction) {
        guard let w = selectedWorld else { return }
        let target = w.room(selectedRoom).link(direction)
        if target != selectedRoom { selectedRoom = target }
    }

    /// Selects `room`, and in it `item` (an object, a wire).
    func show(room: Int, item: RoomItem? = nil) {
        selectedRoom = room
        selection = item
    }

    // MARK: images

    func image(world: World, room: Int) -> CGImage? {
        if let live = liveImage(world: world, room: room) { return live }
        let key = "\(world.id)#\(room)#\(mode.rawValue)"
        if let cached = roomImage, cached.key == key { return cached.image }
        let image = Screen.image(screen(world: world, room: room), style: mode)
        roomImage = (key, image)
        return image
    }

    /// The room as the running loop shows it, if it is the one on screen;
    /// the loader's screen while it runs.
    func liveImage(world: World, room: Int) -> CGImage? {
        if let loaderImage { return loaderImage }
        guard let live = liveFrame, live.world == world.id, live.room == room else { return nil }
        return live.picture.image
    }

    /// Layers 3 and 4, what the canvas draws over `liveImage` (`NativeLayer`).
    func liveNatives(world: World, room: Int) -> NativeDrawing {
        if let loader = loaderFrame { return loader.natives }
        guard let live = liveFrame, live.world == world.id, live.room == room else { return .empty }
        return live.picture.natives
    }

    /// The room's thumbnail as the running loop shows it: as the canvas does.
    func liveThumbnail(world: World, room: Int) -> RoomPicture? {
        guard let live = liveFrame, live.world == world.id, live.room == room else { return nil }
        return live.picture
    }

    /// The room as last seen, else as the world starts once `prepareRooms`
    /// has drawn it (with other settings while it draws it again).
    func thumbnail(room: Int) -> RoomPicture? {
        thumbnails[room] ?? (startThumbnails?.world == selectedWorldID ? startThumbnails?.pictures[room] : nil)
    }

    /// The selected room as the loop last drew it, else as the world starts.
    func contents(_ world: World) -> RoomContents {
        if let live = liveContents, live.world.id == world.id, live.room == selectedRoom { return live }
        // As the world starts: made once, not at each of the panels' many calls.
        if let start = startContents, start.world.id == world.id, start.room == selectedRoom { return start }
        let start = RoomContents(world: world, room: selectedRoom)
        startContents = start
        return start
    }

    /// The room as the game draws it, else by the engine's room routines (`Self.screen`).
    private func screen(world: World, room: Int) -> HiresScreen {
        let (screen, error) = Self.screen(world: world, room: room, game: gameScreen(world))
        if let error { renderErrors["\(world.id)#\(room)"] = error }
        return screen
    }

    /// The room as `game` draws it, else (code rooms), or if its code fails
    /// (the error), as the engine's room routines alone draw it
    /// (`GameScreen.drawRoomOnly`); blank if they fail too, or without
    /// `game` (no main loop found: its error is the world's).
    private nonisolated static func screen(world: World, room: Int, game: GameScreen?) -> (HiresScreen, error: String?) {
        let (frame, error) = frame(world: world, room: room, game: game)
        return (frame.screen, error)
    }

    /// `screen` with the layers the game's draw left: its texts and wires;
    /// the natives in `off` switched off, those of the layers in
    /// `discarding` drawing nowhere (`GameScreen.render`).
    private nonisolated static func frame(world: World, room: Int, game: GameScreen?,
                                          off: Set<String> = [], discarding: Set<UInt8> = []) -> (PageFrame, error: String?) {
        guard let game else { return (PageFrame(screen: HiresScreen()), nil) }
        var failure: String?
        if world.codeRooms[room] == nil {
            do {
                return (try game.render(room: room, switchedOff: off, discarding: discarding).machine.drawnFrame(), nil)
            } catch {
                failure = error.localizedDescription
            }
        }
        do {
            return (PageFrame(screen: try game.drawRoomOnly(room: room, switchedOff: off)), failure)
        } catch {
            return (PageFrame(screen: HiresScreen()), failure ?? error.localizedDescription)
        }
    }

    private func gameScreen(_ world: World) -> GameScreen? {
        if let cached = gameScreens[world.id] { return cached }
        do {
            let screen = try GameScreen(world: world)
            gameScreens[world.id] = screen
            return screen
        } catch {
            gameScreens[world.id] = .some(nil)
            renderErrors[world.id] = error.localizedDescription
            return nil
        }
    }

    /// The rooms laid out as they connect, once `prepareRooms` has done it:
    /// the same until the disks change.
    func map(_ world: World) -> WorldMap? {
        maps[world.id]
    }

    // MARK: preparing the rooms

    /// What the thumbnails as the world starts depend on: the world, the
    /// mode, the layers hidden and the natives switched off.  The rooms
    /// views' task (`prepareRooms`) runs again when it changes.
    var roomsKey: String? {
        selectedWorldID.map { "\($0)#\(mode.rawValue)#" + thumbnailSettings(hidden: layersHidden, off: engineNativesOff) }
    }

    /// The thumbnails of the selected world as it starts are drawn.
    var thumbnailsReady: Bool {
        startThumbnails != nil && startThumbnails?.key == roomsKey
    }

    /// In two passes, off the main thread: first lays out the world's map
    /// (`withMap`) if it has none yet, which is kept (`maps`); then draws
    /// the selected world's rooms as it starts, for the thumbnails: the
    /// 6502 code draws each room, which takes seconds in a Debug build.
    /// Runs as the rooms views' task; they show the map's rooms as soon as
    /// it is laid out, their pictures once drawn.
    func prepareRooms(world: World, withMap: Bool) async {
        guard world.id == selectedWorldID else { return }
        if withMap, maps[world.id] == nil {
            // Kept even if the task is cancelled meanwhile: the map is the same for any settings.
            let map = await Self.layOut(world)
            if maps[world.id] == nil, groups.contains(where: { $0.worlds.contains { $0.id == world.id } }) {
                maps[world.id] = map
            }
        }
        guard !Task.isCancelled, world.id == selectedWorldID, let key = roomsKey, !thumbnailsReady,
              let prepared = await Self.drawRooms(world, mode: mode, hidden: layersHidden, off: engineNativesOff),
              !Task.isCancelled, key == roomsKey else { return }
        renderErrors.merge(prepared.errors) { $1 }
        startThumbnails = (world.id, key, prepared.pictures)
    }

    /// The rooms laid out as they connect.
    @concurrent
    private nonisolated static func layOut(_ world: World) async -> WorldMap {
        WorldMap(world: world)
    }

    /// Every room's thumbnail but the code rooms', as `frame` draws it and
    /// the canvas shows it (the layers in `hidden` left out, the natives in
    /// `off` switched off); nil when cancelled.
    @concurrent
    private nonisolated static func drawRooms(_ world: World, mode: Screen.Style, hidden: Set<UInt8>, off: Set<String>) async
        -> (pictures: [Int: RoomPicture], errors: [String: String])? {
        var errors: [String: String] = [:]
        var gameScreen: GameScreen?
        do {
            gameScreen = try GameScreen(world: world)
        } catch {
            errors[world.id] = error.localizedDescription
        }
        var pictures: [Int: RoomPicture] = [:]
        for room in 0 ..< World.roomCount where world.codeRooms[room] == nil {
            guard !Task.isCancelled else { return nil }
            let (drawn, error) = frame(world: world, room: room, game: gameScreen, off: off, discarding: hidden.subtracting([0]))
            errors["\(world.id)#\(room)"] = error
            pictures[room] = RoomPicture(drawn, style: mode, hiding: hidden)
        }
        return (pictures, errors)
    }

    /// How the room in the canvas was drawn.
    func renderNote(world: World, room: Int) -> String {
        guard let game = gameScreen(world) else {
            return "The world could not be started (\(renderErrors[world.id] ?? "?")) – not drawn"
        }
        let routines = "the engine's room routines (tiles, texts, objects)"
        if let e = renderErrors["\(world.id)#\(room)"] {
            return "The game's code could not draw this room (\(e)) – drawn by " + routines
        }
        if world.codeRooms[room] != nil { return "Code room – its code drawn as walls by " + routines }
        return String(format: "The world's main loop on the 6502 emulator; its draw phase ($%04X–$%04X) draws this room.",
                      game.phase.start, game.phase.end)
    }

    /// The native routines the game runs in place of the original code
    /// (`CodeCheck`), with their entry points.
    func natives(world: World) -> [(native: Native, entry: UInt16)] {
        gameScreen(world)?.natives ?? []
    }

    // MARK: running the game

    /// Runs the selected world's main loop as in the game, paced by its CPU
    /// cycles at 1.0205 MHz, plays its sounds and shows the selected room;
    /// with a drive for the loader, which takes the game on to other worlds.
    /// Frame by frame of the display: each tick runs as the clock reaches
    /// it, its page on screen at once (`GameLoop.run`), and with `smooth`
    /// the frames in between show what moves on its way.  Runs as the
    /// canvas's task: ends when `session` changes.
    func runGame() async {
        loop = nil
        clockCycle = nil
        releaseMouse()
        liveFrame = nil
        loaderFrame = nil
        worldsLoaded = 0
        liveSource = nil
        liveContents = nil
        contentsSource = nil
        loopStatus = ""
        lastSound = nil
        soundPlayer.stop()
        thumbnails.removeAll()                      // the rooms as the world starts
        carried = nil
        leftRooms = []
        guard let world = selectedWorld else { return }
        let loop: GameLoop
        /// The rooms as last seen are drawn again: the thumbnails' settings changed since.
        var redraw = false
        let key = game(in: world.id)
        if key == nil, world.engine == .preview {
            loopStatus = "Play runs the Preview from its start"
            return
        }
        if let key, let kept = games[key]?.loop {
            // The game goes on as it was left, its rooms as last seen.
            loop = kept
            worldsLoaded = kept.worldsLoaded
            for (room, picture) in games[key]?.left?.thumbnails ?? [:] { thumbnails[room] = picture }
            redraw = games[key]?.left.map { $0.settings != thumbnailSettings(hidden: hiddenLayers, off: nativesOff) } ?? false
            games[key]?.left = nil
        } else {
            guard let game = gameScreen(world) else { return }
            let drive = groups.first { $0.worlds.contains { $0.id == world.id } }.map {
                DiskDrive(program: $0.disks, storage: storageDisk(for: $0.disks.version), others: disks, inserted: DiskDrive.Disk(world.side))
            }
            loop = game.loop(room: viewedRoom(world), drive: drive)
            if let key { games[key]?.loop = loop }
        }
        loop.switchedOff = nativesOff
        self.loop = (world.id, loop)
        discardLayers(loop)
        if redraw { redrawSeenRooms() }
        driveDisk = loop.drive?.insertedIndex
        showLive()
        var last: CFTimeInterval?
        for await time in DisplayFrames.stream() {
            // A frame that comes after Restart (or another world) cancelled this
            // run belongs to the old game: its clock would set the new game's
            // (`clockCycle`), which would then run all the old game's cycles at once.
            guard !Task.isCancelled, self.loop?.loop === loop else { return }
            // At most 0.1 s per frame: a busy main thread slows the game down instead of skipping.
            let elapsed = min(max(time - (last ?? time), 0), 0.1)
            last = time
            readController(loop)
            guard !paused, !loop.halted, !loopStopped else {
                clockCycle = nil
                continue
            }
            let cycles = (clockCycle ?? loop.cycles) + UInt64(elapsed * Apple2Machine.clock)
            clockCycle = cycles
            do {
                try loop.run(until: cycles, finishingTick: true)
            } catch {
                stopGame(error)
                return
            }
            afterRun(loop)
        }
    }

    /// `stepped`: a tick run while paused (`stepTick`), its sound played to its end.
    private func afterRun(_ loop: GameLoop, stepped: Bool = false) {
        if loop.inLoader { releaseMouse() }        // the loader's prompts may want the pointer
        playSounds(loop, stepped: stepped)
        followLoader(loop)
        keepStorage(loop.drive)
        showLive()
    }

    /// The loader started a world (`GameLoop.loadedWorld`): it becomes the
    /// selected world, the game going on in it.
    private func followLoader(_ loop: GameLoop) {
        guard loop.worldsLoaded != worldsLoaded else { return }
        worldsLoaded = loop.worldsLoaded
        guard let def = loop.loadedWorld, let set = loop.drive?.program,
              let world = groups.lazy.flatMap(\.worlds).first(where: { $0.id == "\(set.versionName)/\(def.id)" })
        else { return }
        self.loop = (world.id, loop)
        if let key = games.first(where: { $0.value.loop === loop })?.key { games[key]?.world = world.id }
        keepingGame = true
        selectedWorldID = world.id
        keepingGame = false
        discardLayers(loop)
    }

    /// What the game wrote on the storage disk: kept in the app's folder
    /// (`StorageDisks`) in place of the disk loaded, and its saved games read again.
    private func keepStorage(_ drive: DiskDrive?) {
        guard let drive else { return }
        for disk in drive.takeWritten() { keepStorage(disk, drive.program) }
    }

    private func keepStorage(_ disk: DiskSectors, _ program: DiskSet) {
        do {
            try StorageDisks.keep(disk)
            ownCopies.insert(disk.name)
        } catch {
            messages.append("\(disk.name) could not be kept: \(error.localizedDescription)")
        }
        if let i = disks.firstIndex(where: { ($0.role == .storage || $0.role == .storage20) && $0.name == disk.name }) {
            disks[i] = disk
        } else {
            disks.append(disk)
        }
        let group = savedGames(on: disk, program)
        for w in group.worlds {
            gameScreens[w.id] = nil
            maps[w.id] = nil
        }
        if group.worlds.contains(where: { $0.id == selectedWorldID }) { startThumbnails = nil }
        if let i = groups.firstIndex(where: { $0.id == group.id }) {
            groups[i] = group
            startContents = nil
        } else {
            groups.append(group)
        }
        messages.removeAll { $0 == "\(disk.name): storage disk without saved games." }
    }

    /// The disks the drive can take: all open disks of the running loader's
    /// family (v1.x or v2.0), by shelf index, each with its side and version
    /// (a storage disk not there yet: the one the drive makes when asked).
    var driveChoices: [(index: Int, name: String)] {
        guard let drive = loop?.loop.drive else { return [] }
        var choices: [(index: Int, name: String)] = drive.choices.map { i, item in
            let label = switch item.disk {
            case .sideA: "Side A"
            case .sideB: "Side B"
            case .sideC: "Side C"
            case .storage: "Storage"
            }
            let version = item.disk == .storage ? "" : " v\(item.version?.rawValue ?? "?")"
            return (i, "\(label)\(version) – \(item.name)")
        }
        if !drive.choices.contains(where: { $0.item.disk == .storage }) {
            choices.append((-1, "Storage – new \(DiskDrive.storageName(for: drive.program.version))"))
        }
        return choices
    }

    /// Puts the drive's disk `index` in the drive (-1: a new storage disk),
    /// for the loader's prompts that take any disk: chips from a storage disk.
    func insert(_ index: Int) {
        guard let drive = loop?.loop.drive else { return }
        if index < 0 { drive.insert(.storage) } else { drive.insert(at: index) }
        driveDisk = drive.insertedIndex
    }

    /// What the speaker played since the last call, up to a little behind
    /// the clock (`GameLoop.speakerTime`): one stretch of sound through the
    /// ticks, each click at its cycle as `GameLoop.takeSpeaker` places it,
    /// whenever the frames come.  Stepped while paused there is no clock:
    /// the sound to its end.
    private func playSounds(_ loop: GameLoop, stepped: Bool = false) {
        let (sounds, clicks) = loop.takeSpeaker()
        soundPlayer.play(clicks, upTo: GameLoop.speakerTime(clock: clockCycle ?? loop.cycles), quiet: stepped, muted: !sound)
        if let latest = sounds.last {
            lastSound = (GameSounds.name(for: latest), latest, Int(loop.memory[\.objRoom, 0]))
        }
    }

    /// Plays a sound of `world`'s table, alone, as the game would
    /// (`Sound.play`), also when the game's sounds are muted.
    func play(_ sound: Sound.Parameters, in world: World) {
        guard let played = try? Sound.play(sound, in: world) else { return }
        soundPreview.play(SpeakerRenderer.samples([played]))
    }

    /// Runs the paused main loop to the start of the next tick.
    func stepTick() {
        guard let running = loop, running.world == selectedWorldID else { return }
        do {
            // A tick is about 100,000 instructions; one that runs much longer waits for a key.
            try running.loop.runTick(maxSteps: 2_000_000)
            afterRun(running.loop, stepped: true)
        } catch CPU6502.CPUError.tooManySteps {
            afterRun(running.loop, stepped: true)
            loopStatus = running.loop.inLoader ? "Paused: the loader waits for a key"
                : "Paused in tick \(running.loop.ticks): the game waits for a key"
        } catch {
            stopGame(error)
        }
    }

    /// Restart in a game's world starts a new game where the game started
    /// (`Game.start`): the world it is in now as the disk has it would not
    /// be the game.  Elsewhere the world shown starts again.
    func restartGame() {
        if let key = selectedGame, let start = games[key]?.start {
            games[key] = Game(world: start, start: start)
            keepingGame = true
            selectedWorldID = start
            keepingGame = false
        }
        session += 1
    }

    /// Restart as the toolbar and the menu ask for it: a new game asks first
    /// (`confirmingNewGame`), the game played so far would be lost.
    func requestRestart() {
        if restartsGame { confirmingNewGame = true } else { restartGame() }
    }

    /// The new game's confirmation is shown (`requestRestart`).
    var confirmingNewGame = false

    /// The game in the selected world, by its version (its group).
    private var selectedGame: String? { selectedWorldID.flatMap(game(in:)) }

    /// The world the selected world's game is in now (the selected one), by name.
    var playedWorldName: String? {
        selectedWorld.flatMap { isGameWorld($0.id) ? $0.name : nil }
    }

    /// Restart starts a new game (`restartGame`).
    var restartsGame: Bool { selectedGame != nil }

    /// The world Restart starts a new game in.
    var gameStartName: String? {
        let start = selectedGame.flatMap { games[$0]?.start }
        return groups.lazy.flatMap(\.worlds).first { $0.id == start }?.name
    }

    /// A key down on the Apple's keyboard (Play), `key` the Mac's, until
    /// `release`: the game reads it at its next tick, and the //e repeats
    /// it while it is held (Apple2Kit's `Keyboard`); the Mac's repeats are
    /// dropped.
    func type(_ code: UInt8, key: String, repeated: Bool = false) {
        guard !repeated, let running = loop, running.world == selectedWorldID else { return }
        running.loop.apple.keyDown(code, id: key.hashValue)
    }

    /// A key let go.
    func release(_ key: String) {
        loop?.loop.apple.keyUp(id: key.hashValue)
    }

    /// Every key let go: the game lost the keyboard.
    func releaseKeys() {
        loop?.loop.apple.releaseKeys()
    }

    /// The key of TOOL_KEYS (C, S, R) that takes the tool after the one in
    /// the player's hand (TOOL_MODE): the soldering pen after none, the
    /// remote control after the pen, the player's own look after the remote.
    /// TAKE_TOOL ($BDE1) puts the tool in hand away and takes the other at
    /// once (the key of the tool in hand does nothing).  v2.0 takes no remote
    /// control in hand – R switches it on or off at once –: the pen and the
    /// player's own look in turn.  Nil in the loader.
    var nextToolKey: UInt8? {
        guard let running = loop, running.world == selectedWorldID, !running.loop.inLoader,
              let world = selectedWorld
        else { return nil }
        let toolMode = world.symbols.toolMode.address
        if world.version == .v2_0 {
            return running.loop.memory[toolMode] == 0xFD ? 0xC3 : 0xD3
        }
        switch running.loop.memory[toolMode] {
        case 0x00: return 0xD3                      // S: the soldering pen
        case 0xFD: return 0xD2                      // R: the remote control
        default: return 0xC3                        // C: the player (the cursor)
        }
    }

    // MARK: the mouse

    /// The selected room as the running game draws it, when the canvas shows
    /// that (in Play, or the room the loop runs in).
    private var runningRoom: RoomContents? {
        guard let running = loop, running.world == selectedWorldID, !running.loop.inLoader,
              playing || running.loop.room == selectedRoom,
              let live = liveContents, live.world.id == selectedWorldID, live.room == selectedRoom
        else { return nil }
        return live
    }

    /// The Mac's mouse is the game's (`takeMouse`): the pointer hidden, the
    /// mouse moves the player as the Apple's mouse card would.
    private(set) var mouseTaken = false
    /// The canvas has the keyboard: a press of ⌘ alone takes the mouse.
    @ObservationIgnored var canvasFocused = false
    /// The canvas's frame in the window (SwiftUI's global space), for the
    /// scale of the mouse's motion and where the pointer comes back.
    @ObservationIgnored var canvasFrame: CGRect?
    @ObservationIgnored private let mouseCapture = MouseCapture()
    /// The motion of less than a unit not yet passed on (`moveMouse`).
    @ObservationIgnored private var mouseRest = (x: 0.0, y: 0.0)

    /// The canvas is shown: ⌘ is watched, the mouse can be taken.
    func canvasAppeared() {
        mouseCapture.onMove = { [weak self] in self?.moveMouse(by: $0, $1) }
        mouseCapture.onButton = { [weak self] in self?.loop?.loop.apple.mouseButton(down: $0) }
        mouseCapture.onCommand = { [weak self] in self?.commandPressed() }
        mouseCapture.start()
    }

    func canvasDisappeared() {
        releaseMouse()
        mouseCapture.stop()
    }

    /// The mouse becomes the game's (Play, a world running): a mouse card in
    /// the Apple (`GameLoop.mouse`, `AppleMouse`), the Mac's pointer hidden
    /// and held (`MouseCapture`).  Its motion moves the player – as the
    /// game's own mouse mode does, at most 7 across and 15 up or down a tick,
    /// stopped at walls –, its button is the game's: take, drop, solder, the
    /// remote control.  A press of ⌘ alone takes it and gives it back.
    func takeMouse() {
        guard playing, !mouseTaken, let running = loop, running.world == selectedWorldID, !running.loop.inLoader
        else { return }
        running.loop.mouse = true
        mouseRest = (0, 0)
        mouseTaken = true
        mouseCapture.take()
    }

    /// The mouse is the Mac's again: the card out where the next tick starts,
    /// the pointer back on the player if the canvas shows it.
    func releaseMouse() {
        guard mouseTaken else { return }
        loop?.loop.apple.mouseButton(down: false)
        loop?.loop.mouse = false
        mouseTaken = false
        mouseCapture.give(at: playerOnCanvas())
    }

    /// ⌘ pressed alone: takes the mouse (Play, the canvas has the keyboard) or gives it back.
    private func commandPressed() {
        if mouseTaken {
            releaseMouse()
        } else if canvasFocused {
            takeMouse()
        }
    }

    /// The mouse moved by (dx, dy) points (y down) while the game has it:
    /// on the card at the canvas's scale – a unit of the player's move is 4
    /// image pixels across, 2 up or down –, in whole units (the game halves
    /// the card's counts, `AppleMouse.countsPerUnit`), the rest kept for later.
    private func moveMouse(by dx: CGFloat, _ dy: CGFloat) {
        guard mouseTaken, let running = loop, let frame = canvasFrame, frame.width > 0 else { return }
        let k = frame.width / 560                   // view points per image pixel
        mouseRest.x += dx / k / 4
        mouseRest.y += dy / k / 2
        let units = (x: mouseRest.x.rounded(.towardZero), y: mouseRest.y.rounded(.towardZero))
        mouseRest.x -= units.x
        mouseRest.y -= units.y
        running.loop.apple.moveMouse(dx: Int(units.x) * AppleMouse.countsPerUnit, dy: Int(units.y) * AppleMouse.countsPerUnit)
    }

    /// A finger dragged on the screen (iOS) by (dx, dy) points: the mouse
    /// becomes the game's at the first drag (`takeMouse`), and moves the
    /// player as the Mac's mouse does.
    func dragMouse(by dx: CGFloat, _ dy: CGFloat) {
        if !mouseTaken { takeMouse() }
        moveMouse(by: dx, dy)
    }

    /// A tap on the screen (iOS) while the game has the mouse: its button
    /// pressed and let go – the card keeps the press till the game reads it.
    /// False if the game hasn't the mouse (the card, put in now, starts
    /// afresh and would lose the press).
    func clickMouse() -> Bool {
        guard mouseTaken, let running = loop else { return false }
        running.loop.apple.mouseButton(down: true)
        running.loop.apple.mouseButton(down: false)
        return true
    }

    /// The middle of the player on the canvas, in the window (as `canvasFrame`), if the canvas shows it.
    private func playerOnCanvas() -> CGPoint? {
        guard let frame = canvasFrame, let live = runningRoom else { return nil }
        let player = live.world.object(0)
        guard player.room == selectedRoom else { return nil }
        let k = frame.width / 560
        return CGPoint(x: frame.minX + (CGFloat(player.x * 4) + 14) * k,
                       y: frame.minY + (CGFloat(191 - player.y) - 7.5) * 2 * k)
    }

    /// An Option- or Control-click on the canvas at `point`: selects what is
    /// there (a sprite, else a wire; nothing there, no selection).
    func select(at point: RoomPoint, in world: World) {
        selection = contents(world).item(atX: point.x, y: point.y)
    }

    /// The game controller as the Apple's joystick (Apple2Kit's
    /// `GameControllers`), every display frame: its stick and buttons when
    /// playing, else let go.  Once a controller is connected the joystick
    /// stays plugged in: the game would read one unplugged as pushed right
    /// and down.
    private func readController(_ loop: GameLoop) {
        let name = loop.apple.readGameController(playing: playing && self.loop?.world == selectedWorldID)
        if controllerName != name { controllerName = name }
    }

    /// The room drawings stay (GameScreen); only the loop stops.
    private func stopGame(_ error: Error) {
        releaseMouse()
        loop = nil
        liveFrame = nil
        loopStatus = "Main loop stopped: \(error)"
    }

    /// The room the loop draws: the selected one; when playing, and for code
    /// rooms (which can't be drawn elsewhere), the player's.
    private func viewedRoom(_ world: World) -> Int? {
        !playing && world.codeRooms[selectedRoom] == nil ? selectedRoom : nil
    }

    /// Updates `liveFrame` from the loop: the page on screen once the loop has
    /// drawn the selected room, until then the room drawn from the state at the
    /// start of the tick.  When playing, the selected room follows the room on screen.
    private func showLive() {
        guard let running = loop, let world = selectedWorld, world.id == running.world else { return }
        let loop = running.loop
        loop.room = viewedRoom(world)
        let speed = loop.tickCycles == 0 ? "" : String(format: " · %.1f ticks/s", Apple2Machine.clock / Double(loop.tickCycles))
        var status = paused ? "Paused at tick \(loop.ticks)"
            : loopStopped ? "Stopped at tick \(loop.ticks): Play goes on" : "Tick \(loop.ticks)" + speed
        if loop.halted, let exit = loop.exit {
            status = "Tick \(loop.ticks): the world hands back to the loader, \(exit) – no program disk to boot, Restart to play again"
        } else if loop.inLoader {
            status = (paused ? "Paused · " : "") + (loop.exit.map { "The loader: \($0)" } ?? "The loader starts \(loop.loadedWorld?.name ?? "a world")")
        }
        if loopStatus != status { loopStatus = status }
        if driveDisk != loop.drive?.insertedIndex { driveDisk = loop.drive?.insertedIndex }
        if loop.inLoader {
            // The loader's screen (and a world's start-up) in place of the room, with its layers.
            if liveFrame != nil { liveFrame = nil }
            let frame = loop.shownFrame()
            let key = "loader#\(mode.rawValue)"
            guard !isLiveSource(key, frame) else { return }
            liveSource = (key, frame.screen, frame.texts, frame.wires)
            if let picture = picture(frame) { loaderFrame = (picture.image, picture.natives) }
            return
        }
        if loaderFrame != nil { loaderFrame = nil }
        if playing, let shown = loop.shownRoom, shown != selectedRoom {
            selectedRoom = shown                    // shows it
            return
        }
        // Once the live frame is set: a room left keeps its last one as its thumbnail till then.
        defer { redrawCarriedRooms(world, loop) }
        let room = selectedRoom
        guard playing || loop.room == room else {
            liveFrame = nil
            return
        }
        let shown = loop.shownRoom == room
        updateContents(world, loop, room: room, shown: shown)
        let key = "\(room)#\(mode.rawValue)#\(shown)"
        let frame: PageFrame
        if shown {
            let inBetween = smooth ? clockCycle.flatMap { try? loop.inBetween(at: $0) } : nil
            frame = inBetween ?? loop.shownFrame()
            if isLiveSource(key, frame) { return }
        } else {
            if liveSource?.key == key { return }
            do {
                frame = try loop.previewFrame(room: room)
            } catch {
                renderErrors["\(world.id)#\(room)"] = error.localizedDescription
                liveFrame = nil
                return
            }
        }
        liveSource = (key, frame.screen, frame.texts, frame.wires)
        // The page as the image, the texts and the sprites' layer over it.
        if let picture = picture(frame) { liveFrame = (world.id, room, picture) }
    }

    /// `frame` under `key` is what `liveSource` says is shown.
    private func isLiveSource(_ key: String, _ frame: PageFrame) -> Bool {
        guard let source = liveSource else { return false }
        return source.key == key && source.texts == frame.texts && source.wires == frame.wires && source.screen == frame.screen
    }

    /// `frame` as the canvas shows it (`RoomPicture`), the layers in
    /// `hiddenLayers` left out.
    private func picture(_ frame: PageFrame) -> RoomPicture? {
        RoomPicture(frame, style: mode, hiding: layersHidden)
    }

    /// Makes `liveContents` what `liveFrame` shows: the draw of the page on
    /// screen once the loop has drawn `room` (again with every new page),
    /// until then the preview.  Records the sprites only while the details
    /// show them (`showSprites`): that draws the room once more as 6502 code
    /// (about 1 ms per tick in a Release build, 10 in a Debug one).
    private func updateContents(_ world: World, _ loop: GameLoop, room: Int, shown: Bool) {
        let record = showSprites
        let source = (shown ? "\(room)#\(loop.flips)" : "\(room)#preview") + (record ? "#sprites" : "")
        guard source != contentsSource else { return }
        contentsSource = source
        let start = loop.memory(drawing: room)
        let live = world.with(mem: start.memory, bank1: start.bank1)
        // A draw that fails leaves the objects without their sprites.
        let sprites = record ? (try? loop.sprites(room: room)) : nil
        liveContents = RoomContents(world: live, room: room, live: true, sprites: sprites)
    }

    /// The rooms seen live but the selected one drawn again as the loop now
    /// has them (`GameLoop.previewFrame`), as the layers hidden or the
    /// natives switched off changed: else they would show them as before.
    /// One the loop can't draw (in the loader) shows the room as the world starts.
    private func redrawSeenRooms() {
        guard let (id, loop) = loop, id == selectedWorldID, let world = selectedWorld else { return }
        for room in thumbnails.pictures.keys where room != liveFrame?.room && world.codeRooms[room] == nil {
            guard let frame = try? loop.previewFrame(room: room), let picture = picture(frame) else {
                thumbnails[room] = nil
                carriedPages[room] = nil
                continue
            }
            carriedPages[room] = (frame.screen.bytes, frame.texts, frame.wires)
            thumbnails[room] = picture
        }
    }

    /// Each tick, the thumbnails of the rooms the player and what it carries
    /// are in, but the player's and the selected one, drawn as the loop's
    /// preview (the room's own animations going on), and once they moved,
    /// of the rooms they were in.  So a room left is drawn again tick by tick
    /// until all of it is out: what the player carries can stay behind,
    /// partly or all, until the player gets far enough, or follow a tick late
    /// (`World.carried`); and a room it pokes into ahead of the player shows
    /// it.  (In the tick the player changes room, its start still has the
    /// player at the exit: the next one has it in the new room.)  The rooms
    /// the canvas left (`leftRooms`) too, once the player is out of them.
    private func redrawCarriedRooms(_ world: World, _ loop: GameLoop) {
        guard carried?.world != world.id || carried?.tick != loop.ticks else { return }
        let start = loop.tickStartMemory
        let now = world.with(mem: start.memory, bank1: start.bank1)
        let objects = now.carried.map(now.object)
        let last = carried
        carried = (world.id, loop.ticks, objects)
        guard let last, last.world == world.id else { return }
        var rooms = Set(objects.map(\.room))
        if last.objects != objects { rooms.formUnion(last.objects.map(\.room)) }
        rooms.formUnion(leftRooms)
        rooms.subtract([now.object(0).room, selectedRoom])
        leftRooms.subtract(rooms)
        for room in rooms where world.codeRooms[room] == nil {
            guard let frame = try? loop.previewFrame(room: room) else { continue }
            if thumbnails[room] != nil, let last = carriedPages[room], last.bytes == frame.screen.bytes,
               last.texts == frame.texts, last.wires == frame.wires { continue }
            guard let picture = picture(frame) else { continue }
            carriedPages[room] = (frame.screen.bytes, frame.texts, frame.wires)
            thumbnails[room] = picture
        }
    }
}

/// Remembers the last opened disks (security-scoped bookmarks, macOS).
enum Bookmarks {
    private static let key = "lastDisks"

    static func save(_ urls: [URL]) {
        #if os(macOS)
        let known = Set(load().map(\.standardizedFileURL))
        var data = UserDefaults.standard.array(forKey: key) as? [Data] ?? []
        for url in urls where !known.contains(url.standardizedFileURL) {
            if let b = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) {
                data.append(b)
            }
        }
        UserDefaults.standard.set(data, forKey: key)
        #endif
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func load() -> [URL] {
        #if os(macOS)
        let data = UserDefaults.standard.array(forKey: key) as? [Data] ?? []
        return data.compactMap {
            var stale = false
            return try? URL(resolvingBookmarkData: $0, options: .withSecurityScope, bookmarkDataIsStale: &stale)
        }
        #else
        return []
        #endif
    }
}

/// The storage disks the game wrote, kept by the app in its Application
/// Support folder ("Storage Disks", in the app's container): loaded first at
/// launch, they stand in for the disks of the same name they were made from
/// (the bundled save.dsk, a disk opened), which stay as they were.
enum StorageDisks {
    static var folder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "Storage Disks", directoryHint: .isDirectory)
    }

    #if os(macOS)
    /// The folder in the Finder, `name` (a storage disk's) selected if the
    /// game wrote it; the folder made if there is none yet.
    static func show(_ name: String? = nil) {
        guard let folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let chosen = files.filter { $0.lastPathComponent == name }
        if !(chosen.isEmpty ? files : chosen).isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(chosen.isEmpty ? files : chosen)
        } else {
            NSWorkspace.shared.open(folder)
        }
    }
    #endif

    /// `disk` in its file's format (a .woz stays a .woz), under its name.
    static func keep(_ disk: DiskSectors) throws {
        guard let folder else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var disk = disk
        try Data(disk.fileData()).write(to: folder.appending(path: disk.name), options: .atomic)
    }
}

/// A list the details below the canvas show, chosen as a line in the sidebar:
/// the current room's contents or the world's.
enum DetailPane: String, CaseIterable, Identifiable {
    case roomObjects, carried, otherSprites, roomWires, roomTexts
    case rooms, wallTypes, sprites, objects, robots, chips, wires, sounds, texts

    var id: String { rawValue }

    /// The current room's, in the sidebar's Current Room section.
    static let room: [DetailPane] = [.roomObjects, .carried, .otherSprites, .roomWires, .roomTexts]
    /// The world's, in the sidebar's World section.
    static let world: [DetailPane] = [.rooms, .wallTypes, .sprites, .objects, .robots, .chips, .wires, .sounds, .texts]

    var title: String {
        switch self {
        case .roomObjects: "Objects in the room"
        case .carried: "Carried objects"
        case .otherSprites: "Other sprites drawn"
        case .roomWires, .wires: "Wires"
        case .roomTexts, .texts: "Texts"
        case .rooms: "Rooms"
        case .wallTypes: "Wall types"
        case .sprites: "Sprites"
        case .objects: "Objects"
        case .robots: "Robots"
        case .chips: "Chips"
        case .sounds: "Sounds"
        }
    }
}

/// The rooms' thumbnails as last seen live (`ViewerModel.thumbnail`), one
/// observed slot a room: setting one invalidates only the views of that room.
final class RoomThumbnails {
    @Observable
    final class Slot {
        var picture: RoomPicture?
    }

    private let slots = (0 ..< World.roomCount).map { _ in Slot() }

    subscript(room: Int) -> RoomPicture? {
        get { slots.indices.contains(room) ? slots[room].picture : nil }
        set {
            guard slots.indices.contains(room) else { return }
            switch (slots[room].picture, newValue) {
            case (nil, nil): return
            case let (old?, new?) where old.isSame(as: new): return
            default: slots[room].picture = newValue
            }
        }
    }

    func removeAll() {
        for slot in slots where slot.picture != nil { slot.picture = nil }
    }

    /// The thumbnails there are, by room.
    var pictures: [Int: RoomPicture] {
        var pictures: [Int: RoomPicture] = [:]
        for (room, slot) in slots.enumerated() { pictures[room] = slot.picture }
        return pictures
    }
}
