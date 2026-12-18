import Apple2Kit
import SwiftUI

/// The selected room large, and below it, if shown, the details chosen in
/// the sidebar: the room's objects, the world's rooms, sprites… (`WorldPanel`).
/// With a zoom (the Mac) the room keeps its size and the details take the
/// height it leaves; with Fit the details keep theirs and the room fits.
struct WorldView: View {
    @Bindable var model: ViewerModel
    let world: World
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { geo in
            // The canvas keeps at least 160 points.
            let maxWorld = max(geo.size.height - 160, ViewerModel.minDetailsHeight)
            let room = roomHeight(in: geo.size)
            VStack(spacing: 0) {
                RoomCanvas(model: model, world: world)
                    .focusable()
                    .focused($focused)
                    .focusEffectDisabled()
                    .onKeyPress(phases: [.down, .repeat, .up]) { press in
                        // The chip view over the room: Esc closes it, no key is the game's.
                        if model.shownChip != nil {
                            switch press.phase {
                            case .up: model.release(press.key.character.lowercased())
                            case .down where press.key == .escape: model.selectedChip = nil
                            case .down: beep()
                            default: break
                            }
                            return .handled
                        }
                        if model.playing {
                            let key = press.key.character.lowercased()
                            if press.phase == .up {
                                model.release(key)
                                return .handled
                            }
                            guard let code = AppleKeyboard.code(for: press, appleArrows: model.inLoader) else { return .ignored }
                            model.type(code, key: key, repeated: press.phase == .repeat)
                            return .handled
                        }
                        guard press.phase != .up else { return .ignored }
                        switch press.key {
                        case .upArrow: model.go(.up)
                        case .downArrow: model.go(.down)
                        case .leftArrow: model.go(.left)
                        case .rightArrow: model.go(.right)
                        case .space: model.paused.toggle()
                        default: return .ignored
                        }
                        return .handled
                    }
                    // Key ups go elsewhere then: a key held would walk on.
                    // The keys stay the game's: a click in the sidebar (a list
                    // would choose rows by typing) or the details gives them
                    // back at once; only the chip view's listing keeps them
                    // (to copy from it), until the chip view closes.
                    .onChange(of: focused) {
                        model.canvasFocused = focused
                        if !focused {
                            model.releaseKeys()
                            model.releaseMouse()
                            if model.shownChip == nil { refocus() }
                        }
                    }
                    .onChange(of: model.shownChip) {
                        if model.shownChip == nil { refocus() } else { model.releaseKeys() }
                    }
                    #if os(macOS)
                    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                        model.releaseKeys()
                        model.releaseMouse()
                    }
                    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                        model.releaseMouse()
                    }
                    #endif
                    .task(id: model.session) {
                        await model.runGame()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(height: room)
                    // A chip chosen in the details shows over the room; the room's loop runs on.
                    .overlay {
                        if let chip = model.shownChip {
                            ChipView(model: model, world: world, chip: chip)
                        }
                    }
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { model.canvasSpace = $0 }
                if model.showDetails {
                    VStack(spacing: 0) {
                        ResizeHandle(size: handleHeight(room, in: geo.size),
                                     range: ViewerModel.minDetailsHeight ... maxWorld, panel: .bottom)
                        if room != nil {
                            // The height the room leaves, kept for showing them again.
                            WorldPanel(model: model, world: world)
                                .frame(maxHeight: .infinity)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                    if !model.sizingWindow { model.detailsHeight = height }
                                }
                        } else {
                            WorldPanel(model: model, world: world)
                                .frame(height: min(model.detailsHeight, maxWorld))
                        }
                    }
                    .transition(.move(edge: .bottom))
                }
            }
            .animation(.default, value: model.showDetails)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.viewSpace = $0 }
        .onAppear { focused = true }
    }

    /// The canvas takes the keys again, once the event that took them is done.
    private func refocus() {
        DispatchQueue.main.async { focused = true }
    }

    /// A key that does nothing here.
    private func beep() {
        #if os(macOS)
        NSSound.beep()
        #endif
    }

    /// With the details shown and a zoom, the room's height if the space
    /// has room for it and the details; else (Fit, no details) nil.
    private func roomHeight(in space: CGSize) -> CGFloat? {
        guard model.showDetails, model.zoom > 0 else { return nil }
        let room = 192 * CGFloat(model.zoom)
        return space.height - room >= ViewerModel.minDetailsHeight + 1 ? room : nil
    }

    /// The details' handle: with a zoom it starts at their height now, and
    /// dragging it makes the zoom Fit with the details' height set by it
    /// (a size by hand: the room's is kept, `ViewerModel.sizedByHand`).
    private func handleHeight(_ room: CGFloat?, in space: CGSize) -> Binding<Double> {
        Binding(get: { room.map { Double(space.height - $0 - 1) } ?? model.detailsHeight },
                set: { height in
                    model.detailsHeight = height
                    model.sizedByHand()
                })
    }
}
