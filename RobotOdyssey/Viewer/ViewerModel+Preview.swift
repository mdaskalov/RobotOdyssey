import Foundation

extension ViewerModel {
    /// A model for SwiftUI previews, in every target (Mac, Apple TV, iPhone
    /// and iPad): the disks of `openAtLaunch` but the last opened ones (the
    /// app's resources, the storage disks the game wrote), with Level 1 of
    /// the newest version selected – saved games never are – in `room` if
    /// given (its start room otherwise).  Without program disks in the
    /// resources (not tracked in git) no world is selected.
    static func preview(room: Int? = nil) -> ViewerModel {
        let model = ViewerModel()
        model.openAtLaunch([])
        let worlds = model.groups.flatMap(\.worlds)
        if let level1 = worlds.first(where: { $0.kind == .level }) {
            model.selectedWorldID = level1.id
        }
        if let room { model.selectedRoom = room }
        return model
    }
}
