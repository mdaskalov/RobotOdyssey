#if os(macOS)
import AppKit
import SwiftUI

/// View ▸ Zoom sizes the Mac's window: a zoom of 1…5 makes it the room's
/// size plus the toolbar and the sidebar if shown.  With the details shown
/// the window keeps its height and they take what the room leaves, the
/// window growing only to give them their least; showing them grows the
/// window by their height, hiding them shrinks it to the room, and the
/// sidebar shown or hidden widens or narrows it.  The window keeps its top
/// left corner and stays on the screen; when the screen has no room for it
/// the window fills the screen and the zoom becomes Fit (for now: the zoom
/// kept is the one chosen).  Resizing the window by hand makes the zoom Fit
/// too, kept, but for its height with the details shown: they take it; with
/// Fit the room's size is kept then (`ViewerModel.keptRoom`).  At launch
/// (the game alone) the window is sized for the kept zoom or, with Fit, for
/// the room's kept size, whatever size macOS restored it at with the panels
/// shown before; without a kept size it takes the room's width at its height.
@MainActor
final class WindowSizer {
    private weak var window: NSWindow?
    private var observer: NSObjectProtocol?
    /// The window is being sized here: not a resize by hand.
    private var sizing = false
    /// The window's size after its last resize.
    private var lastSize = CGSize.zero

