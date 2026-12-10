import SwiftUI
import CoreMotion

// MARK: - Maze data

struct MazeCell {
    var top = true, right = true, bottom = true, left = true
    var visited = false
}

enum MazeGenerator {
    /// Recursive-backtracker maze plus a few extra openings so there are loops (less frustrating to tilt through).
    static func generate(cols: Int, rows: Int) -> [MazeCell] {
        var cells = Array(repeating: MazeCell(), count: cols * rows)
        var stack: [(Int, Int)] = [(0, 0)]
        cells[0].visited = true

        while let (x, y) = stack.last {
            var options: [(Int, Int, Int)] = []   // nx, ny, direction (0 top, 1 right, 2 bottom, 3 left)
            if y > 0 && !cells[(y - 1) * cols + x].visited { options.append((x, y - 1, 0)) }
            if x < cols - 1 && !cells[y * cols + x + 1].visited { options.append((x + 1, y, 1)) }
            if y < rows - 1 && !cells[(y + 1) * cols + x].visited { options.append((x, y + 1, 2)) }
            if x > 0 && !cells[y * cols + x - 1].visited { options.append((x - 1, y, 3)) }

            if let (nx, ny, d) = options.randomElement() {
                let a = y * cols + x, b = ny * cols + nx
                switch d {
                case 0: cells[a].top = false;    cells[b].bottom = false
                case 1: cells[a].right = false;  cells[b].left = false
                case 2: cells[a].bottom = false; cells[b].top = false
                default: cells[a].left = false;  cells[b].right = false
                }
                cells[b].visited = true
                stack.append((nx, ny))
            } else {
                stack.removeLast()
            }
        }

        if cols >= 3 && rows >= 3 {
            for _ in 0..<(cols * rows / 10) {
                let x = Int.random(in: 1..<(cols - 1)), y = Int.random(in: 1..<(rows - 1))
                let a = y * cols + x
                switch Int.random(in: 0..<4) {
                case 0: cells[a].top = false;    cells[(y - 1) * cols + x].bottom = false
                case 1: cells[a].right = false;  cells[y * cols + x + 1].left = false
                case 2: cells[a].bottom = false; cells[(y + 1) * cols + x].top = false
                default: cells[a].left = false;  cells[y * cols + x - 1].right = false
                }
            }
        }
        return cells
    }
}

// MARK: - Model (physics + motion)

final class MazeModel: NSObject, ObservableObject {
    @Published var pos = CGPoint.zero
    @Published var level = 1
    @Published var won = false
    @Published var elapsed: TimeInterval = 0
    @Published var motionAvailable = true
    @Published var bestLevel = UserDefaults.standard.integer(forKey: "maze.bestLevel")

    private(set) var cols = 0
    private(set) var rows = 0
    private(set) var cell: CGFloat = 0
    private(set) var origin = CGPoint.zero
    private(set) var walls: [CGRect] = []
    private(set) var wallPath = Path()
    private(set) var goal = CGPoint.zero
    private(set) var start = CGPoint.zero
    private(set) var radius: CGFloat = 0
    private(set) var clock: TimeInterval = 0

    /// Used only when the device has no motion hardware (Simulator): fed by a drag gesture.
    var manualTilt = CGVector.zero

    private var vel = CGVector.zero
    private var area = CGSize.zero
    private let motion = CMMotionManager()
    private var link: CADisplayLink?
    private var lastStamp: CFTimeInterval = 0
    private var ref = CGVector.zero
    private var needsCalibration = true
    private var lastImpactClock: TimeInterval = -1
    private var lastCellIndex = -1
    private var inWell = false

    // MARK: lifecycle

    func begin(area: CGSize) {
        guard area.width > 0, area.height > 0, link == nil else { return }
        self.area = area
        motionAvailable = motion.isDeviceMotionAvailable
        if motionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 60.0
            motion.startDeviceMotionUpdates()   // fuses gyroscope + accelerometer
        }
        buildLevel()
        GameHaptics.shared.prepare()
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stop() {
        link?.invalidate()
        link = nil
        motion.stopDeviceMotionUpdates()
        lastStamp = 0
    }

