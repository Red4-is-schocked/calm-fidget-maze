import SwiftUI

// MARK: - Model

final class SafeModel: ObservableObject {
    @Published var rotation: Double = 0        // radians, clockwise rotation of the dial
    @Published var current = 0                 // number under the top marker
    @Published var pin = 0                     // pins already opened
    @Published var solved = false
    @Published var hint = "Turn the dial. Feel for the pin."

    let count = 100
    private(set) var targets: [Int] = []
    private var lastAngle: Double?
    private var lastNumber = 0

    init() { newLock() }

    func newLock(pins: Int = 3) {
        var t: [Int] = []
        var prev = 0
        while t.count < pins {
            let n = Int.random(in: 0..<count)
            if circDist(n, prev) >= 15 { t.append(n); prev = n }
        }
        targets = t
        pin = 0
        solved = false
        hint = "Turn the dial. Feel for the pin."
    }

    private func circDist(_ a: Int, _ b: Int) -> Int {
        let d = abs(a - b) % count
        return min(d, count - d)
    }

    private func number(for rotation: Double) -> Int {
        let raw = (-rotation / (2 * Double.pi)) * Double(count)
        let n = Int(raw.rounded()) % count
        return n < 0 ? n + count : n
    }

    /// `angle` is the touch angle around the dial centre (atan2).
    func drag(angle: Double) {
        guard !solved else { return }
        if let last = lastAngle {
            var d = angle - last
            while d > Double.pi { d -= 2 * Double.pi }
            while d < -Double.pi { d += 2 * Double.pi }
            rotation += d
            update()
        }
        lastAngle = angle
    }

    func endDrag() { lastAngle = nil }

    private func update() {
        let new = number(for: rotation)
        guard new != lastNumber else { return }

        let diff = ((new - lastNumber + 150) % count) - 50   // shortest signed step, -50...49
        let dir = diff >= 0 ? 1 : -1
        var n = lastNumber
        var hit = false
        for _ in 0..<abs(diff) {
            n = (n + dir + count) % count
            if n == targets[pin] { hit = true; break }
        }
        lastNumber = new
        current = new

        if hit {
            GameHaptics.shared.lockClick()
            pin += 1
            if pin >= targets.count {
                solved = true
                hint = "Safe cracked!"
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { GameHaptics.shared.success() }
            } else {
                hint = "Pin \(pin) dropped. Keep going."
            }
            return
        }

        // proximity feedback: stronger and sharper the closer you are
        let d = circDist(new, targets[pin])
        if d <= 10 {
            let k = Float(10 - d) / 10
            GameHaptics.shared.tick(0.25 + 0.75 * k, sharpness: 0.4 + 0.6 * k)
        } else {
            GameHaptics.shared.tick(0.12, sharpness: 0.3)
        }
    }
}

// MARK: - View

struct SafeCrackerView: View {
    @StateObject private var model = SafeModel()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.08, blue: 0.10),
                                    Color(red: 0.16, green: 0.12, blue: 0.10)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            GeometryReader { geo in
                let s = min(geo.size.width - 40, 360)
                VStack(spacing: 22) {
                    Text(model.hint)
                        .font(.headline)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.top, 8)

                    HStack(spacing: 10) {
                        ForEach(0..<model.targets.count, id: \.self) { i in
                            Circle()
                                .fill(i < model.pin ? Color.green : Color.white.opacity(0.2))
                                .frame(width: 16, height: 16)
                        }
                    }

                    dial(size: s)

                    if model.solved {
                        Button {
                            GameHaptics.shared.tick(0.6)
                            model.newLock()
                        } label: {
                            Text("New safe")
                                .font(.headline)
                                .padding(.horizontal, 28).padding(.vertical, 12)
                                .background(Capsule().fill(Color.white))
                                .foregroundColor(.black)
                        }
                    } else {
                        Text("Tip: close your eyes and trust your fingers")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Safe Cracker")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear { GameHaptics.shared.prepare() }
    }

    private func dial(size s: CGFloat) -> some View {
        ZStack {
            // rotating part
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.30), Color(white: 0.12)],
                                         center: .center, startRadius: 10, endRadius: s / 2))
                Circle().stroke(Color.white.opacity(0.25), lineWidth: 3)

                ForEach(0..<100, id: \.self) { i in
                    VStack {
                        Capsule()
                            .fill(Color.white.opacity(i % 10 == 0 ? 0.9 : 0.45))
                            .frame(width: i % 10 == 0 ? 3 : 1.5, height: i % 10 == 0 ? 16 : 9)
                        Spacer()
                    }
                    .padding(.top, 6)
                    .frame(width: s, height: s)
                    .rotationEffect(.degrees(Double(i) * 3.6))
                }
                ForEach(0..<10, id: \.self) { i in
                    VStack {
                        Text("\(i * 10)")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.top, 28)
                    .frame(width: s, height: s)
                    .rotationEffect(.degrees(Double(i) * 36))
                }
            }
            .frame(width: s, height: s)
            .rotationEffect(.radians(model.rotation))

            // fixed centre cap + readout
            Circle()
                .fill(Color(white: 0.08))
                .frame(width: s * 0.38, height: s * 0.38)
                .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 2))
            Text("\(model.current)")
                .font(.system(size: s * 0.16, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)

            // fixed top marker
            VStack {
                Image(systemName: "arrowtriangle.down.fill")
                    .foregroundStyle(.red)
                    .font(.title2)
                    .offset(y: -14)
                Spacer()
            }
            .frame(width: s, height: s)
        }
        .frame(width: s, height: s)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let a = atan2(v.location.y - s / 2, v.location.x - s / 2)
                    model.drag(angle: Double(a))
                }
                .onEnded { _ in model.endDrag() }
        )
    }
}
