import Apple2Kit
import SwiftUI

/// The Mac's menus, as Apple2Emu's: the disks in File; the display, the
/// zoom and the panels in View; how the game is shown in Game; the game
/// running in Machine.
struct GameCommands: Commands {
    @Bindable var model: ViewerModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Disk Images…") { model.choosingDisks = true }
                .keyboardShortcut("o")
            Divider()
            Button("Close All Disks") { model.closeAll() }
                .disabled(model.disks.isEmpty)
            Divider()
            Button("Show Storage Disks in Finder") { StorageDisks.show(DiskDrive.storageName) }
                .help("The storage disks the game wrote (save.dsk…), kept in the app's folder")
        }
        CommandGroup(before: .toolbar) {
            Picker("Display", selection: $model.mode) {
                ForEach(Screen.Style.allCases) { Text($0.rawValue).tag($0) }
            }
            // Toggles, not a picker: choosing the zoom shown sizes the window again.
            Menu("Zoom") {
                ForEach(0 ... 5, id: \.self) { z in
                    Toggle(z == 0 ? "Fit" : "\(z)×", isOn: Binding(get: { model.zoom == z },
                                                                set: { _ in model.chooseZoom(z) }))
                }
            }
            Divider()
            Toggle("Sidebar", isOn: $model.showSidebar)
                .keyboardShortcut("1")
            Toggle("Details", isOn: $model.showDetails)
                .keyboardShortcut("2")
            Divider()
        }
        CommandMenu("Game") {
            Toggle("Smooth Movement", isOn: $model.smooth)
            Divider()
            Toggle("Tile Grid", isOn: $model.showGrid)
            Toggle("Empty Rooms", isOn: $model.showEmptyRooms)
        }
        CommandMenu("Machine") {
            Group {
                Toggle("Play", isOn: $model.play)
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(!model.canPlay)
                Button(model.paused ? "Run" : "Pause") { model.paused.toggle() }
                    .keyboardShortcut("p")
                Button("Step Tick") { model.stepTick() }
                    .keyboardShortcut("t")
                    .disabled(!model.paused)
                Divider()
                Button(model.restartsGame ? "New Game…" : "Restart World") { model.requestRestart() }
                    .keyboardShortcut("r")
            }
            .disabled(model.selectedWorld == nil)
            Divider()
            Menu("Sound") {
                Toggle("Enable Sound", isOn: $model.sound)
                Button(VolumeMenuItem.title) {}     // becomes the slider: VolumeMenuItem
            }
            Button(model.mouseTaken ? "Release the Mouse (⌘)" : "Give the Game the Mouse (⌘)") {
                if model.mouseTaken { model.releaseMouse() } else { model.takeMouse() }
            }
            .disabled(!model.mouseTaken && (!model.playing || model.inLoader || model.selectedWorld == nil))
        }
    }
}