    func recenter() {
        needsCalibration = true
        GameHaptics.shared.tick(0.4, sharpness: 0.5)
    }

    func nextLevel() {
        level += 1
        buildLevel()
    }

    func newMaze() { buildLevel() }

    func resetGame() {
        level = 1
        buildLevel()
    }

    // MARK: level building

    private func buildLevel() {
        cols = min(5 + level, 11)
        cell = floor(area.width / CGFloat(cols))
        rows = max(5, Int(area.height / cell))
        origin = CGPoint(x: (area.width - cell * CGFloat(cols)) / 2,
                         y: (area.height - cell * CGFloat(rows)) / 2)
        radius = cell * 0.28

        let cells = MazeGenerator.generate(cols: cols, rows: rows)
        let t = max(3, cell * 0.09)
        var rects: [CGRect] = []
        for y in 0..<rows {
            for x in 0..<cols {
                let c = cells[y * cols + x]
                let x0 = origin.x + CGFloat(x) * cell, y0 = origin.y + CGFloat(y) * cell
                if c.top    { rects.append(CGRect(x: x0 - t / 2, y: y0 - t / 2, width: cell + t, height: t)) }
                if c.left   { rects.append(CGRect(x: x0 - t / 2, y: y0 - t / 2, width: t, height: cell + t)) }
                if y == rows - 1 && c.bottom { rects.append(CGRect(x: x0 - t / 2, y: y0 + cell - t / 2, width: cell + t, height: t)) }
                if x == cols - 1 && c.right  { rects.append(CGRect(x: x0 + cell - t / 2, y: y0 - t / 2, width: t, height: cell + t)) }
            }
        }
        walls = rects
        var p = Path()
        for r in rects { p.addRoundedRect(in: r, cornerSize: CGSize(width: t / 2, height: t / 2)) }
        wallPath = p

        func center(_ x: Int, _ y: Int) -> CGPoint {
            CGPoint(x: origin.x + (CGFloat(x) + 0.5) * cell, y: origin.y + (CGFloat(y) + 0.5) * cell)
        }
        goal = center(cols / 2, rows / 2)               // the target is the centre of the maze
        let corners = [(0, 0), (cols - 1, 0), (0, rows - 1), (cols - 1, rows - 1)]
        let c = corners.randomElement()!
        start = center(c.0, c.1)

        pos = start
        vel = .zero
        won = false
        inWell = false
        elapsed = 0
        lastCellIndex = -1
    }

    // MARK: frame loop

