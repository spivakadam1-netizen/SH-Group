import SwiftUI

struct ProfileView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountService: UserAccountService
    @State private var nickname = ""
    @State private var saveMessage = ""
    @State private var isSavingNickname = false

    var body: some View {

        ScrollView {

            VStack(spacing: 20) {

                ZStack {
                    Circle()
                        .fill(AppBrand.heroGradient)
                        .frame(width: 104, height: 104)
                        .shadow(color: AppBrand.deepBlue.opacity(0.16), radius: 18, y: 10)

                    Image(systemName: "person.fill")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(.white)
                }

                Text("פרופיל")
                    .font(.system(size: 31, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.black)

                if let profile = accountService.currentProfile {
                    profileContent(profile)
                } else {
                    ProgressView("טוען פרטים")
                }
            }
            .padding()
        }
        .background(AppBrand.page)
        .navigationTitle("פרופיל")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            nickname = accountService.currentProfile?.nickname ?? ""
        }
        .onChange(of: accountService.currentProfile?.nickname ?? "") { value in
            nickname = value
        }
    }

    private func profileContent(_ profile: RegisteredUserProfile) -> some View {
        VStack(spacing: 14) {
            ProfileSectionView(
                title: "פרטי פרופיל",
                rows: compactRows([
                    ("שם מלא:", profile.fullName),
                    ("מייל:", profile.email.isEmpty ? profile.loginEmail : profile.email),
                    ("טלפון:", formattedPhone(profile.phone.isEmpty ? profile.loginPhone : profile.phone)),
                    ("כינוי:", nicknameDisplay(for: profile))
                ])
            )

            nicknameSection(profile)

            Button(role: .destructive) {
                accountService.resetForFreshAuthFlow()
            } label: {
                Label("התנתקות", systemImage: "rectangle.portrait.and.arrow.right")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
            }
            .buttonStyle(.bordered)
            .padding(.top, 8)
        }
        .textSelection(.enabled)
    }

    private func nicknameSection(_ profile: RegisteredUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("כינוי")
                .font(.headline)
                .foregroundStyle(Color.black)

            TextField("כינוי", text: $nickname, prompt: Text("כינוי").foregroundColor(.white.opacity(0.72)))
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(AppBrand.deepBlue)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .multilineTextAlignment(.leading)
                .environment(\.layoutDirection, .rightToLeft)
                .foregroundStyle(Color.white)
                .tint(Color.white)

            Button {
                guard !isSavingNickname else { return }
                isSavingNickname = true
                accountService.updateNickname(nickname)
                saveMessage = "הכינוי נשמר"
                isSavingNickname = false
            } label: {
                Label("שמור כינוי", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(AppBrand.heroGradient)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)

            if !saveMessage.isEmpty {
                Text(saveMessage)
                    .font(.caption.bold())
                    .foregroundStyle(.green)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AppBrand.softBorder, lineWidth: 1)
        )
    }

    private func compactRows(_ rows: [(String, String)]) -> [(String, String)] {
        rows.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func nicknameDisplay(for profile: RegisteredUserProfile) -> String {
        let trimmedNickname = profile.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedNickname.isEmpty ? "----" : trimmedNickname
    }

    private func formattedPhone(_ phone: String) -> String {
        let trimmedPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPhone.hasPrefix("+") else { return trimmedPhone }

        let digits = UserAccountService.normalizedPhone(trimmedPhone)
        if digits.hasPrefix("0"), digits.count == 10 {
            return "+972" + digits.dropFirst()
        }

        return trimmedPhone
    }
}

private struct ProfileSectionView: View {
    let title: String
    let rows: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity, alignment: .leading)

            ForEach(rows, id: \.0) { row in
                HStack(alignment: .top, spacing: 10) {
                    Text(row.0)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.black)
                        .frame(width: 132, alignment: .leading)

                    Text(row.1)
                        .font(.subheadline)
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AppBrand.softBorder, lineWidth: 1)
        )
        .shadow(color: AppBrand.deepBlue.opacity(0.05), radius: 12, y: 7)
    }
}

#Preview {
    ProfileView()
        .environmentObject(UserAccountService.shared)
}
