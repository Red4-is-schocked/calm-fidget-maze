import UIKit
import CoreHaptics

/// Core Haptics wrapper with UIKit fallbacks.
/// Named `GameHaptics` so it never collides with the app's existing `Haptics` class.
final class GameHaptics {
    static let shared = GameHaptics()

    struct Beat {
        var time: TimeInterval
        var intensity: Float
        var sharpness: Float
        var duration: TimeInterval = 0   // > 0 => continuous event
    }

    private var engine: CHHapticEngine?
    private let supportsCore = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private let lightGen = UIImpactFeedbackGenerator(style: .light)
    private let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private let heavyGen = UIImpactFeedbackGenerator(style: .heavy)
    private let notifyGen = UINotificationFeedbackGenerator()

    private init() {
        guard supportsCore else { return }
        do {
            let e = try CHHapticEngine()
            e.isAutoShutdownEnabled = true
            e.resetHandler = { [weak self] in
                do { try self?.engine?.start() } catch { self?.engine = nil }
            }
            engine = e
            try e.start()
        } catch {
            engine = nil
        }
    }

    // MARK: - Core playback

    func play(_ beats: [Beat]) {
        guard let engine else { fallback(beats); return }
        let events: [CHHapticEvent] = beats.map { b in
            let params = [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: b.intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: b.sharpness)
            ]
            if b.duration > 0 {
                return CHHapticEvent(eventType: .hapticContinuous, parameters: params,
                                     relativeTime: b.time, duration: b.duration)
            }
            return CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: b.time)
        }
        do {
            try engine.start()   // no-op if already running; restarts after auto-shutdown
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            fallback(beats)
        }
    }

    private func fallback(_ beats: [Beat]) {
        guard let top = beats.map({ $0.intensity }).max() else { return }
        let gen = top > 0.7 ? heavyGen : (top > 0.4 ? mediumGen : lightGen)
        gen.impactOccurred(intensity: CGFloat(max(0.2, top)))
    }

    // MARK: - Vocabulary used by the games

    /// Small crisp click (dial notch, cell crossing, metronome).
    func tick(_ intensity: Float = 0.5, sharpness: Float = 0.8) {
        play([Beat(time: 0, intensity: intensity, sharpness: sharpness)])
    }

    /// Dull impact (ball hitting a wall).
    func thud(_ intensity: Float = 0.7) {
        let i = max(0.2, min(1, intensity))
        play([
            Beat(time: 0, intensity: i, sharpness: 0.35),
            Beat(time: 0.0, intensity: i * 0.5, sharpness: 0.1, duration: 0.07)
        ])
    }

    /// Short buzz.
    func rumble(duration: TimeInterval = 0.25, intensity: Float = 0.6) {
        play([Beat(time: 0, intensity: intensity, sharpness: 0.2, duration: duration)])
    }

    /// Two quick taps.
    func doubleTick(_ intensity: Float = 0.7) {
        play([
            Beat(time: 0, intensity: intensity, sharpness: 0.9),
            Beat(time: 0.09, intensity: intensity, sharpness: 0.9)
        ])
    }

    /// Rising celebration.
    func success() {
        guard engine != nil else { notifyGen.notificationOccurred(.success); return }
        play([
            Beat(time: 0.00, intensity: 0.4, sharpness: 0.6),
            Beat(time: 0.09, intensity: 0.6, sharpness: 0.7),
            Beat(time: 0.18, intensity: 0.9, sharpness: 0.8),
            Beat(time: 0.18, intensity: 0.5, sharpness: 0.2, duration: 0.3)
        ])
    }

    func failure() {
        guard engine != nil else { notifyGen.notificationOccurred(.error); return }
        play([
            Beat(time: 0.00, intensity: 1.0, sharpness: 0.3),
            Beat(time: 0.12, intensity: 0.8, sharpness: 0.2),
            Beat(time: 0.00, intensity: 0.6, sharpness: 0.1, duration: 0.25)
        ])
    }

    /// Heavy two-stage "clunk" of a safe pin dropping.
    func lockClick() {
        play([
            Beat(time: 0.00, intensity: 1.0, sharpness: 0.9),
            Beat(time: 0.07, intensity: 0.9, sharpness: 0.3),
            Beat(time: 0.07, intensity: 0.7, sharpness: 0.1, duration: 0.12)
        ])
    }

    /// Each Pulse Memory pad has its own haptic "texture".
    func pad(_ index: Int) {
        switch index {
        case 0: tick(0.6, sharpness: 1.0)                       // sharp tick
        case 1: doubleTick(0.7)                                  // double tap
        case 2: thud(1.0)                                        // heavy thud
        default: rumble(duration: 0.3, intensity: 0.7)          // buzz
        }
    }

    func prepare() {
        lightGen.prepare(); mediumGen.prepare(); heavyGen.prepare(); notifyGen.prepare()
        try? engine?.start()
    }
}
