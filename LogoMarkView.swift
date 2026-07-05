import SwiftUI

struct LogoMarkView: View {

    var size: CGFloat = 72
    var showsBackground: Bool = true

    var body: some View {
        ZStack {
            if showsBackground {
                Circle()
                    .fill(AppBrand.heroGradient)
            }

            StarOfDavidShape()
                .stroke(
                    showsBackground ? .white : AppBrand.deepBlue,
                    style: StrokeStyle(lineWidth: size * 0.105, lineCap: .round, lineJoin: .round)
                )
                .frame(width: size * 0.58, height: size * 0.58)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

enum AppBrand {
    static let navy = Color(red: 0.02, green: 0.10, blue: 0.25)
    static let deepBlue = Color(red: 0.02, green: 0.23, blue: 0.72)
    static let blue = Color(red: 0.05, green: 0.36, blue: 0.90)
    static let skyBlue = Color(red: 0.70, green: 0.88, blue: 1.0)
    static let ice = Color(red: 0.94, green: 0.98, blue: 1.0)
    static let page = Color(red: 0.97, green: 0.985, blue: 1.0)
    static let softBorder = Color(red: 0.82, green: 0.90, blue: 1.0)
    static let success = Color(red: 0.06, green: 0.62, blue: 0.39)
    static let danger = Color(red: 0.86, green: 0.10, blue: 0.17)
    static let heroGradient = LinearGradient(
        colors: [Color(red: 0.02, green: 0.25, blue: 0.80), Color(red: 0.28, green: 0.75, blue: 1.0)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct AppIconButton: View {
    let icon: String

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(AppBrand.deepBlue)
            .frame(width: 46, height: 46)
            .background(.white)
            .clipShape(Circle())
            .overlay(Circle().stroke(AppBrand.softBorder, lineWidth: 1))
            .shadow(color: AppBrand.deepBlue.opacity(0.10), radius: 12, y: 6)
    }
}

struct AuthBackToolbarButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.right")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(AppBrand.deepBlue)
        }
        .accessibilityLabel("חזרה")
    }
}

struct AuthBackToolbar: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AuthBackToolbarButton(action: action)
                }
            }
    }
}

extension View {
    func authBackToolbar(action: @escaping () -> Void) -> some View {
        modifier(AuthBackToolbar(action: action))
    }
}

struct AppCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AppBrand.softBorder, lineWidth: 1)
            )
            .shadow(color: AppBrand.deepBlue.opacity(0.06), radius: 14, y: 8)
    }
}

private struct StarOfDavidShape: Shape {

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2

        addTriangle(to: &path, center: center, radius: radius, rotation: -.pi / 2)
        addTriangle(to: &path, center: center, radius: radius, rotation: .pi / 2)

        return path
    }

    private func addTriangle(to path: inout Path, center: CGPoint, radius: CGFloat, rotation: CGFloat) {
        let points = (0..<3).map { index in
            let angle = rotation + CGFloat(index) * 2 * .pi / 3
            return CGPoint(
                x: center.x + cos(angle) * radius,
                y: center.y + sin(angle) * radius
            )
        }

        path.move(to: points[0])
        path.addLine(to: points[1])
        path.addLine(to: points[2])
        path.closeSubpath()
    }
}

#Preview {
    VStack(spacing: 24) {
        LogoMarkView(size: 96)
        LogoMarkView(size: 220)
    }
    .padding()
    .background(Color(.systemGroupedBackground))
}