    /// The window the view is in, watched for resizing by hand.
    func attach(_ window: NSWindow, model: ViewerModel) {
        guard window !== self.window else { return }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        self.window = window
        lastSize = window.frame.size
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification,
                                                          object: window, queue: .main) { [weak self, weak model] _ in
            MainActor.assumeIsolated {
                guard let self, let window = self.window else { return }
                let size = window.frame.size
                defer { self.lastSize = size }
                guard !self.sizing, let model, !model.sizingWindow,
                      !window.styleMask.contains(.fullScreen) else { return }
                let wider = abs(size.width - self.lastSize.width) > 0.5
                let higher = abs(size.height - self.lastSize.height) > 0.5
                // With a zoom and the details shown, the height is theirs.
                if wider || (higher && (model.zoom == 0 || !model.showDetails)) { model.sizedByHand() }
            }
        }
    }

    /// The window sized for the zoom, and again once laid out (a panel
    /// shown or hidden takes its place); then, if the room still has no
    /// room for it, the zoom becomes Fit.
    /// At launch the window or the view may not be there yet: tried again
    /// on the next turns (`tries`) until they are.
    func choose(_ model: ViewerModel, tries: Int = 20) {
        model.sizingWindow = true
        guard (window != nil && model.viewSpace.width > 0 && model.viewSpace.height > 0) || tries <= 0 else {
            DispatchQueue.main.async { self.choose(model, tries: tries - 1) }
            return
        }
        apply(model)
        DispatchQueue.main.async {
            self.apply(model)
            DispatchQueue.main.async {
                model.sizingWindow = false
                model.fitsWindow = false
                model.checkZoom()
            }
        }
    }

    /// The window sized for `model.zoom` (1…5); Fit leaves it as it is, but
    /// at launch (`model.fitsWindow`) it is sized for the room's kept size,
    /// or without one takes the room's width.
    private func apply(_ model: ViewerModel) {
        guard model.zoom > 0 else {
            if model.fitsWindow {
                if let room = model.keptRoom { fitRoom(room, model) } else { fitWidth(model) }
            }
            return
        }
        guard let window else { return }
        let room = CGSize(width: 280 * CGFloat(model.zoom), height: 192 * CGFloat(model.zoom))
        let space = model.viewSpace
        guard space.width > 0, space.height > 0 else { return }
        // The details' least: their line and height.
        let least = model.showDetails ? ViewerModel.minDetailsHeight + 1 : 0
        if window.styleMask.contains(.fullScreen) {
            // The window's size is the screen's: the zoom if the room fits.
            if room.width > space.width || room.height + least > space.height { model.zoom = 0 }
            return
        }
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        var frame = window.frame
        // The window around the view: the toolbar, the sidebar.
        let chrome = CGSize(width: frame.width - space.width, height: frame.height - space.height)
        var height = room.height
        if model.showDetails {
            height += model.growsDetails ? model.detailsHeight + 1 : max(space.height - room.height, least)
        }
        let size = CGSize(width: (chrome.width + room.width).rounded(),
                          height: min((chrome.height + height).rounded(), visible.height))
        if size.width > visible.width || chrome.height + room.height + least > visible.height + 0.5 {
            setFrame(visible, of: window)
            model.zoom = 0
            return
        }
        let top = frame.maxY
        frame.size = size
        frame.origin.y = top - size.height
        frame.origin.x = min(max(frame.origin.x, visible.minX), visible.maxX - size.width)
        frame.origin.y = min(max(frame.origin.y, visible.minY), visible.maxY - size.height)
        guard frame != window.frame else { return }
        setFrame(frame, of: window)
    }

    /// Fit at launch: the window around the room at `room` (the game alone),
    /// keeping its top left corner; if the screen is too small for that, as
    /// large as the screen allows at the room's proportions.
    private func fitRoom(_ room: CGSize, _ model: ViewerModel) {
        guard let window, !model.showDetails, !window.styleMask.contains(.fullScreen) else { return }
        let space = model.viewSpace
        guard space.width > 0, space.height > 0,
              let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        var frame = window.frame
        let chrome = CGSize(width: frame.width - space.width, height: frame.height - space.height)
        let scale = min(1, (visible.width - chrome.width) / room.width, (visible.height - chrome.height) / room.height)
        let size = CGSize(width: (chrome.width + room.width * scale).rounded(),
                          height: (chrome.height + room.height * scale).rounded())
        let top = frame.maxY
        frame.size = size
        frame.origin.y = top - size.height
        frame.origin.x = min(max(frame.origin.x, visible.minX), visible.maxX - size.width)
        frame.origin.y = min(max(frame.origin.y, visible.minY), visible.maxY - size.height)
        guard abs(frame.width - window.frame.width) > 0.5 || abs(frame.height - window.frame.height) > 0.5 else { return }
        setFrame(frame, of: window)
    }

    /// Fit: the window as wide as the room at the view's height (the game
    /// alone), keeping its top left corner; if the screen is too narrow for
    /// that, the screen's width and the room's height at it.
    private func fitWidth(_ model: ViewerModel) {
        guard let window, !model.showDetails, !window.styleMask.contains(.fullScreen) else { return }
        let space = model.viewSpace
        guard space.width > 0, space.height > 0,
              let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        var frame = window.frame
        let chrome = CGSize(width: frame.width - space.width, height: frame.height - space.height)
        var size = CGSize(width: (chrome.width + space.height * 280 / 192).rounded(), height: frame.height)
        if size.width > visible.width {
            size = CGSize(width: visible.width,
                          height: (chrome.height + (visible.width - chrome.width) * 192 / 280).rounded())
        }
        let top = frame.maxY
        frame.size = size
        frame.origin.y = top - size.height
        frame.origin.x = min(max(frame.origin.x, visible.minX), visible.maxX - size.width)
        frame.origin.y = min(max(frame.origin.y, visible.minY), visible.maxY - size.height)
        guard abs(frame.width - window.frame.width) > 0.5 || abs(frame.height - window.frame.height) > 0.5 else { return }
        setFrame(frame, of: window)
    }

    private func setFrame(_ frame: CGRect, of window: NSWindow) {
        sizing = true
        window.setFrame(frame, display: true, animate: true)
        sizing = false
        lastSize = window.frame.size
    }
}

/// Hands the window the view is in to `found`.
struct WindowReader: NSViewRepresentable {
    let found: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView { Reader(found: found) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Reader: NSView {
        let found: (NSWindow) -> Void

        init(found: @escaping (NSWindow) -> Void) {
            self.found = found
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { found(window) }
        }
    }
}
#endif
