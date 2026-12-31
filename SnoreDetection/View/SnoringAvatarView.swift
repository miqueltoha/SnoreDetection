//
//  SnoringAvatarView.swift
//  SnoreDetection
//

import SwiftUI

struct SnoringAvatarView: View {
    @State private var isAnimating = false
    @State private var showTitle = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.005, green: 0.005, blue: 0.035),
                    Color(red: 0.015, green: 0.015, blue: 0.10)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 34) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 0.36, green: 0.30, blue: 1.0).opacity(0.34),
                                    Color(red: 0.20, green: 0.10, blue: 0.62).opacity(0.08),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 12,
                                endRadius: 150
                            )
                        )
                        .frame(width: 290, height: 290)
                        .scaleEffect(isAnimating ? 1.04 : 0.98)
                        .opacity(isAnimating ? 0.95 : 0.72)

                    CrescentShape()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.76, green: 0.84, blue: 1.0),
                                    Color(red: 0.44, green: 0.32, blue: 1.0)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: FillStyle(eoFill: true)
                        )
                        .frame(width: 165, height: 165)
                        .shadow(
                            color: Color(red: 0.48, green: 0.36, blue: 1.0).opacity(0.70),
                            radius: isAnimating ? 22 : 14
                        )
                        .offset(y: isAnimating ? -4 : 4)

                    SoundWaveBars(isAnimating: isAnimating)
                        .frame(width: 116, height: 82)
                        .offset(x: 18, y: isAnimating ? -4 : 4)
                }

                Text("Healthy Sleep")
                    .font(.system(size: 42, weight: .light, design: .rounded))
                    .foregroundStyle(.white)
                    .opacity(showTitle ? 1 : 0)
                    .offset(y: showTitle ? 0 : 8)

                Spacer()
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) {
                isAnimating = true
            }

            withAnimation(.easeOut(duration: 1.0).delay(0.35)) {
                showTitle = true
            }
        }
    }
}

private struct CrescentShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: rect)

        let cutout = rect
            .insetBy(dx: rect.width * 0.22, dy: rect.height * 0.04)
            .offsetBy(dx: rect.width * 0.25, dy: -rect.height * 0.02)

        path.addEllipse(in: cutout)
        return path
    }

    var animatableData: CGFloat {
        get { 0 }
        set { }
    }
}

private struct SoundWaveBars: View {
    let isAnimating: Bool

    private let heights: [CGFloat] = [22, 46, 68, 46, 26]

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Array(heights.enumerated()), id: \.offset) { index, height in
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.72, green: 0.70, blue: 1.0),
                                Color(red: 0.47, green: 0.32, blue: 0.98)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 13, height: height)
                    .scaleEffect(y: isAnimating && index.isMultiple(of: 2) ? 1.12 : 0.92)
                    .animation(
                        .easeInOut(duration: 1.8)
                            .delay(Double(index) * 0.12)
                            .repeatForever(autoreverses: true),
                        value: isAnimating
                    )
            }
        }
    }
}
