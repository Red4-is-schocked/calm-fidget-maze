import SwiftUI

/// Entry screen for all the new games. Present it from your existing UI:
///
///     @State private var showGames = false
///     Button { showGames = true } label: { Image(systemName: "gamecontroller.fill") }
///         .fullScreenCover(isPresented: $showGames) { GamesHubView() }
struct GamesHubView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.05, green: 0.06, blue: 0.12),
                                        Color(red: 0.10, green: 0.08, blue: 0.20)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 14) {
                        NavigationLink { TiltMazeView() } label: {
                            card("Tilt Maze", "Tilt your phone to roll the ball to the centre", "circle.grid.cross.fill", .cyan)
                        }
                        NavigationLink { SafeCrackerView() } label: {
                            card("Safe Cracker", "Turn the dial and feel the pins with haptics", "lock.rotation", .orange)
                        }
                        NavigationLink { PulseMemoryView() } label: {
                            card("Pulse Memory", "Four pads, four haptic textures. Repeat the pattern", "square.grid.2x2.fill", .purple)
                        }
                        NavigationLink { BeatTapView() } label: {
                            card("Beat Tap", "Tap in time with the haptic metronome", "metronome.fill", .mint)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Calm Fidget")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func card(_ title: String, _ subtitle: String, _ icon: String, _ tint: Color) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundStyle(tint)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 14).fill(tint.opacity(0.18)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.leading)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.4))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}