    @objc private func tick(_ l: CADisplayLink) {
        var dt = lastStamp == 0 ? 1.0 / 60.0 : l.timestamp - lastStamp
        lastStamp = l.timestamp
        dt = min(dt, 1.0 / 30.0)
        clock += dt

        if won {
            // glide into the exact centre
            let d = hypot(goal.x - pos.x, goal.y - pos.y)
            if d > 0.3 {
                pos = CGPoint(x: pos.x + (goal.x - pos.x) * min(1, CGFloat(dt) * 10),
                              y: pos.y + (goal.y - pos.y) * min(1, CGFloat(dt) * 10))
            }
            return
        }
        elapsed += dt

        // 1. tilt input
        var tilt = CGVector.zero
        if let d = motion.deviceMotion {
            if needsCalibration {
                ref = CGVector(dx: d.gravity.x, dy: d.gravity.y)
                needsCalibration = false
            }
            // gravity.x > 0 => right edge is lower; gravity.y > 0 => top edge is lower (screen y is flipped)
            tilt = CGVector(dx: d.gravity.x - ref.dx, dy: -(d.gravity.y - ref.dy))
        } else {
            tilt = manualTilt
        }
        let mag = hypot(tilt.dx, tilt.dy)
        if mag > 0.7 { tilt = CGVector(dx: tilt.dx / mag * 0.7, dy: tilt.dy / mag * 0.7) }

        // 2. integrate
        let gain = cell * 42
        let dtc = CGFloat(dt)
        vel.dx += tilt.dx * gain * dtc
        vel.dy += tilt.dy * gain * dtc

        // soft pull when close to the centre
        var p = pos
        let dg = hypot(goal.x - p.x, goal.y - p.y)
        if dg < cell * 0.55 {
            vel.dx += (goal.x - p.x) * 18 * dtc
            vel.dy += (goal.y - p.y) * 18 * dtc
            if !inWell { inWell = true; GameHaptics.shared.tick(0.55, sharpness: 0.3) }
        } else {
            inWell = false
        }

        let damp = max(0, 1 - 1.6 * dtc)
        vel.dx *= damp; vel.dy *= damp
        let maxSpeed = cell * 13
        let sp = hypot(vel.dx, vel.dy)
        if sp > maxSpeed { vel.dx *= maxSpeed / sp; vel.dy *= maxSpeed / sp }

        // 3. move with sub-steps + wall collisions
        let steps = 3
        var impact: CGFloat = 0
        for _ in 0..<steps {
            let h = dtc / CGFloat(steps)
            p.x += vel.dx * h
            p.y += vel.dy * h
            impact = max(impact, resolveWalls(&p))
        }
        pos = p

        if impact > cell * 1.5, clock - lastImpactClock > 0.08 {
            lastImpactClock = clock
            GameHaptics.shared.thud(Float(impact / (cell * 9)))
        }

        // 4. soft tick when crossing into a new cell
        let cx = Int((p.x - origin.x) / cell), cy = Int((p.y - origin.y) / cell)
        let idx = cy * cols + cx
        if idx != lastCellIndex {
            if lastCellIndex != -1 { GameHaptics.shared.tick(0.18, sharpness: 0.4) }
            lastCellIndex = idx
        }

        // 5. reached the centre?
        let dg2 = hypot(goal.x - p.x, goal.y - p.y)
        if dg2 < radius * 0.8 && hypot(vel.dx, vel.dy) < cell * 9 {
            won = true
            vel = .zero
            if level > bestLevel {
                bestLevel = level
                UserDefaults.standard.set(level, forKey: "maze.bestLevel")
            }
            GameHaptics.shared.success()
        }
    }

    /// Pushes the ball out of any wall it overlaps; returns the strongest impact speed.
    private func resolveWalls(_ p: inout CGPoint) -> CGFloat {
        var strongest: CGFloat = 0
        let r = radius
        let restitution: CGFloat = 0.35
        for w in walls {
            // cheap reject
            if p.x < w.minX - r || p.x > w.maxX + r || p.y < w.minY - r || p.y > w.maxY + r { continue }
            let qx = min(max(p.x, w.minX), w.maxX)
            let qy = min(max(p.y, w.minY), w.maxY)
            let dx = p.x - qx, dy = p.y - qy
            let d2 = dx * dx + dy * dy
            guard d2 < r * r else { continue }

            var nx: CGFloat, ny: CGFloat, d: CGFloat
            if d2 > 0.0001 {
                d = sqrt(d2); nx = dx / d; ny = dy / d
            } else {
                // centre ended up inside the wall: push along the shallow axis
                let ox = p.x - w.midX, oy = p.y - w.midY
                if abs(ox) / max(w.width, 1) > abs(oy) / max(w.height, 1) {
                    nx = ox >= 0 ? 1 : -1; ny = 0
                } else {
                    nx = 0; ny = oy >= 0 ? 1 : -1
                }
                d = 0
            }
            p.x += nx * (r - d)
            p.y += ny * (r - d)

            let vn = vel.dx * nx + vel.dy * ny
            if vn < 0 {
                vel.dx -= (1 + restitution) * vn * nx
                vel.dy -= (1 + restitution) * vn * ny
                strongest = max(strongest, -vn)
            }
        }
        return strongest
    }

    deinit { stop() }
}

// MARK: - View

