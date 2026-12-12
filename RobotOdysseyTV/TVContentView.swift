import Apple2Kit
import GameController
import SwiftUI

/// The game full screen from launch (`TVGameView`): the world played last,
/// else the first one.  Without disks, the title and a note.
struct TVContentView: View {
    @State private var model = ViewerModel()
    /// The world played last, kept.
    @AppStorage("tvWorld") private var lastWorld = ""

    var body: some View {
        Group {
            if model.selectedWorld != nil {
                TVGameView(model: model)
            } else {
                HStack(spacing: 60) {
                    // The game's title screen (Data/ro_title.py, title_2.png of v1.1)
                    Image(.title)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 700)
                    ContentUnavailableView("No Disks", systemImage: "opticaldisc",
                                           description: Text("The Robot Odyssey I disk images (side A and side B) "
                                                             + "go in the app's resources."))
                }
            }
        }
        .task {
            model.openAtLaunch()
            let worlds = model.groups.flatMap(\.worlds)
            model.selectedWorldID = (worlds.first { $0.id == lastWorld } ?? worlds.first)?.id
        }
        // The loader takes the game to other worlds too.
        .onChange(of: model.selectedWorldID) { if let id = model.selectedWorldID { lastWorld = id } }
    }
}

/// The selected world played full screen, following the player and the
/// loader into the next world.
///
/// The Siri Remote (read as a game controller, `SiriRemote`): a click on
/// the clickpad's edge is an arrow key, held as long as the click (I J K M;
/// in the loader the Apple's arrow keys), a click in its middle is space
/// (take or drop; in the loader Return); a finger moving on it is the
/// Apple's mouse (`ViewerModel.dragMouse`, as a drag on iOS): the player
/// moves smoothly, into a robot.  Play/pause the next tool
/// (`ViewerModel.nextToolKey`: C S R, the cursor, the soldering pen, the
/// remote control; v2.0 C S), held R (v1.1 takes the remote control, v2.0
/// switches it on or off); in the loader it pauses.  Menu the menu
/// (`TVMenu`: the levels, the rooms, the game's keys…).  Without the remote
/// as a controller, the system's commands: each arrow one key, select space.
///
/// Inspecting (not playing, a room chosen on the map): the arrows go to the
/// room next door (`ViewerModel.go`), the game running on; select or Menu
/// goes back to the map (`WorldMapScreen`, from the menu's Inspect Rooms),
/// where Menu goes back to the player's room and plays.
///
/// A game controller is the Apple's joystick (Apple2Kit's
/// `GameControllers`: the stick or the d-pad, A or X button 0, B or Y
/// button 1); the shoulders take the tools (left the cursor, right the pen,
/// a trigger the remote), its menu button opens the menu.  What the system
/// makes of its presses (select, arrows, B as Menu) is left out.
struct TVGameView: View {
    @Bindable var model: ViewerModel
    @FocusState private var focused: Bool
    @State private var showMenu = false
    /// The map of the rooms is up (`WorldMapScreen`, full screen).
    @State private var showRooms = false
    /// The menu's Inspect Rooms: the map opens as the menu has closed.
    @State private var roomsAfterMenu = false
    /// A room was chosen on the map: inspected once the map has closed.
    @State private var pickedRoom = false
    /// Paused before the menu opened (the menu pauses the game).
    @State private var pausedBefore = false
    @State private var pad = PadButtons()
    @State private var siri = SiriRemote()

