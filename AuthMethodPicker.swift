import SwiftUI

enum AuthVerificationMethod: String, CaseIterable, Identifiable {
    case phone
    case email

    var id: String { rawValue }

    var title: String {
        switch self {
        case .phone:
            return "SMS"
        case .email:
            return "מייל"
        }
    }

    var subtitle: String {
        switch self {
        case .phone:
            return "קוד ב-SMS לטלפון"
        case .email:
            return "6 ספרות אקראיות למייל"
        }
    }
}

struct AuthMethodPicker: View {
    @Binding var method: AuthVerificationMethod

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("איך לקבל את האימות?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppBrand.deepBlue)

            HStack(spacing: 10) {
                ForEach(AuthVerificationMethod.allCases) { option in
                    Button {
                        method = option
                    } label: {
                        VStack(spacing: 4) {
                            Text(option.title)
                                .font(.headline)
                            Text(option.subtitle)
                                .font(.caption2)
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(method == option ? .white : AppBrand.deepBlue)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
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
                }
            }
        }
    }
}
