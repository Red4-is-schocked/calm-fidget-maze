import SwiftUI

// MARK: - Model

@MainActor
final class PulseModel: ObservableObject {
    enum Phase { case idle, showing, input, over }

    @Published var phase = Phase.idle
    @Published var lit: Int? = nil
    @Published var score = 0
    @Published var best = UserDefaults.standard.integer(forKey: "pulse.best")

    private var sequence: [Int] = []
    private var inputIndex = 0
    private var task: Task<Void, Never>?

    func start() {
        task?.cancel()
        score = 0
        sequence = [Int.random(in: 0..<4)]
        playSequence()
    }

    func stop() {
        task?.cancel()
        lit = nil
    }

    private func playSequence() {
        task?.cancel()
        phase = .showing
        inputIndex = 0
        let on = max(0.25, 0.45 - 0.02 * Double(score))
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard let self else { return }
            for p in self.sequence {
                if Task.isCancelled { return }
                self.lit = p
                GameHaptics.shared.pad(p)
                try? await Task.sleep(nanoseconds: UInt64(on * 1_000_000_000))
                self.lit = nil
                try? await Task.sleep(nanoseconds: 180_000_000)
            }
            if !Task.isCancelled { self.phase = .input }
        }
    }

    func tap(_ pad: Int) {
        guard phase == .input else { return }
        lit = pad
        GameHaptics.shared.pad(pad)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 160_000_000)
            if self?.lit == pad { self?.lit = nil }
        }

        if pad == sequence[inputIndex] {
            inputIndex += 1
            if inputIndex == sequence.count {
                score += 1
                if score > best {
                    best = score
                    UserDefaults.standard.set(best, forKey: "pulse.best")
                }
                sequence.append(Int.random(in: 0..<4))
                Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    GameHaptics.shared.success()
                    self?.playSequence()
                }
                phase = .showing   // block input during the gap
            }
        } else {
            phase = .over
            Task {
                try? await Task.sleep(nanoseconds: 200_000_000)
                GameHaptics.shared.failure()
            }
        }
    }
}

// MARK: - View

struct PulseMemoryView: View {
    @StateObject private var model = PulseModel()

    private let colors: [Color] = [
        Color(red: 0.30, green: 0.80, blue: 1.00),
        Color(red: 0.55, green: 0.95, blue: 0.55),
        Color(red: 1.00, green: 0.55, blue: 0.40),
        Color(red: 0.80, green: 0.50, blue: 1.00)
    ]
    private let names = ["Tick", "Double", "Thud", "Buzz"]

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.14),
                                    Color(red: 0.12, green: 0.06, blue: 0.20)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Score \(model.score)").font(.title2.bold())
                        Text("Best \(model.best)").font(.caption).opacity(0.6)
                    }
                    Spacer()
                    Text(status).font(.headline).opacity(0.85)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 16) {
                    ForEach(0..<4, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(colors[i].opacity(model.lit == i ? 1.0 : 0.28))
                            .overlay(
                                Text(names[i])
                                    .font(.headline)
                                    .foregroundStyle(.white.opacity(0.8))
                            )
                            .aspectRatio(1, contentMode: .fit)
                            .scaleEffect(model.lit == i ? 1.04 : 1)
                            .animation(.easeOut(duration: 0.12), value: model.lit)
                            .onTapGesture { model.tap(i) }
                    }
                }
                .padding(.horizontal, 24)

                if model.phase == .idle || model.phase == .over {
                    Button {
                        GameHaptics.shared.tick(0.6)
                        model.start()
                    } label: {
                        Text(model.phase == .over ? "Try again" : "Start")
                            .font(.headline)
                            .padding(.horizontal, 36).padding(.vertical, 14)
                            .background(Capsule().fill(Color.white))
                            .foregroundColor(.black)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
        }
        .navigationTitle("Pulse Memory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onAppear { GameHaptics.shared.prepare() }
        .onDisappear { model.stop() }
    }

    private var status: String {
        switch model.phase {
        case .idle: return "Watch, feel, repeat"
        case .showing: return "Watch & feel…"
        case .input: return "Your turn"
        case .over: return "Missed it"
        }
    }
}
