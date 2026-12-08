import CoreGraphics
import Foundation

@main
struct TelemetryPanelLayoutSmoke {
    static func main() throws {
        func near(_ a: CGFloat, _ b: CGFloat) { precondition(abs(a - b) < 0.000_01, "\(a) != \(b)") }
        let legacy = """
        {"panels":{"gravity":{"visible":true,"frame":{"x":0.66,"y":0.34,"w":0.31,"h":0.30},"hiddenContents":["longitudinalG"]}}}
        """
        let panel = TelemetryPanel.gravity
        var layout = try JSONDecoder().decode(TelemetryLayout.self, from: Data(legacy.utf8)).normalized()
        let old = layout.config(panel)
        precondition(old.frame == TelemetryFrame(panel.defaultFrame))
        precondition(old.shows(.lateralG) && !old.shows(.longitudinalG))
        precondition(old.gravityFill == 100 && old.gravityFillOpacity == 1)
        precondition(layout.leanScale == 45 && layout.speedFullScaleKPH == 120)
        var custom = old
        for (stored, effective) in [(-8, 0), (0, 0), (37, 37), (100, 100), (120, 100)] {
            custom.gravityFillPercent = stored
            layout.set(custom, for: panel)
            let saved = try JSONEncoder().encode(layout.normalized())
            let config = try JSONDecoder().decode(TelemetryLayout.self, from: saved).config(panel)
            precondition(config.gravityFill == effective && config.frame == old.frame)
            near(config.gravityFillOpacity, CGFloat(effective) / 100)
        }

        for canvas in [CGSize(width: 800, height: 386), CGSize(width: 600, height: 1024),
                       CGSize(width: 1024, height: 600), CGSize(width: 480, height: 272)] {
            let area = CGRect(origin: .zero, size: canvas).insetBy(dx: -0.001, dy: -0.001)
            let start = panel.rect(for: old.frame, in: canvas)
            near(start.width, start.height)
            near(start.minX, CGFloat(old.frame.x) * canvas.width)
            near(start.minY, CGFloat(old.frame.y) * canvas.height)
            let dragged = panel.resized(start, by: CGPoint(x: 23, y: -1), in: canvas)
            near(dragged.width, start.width + 11)
            near(dragged.height, dragged.width)
            for resize in [dragged, panel.resized(start, by: CGPoint(x: 9999, y: 9999), in: canvas),
                           panel.resized(start, by: CGPoint(x: -9999, y: -9999), in: canvas)] {
                precondition(area.contains(resize))
                let saved = panel.committedFrame(resize, in: canvas, resizing: true)
                let result = saved.rect(in: canvas) // serialized axes must also describe a square in pixels
                near(result.width, result.height)
                near(result.minX, start.minX); near(result.minY, start.minY)
                precondition(area.contains(result))
                precondition(result.width >= min(canvas.width, canvas.height) * 0.14 - 0.001)
                let edge = result.offsetBy(dx: canvas.width - result.maxX, dy: canvas.height - result.maxY)
                let moved = panel.rect(for: panel.committedFrame(edge, in: canvas, resizing: false), in: canvas)
                near(moved.width, result.width)
                near(moved.height, result.height)
                precondition(area.contains(moved))
            }
            let speed = TelemetryPanel.speed
            let original = speed.rect(for: TelemetryFrame(speed.defaultFrame), in: canvas)
            let resized = speed.resized(original, by: CGPoint(x: 12, y: -5), in: canvas)
            near(resized.width, original.width + 12); near(resized.height, original.height - 5)
            precondition(area.contains(speed.committedFrame(resized, in: canvas, resizing: true).rect(in: canvas)))
        }

        func g(_ lateral: Double?, _ longitudinal: Double?, lateralOn: Bool = true, longOn: Bool = true) -> GravityDialReading {
            GravityDialReading(lateral: lateral, longitudinal: longitudinal, showsLateral: lateralOn, showsLongitudinal: longOn)
        }
        let leftAccel = g(-0.24, 0.36)
        precondition(leftAccel.top == "0.36" && leftAccel.bottom == "0.00")
        precondition(leftAccel.left == "0.24" && leftAccel.right == "0.00")
        near(leftAccel.position!.x, -0.24); near(leftAccel.position!.y, -0.36)
        let rightBrake = g(0.43, -0.62)
        precondition(rightBrake.top == "0.00" && rightBrake.bottom == "0.62")
        precondition(rightBrake.left == "0.00" && rightBrake.right == "0.43")
        near(rightBrake.position!.x, 0.43); near(rightBrake.position!.y, 0.62)
        precondition(g(-0.0, 0).position == .zero && g(-0.0, 0).left == "0.00")
        precondition(!g(0.94, 0).isWarning && g(0.95, 0).isWarning && g(0.70, 0.65).isWarning)
        let edge = g(3, -4).position!
        near(edge.x, 0.6); near(edge.y, 0.8)
        let dot = GravityDialReading.markerRect(at: edge, in: CGRect(x: 10, y: 20, width: 124, height: 124))
        near(dot.midX, 72 + edge.x * 27.75); near(dot.midY, 82 + edge.y * 27.75)
        let noData = g(nil, .infinity)
        precondition(noData.position == nil && noData.left == "—" && noData.bottom == "—")
        let onlyLong = g(5, -0.8, lateralOn: false)
        precondition(onlyLong.position == CGPoint(x: 0, y: 0.8) && !onlyLong.isWarning)
        precondition(onlyLong.left == nil && onlyLong.right == nil && onlyLong.bottom == "0.80")
        precondition(g(0.4, 0.2, lateralOn: false, longOn: false).position == nil)

        let motion = GravityDialMotion(from: .zero, target: edge, start: 1)
        precondition(motion.position(at: 0.8) == .zero)
        let half = motion.position(at: 1.05)
        near(half.x, 0.3); near(half.y, 0.4)
        precondition(motion.position(at: 1.2) == edge)

        var gate = TelemetryPreviewRefreshGate()
        precondition(!gate.allow(at: 0, force: true))
        gate.isVisible = true
        precondition(gate.allow(at: 0))
        precondition(!gate.allow(at: 0.05))
        precondition(gate.allow(at: 0.11))
        gate.isEditing = true
        precondition(!gate.allow(at: 1, force: true))
        gate.isEditing = false
        precondition(gate.allow(at: 1, force: true))
        gate.isVisible = false
        precondition(!gate.allow(at: 9))
        gate.isVisible = true
        precondition(gate.allow(at: 9, force: true))
        print("Telemetry square geometry, legacy layouts, gravity opacity/directions/motion and refresh gating OK")
    }
}