    /// The id the remote's presses type under (`ViewerModel.type`).
    private static let remoteKey = "siri-remote"

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let world = model.selectedWorld {
                RoomCanvas(model: model, world: world)
            }
        }
        .overlay(alignment: .topLeading) {
            if !model.playing {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Inspecting " + roomTitle(model.selectedRoom), systemImage: "eye")
                    Text("Arrows: the room next door · Select or Menu: back to the map")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding()
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(40)
            }
        }
        .overlay(alignment: .topTrailing) {
            if model.paused && !showMenu {
                Label("Paused", systemImage: "pause.fill")
                    .padding()
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(40)
            }
        }
        .overlay(alignment: .bottom) {
            if model.loopStatus.hasPrefix("Main loop stopped") {
                Text(model.loopStatus).foregroundStyle(.red).padding()
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat, .up]) { press in
            let key = press.key.character.lowercased()
            if press.phase == .up {
                model.release(key)
                return .handled
            }
            guard let code = AppleKeyboard.code(for: press, appleArrows: model.inLoader) else { return .ignored }
            model.type(code, key: key, repeated: press.phase == .repeat)
            return .handled
        }
        .onMoveCommand { direction in
            guard !fromGamepad else { return }
            if !model.playing {
                switch direction {
                case .up: model.go(.up)
                case .down: model.go(.down)
                case .left: model.go(.left)
                case .right: model.go(.right)
                @unknown default: break
                }
                return
            }
            guard !SiriRemote.connected else { return }     // readPad has it
            switch direction {
            case .up: tap(model.inLoader ? 0x8B : 0xC9)
            case .down: tap(model.inLoader ? 0x8A : 0xCD)
            case .left: tap(model.inLoader ? 0x88 : 0xCA)
            case .right: tap(model.inLoader ? 0x95 : 0xCB)
            @unknown default: break
            }
        }
        .onTapGesture {
            guard !fromGamepad else { return }
            if model.playing {
                guard !SiriRemote.connected else { return }
                tap(model.inLoader ? 0x8D : 0xA0)
            } else {
                openRooms()                         // back to the map
            }
        }
        .onPlayPauseCommand {
            guard !fromGamepad, !SiriRemote.connected else { return }
            playPause()
        }
        .onExitCommand {
            guard !fromGamepad else { return }
            if model.playing { showMenu = true } else { openRooms() }
        }
        .sheet(isPresented: $showMenu) {
            if roomsAfterMenu {
                roomsAfterMenu = false
                openRooms()
            }
        } content: {
            TVMenu(model: model, typeKey: tap) {
                roomsAfterMenu = true
                showMenu = false
            }
        }
        // Menu closes the map, back to the game; a room chosen is inspected.
        .fullScreenCover(isPresented: $showRooms) {
            if !pickedRoom && !model.playing { model.playing = true }
        } content: {
            WorldMapScreen(model: model) { r in
                model.playing = false
                model.show(room: r)
                pickedRoom = true
                showRooms = false
            }
            .background(.black)
        }
        .onChange(of: showMenu || showRooms) { _, open in
            if open {
                pausedBefore = model.paused
                model.releaseKeys()
                model.paused = true
            } else {
                model.paused = pausedBefore
                focused = true
            }
        }
        .task(id: model.session) {
            await model.runGame()
        }
        .task { await readPad() }
        .onAppear {
            model.playing = true
            focused = true
        }
        .onDisappear {
            model.playing = false
        }
    }

    private func openRooms() {
        pickedRoom = false
        showRooms = true
    }

    /// The press came from a game controller (the one used last): the
    /// joystick has it already, or the shoulders (`readPad`).
    private var fromGamepad: Bool {
        GCController.current?.extendedGamepad != nil
    }

    /// Play/pause pressed: the next tool, or (not playing, in the loader) pause or go on.
    private func playPause() {
        if model.playing, let key = model.nextToolKey {
            tap(key)
        } else {
            model.paused.toggle()
        }
    }

    /// A key pressed and let go at once: the Apple's latch keeps it till the game reads it.
    private func tap(_ code: UInt8) {
        model.type(code, key: TVGameView.remoteKey)
        model.release(TVGameView.remoteKey)
    }

    /// Every display frame, the game controller's buttons the joystick
    /// doesn't use: a new press of a shoulder takes a tool, of the menu
    /// button opens or closes the menu.
    private func readPad() async {
        for await _ in DisplayFrames.stream() {
            let gamepad = GCController.current?.extendedGamepad
                ?? GCController.controllers().lazy.compactMap(\.extendedGamepad).first
            let pressed = pad.newPresses(gamepad)
            if pressed.contains(.menu) {
                if showRooms {
                    showRooms = false
                } else if showMenu || model.playing {
                    showMenu.toggle()
                } else {
                    openRooms()
                }
            }
            readSiriRemote()
            guard model.playing, !showMenu, !model.inLoader else { continue }
            if pressed.contains(.cursor) { tap(0xC3) }
            if pressed.contains(.pen) { tap(0xD3) }
            if pressed.contains(.remote) { tap(0xD2) }
        }
    }
}

