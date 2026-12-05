import SwiftUI

/// 「染の台所帖」のマスコット「そめまる」の差し替え可能なプレースホルダイラスト。
///
/// 店主から正式イラストを受領した際は、本ビュー内部の図形描画を公式アセット
/// （例：`Image("Somemaru")`）へ置き換えるだけで全画面に反映できます。
/// 装飾用途（空状態・アプリ情報画面など）に限定し、既定で `.accessibilityHidden(true)` を適用します。
public struct SomemaruView: View {
    private let size: CGFloat
    private let isDecorative: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    public init(size: CGFloat = 88, isDecorative: Bool = true) {
        self.size = size
        self.isDecorative = isDecorative
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(crestBackgroundStyle)

            Circle()
                .strokeBorder(crestRingColor, lineWidth: max(2, size * 0.04))

            Circle()
                .inset(by: size * 0.085)
                .strokeBorder(crestInnerRingColor, lineWidth: max(1, size * 0.015))

            VStack(spacing: size * 0.04) {
                HStack(spacing: size * 0.075) {
                    SteamWaveShape()
                        .stroke(
                            steamColor,
                            style: StrokeStyle(
                                lineWidth: max(1.5, size * 0.028),
                                lineCap: .round
                            )
                        )
                        .frame(width: size * 0.07, height: size * 0.16)

                    SteamWaveShape()
                        .stroke(
                            steamColor,
                            style: StrokeStyle(
                                lineWidth: max(1.5, size * 0.028),
                                lineCap: .round
                            )
                        )
                        .frame(width: size * 0.07, height: size * 0.2)
                        .offset(y: -size * 0.02)

                    SteamWaveShape()
                        .stroke(
                            steamColor,
                            style: StrokeStyle(
                                lineWidth: max(1.5, size * 0.028),
                                lineCap: .round
                            )
                        )
                        .frame(width: size * 0.07, height: size * 0.16)
                }

                VStack(spacing: 0) {
                    Capsule()
                        .fill(bowlRimColor)
                        .frame(width: size * 0.56, height: size * 0.065)

                    BowlBodyShape()
                        .fill(bowlFillColor)
                        .overlay {
                            BowlBodyShape()
                                .stroke(bowlRimColor, lineWidth: max(1, size * 0.016))
                        }
                        .frame(width: size * 0.52, height: size * 0.24)

                    RoundedRectangle(cornerRadius: size * 0.02)
                        .fill(bowlRimColor)
                        .frame(width: size * 0.24, height: size * 0.05)
                }
            }
            .offset(y: size * 0.02)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(isDecorative)
    }

    private var usesHighContrastSurface: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    private var crestBackgroundStyle: Color {
        if usesHighContrastSurface {
            return colorScheme == .dark
                ? Color(uiColor: .secondarySystemBackground)
                : Color(uiColor: .systemBackground)
        }
        return Color.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.12)
    }

    private var crestRingColor: Color {
        Color.accentColor
    }

    private var crestInnerRingColor: Color {
        usesHighContrastSurface
            ? Color.accentColor.opacity(0.75)
            : Color.accentColor.opacity(colorScheme == .dark ? 0.55 : 0.35)
    }

    private var bowlFillColor: Color {
        Color.accentColor.opacity(usesHighContrastSurface ? 1.0 : 0.88)
    }

    private var bowlRimColor: Color {
        colorScheme == .dark
            ? Color(uiColor: .label).opacity(0.9)
            : Color.accentColor
    }

    private var steamColor: Color {
        colorScheme == .dark
            ? Color.orange.opacity(usesHighContrastSurface ? 0.95 : 0.85)
            : Color.orange.opacity(usesHighContrastSurface ? 0.95 : 0.8)
    }
}

private struct BowlBodyShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX * 0.78, y: rect.maxY),
            control: CGPoint(x: rect.maxX * 0.96, y: rect.maxY * 0.85)
        )
        path.addLine(to: CGPoint(x: rect.maxX * 0.22, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control: CGPoint(x: rect.maxX * 0.04, y: rect.maxY * 0.85)
        )
        path.closeSubpath()
        return path
    }
}

private struct SteamWaveShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control1: CGPoint(x: rect.minX, y: rect.height * 0.68),
            control2: CGPoint(x: rect.maxX, y: rect.height * 0.32)
        )
        return path
    }
}
