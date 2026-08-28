import SwiftUI

enum AuthVerificationMethod: String, CaseIterable, Identifiable {
    case phone
    case email

    var id: String { rawValue }

    var title: String {
        switch self {
        case .phone:
            return "WhatsApp"
        case .email:
            return "מייל"
        }
    }

    var selectionHint: String {
        switch self {
        case .phone:
            return "קוד אימות יישלח ל-WhatsApp בטלפון שהזנת"
        case .email:
            return "קוד אימות יישלח לכתובת המייל שהזנת"
        }
    }
}

struct AuthMethodPicker: View {
    @Binding var method: AuthVerificationMethod
    var showsVerificationHeader = false
    var showsMethodHint = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsVerificationHeader {
                Text("אימות בעזרת")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppBrand.navy)
                    .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
            }

            HStack(spacing: 10) {
                ForEach(AuthVerificationMethod.allCases) { option in
                    Button {
                        method = option
                    } label: {
                        Text(option.title)
                            .font(.headline)
                            .foregroundStyle(method == option ? .white : AppBrand.deepBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(method == option ? AnyShapeStyle(AppBrand.heroGradient) : AnyShapeStyle(AppBrand.ice.opacity(0.7)))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(method == option ? Color.clear : AppBrand.softBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(option.selectionHint)
                }
            }

            if showsMethodHint {
                Text(method.selectionHint)
                    .font(.caption)
                    .foregroundStyle(AppTypography.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                    .animation(.easeInOut(duration: 0.2), value: method)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