extension TVGameView {
    /// The Siri Remote as a game controller, every display frame (playing,
    /// the menu closed): clicks, the finger's motion, play/pause.
    private func readSiriRemote() {
        let events = siri.read(SiriRemote.current, active: model.playing && !showMenu)
        for event in events {
            switch event {
            case .arrow(let direction):
                let code: UInt8 = switch direction {
                case .up: model.inLoader ? 0x8B : 0xC9
                case .down: model.inLoader ? 0x8A : 0xCD
                case .left: model.inLoader ? 0x88 : 0xCA
                case .right: model.inLoader ? 0x95 : 0xCB
                }
                model.type(code, key: SiriRemote.arrowKey)
            case .arrowUp:
                model.release(SiriRemote.arrowKey)
            case .select:
                tap(model.inLoader ? 0x8D : 0xA0)
            case .move(let dx, let dy):
                // The whole clickpad across (2) is half the canvas's width.
                guard !model.inLoader, !model.paused, let frame = model.canvasFrame else { continue }
                model.dragMouse(by: dx / 4 * frame.width, dy / 4 * frame.width)
            case .playPause:
                if !showMenu { playPause() }
            case .playPauseHeld:
                if model.playing, model.nextToolKey != nil { tap(0xD2) }
            }
        }
    }
}

/// The Siri Remote as Game Controller's micro gamepad (the clickpad's
/// finger at absolute positions, -1…1 each way, y up; its click button A;
/// play/pause button X), read every display frame into what it does in the
/// game.  A click is taken by where the finger is: within the middle half
/// select, else the arrow its way.  The finger moving (no click down) is
/// the mouse's motion (y down).  Play/pause let go before `holdTime` is a
/// press, held that long a hold (once, the release then nothing).
struct SiriRemote {
    enum Direction { case up, down, left, right }

    enum Event {
        /// A click on the edge, down; `arrowUp` as it is let go.
        case arrow(Direction)
        case arrowUp
        case select
        /// The finger moved by (dx, dy) of the clickpad (2 across), y down.
        case move(CGFloat, CGFloat)
        case playPause
        case playPauseHeld
    }

    /// The id the held arrows type under (`ViewerModel.type`).
    static let arrowKey = "siri-remote-arrow"
    static let holdTime: TimeInterval = 0.5

    /// The connected Siri Remote (a micro gamepad only), set up for absolute positions.
    static var current: GCMicroGamepad? {
        guard let pad = GCController.controllers().lazy
            .compactMap({ $0.extendedGamepad == nil ? $0.microGamepad : nil }).first
        else { return nil }
        if !pad.reportsAbsoluteDpadValues { pad.reportsAbsoluteDpadValues = true }
        if pad.allowsRotation { pad.allowsRotation = false }
        return pad
    }

    /// A Siri Remote is read here (the system's commands from it are left out).
    static var connected: Bool { current != nil }

    /// The finger at the last look (nil: not on the clickpad).
    private var finger: CGPoint?
    private var clickDown = false
    /// An arrow is held (`arrowUp` due).
    private var arrowHeld = false
    /// When play/pause went down, nil once its hold was taken or it is up.
    private var playDownAt: Date?
    private var playDown = false

    mutating func read(_ pad: GCMicroGamepad?, active: Bool) -> [Event] {
        var events: [Event] = []
        let x = CGFloat(pad?.dpad.xAxis.value ?? 0), y = CGFloat(pad?.dpad.yAxis.value ?? 0)
        let now: CGPoint? = x != 0 || y != 0 ? CGPoint(x: x, y: y) : nil
        let click = pad?.buttonA.isPressed ?? false
        let play = pad?.buttonX.isPressed ?? false
        defer { finger = now; clickDown = click; playDown = play }

        // The click.
        if click && !clickDown && active {
            let at = now ?? finger ?? .zero
            if max(abs(at.x), abs(at.y)) < 0.5 {
                events.append(.select)
            } else {
                events.append(.arrow(abs(at.x) > abs(at.y) ? (at.x > 0 ? .right : .left) : (at.y > 0 ? .up : .down)))
                arrowHeld = true
            }
        }
        if arrowHeld && (!click || !active) {
            events.append(.arrowUp)
            arrowHeld = false
        }
        // The finger's motion, not while clicking.
        if active, !click, !clickDown, let now, let finger {
            let dx = now.x - finger.x, dy = finger.y - now.y
            if dx != 0 || dy != 0 { events.append(.move(dx, dy)) }
        }
        // Play/pause.
        if play && !playDown {
            playDownAt = Date()
        } else if play, let at = playDownAt, Date().timeIntervalSince(at) >= Self.holdTime {
            playDownAt = nil
            if active { events.append(.playPauseHeld) }
        } else if !play && playDown, playDownAt != nil {
            playDownAt = nil
            events.append(.playPause)
        }
        return events
    }
}

