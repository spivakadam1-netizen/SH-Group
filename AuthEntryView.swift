import SwiftUI

/// מסך פתיחה — בחירה בין הרשמה (משתמש חדש) להתחברות (משתמש קיים).
struct AuthEntryView: View {

    let onRegister: () -> Void
    let onLogin: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 40)

            LogoMarkView(size: 110)
                .shadow(color: AppBrand.deepBlue.opacity(0.16), radius: 18, y: 10)

            VStack(spacing: 8) {
                Text("ישראלה")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.deepBlue)

                Text("ישראלים ללא גבולות")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 14) {
                Button(action: onLogin) {
                    Text("התחברות")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(AppBrand.heroGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Text("משתמש/ת קיים/ה — אימות מייל או SMS")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button(action: onRegister) {
                    Text("הרשמה")
                        .font(.headline)
                        .foregroundStyle(AppBrand.deepBlue)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(AppBrand.softBorder, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)

                Text("משתמש/ת חדש/ה — פרטים, אימות, ת.ז./דרכון, אישור מפעיל")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBrand.page)
        .navigationTitle("כניסה")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        AuthEntryView(onRegister: {}, onLogin: {})
    }
}
