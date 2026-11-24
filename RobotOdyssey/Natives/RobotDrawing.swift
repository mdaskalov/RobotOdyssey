import Apple2Kit
import Foundation
import MOS6502

/// The engine's robot drawing (Docs/Robots.md), ported to Swift from the 6502
/// code, for the robots on the native page (`PageLayers`): the outside of
/// every robot in the current room (DRAW_ROBOTS) and the inside of the
/// robot whose interior is the current room (DRAW_ROBOT_INTERIOR), with the
/// drawing routines they call (`RobotDrawing+Graphics`).
///
/// It runs where the routine starts, on the native RAM (`PageLayers.ram`):
/// the original code then runs on the machine as ever, memory, registers
/// and cycles the original's.  The native RAM is main memory but for its
/// hi-res pages, the natives' own: the port draws there as the code draws
/// on the page, byte for byte, over the sprites drawn before it.  The
/// robot check (Data/robot_check.swift) runs it on a copy of memory and
/// notes every bit it writes to the page (`written`).
///
/// The three engines run the same code with the variables, tables and
/// sprites elsewhere (each engine's symbols have them, `EngineSymbols` the
/// names); the levels' has a fourth robot and resets the rainbow's step
/// before every draw.
nonisolated struct RobotDrawing<Map: EngineSymbols> {
    /// The memory it runs on, by the engine's names.
    let m: RAM<Map>
    /// Where the page the engine draws on starts ($2000 or $4000).
    let pageBase: Int
    /// For each byte of that page (as in memory), the bits written to it;
    /// nil: not noted.
    let written: UnsafeMutablePointer<UInt8>?

    /// The world's engine: the robot drawing differs a little between them.
    var build: EngineBuild { m.map.build }

    /// The address of world sprite `n` (SPRITES, 16 rows each).
    func sprite(_ n: Int) -> Int { m.sprites.address + 16 * n }

    /// Runs `draw` by `map`'s names on `layers`' native RAM, main memory
    /// `mem` but for its pages: it draws on the native page of the page the
    /// engine draws on.
    static func draw(_ mem: [UInt8], on layers: PageLayers, _ map: Map, _ draw: (RobotDrawing) -> Void) {
        let base = 0x2000 + PageLayers.page(lineHigh: mem[mem[\.lineHighTable]]) * PageLayers.pageSize
        layers.withRAM(memory: mem) { ram in
            draw(RobotDrawing(m: RAM(ram, map: map), pageBase: base, written: nil))
        }
    }

    /// Runs `draw` on `mem` by `map`'s names: the bits it wrote to each byte
    /// of the page the engine draws on, and where that page starts.
    static func run(_ mem: inout [UInt8], _ map: Map, _ draw: (RobotDrawing) -> Void) -> (written: [UInt8], base: Int) {
        let page = PageLayers.page(lineHigh: mem[mem[\.lineHighTable]])
        let base = 0x2000 + page * PageLayers.pageSize
        var written = [UInt8](repeating: 0, count: PageLayers.pageSize)
        mem.withUnsafeMutableBufferPointer { bytes in
            written.withUnsafeMutableBufferPointer { w in
                draw(RobotDrawing(m: RAM(bytes.baseAddress!, map: map), pageBase: base, written: w.baseAddress!))
            }
        }
        return (written, base)
    }
}

nonisolated extension RobotDrawing {
    // MARK: outside

    /// DRAW_ROBOTS ($D2BC in the levels): robots 0, 1, 2 (and 3), each only
    /// if its body is in the current room: its own look at the body's
    /// position (ROBOT_X/Y, both set before anything is drawn), then its parts.
    func drawRobots() {
        for robot in Robot.all(build) where m.objRoom[robot.body] == m.currentRoom {
            m.robotX = m.objX[robot.body]
            m.robotY = m.objY[robot.body]
            switch robot {
            case .checkers: drawCheckers()
            case .sparky: drawSparky()
            case .scanner: drawScanner()
            case .pulser: drawPulser()
            }
            drawParts(of: robot)
        }
    }

    /// DRAW_ROBOT0_RAINBOW: two blanks for its window, which is then drawn
    /// pixel by pixel in cycling colours.
    private func drawCheckers() {
        m.drawX = m.robotX &+ 1
        m.drawY = m.robotY &+ 3
        m.spritePointer = m.blankSprite
        drawSprite(colour: 4)
        m.drawX = m.robotX &+ 5
        m.drawY = m.robotY &+ 3
        drawSprite(colour: 4)
        if build == .levels { m.rainbowStep = 0 }
        drawRainbow(x: m.robotX &+ 2, y: m.robotY)
    }

    /// DRAW_ROBOT1_SPARKS: a blank, a spark pattern that alternates every tick
    /// and two dots at random places (the random number generator advances 32 steps).
    private func drawSparky() {
        m.drawX = m.robotX &+ 3
        m.drawY = m.robotY &+ 3
        m.spritePointer = m.blankSprite
        drawSprite(colour: 4)
        if m.sparkToggle != 0 {
            m.sparkToggle = 0
            m.spritePointer = m.sparkSprites
        } else {
            m.sparkToggle = 1
            m.spritePointer = m.sparkSprites + 16
        }
        drawSprite(colour: 7)
        m.spritePointer = m.dotSprite
        placeSpark()
        drawSprite(colour: 6)
        placeSpark()
        drawSprite(colour: 5)
    }

    /// DRAW_ROBOT2_SCAN: a black bar with a light running back and forth (14 positions).
    private func drawScanner() {
        var add = CPU6502.Adder()
        m.lineX1 = add(m.robotX, 1)
        m.lineX2 = add(m.lineX1, 9)
        add = CPU6502.Adder()
        m.lineY1 = add(m.robotY, 7)
        m.lineY2 = add(m.lineY1, 1)
        m.lineColour = 4
        drawBox()
        m.spritePointer = m.dotSprite
        m.drawX = m.scanDX[m.scanPosition] &+ m.robotX
        m.drawY = m.robotY &+ 7
        drawSprite(colour: 5)
        m.scanPosition &-= 1
        if m.scanPosition & 0x80 != 0 { m.scanPosition = 0x0D }
    }

    /// DRAW_ROBOT3_PULSE: the levels' fourth robot, with symbols only they have.
    private func drawPulser() {
        (self as? RobotDrawing<LevelsSymbols>)?.drawPulse()
    }
}