/// The game controller's buttons besides the joystick's, and which were
/// down at the last look, for new presses.
struct PadButtons {
    enum Button: CaseIterable { case cursor, pen, remote, menu }

    private var down: Set<Button> = []

    mutating func newPresses(_ pad: GCExtendedGamepad?) -> Set<Button> {
        var now: Set<Button> = []
        if let pad {
            if pad.leftShoulder.isPressed { now.insert(.cursor) }
            if pad.rightShoulder.isPressed { now.insert(.pen) }
            if pad.leftTrigger.isPressed || pad.rightTrigger.isPressed { now.insert(.remote) }
            if pad.buttonMenu.isPressed { now.insert(.menu) }
        }
        defer { down = now }
        return now.subtracting(down)
    }
}

/// The menu over the game (Menu on the remote; Menu again closes it):
/// back to the game, the levels, inspecting the rooms, the game's own keys
/// (Esc, ?, Ctrl-S), the display.
struct TVMenu: View {
    @Bindable var model: ViewerModel
    /// Types a key into the game (as the remote does).
    let typeKey: (UInt8) -> Void
    /// Closes the menu and opens the map of the rooms.
    let inspectRooms: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Back to the Game", systemImage: "gamecontroller") {
                        model.playing = true
                        dismiss()
                    }
                    NavigationLink {
                        TVLevels(model: model) { dismiss() }
                    } label: {
                        Label("Levels", systemImage: "building.2")
                    }
                    Button("Inspect Rooms", systemImage: "map", action: inspectRooms)
                    Button("Restart World", systemImage: "arrow.counterclockwise") {
                        model.restartGame()
                        model.playing = true
                        dismiss()
                    }
                }
                Section("The Game's Keys") {
                    key("Esc – the Game's Menu", "escape", 0x9B)
                    key("? – Help", "questionmark", 0xBF)
                    key("Ctrl-S – Sound On or Off", "speaker.wave.2", 0x93)
                }
                Section("Display") {
                    Button("Display: \(model.mode.rawValue)", systemImage: "paintpalette") {
                        let all = Screen.Style.allCases
                        model.mode = all[(all.firstIndex(of: model.mode)! + 1) % all.count]
                    }
                    Toggle(isOn: Binding { !model.sound } set: { model.sound = !$0 }) {
                        Label("Mute", systemImage: "speaker.slash")
                    }
                    Picker(selection: $model.volume) {
                        ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { Text("\(Int($0 * 100))%").tag($0) }
                    } label: {
                        Label("Volume", systemImage: "speaker.wave.2")
                    }
                    .disabled(!model.sound)
                }
                Section("Controls") {
                    Text("Siri Remote: click the clickpad's edge to step (hold to walk), slide a finger on it "
                         + "to walk smoothly (into a robot) · click its middle to take or drop · play/pause the next "
                         + "tool (cursor, soldering pen; v1.1 also the remote control) · hold play/pause "
                         + "for the remote control (v2.0: on or off) · Menu this menu")
                    Text("Game controller: stick or d-pad walks · A or X, B or Y the buttons · "
                         + "left shoulder the cursor, right shoulder the pen, a trigger the remote · ☰ this menu")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .navigationTitle(model.selectedWorld?.name ?? "Robot Odyssey")
        }
    }

    /// A key of the game's, typed as the menu closes (the game reads it when it runs on).
    private func key(_ title: String, _ image: String, _ code: UInt8) -> some View {
        Button(title, systemImage: image) {
            model.playing = true
            dismiss()
            typeKey(code)
        }
        .disabled(model.inLoader)
    }
}

/// The worlds of the disks and the saved games; one chosen is played.
struct TVLevels: View {
    var model: ViewerModel
    let done: () -> Void

    var body: some View {
        List {
            ForEach(model.groups) { group in
                Section(group.title) {
                    ForEach(group.worlds) { world in
                        Button {
                            model.selectedWorldID = world.id
                            model.playing = true
                            done()
                        } label: {
                            Label(world.name, systemImage: world.kind.systemImage)
                        }
                    }
                }
            }
            if !model.messages.isEmpty {
                Section("Notes") {
                    ForEach(model.messages, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle("Levels")
    }
}

#Preview {
    @Previewable @State var model = ViewerModel.preview()
    TVMenu(model: model) { _ in } inspectRooms: {}
}
