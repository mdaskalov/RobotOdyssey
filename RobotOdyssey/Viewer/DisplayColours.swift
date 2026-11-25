#if os(macOS)
import AppKit
import Apple2Kit

/// The screen's images in the colour space of the screen the window is on
/// (`Screen.colorSpace`): the room's colours converted into it once, so
/// Core Animation shows each new image as it is.  In another space it
/// converts every image pixel by pixel on the CPU as it shows it – with
/// the in-between frames many a second, about as much as drawing them.
/// Followed as the window moves to another screen or the screen's profile
/// changes; images made before stay in their space (and show right).
@MainActor
final class DisplayColours {
    private weak var window: NSWindow?
    private var observers: [NSObjectProtocol] = []

    /// Follows `window`'s screen.
    func attach(_ window: NSWindow) {
        guard window !== self.window else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        self.window = window
        observers = [NSWindow.didChangeScreenNotification, NSWindow.didChangeScreenProfileNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
        }
        update()
    }

    private func update() {
        guard let window, let space = (window.colorSpace ?? window.screen?.colorSpace)?.cgColorSpace,
              space.model == .rgb, !CFEqual(space, Screen.colorSpace) else { return }
        Screen.colorSpace = space
    }
}
#endif