nonisolated extension RobotDrawing where Map == LevelsSymbols {
    /// DRAW_ROBOT3_PULSE (levels only): three nested squares, the orange one moving inwards.
    fileprivate func drawPulse() {
        m.drawX = m.robotX &+ 3
        m.drawY = m.robotY &+ 3
        m.spritePointer = m.blankSprite
        drawSprite(colour: 4)
        m.pulsePhase &+= 1
        if m.pulsePhase >= 3 { m.pulsePhase = 0 }
        m.drawX &-= 1
        m.pulseIndex = m.pulseStart[m.pulsePhase]
        for square in 0 ..< 3 {
            if square > 0 { m.pulseIndex &+= 1 }
            m.spritePointer = m.squareSprites + 16 * square
            drawSprite(colour: m.pulseColours[m.pulseIndex])
        }
    }

}

nonisolated extension RobotDrawing {
    /// DRAW_ROBOT_PARTS: what every robot has: bumpers (lines in the bumpers'
    /// colours), thruster flames, grabbers, the antenna and its signal.
    private func drawParts(of robot: Robot) {
        for k in (0 ..< 4).reversed() {
            m.drawnThrusters[k] = m.robotThrusters[robot.state + k]
            m.drawnBumpers[k] = m.robotBumpers[robot.state + k]
            m.drawnGrabbers[k] = m.robotGrabbers[robot.grabbers + k]
        }
        m.antennaColour = m.objColour[robot.antennaObject]
        m.antennaSignal = m.robotBattery[robot.state] != 0 && m.objColour[robot.signalObject] == 5 ? 1 : 0

        var add = CPU6502.Adder()                           // bottom, top, left, right bumper
        m.lineX1 = add(m.robotX, 3)
        m.lineX2 = add(m.lineX1, 5)
        m.drawY = m.robotY &- 2
        m.lineColour = m.drawnBumpers[0]
        horizontalLine()
        m.lineColour = m.drawnBumpers[2]
        m.drawY = m.robotY &+ 0x12
        horizontalLine()
        m.lineColour = m.drawnBumpers[1]
        add = CPU6502.Adder()
        m.lineY1 = add(m.robotY, 3)
        m.lineY2 = add(m.lineY1, 9)
        m.drawX = m.robotX &- 2
        verticalLine()
        m.lineColour = m.drawnBumpers[3]
        m.drawX = m.robotX &+ 0x0D
        verticalLine()

        m.partsLoop = 3                                     // thrusters: up, right, down, left
        repeat {
            let k = Int(m.partsLoop), value = m.drawnThrusters[k]
            if value != 0 {
                let flames = 8 * (min(Int(value), 3) - 1)
                m.spritePointer = Int(m.flameSprites[flames + k]) | Int(m.flameSprites[flames + 4 + k]) << 8
                m.drawX = m.robotX &+ m.flameDX[k]
                m.drawY = m.robotY &+ m.flameDY[k]
                drawSprite(colour: 5)
            }
            m.partsLoop &-= 1
        } while m.partsLoop & 0x80 == 0

        m.partsLoop = 3                                     // grabbers
        repeat {
            let k = Int(m.partsLoop), value = m.drawnGrabbers[k]
            if value != 0 {
                m.spritePointer = sprite(Robot.grabberSprite(value, build))
                m.drawX = m.robotX &+ m.grabberDX[k]
                m.drawY = m.robotY &+ m.grabberDY[k]
                drawSprite(colour: 7)
            }
            m.partsLoop &-= 1
        } while m.partsLoop & 0x80 == 0

        m.spritePointer = m.antennaSprite
        m.drawX = m.robotX
        m.drawY = m.robotY &+ 0x10
        drawSprite(colour: m.antennaColour)
        if m.antennaSignal != 0 {
            m.spritePointer = m.signalSprite
            drawSprite(colour: 7)
        }
    }

    /// DRAW_RAINBOW: the window sprite plotted pixel by pixel from (x, y),
    /// RAINBOW_STEP units apart, each set pixel in the next of the colours 4-7
    /// (the colour also advances once per bit).  Keeps the 6502's carry where
    /// it ends up in memory.
    private func drawRainbow(x: UInt8, y: UInt8) {
        m.spritePointer = m.windowSprite
        var carry = m.rainbowStep >= 1                      // CMP #$01
        if m.rainbowStep != 1 { m.rainbowStep &+= 1 }
        m.rainbowX = x
        m.drawY = y
        m.rainbowRow = 0
        repeat {
            m.drawX = m.rainbowX
            m.rainbowBits = m[m.spritePointer + Int(m.rainbowRow)]
            repeat {
                let bit = m.rainbowBits & 0x80 != 0         // ROL
                m.rainbowBits = m.rainbowBits << 1 | (carry ? 1 : 0)
                if bit, m.drawY < 0xBE, m.drawX < 0x8B {
                    nextRainbowColour()
                    plot(colour: m.rainbowColour)
                }
                m.drawX = m.rainbowStep &+ m.drawX
                carry = nextRainbowColour()
                m.rainbowBit &-= 1
            } while m.rainbowBit & 0x80 == 0
            m.rainbowBit = 7
            m.drawY = m.rainbowStep &+ m.drawY
            m.rainbowRow &+= 1
            carry = false                                   // CPY #$10 below 16
        } while m.rainbowRow < 0x10
    }

    /// Next colour 4, 5, 6, 7, 4...; true when it wrapped (the carry the code leaves).
    @discardableResult
    private func nextRainbowColour() -> Bool {
        m.rainbowColour &+= 1
        guard m.rainbowColour >= 8 else { return false }
        m.rainbowColour = 4
        return true
    }

    /// SPARK_POSITION: a random spark position on robot 1.
    private func placeSpark() {
        m.drawX = m.sparkDX[random(below: 3)] &+ m.robotX
        m.drawY = m.sparkDY[random(below: 5)] &+ m.robotY
    }

    /// RANDOM_BELOW_A: a random number below n (n > 0), by subtraction.
    private func random(below n: UInt8) -> UInt8 {
        m.randomModulus = n
        var value = randomByte()
        while value >= n { value -= n }
        return value
    }

    /// RANDOM: 8 steps of the 16-bit shift register RANDOM_LOW/HIGH; returns the high byte.
    private func randomByte() -> UInt8 {
        for _ in 0 ..< 8 {
            let high = m.randomHigh
            let feedback: UInt8 = (high >> 5 ^ high >> 6) & 1
            let carry = m.randomLow >> 7
            m.randomLow = m.randomLow << 1 | feedback
            m.randomHigh = high << 1 | carry
        }
        return m.randomHigh
    }

    // MARK: inside

    /// DRAW_ROBOT_INTERIOR ($D72B in the levels): in a robot's interior room,
    /// the battery gauge, the robot's parts, the window and the switch.
    func drawRobotInterior() {
        guard let robot = Robot.all(build).first(where: { $0.interiorRoom == m.currentRoom }) else { return }
        m.drawnSwitch = m.robotSwitch[robot.state]
        drawBattery(charge: m.robotBattery[robot.state])
        drawInteriorParts(colour: robot.interiorColour)
    }

    /// DRAW_BATTERY: frame, cells and an orange bar of charge + 1 rows (none when empty).
    private func drawBattery(charge: UInt8) {
        m.drawnBattery = charge
        m.spritePointer = sprite(Robot.batteryFrame)
        m.drawX = 0x15
        m.drawY = 0x21
        drawSprite(colour: 7)
        m.spritePointer = sprite(Robot.batteryCells)
        m.drawX = 0x0E
        drawSprite(colour: 7)
        for row in 0 ..< 16 { m.batteryBar[row] = 0 }
        var row = m.drawnBattery
        if row != 0 {
            repeat {
                m.batteryBar[row] = 0x0C
                row &-= 1
            } while row & 0x80 == 0
        }
        m.spritePointer = m.batteryBar.address
        drawSprite(colour: 5)
    }

    /// DRAW_INTERIOR_PARTS: the 10 parts in the robot's colour, the window,
    /// and the switch (orange = on).
    private func drawInteriorParts(colour: UInt8) {
        m.drawnBattery = colour
        m.partIndex = 9
        repeat {
            let k = m.partIndex
            m.spritePointer = Int(m.partSpritesLow[k]) | Int(m.partSpritesHigh[k]) << 8
            m.drawX = m.partX[k]
            m.drawY = m.partY[k]
            drawSprite(colour: m.drawnBattery)
            m.partIndex &-= 1
        } while m.partIndex & 0x80 == 0
        m.spritePointer = m.windowSprite
        m.drawX = 0x76
        m.drawY = 0x8E
        drawSprite(colour: 7)
        let on = m.drawnSwitch != 0
        m.spritePointer = sprite(on ? Robot.switchOn : Robot.switchOff)
        m.drawY = 0x21
        drawSprite(colour: on ? 5 : 7)
    }
}
