import SwiftUI
import UIKit

struct LogoMarkView: View {

    var size: CGFloat = 72
    var showsBackground: Bool = true

    var body: some View {
        ZStack {
            if showsBackground {
                Circle()
                    .fill(AppBrand.heroGradient)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.32), lineWidth: max(1, size * 0.012))
                    )
                    .overlay(
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Color.white.opacity(0.30), Color.white.opacity(0)],
                                    center: UnitPoint(x: 0.32, y: 0.26),
                                    startRadius: 0,
                                    endRadius: size * 0.55
                                )
                            )
                    )
                    .shadow(color: AppBrand.deepBlue.opacity(0.28), radius: size * 0.06, y: size * 0.03)
            }

            StarOfDavidShape()
                .stroke(
                    showsBackground ? AnyShapeStyle(Color.white) : AnyShapeStyle(AppBrand.starGradient),
                    style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round, lineJoin: .round)
                )
                .frame(width: size * 0.58, height: size * 0.58)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

enum AppBrand {
    static let navy = Color(red: 0.02, green: 0.09, blue: 0.22)
    static let deepBlue = Color(red: 0.01, green: 0.20, blue: 0.68)
    static let blue = Color(red: 0.07, green: 0.35, blue: 0.90)
    static let skyBlue = Color(red: 0.68, green: 0.87, blue: 1.0)
    static let ice = Color(red: 0.94, green: 0.98, blue: 1.0)
    static let page = Color(red: 0.97, green: 0.985, blue: 1.0)
    static let softBorder = Color(red: 0.82, green: 0.90, blue: 1.0)
    static let success = Color(red: 0.06, green: 0.62, blue: 0.39)
    static let danger = Color(red: 0.86, green: 0.10, blue: 0.17)
    static let heroGradient = LinearGradient(
        colors: [Color(red: 0.01, green: 0.20, blue: 0.68), Color(red: 0.20, green: 0.62, blue: 0.98)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    static let starGradient = LinearGradient(
        colors: [Color(red: 0.01, green: 0.20, blue: 0.68), Color(red: 0.12, green: 0.44, blue: 0.92)],
        startPoint: .top,
        endPoint: .bottom
    )
    static let surface = Color.white
    static let cardFill = Color.white
    static let secondaryText = Color(red: 0.28, green: 0.36, blue: 0.48)
    static let mutedText = Color(red: 0.45, green: 0.52, blue: 0.62)
    static let assistDisabled = Color(red: 0.78, green: 0.84, blue: 0.92)
    static let cardShadow = Color(red: 0.01, green: 0.20, blue: 0.68).opacity(0.10)
}

enum AppAppearance {
    static func configureGlobalChrome() {
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = UIColor(AppBrand.page)
        navAppearance.titleTextAttributes = [.foregroundColor: UIColor(AppBrand.navy)]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor(AppBrand.navy)]

        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance
        UINavigationBar.appearance().tintColor = UIColor(AppBrand.deepBlue)

        UITabBar.appearance().tintColor = UIColor(AppBrand.deepBlue)
        UITabBar.appearance().unselectedItemTintColor = UIColor(AppBrand.mutedText)

        UITextField.appearance().textColor = UIColor.black
        UITextView.appearance().textColor = UIColor.black
        UITextView.appearance().backgroundColor = .clear
    }
}

enum AppTypography {
    static let body = Color.black
    static let secondary = Color(red: 0.32, green: 0.36, blue: 0.42)
}

/// יישור לפי צד פיזי של המסך (באפליקציה RTL: leading = ימין, trailing = שמאל).
enum AppPhysicalAlignment {
    static let hebrew: Alignment = .leading
    static let latin: Alignment = .trailing
}

extension View {
    func appHebrewText() -> some View {
        self
            .foregroundStyle(AppTypography.body)
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, .rightToLeft)
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
    }

    func appHebrewSecondaryText() -> some View {
        self
            .foregroundStyle(AppTypography.secondary)
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, .rightToLeft)
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
    }

    func appHebrewHeadline() -> some View {
        self
            .foregroundStyle(AppBrand.navy)
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, .rightToLeft)
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
    }

    /// שדה עברית — placeholder והקלדה מימין. לשדות עם placeholder מובנה השתמשו ב-`AppFormTextField`.
    func appHebrewFormField() -> some View {
        self
            .foregroundStyle(Color.black)
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, .rightToLeft)
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
    }

    /// שדה latin — הקלדה משמאל לימין. לשדות עם placeholder מובנה השתמשו ב-`AppFormTextField`.
    func appLatinFormField() -> some View {
        self
            .foregroundStyle(Color.black)
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, .leftToRight)
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.latin)
    }

    /// שדה על רקע כהה — רק הטקסט שהוקלד לבן.
    func appDarkFormField() -> some View {
        self
            .foregroundStyle(Color.white)
            .tint(.white)
    }

    func appReadableFormSurface() -> some View {
        self
            .colorScheme(.light)
    }
}

