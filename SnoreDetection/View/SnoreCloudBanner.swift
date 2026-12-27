import SwiftUI

struct SnoreCloudBanner: View {
    let confidence: Double

    @State private var hasFloated = false
    @State private var animationStart = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let elapsed = context.date.timeIntervalSince(animationStart)
            let horizontalDrift = sin(elapsed * 2.0) * 62 + cos(elapsed * 3.1) * 25
            let verticalDrift = cos(elapsed * 1.7) * 38 + sin(elapsed * 2.8) * 18

            ZStack {
                Image(systemName: "cloud.fill")
                    .font(.system(size: 132))
                    .foregroundStyle(.white, .blue.opacity(0.75))
                    .shadow(color: .blue.opacity(0.3), radius: 10, y: 5)

                VStack(spacing: 3) {
                    Text("Ronc")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)

                    Text(String(format: "%.0f%%", confidence * 100))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .offset(y: 10)
            }
            .frame(width: 220, height: 150)
            .offset(
                x: horizontalDrift,
                y: verticalDrift + (hasFloated ? -230 : 0)
            )
            .opacity(hasFloated ? 0 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ronc detectat")
        .accessibilityValue(String(format: "%.0f%% de confiança", confidence * 100))
        .onAppear {
            animationStart = Date()
            withAnimation(.easeOut(duration: 1.8)) {
                hasFloated = true
            }
        }
    }
}
