import Apple2Kit
import SwiftUI

/// The window: the sidebar on the left (the current room, the game, the
/// disks' worlds and the world, the native routines), the game with the
/// details chosen in the sidebar below it (`WorldView`); each panel shown or
/// hidden from the View menu (the sidebar also from the toolbar, the details
/// from a line in the sidebar).  The display and the game view
/// are in the View menu (`GameCommands`).  It starts playing.
struct ContentView: View {
    @Bindable var model: ViewerModel
    @AppStorage("sidebarWidth") private var sidebarWidth = 300.0
    /// View ▸ Zoom sizes the window.
    @State private var sizer = WindowSizer()
    @State private var colours = DisplayColours()

    var body: some View {
        HStack(spacing: 0) {
            if model.showSidebar {
                HStack(spacing: 0) {
                    Sidebar(model: model)
                        .frame(width: sidebarWidth)
                        .clipped()                  // a list reaches up under the toolbar; keep the bar whole
                    ResizeHandle(size: $sidebarWidth, range: 220 ... 480, panel: .leading)
                }
                .transition(.move(edge: .leading))
                .zIndex(1)                          // the handle above the room
            }
            Group {
                if let world = model.selectedWorld {
                    WorldView(model: model, world: world)
                } else {
                    noWorld
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.default, value: model.showSidebar)
        .background(WindowReader { window in
            sizer.attach(window, model: model)
            colours.attach(window)
        })
        .onChange(of: model.windowSizings) { sizer.choose(model) }
        .navigationTitle(model.selectedWorld?.name ?? "Robot Odyssey")
        .toolbar { toolbar }
        .confirmationDialog("Start a new game?", isPresented: $model.confirmingNewGame) {
            Button("New Game", role: .destructive) { model.restartGame() }
        } message: {
            Text("The game starts again in \(model.gameStartName ?? "the world it started in"). "
                 + "What you did in \(model.playedWorldName ?? "this world") since your last save (Esc S) is lost.")
        }
        .fileImporter(isPresented: $model.choosingDisks, allowedContentTypes: ViewerModel.diskTypes,
                      allowsMultipleSelection: true) { model.open($0) }
        .dropDestination(for: URL.self) { urls, _ in
            model.open(urls: urls)
            return true
        }
        .task {
            #if DEBUG
            // Development: -openDisks <path>... (needs the app sandbox off, e.g. ENABLE_APP_SANDBOX=NO)
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-openDisks") {
                model.openAtLaunch(args[(i + 1)...].prefix { !$0.hasPrefix("-") }.map { URL(fileURLWithPath: $0) })
                model.sizeWindowAtLaunch()
                model.play = true
                return
            }
            #endif
            model.openAtLaunch()
            model.sizeWindowAtLaunch()
            model.play = true
            #if DEBUG
            if let i = args.firstIndex(of: "-show") {
                try? await Task.sleep(for: .seconds(1))
                show(args[(i + 1)...].prefix { !$0.hasPrefix("-") })
            }
            #endif
        }
    }

    #if DEBUG
    /// Development, for screenshots: -show room=HEX sidebar details=PANE
    /// chip=N (1-8, in the details' Chips).  Play goes off, so the room
    /// chosen stays.
    private func show(_ options: ArraySlice<String>) {
        model.play = false
        for option in options {
            let parts = option.split(separator: "=", maxSplits: 1).map(String.init)
            let value = parts.count > 1 ? parts[1] : ""
            switch parts[0] {
            case "room": if let room = Int(value, radix: 16) { model.selectedRoom = room }
            case "sidebar": model.showSidebar = true
            case "details": if let pane = DetailPane(rawValue: value) { model.showDetail(pane) }
            case "chip": if let n = Int(value) { model.showDetail(.chips); model.selectedChip = n - 1 }
            default: break
            }
        }
    }
    #endif

    /// From left to right: the sidebar, the disks, the game (the details:
    /// View ▸ Details or a line in the sidebar; the sound: Machine ▸ Sound).
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Where a sidebar's button goes: at the left, by the window's buttons.
        ToolbarItem(placement: .navigation) {
            Toggle("Sidebar", systemImage: "sidebar.leading", isOn: $model.showSidebar)
                .help("Show or hide the sidebar: the current room, the game, the disks and the world, the native routines")
        }
        ToolbarItem {
            Button("Open Disk Images…", systemImage: "opticaldiscdrive") { model.choosingDisks = true }
        }
        ToolbarSpacer(.fixed)
        ToolbarItemGroup {
            Group {
                Toggle("Play", systemImage: "gamecontroller", isOn: $model.play)
                    .disabled(!model.canPlay)
                    .help(model.canPlay
                          ? "Play: the keyboard goes to the game (I J K M, ↑ ↓ for I M, space, ?, Esc…) and the loader, "
                            + "and the view follows the player into the next level or the world chosen in the menu"
                          : "Play is in each version's game's world only (marked in the sidebar): other levels and saved games "
                            + "are reached in the game, through its menus")
                Button(model.paused ? "Run" : "Pause", systemImage: model.paused ? "play.fill" : "pause.fill") {
                    model.paused.toggle()
                }
                .help(model.paused ? "Run the world's main loop" : "Pause the world's main loop")
                Button("Step", systemImage: "forward.frame.fill") { model.stepTick() }
                    .disabled(!model.paused)
                    .help("Run one tick")
                Button("Restart", systemImage: "arrow.counterclockwise") { model.requestRestart() }
                    .help(model.restartsGame
                          ? "Start a new game in \(model.gameStartName ?? "the world it started in")"
                          : "Start the selected world again from its start-up state")
            }
            .disabled(model.selectedWorld == nil)
        }
    }

    private var noWorld: some View {
        ContentUnavailableView {
            VStack(spacing: 20) {
                // The game's title screen (Data/ro_title.py, title_2.png of v1.1)
                Image(.title)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 560)
                Label("No Disks", systemImage: "opticaldisc")
            }
        } description: {
            Text("Open the Robot Odyssey I disk images (side A and side B, v1.0 or v1.1), "
                 + "or a folder containing them. Storage disks with saved games can be added too.")
        } actions: {
            Button("Open Disk Images…") { model.choosingDisks = true }
        }
    }
}

/// The line between a panel and the rest of the window; drag it to resize
/// the panel (`size`: its width, or its height for a bottom panel).
struct ResizeHandle: View {
    @Binding var size: Double
    let range: ClosedRange<Double>
    /// Where the panel is: .leading (left of the line) or .bottom (below it).
    let panel: Edge
    /// `size` when the drag started.
    @State private var start: Double?

    var body: some View {
        let vertical = panel != .bottom
        Divider()
            .overlay {
                Color.clear
                    .frame(width: vertical ? 7 : nil, height: vertical ? nil : 7)
                    .contentShape(Rectangle())
                    #if os(macOS)
                    .pointerStyle(.frameResize(position: vertical ? .trailing : .top))
                    #endif
                    .gesture(
                        // Global: the handle moves with the drag.
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { drag in
                                let start = start ?? size
                                self.start = start
                                let delta = vertical ? drag.translation.width : -drag.translation.height
                                size = min(max(start + delta, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in start = nil }
                    )
            }
            .zIndex(1)                              // above the views next to it
    }
}

#Preview {
    ContentView(model: .preview())
}
