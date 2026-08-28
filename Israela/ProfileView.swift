import SwiftUI

struct ProfileView: View {

    @EnvironmentObject private var accountService: UserAccountService
    @Namespace private var photoAnimation

    @State private var nickname = ""
    @State private var saveMessage = ""
    @State private var isSavingNickname = false
    @State private var photoMessage = ""
    @State private var isUploadingPhoto = false
    @State private var previewImageData: Data?
    @State private var isShowingCamera = false
    @State private var isShowingPhotoLibrary = false
    @State private var isShowingContactChange = false
    @State private var contactChangeInitialField: ProfileContactField?
    @State private var isShowingDeleteConfirmation = false
    @State private var isDeletingAccount = false
    @State private var deleteAccountMessage = ""
    @State private var isPhotoExpanded = false

    var body: some View {
        ZStack {
            ScrollView {
                VStack(spacing: 22) {
                    if let profile = accountService.currentProfile {
                        Text("פרופיל")
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .foregroundStyle(AppBrand.navy)
                            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

                        photoSection(profile)
                        detailsCard(profile)
                        legalSection
                        logoutButton
                        deleteAccountButton
                    } else {
                        ProgressView("טוען פרטים")
                            .tint(AppBrand.deepBlue)
                            .foregroundStyle(AppTypography.body)
                            .padding(.top, 40)
                    }
                }
                .padding(20)
                .padding(.bottom, 150)
            }
            .appReadableFormSurface()
            .background(AppBrand.page)

            if isPhotoExpanded, let profile = accountService.currentProfile {
                photoExpandedOverlay(profile)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .task {
            accountService.ensureProfileListenerRunning()
            await accountService.refreshCurrentProfileFromServer()
            nickname = accountService.currentProfile?.nickname ?? ""
            previewImageData = accountService.currentProfile?.profileImageData
        }
        .onAppear {
            nickname = accountService.currentProfile?.nickname ?? ""
            previewImageData = accountService.currentProfile?.profileImageData
        }
        .onChange(of: accountService.currentProfile?.nickname ?? "") { value in
            nickname = value
        }
        .onChange(of: accountService.currentProfile?.profileImageBase64 ?? "") { _ in
            previewImageData = accountService.currentProfile?.profileImageData
        }
        .onChange(of: isShowingContactChange) { showing in
            if !showing {
                contactChangeInitialField = nil
            }
        }
        .sheet(isPresented: $isShowingCamera) {
            ProfileImagePicker(source: .camera) { image in
                applyPickedImage(image)
            }
        }
        .sheet(isPresented: $isShowingPhotoLibrary) {
            ProfileImagePicker(source: .photoLibrary) { image in
                applyPickedImage(image)
            }
        }
        .sheet(isPresented: $isShowingContactChange) {
            if let profile = accountService.currentProfile {
                ProfileContactChangeView(
                    profile: profile,
                    initialField: contactChangeInitialField
                )
                .environmentObject(accountService)
            }
        }
        .confirmationDialog(
            "למחוק את החשבון לצמיתות?",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("מחק חשבון", role: .destructive) {
                deleteAccount()
            }
            Button("ביטול", role: .cancel) {}
        } message: {
            Text("הפעולה תמחק את הפרופיל, התמונה והנתונים שלך. לא ניתן לשחזר.")
        }
    }

    private func photoSection(_ profile: RegisteredUserProfile) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Button {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                    isPhotoExpanded = true
                }
            } label: {
                Group {
                    if !isPhotoExpanded {
                        ProfileAvatarView(
                            imageData: previewImageData ?? profile.profileImageData,
                            size: 96
                        )
                        .matchedGeometryEffect(id: "profilePhoto", in: photoAnimation)
                    } else {
                        Color.clear
                            .frame(width: 96, height: 96)
                    }
                }
            }
            .buttonStyle(.plain)
            .shadow(color: AppBrand.cardShadow, radius: 18, y: 10)
            .accessibilityLabel("תמונת פרופיל")

            Text("תמונה זאת תשמש את המשתמשים ברקע חירום")
                .font(.caption)
                .appHebrewSecondaryText()
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func photoExpandedOverlay(_ profile: RegisteredUserProfile) -> some View {
        ZStack {
            Color.black.opacity(0.48)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                        isPhotoExpanded = false
                    }
                }

            VStack(spacing: 22) {
                ProfileAvatarView(
                    imageData: previewImageData ?? profile.profileImageData,
                    size: 240
                )
                .matchedGeometryEffect(id: "profilePhoto", in: photoAnimation)
                .shadow(color: .black.opacity(0.22), radius: 24, y: 12)

                HStack(spacing: 12) {
                    Button {
                        isShowingPhotoLibrary = true
                    } label: {
                        Label(
                            previewImageData == nil && profile.profileImageData == nil ? "הוסף תמונה" : "החלף תמונה",
                            systemImage: "photo"
                        )
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        isShowingCamera = true
                    } label: {
                        Label("מצלמה", systemImage: "camera.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                    }
                    .buttonStyle(.bordered)
                }
                .environment(\.layoutDirection, .rightToLeft)

                if isUploadingPhoto {
                    ProgressView("שומר תמונה…")
                        .font(.caption)
                } else if !photoMessage.isEmpty {
                    Text(photoMessage)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(photoMessage.contains("נשמר") ? .green : .red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(24)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 28)
        }
    }

    private func detailsCard(_ profile: RegisteredUserProfile) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ProfileDetailRow(label: "שם מלא:", value: displayFullName(for: profile))

            ProfileDetailRow(
                label: "טלפון:",
                value: formattedPhone(displayPhone(for: profile))
            )

            ProfileDetailRow(
                label: "מייל:",
                value: displayEmail(for: profile)
            )

            HStack(spacing: 4) {
                Button {
                    contactChangeInitialField = .phone
                    isShowingContactChange = true
                } label: {
                    Text("החלף טלפון")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                }
                .buttonStyle(.plain)

                Text("/")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTypography.secondary)

                Button {
                    contactChangeInitialField = .email
                    isShowingContactChange = true
                } label: {
                    Text("החלף מייל")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

            VStack(alignment: .leading, spacing: 8) {
                Text("כינוי:")
                    .font(.subheadline.weight(.semibold))
                    .appHebrewText()

                HStack(spacing: 10) {
                    AppFormTextField(
                        placeholder: "לדוגמה: יוסי",
                        text: $nickname,
                        kind: .hebrew,
                        usesRoundedBorder: false
                    )
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(AppBrand.ice.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    Button {
                        guard !isSavingNickname else { return }
                        isSavingNickname = true
                        accountService.updateNickname(nickname)
                        saveMessage = "הכינוי נשמר"
                        isSavingNickname = false
                    } label: {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(AppBrand.deepBlue)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSavingNickname)
                    .accessibilityLabel("שמור כינוי")
                }
                .environment(\.layoutDirection, .rightToLeft)

                Text("הכינוי יוצג לחברים במקום השם המלא — במפה, ברשימה ובצ'אט")
                    .font(.caption)
                    .appHebrewSecondaryText()
                    .fixedSize(horizontal: false, vertical: true)

                if !saveMessage.isEmpty {
                    Text(saveMessage)
                        .font(.caption.bold())
                        .foregroundStyle(.green)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AppBrand.softBorder, lineWidth: 1)
        )
        .shadow(color: AppBrand.cardShadow, radius: 12, y: 7)
        .textSelection(.enabled)
    }

    private var legalSection: some View {
        HStack(spacing: 14) {
            if let termsURL = AppLegalLinks.termsOfUseURL {
                Link(destination: termsURL) {
                    Text("תנאי שימוש")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                }
            }

            if AppLegalLinks.termsOfUseURL != nil,
               AppLegalLinks.privacyPolicyURL != nil {
                Text("/")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTypography.secondary)
            }

            if let privacyURL = AppLegalLinks.privacyPolicyURL {
                Link(destination: privacyURL) {
                    Text("מדיניות")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                }
            }

            if AppLegalLinks.privacyPolicyURL != nil,
               AppLegalLinks.supportURL != nil || URL(string: "mailto:\(AppLegalLinks.supportEmail)") != nil {
                Text("/")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTypography.secondary)
            }

            if let supportURL = AppLegalLinks.supportURL {
                Link(destination: supportURL) {
                    Text("תמיכה")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                }
            } else if let mailURL = URL(string: "mailto:\(AppLegalLinks.supportEmail)") {
                Link(destination: mailURL) {
                    Text("תמיכה")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 4)
    }

    private var logoutButton: some View {
        Button(role: .destructive) {
            accountService.resetForFreshAuthFlow()
        } label: {
            Label("התנתקות", systemImage: "rectangle.portrait.and.arrow.right")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
        }
        .buttonStyle(.bordered)
        .padding(.top, 4)
    }

    private var deleteAccountButton: some View {
        VStack(spacing: 8) {
            Button(role: .destructive) {
                isShowingDeleteConfirmation = true
            } label: {
                Group {
                    if isDeletingAccount {
                        ProgressView()
                    } else {
                        Text("מחק חשבון")
                            .font(.caption.weight(.semibold))
                    }
                }
                .foregroundStyle(.red.opacity(0.85))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .disabled(isDeletingAccount)

            if !deleteAccountMessage.isEmpty {
                Text(deleteAccountMessage)
                    .font(.caption)
                    .foregroundStyle(deleteAccountMessage.contains("נמחק") ? .green : .red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.top, 8)
    }

    private func deleteAccount() {
        isDeletingAccount = true
        deleteAccountMessage = ""

        Task { @MainActor in
            defer { isDeletingAccount = false }
            do {
                try await accountService.deleteAccountPermanently()
                deleteAccountMessage = "החשבון נמחק — אפשר להירשם מחדש עם אותם הפרטים"
            } catch {
                deleteAccountMessage = (error as? LocalizedError)?.errorDescription ?? "מחיקת החשבון נכשלה"
            }
        }
    }

    private func displayPhone(for profile: RegisteredUserProfile) -> String {
        profile.resolvedPhone.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func displayEmail(for profile: RegisteredUserProfile) -> String {
        profile.resolvedEmail.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func displayFullName(for profile: RegisteredUserProfile) -> String {
        let name = profile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != "משתמש" {
            return name
        }

        if let draft = accountService.pendingRegistrationDraft {
            let draftName = draft.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !draftName.isEmpty {
                return draftName
            }
        }

        if let snapshot = UserDefaults.standard.dictionary(forKey: "authContactSnapshot") as? [String: String] {
            let storedName = (snapshot["fullName"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !storedName.isEmpty {
                return storedName
            }
        }

        return name == "משתמש" ? "" : name
    }

    private func formattedPhone(_ phone: String) -> String {
        guard !phone.isEmpty else { return "—" }

        let digits = UserAccountService.normalizedPhone(phone)
        guard digits.count == 10, digits.hasPrefix("0") else {
            return phone.hasPrefix("+") ? phone : phone
        }

        let prefix = digits.prefix(3)
        let middle = digits.dropFirst(3).prefix(3)
        let suffix = digits.dropFirst(6)
        return "\(prefix)-\(middle)-\(suffix)"
    }

    private func applyPickedImage(_ image: UIImage) {
        isUploadingPhoto = true
        photoMessage = ""

        guard let prepared = ProfilePhotoProcessor.prepareUpload(from: image) else {
            isUploadingPhoto = false
            photoMessage = "לא הצלחנו לעבד את התמונה"
            return
        }
        applyUploadedPhoto(preview: prepared.preview, uploadData: prepared.data)
    }

    private func applyUploadedPhoto(preview: UIImage, uploadData: Data) {
        previewImageData = preview.jpegData(compressionQuality: 0.9) ?? uploadData
        accountService.updateProfilePhoto(uploadData)
        isUploadingPhoto = false
        photoMessage = "התמונה נשמרה"
    }
}

private struct ProfileDetailRow: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTypography.body)

            Text(value.isEmpty ? "—" : value)
                .font(.subheadline)
                .foregroundStyle(value.isEmpty ? AppTypography.secondary : AppTypography.body)
                .multilineTextAlignment(.leading)
                .environment(\.layoutDirection, value.filter(\.isNumber).count >= 9 ? .leftToRight : .rightToLeft)
                .frame(maxWidth: .infinity, alignment: value.filter(\.isNumber).count >= 9 ? AppPhysicalAlignment.latin : AppPhysicalAlignment.hebrew)
        }
        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
    }
}

#Preview {
    ProfileView()
        .environmentObject(UserAccountService.shared)
}
