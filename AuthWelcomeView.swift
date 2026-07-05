import SwiftUI

struct AuthWelcomeView: View {

    @EnvironmentObject private var accountService: UserAccountService

    @State private var showRegistration = false
    @State private var showLogin = false

    private var registrationLocked: Bool {
        accountService.isRegistrationLocked
    }

    var body: some View {
        NavigationStack {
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

                Text("ברוכים הבאים")
                    .font(.title3)
                    .fontWeight(.semibold)
                    .padding(.top, 8)

                if registrationLocked {
                    Text("חשבונך ממתין לאישור. השתמש בהתחברות כדי לבדוק סטטוס — לא ניתן להירשם מחדש.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                VStack(spacing: 14) {
                    if !registrationLocked {
                        Button {
                            showRegistration = true
                        } label: {
                            Text("הרשמה")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 54)
                                .background(AppBrand.heroGradient)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        showLogin = true
                    } label: {
                        Text("התחברות")
                            .font(.headline)
                            .foregroundStyle(registrationLocked ? .white : AppBrand.deepBlue)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background {
                                if registrationLocked {
                                    AppBrand.heroGradient
                                } else {
                                    Color.white
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                if !registrationLocked {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(AppBrand.softBorder, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBrand.page)
            .navigationDestination(isPresented: $showRegistration) {
                RegistrationView()
            }
            .navigationDestination(isPresented: $showLogin) {
                LoginView()
            }
        }
    }
}

#Preview {
    AuthWelcomeView()
        .environmentObject(UserAccountService.shared)
}
