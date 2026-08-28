import SwiftUI

enum RobotVerificationDeliveryHint {
    case sms
    case whatsapp
    case email

    var message: String {
        switch self {
        case .sms:
            return "יישלח קוד WhatsApp לטלפון."
        case .whatsapp:
            return "אחרי אימות המייל — אימות ב-WhatsApp לטלפון."
        case .email:
            return "יישלח אימות למייל."
        }
    }
}

/// תיבת «אני לא רובוט» בסגנון reCAPTCHA — לפני שליחת קוד אימות.
struct RobotVerificationConsent: View {
    @Binding var isConfirmed: Bool
    var deliveryHint: RobotVerificationDeliveryHint = .sms

    @State private var isAnimatingCheck = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                guard !isConfirmed else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                    isAnimatingCheck = true
                    isConfirmed = true
                }
            } label: {
                HStack(spacing: 0) {
                    recaptchaCheckbox
                        .padding(.trailing, 14)

                    Text("אני לא רובוט")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.black)
                        .padding(.trailing, 12)

                    Spacer(minLength: 8)

                    recaptchaBadge
                        .padding(.leading, 10)
                }
                .frame(height: 58)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(Color(red: 0.82, green: 0.82, blue: 0.82), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.08), radius: 2, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .disabled(isConfirmed)
            .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private var recaptchaCheckbox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .strokeBorder(Color(red: 0.76, green: 0.76, blue: 0.76), lineWidth: 2)
                .background(Color.white)
                .frame(width: 28, height: 28)

            if isConfirmed {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(red: 0.05, green: 0.55, blue: 0.18))
                    .scaleEffect(isAnimatingCheck ? 1 : 0.4)
                    .opacity(isAnimatingCheck ? 1 : 0)
            }
        }
        .frame(width: 28, height: 28)
    }

    private var recaptchaBadge: some View {
        VStack(spacing: 2) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 22))
                .foregroundStyle(Color(red: 0.16, green: 0.45, blue: 0.85))

            Text("reCAPTCHA")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color(red: 0.45, green: 0.45, blue: 0.45))

            HStack(spacing: 4) {
                Text("פרטיות")
                Text("-")
                Text("תנאים")
            }
            .font(.system(size: 8))
            .foregroundStyle(Color(red: 0.55, green: 0.55, blue: 0.55))
        }
        .multilineTextAlignment(.center)
    }
}
