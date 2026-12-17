import SwiftUI

/// A room's thumbnail with its number below, outlined when selected.
struct RoomCell: View {
    var model: ViewerModel
    let world: World
    let room: Int

    var body: some View {
        let isCode = world.codeRooms[room] != nil
        VStack(spacing: 2) {
            RoomImage(model: model, world: world, room: room, showEmpty: model.showEmptyRooms)
                .aspectRatio(280.0 / 192.0, contentMode: .fit)
                .overlay {
                    if room == model.selectedRoom { Rectangle().stroke(Color.accentColor, lineWidth: 3) }
                }
            Text(hex(room)).font(.caption2.monospaced())
                .foregroundStyle(world.isRoomUsed(room) && !isCode ? .primary : .tertiary)
        }
        .contentShape(Rectangle())
        .help(roomTitle(room) + (isCode ? " – 6502 code" : ""))
    }
}

/// A room's thumbnail; the selected room as the running loop shows it.
/// Unused rooms are blank unless `showEmpty`, code rooms always.
struct RoomImage: View {
    var model: ViewerModel
    let world: World
    let room: Int
    let showEmpty: Bool

    var body: some View {
        if world.codeRooms[room] != nil {
            Rectangle().fill(.quaternary)
                .overlay { Image(systemName: "curlybraces").foregroundStyle(.orange) }
        } else if showEmpty || world.isRoomUsed(room),
                  let picture = (room == model.selectedRoom ? model.liveThumbnail(world: world, room: room) : nil)
                      ?? model.thumbnail(room: room) {
            // As the canvas: the page, the texts, wires and sprites over it;
            // smoothed, as a colour's pixels apart made small turn into stripes.
            Image(decorative: picture.image, scale: 1).interpolation(.medium).resizable()
                .overlay {
                    if !picture.natives.isEmpty {
                        GeometryReader { geo in
                            NativeLayer(natives: picture.natives, style: model.mode, size: geo.size, interpolation: .medium)
                        }
                    }
                }
        } else {
            Rectangle().fill(.quaternary)
        }
    }
}