/// סגנון הקלדה — placeholder תמיד מימין; הטקסט לפי סוג השדה.
enum AuthFormFieldKind {
    /// מייל / טלפון / קוד — placeholder מימין, הקלדה משמאל לימין.
    case latin
    /// שם / כינוי / הודעה — placeholder והקלדה מימין לשמאל.
    case hebrew
}

/// שדה טקסט אחיד — תיאור בעברית מימין; הקלדה לפי סוג השדה.
struct AppFormTextField: View {
    let placeholder: String
    @Binding var text: String
    var kind: AuthFormFieldKind = .latin
    var keyboardType: UIKeyboardType = .default
    var textContentType: UITextContentType?
    var usesRoundedBorder: Bool = true
    var font: Font?
    var latinTextAlignment: TextAlignment = .leading
    var latinTracking: CGFloat = 0

    var body: some View {
        ZStack(alignment: .leading) {
            inputField
                .keyboardType(keyboardType)

            if text.isEmpty {
                Text(placeholder)
                    .font(font ?? .body)
                    .foregroundStyle(Color(.placeholderText))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                    .padding(.leading, usesRoundedBorder ? 8 : 14)
                    .allowsHitTesting(false)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder
    private var inputField: some View {
        let base = styledField
            .foregroundStyle(Color.black)

        if usesRoundedBorder {
            base.textFieldStyle(.roundedBorder)
        } else {
            base
        }
    }

    @ViewBuilder
    private var styledField: some View {
        switch kind {
        case .latin:
            latinStyledField
        case .hebrew:
            hebrewStyledField
        }
    }

    @ViewBuilder
    private var latinStyledField: some View {
        let field = emptyBackedTextField
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .multilineTextAlignment(latinTextAlignment)
            .environment(\.layoutDirection, .leftToRight)
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.latin)

        if let font {
            field.font(font).tracking(latinTracking)
        } else {
            field
        }
    }

    @ViewBuilder
    private var hebrewStyledField: some View {
        let field = emptyBackedTextField
            .textInputAutocapitalization(.words)
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, .rightToLeft)
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

        if let font {
            field.font(font)
        } else {
            field
        }
    }

    @ViewBuilder
    private var emptyBackedTextField: some View {
        if let textContentType {
            TextField("", text: $text)
                .textContentType(textContentType)
        } else {
            TextField("", text: $text)
        }
    }
}

/// שם קודם — נשמר לתאימות עם מסכי ההרשמה.
typealias AuthFormTextField = AppFormTextField

extension View {
    func appSurfaceCard() -> some View {
        self
            .padding(16)
            .background(AppBrand.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppBrand.softBorder, lineWidth: 1)
            )
            .shadow(color: AppBrand.cardShadow, radius: 14, y: 8)
    }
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
                .rotationEffect(.degrees(180))
        }
        .accessibilityLabel("חזרה")
    }
}

struct AuthBackToolbar: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                AuthBackToolbarButton(action: action)
                    .padding(.top, 10)
                    .padding(.horizontal, 16)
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

/// מסך קבוע בלי גלילה — התוכן נחתך למסגרת המסך.
struct FixedScreenLayout<Content: View>: View {
    var alignment: Alignment = .top
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geo in
            content()
                .frame(width: geo.size.width, height: geo.size.height, alignment: alignment)
                .clipped()
        }
    }
}

struct MagenDavidWatermark: View {
    var size: CGFloat = 52
    var opacity: Double = 0.38

    var body: some View {
        StarOfDavidShape()
            .stroke(
                Color.white.opacity(opacity),
                style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round, lineJoin: .round)
            )
            .frame(width: size * 0.58, height: size * 0.58)
            .accessibilityHidden(true)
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

enum KeyboardDismiss {
    static func dismiss() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}

extension View {
    /// סגירת מקלדת בלחיצה על כל מקום במסך שאינו שדה הקלדה.
    func dismissKeyboardOnTapOutside() -> some View {
        background(GlobalKeyboardDismissInstaller())
    }
}

private struct GlobalKeyboardDismissInstaller: UIViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            guard let window = uiView.window else { return }
            context.coordinator.install(on: window)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var window: UIWindow?
        private var tapRecognizer: UITapGestureRecognizer?

        func install(on window: UIWindow) {
            guard self.window !== window else { return }

            if let tapRecognizer, let previousWindow = self.window {
                previousWindow.removeGestureRecognizer(tapRecognizer)
            }

            self.window = window
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            window.addGestureRecognizer(tap)
            tapRecognizer = tap
        }

        @objc private func handleTap() {
            window?.endEditing(true)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view: UIView? = touch.view
            while let current = view {
                if current is UITextField || current is UITextView {
                    return false
                }
                view = current.superview
            }
            return true
        }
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
