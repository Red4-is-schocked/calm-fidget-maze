import SwiftUI
import QuartzCore

// MARK: - Model

@MainActor
final class BeatModel: ObservableObject {
    @Published var running = false
    @Published var bpm: Double = 70 { didSet { if running { restart() } } }
    @Published var verdict = "Tap with the pulse"
    @Published var combo = 0
    @Published var perfects = 0
    @Published var taps = 0
    @Published var bestCombo = UserDefaults.standard.integer(forKey: "beat.bestCombo")

    private(set) var lastBeat: CFTimeInterval = 0
    private var timer: Timer?
    var interval: TimeInterval { 60.0 / bpm }

    func toggle() { running ? stop() : start() }

    func start() {
        combo = 0; perfects = 0; taps = 0
        verdict = "Tap with the pulse"
        running = true
        restart()
    }

    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
    }

    private func restart() {
        timer?.invalidate()
        beat()
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.beat() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func beat() {
        lastBeat = CACurrentMediaTime()
        GameHaptics.shared.tick(0.2, sharpness: 0.3)   // quiet metronome
    }

    func tap() {
        guard running else { return }
        let now = CACurrentMediaTime()
        let sinceLast = now - lastBeat
        let untilNext = interval - sinceLast
        let offMs = min(sinceLast, untilNext) * 1000
        taps += 1

        if offMs <= 70 {
            perfects += 1; combo += 1
            verdict = "Perfect"
            GameHaptics.shared.doubleTick(1.0)
        } else if offMs <= 140 {
            combo += 1
            verdict = "Good"
            GameHaptics.shared.tick(0.7, sharpness: 0.7)
        } else {
            combo = 0
            verdict = sinceLast < untilNext ? "Too late" : "Too early"
            GameHaptics.shared.thud(0.4)
        }
        if combo > bestCombo {
            bestCombo = combo
            UserDefaults.standard.set(bestCombo, forKey: "beat.bestCombo")
        }
    }
}

// MARK: - View

struct BeatTapView: View {
    @StateObject private var model = BeatModel()

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.06, green: 0.08, blue: 0.12),
                                    Color(red: 0.04, green: 0.14, blue: 0.16)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Combo \(model.combo)").font(.title2.bold())
                        Text("Best \(model.bestCombo)").font(.caption).opacity(0.6)
                    }
                    Spacer()
                    Text(model.taps == 0 ? "–" : "\(Int(Double(model.perfects) / Double(model.taps) * 100))% perfect")
                        .font(.headline).opacity(0.8)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)

                Text(model.verdict)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))

                ZStack {
                    TimelineView(.animation) { tl in
                        let _ = tl.date
                        Canvas { ctx, size in
                            let c = CGPoint(x: size.width / 2, y: size.height / 2)
                            let target = min(size.width, size.height) * 0.20
                            let big = min(size.width, size.height) * 0.46
                            var progress = 1.0
                            if model.running {
                                progress = min(1, max(0, (CACurrentMediaTime() - model.lastBeat) / model.interval))
                            }
                            let r = target + (big - target) * CGFloat(1 - progress)
                            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - target, y: c.y - target, width: target * 2, height: target * 2)),
                                       with: .color(.white.opacity(0.9)), lineWidth: 4)
                            ctx.fill(Path(ellipseIn: CGRect(x: c.x - target, y: c.y - target, width: target * 2, height: target * 2)),
                                     with: .color(.white.opacity(0.06)))
                            if model.running {
                                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                                           with: .color(Color(red: 0.4, green: 0.9, blue: 0.9)), lineWidth: 6)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 340)
                .contentShape(Rectangle())
                .onTapGesture { model.tap() }

                VStack(spacing: 6) {
                    Text("\(Int(model.bpm)) BPM").font(.headline).foregroundStyle(.white)
                    Slider(value: $model.bpm, in: 50...120, step: 5)
                        .tint(.white)
                }
                .padding(.horizontal, 32)

                Button {
                    GameHaptics.shared.tick(0.6)
                    model.toggle()
                } label: {
                    Text(model.running ? "Stop" : "Start")
                        .font(.headline)
                        .padding(.horizontal, 40).padding(.vertical, 14)
                        .background(Capsule().fill(Color.white))
                        .foregroundColor(.black)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
        }
        .navigationTitle("Beat Tap")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear { GameHaptics.shared.prepare() }
        .onDisappear { model.stop() }
    }
}