struct TiltMazeView: View {
    @StateObject private var m = MazeModel()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.14),
                                    Color(red: 0.10, green: 0.07, blue: 0.22)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 8) {
                hud
                GeometryReader { geo in
                    ZStack {
                        Canvas { context, size in drawMaze(context) }
                        if m.won { winOverlay }
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { v in
                                guard !m.motionAvailable else { return }
                                m.manualTilt = CGVector(
                                    dx: (v.location.x - geo.size.width / 2) / geo.size.width * 1.4,
                                    dy: (v.location.y - geo.size.height / 2) / geo.size.height * 1.4)
                            }
                            .onEnded { _ in m.manualTilt = .zero }
                    )
                    .onAppear { m.begin(area: geo.size) }
                }
            }
        }
        .navigationTitle("Tilt Maze")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            m.stop()
        }
    }

    private var hud: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Level \(m.level)").font(.headline)
                Text("Best \(m.bestLevel)").font(.caption).opacity(0.6)
            }
            Spacer()
            Text(timeString)
                .font(.system(.title3, design: .monospaced))
            Spacer()
            Button { m.recenter() } label: { Image(systemName: "scope") }
            Button { m.newMaze() } label: { Image(systemName: "arrow.triangle.2.circlepath") }
        }
        .foregroundStyle(.white)
        .font(.title3)
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private var timeString: String {
        let s = Int(m.elapsed)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private var winOverlay: some View {
        VStack(spacing: 14) {
            Text("Centre reached").font(.title.bold())
            Text(timeString).font(.system(.title2, design: .monospaced)).opacity(0.8)
            Button {
                GameHaptics.shared.tick(0.6)
                m.nextLevel()
            } label: {
                Text("Next level")
                    .font(.headline)
                    .padding(.horizontal, 28).padding(.vertical, 12)
                    .background(Capsule().fill(Color.white))
                    .foregroundColor(.black)
            }
        }
        .foregroundStyle(.white)
        .padding(30)
        .background(RoundedRectangle(cornerRadius: 24).fill(.ultraThinMaterial))
        .transition(.scale)
    }

    private func drawMaze(_ ctx: GraphicsContext) {
        // goal
        let pulse = 0.5 + 0.5 * sin(m.clock * 3)
        for i in 0..<3 {
            let rr = m.cell * (0.18 + 0.12 * CGFloat(i)) + CGFloat(pulse) * 3
            let rect = CGRect(x: m.goal.x - rr, y: m.goal.y - rr, width: rr * 2, height: rr * 2)
            ctx.fill(Path(ellipseIn: rect), with: .color(Color.yellow.opacity(0.22 - 0.06 * Double(i))))
        }
        let core = m.radius * 0.55
        ctx.fill(Path(ellipseIn: CGRect(x: m.goal.x - core, y: m.goal.y - core, width: core * 2, height: core * 2)),
                 with: .color(Color.black.opacity(0.7)))
        ctx.stroke(Path(ellipseIn: CGRect(x: m.goal.x - core, y: m.goal.y - core, width: core * 2, height: core * 2)),
                   with: .color(.yellow), lineWidth: 2)

        // walls
        ctx.fill(m.wallPath, with: .color(Color.white.opacity(0.85)))

        // ball
        let r = m.radius
        let rect = CGRect(x: m.pos.x - r, y: m.pos.y - r, width: r * 2, height: r * 2)
        ctx.fill(Path(ellipseIn: rect.offsetBy(dx: 2, dy: 4)), with: .color(.black.opacity(0.35)))
        ctx.fill(Path(ellipseIn: rect),
                 with: .radialGradient(
                    Gradient(colors: [.white,
                                      Color(red: 0.35, green: 0.75, blue: 1.0),
                                      Color(red: 0.10, green: 0.30, blue: 0.80)]),
                    center: CGPoint(x: m.pos.x - r * 0.3, y: m.pos.y - r * 0.35),
                    startRadius: 0, endRadius: r * 1.5))
    }
}
