import SwiftUI
import PhotosUI
import UIKit
import FirebaseAuth
import FirebaseCore
import FirebaseFunctions
import FirebaseStorage

enum IdentityDocumentType: String, CaseIterable, Identifiable {
    case idCard
    case passport
    case license

    var id: String { rawValue }

    var hebrewTitle: String {
        switch self {
        case .idCard:
            return "תעודת זהות"
        case .passport:
            return "דרכון"
        case .license:
            return "רישיון"
        }
    }
}

struct IdentityUploadView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var accountService: UserAccountService

    @State private var selectedDocumentType: IdentityDocumentType = .idCard
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var selectedImageData: Data?
    @State private var previewImage: UIImage?
    @State private var statusMessage = ""
    @State private var isUploading = false

    private var canContinue: Bool {
        selectedImageData != nil && !isUploading
    }

    var body: some View {

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    LogoMarkView(size: 86)
                        .shadow(color: AppBrand.deepBlue.opacity(0.14), radius: 14, y: 8)

                    Text("אימות זהות")
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundStyle(AppBrand.navy)

                    Text("העלה תמונה של מסמך מזהה ישראלי")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("סוג מסמך")
                            .font(.subheadline.weight(.semibold))

                        Picker("סוג מסמך", selection: $selectedDocumentType) {
                            ForEach(IdentityDocumentType.allCases) { type in
                                Text(type.hebrewTitle).tag(type)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(AppBrand.softBorder, lineWidth: 1)
                            )
                    }

                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label(selectedImageData == nil ? "בחר תמונה" : "החלף תמונה", systemImage: "photo")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(AppBrand.heroGradient)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isUploading)

                    Button {
                        completeVerification()
                    } label: {
                        Group {
                            if isUploading {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text("שלח לאישור")
                            }
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(canContinue ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canContinue)

                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    Spacer(minLength: 24)
                }
                .padding(24)
            }
            .background(AppBrand.page)
            .navigationTitle("אימות זהות")
            .navigationBarTitleDisplayMode(.inline)
            .authBackToolbar {
                Task { @MainActor in
                    if accountService.identityStatus == .notSubmitted {
                        try? accountService.signOutForLoginOnly()
                    } else {
                        dismiss()
                    }
                }
            }
        }
        .task(id: selectedPhoto) {
            guard let selectedPhoto else {
                selectedImageData = nil
                previewImage = nil
                statusMessage = ""
                return
            }

            statusMessage = "טוען תמונה..."

            let processed = await IdentityPhotoLoader.load(from: selectedPhoto)
            if let processed {
                selectedImageData = processed.uploadData
                previewImage = processed.previewImage
                statusMessage = ""
            } else {
                selectedImageData = nil
                previewImage = nil
                statusMessage = "לא הצלחנו לפתוח את התמונה. נסה תמונה אחרת, צילום ישיר מהמצלמה, או שמור כ-JPEG."
            }
        }
        .onAppear {
            #if DEBUG
            #if targetEnvironment(simulator)
            UserAccountService.shared.approveSimulatorDemoIdentityIfNeeded()
            #endif
            #endif
        }
    }

    private func completeVerification() {
        guard !isUploading else { return }
        isUploading = true
        statusMessage = ""

        Task {
            do {
                let userId = try await UserAccountService.shared.ensureAuthenticatedUserId()
                UserDefaults.standard.set(userId, forKey: "currentUserId")

                guard let selectedImageData else {
                    await MainActor.run {
                        statusMessage = "בחר תמונה לפני השליחה."
                        isUploading = false
                    }
                    return
                }

                let compressedImageData = await Task.detached(priority: .userInitiated) {
                    IdentityImageProcessor.uploadReadyJPEG(from: selectedImageData)
                }.value

                guard let compressedImageData, !compressedImageData.isEmpty else {
                    await MainActor.run {
                        statusMessage = "לא הצלחנו להכין את התמונה. נסה תמונה אחרת."
                        isUploading = false
                    }
                    return
                }

                guard compressedImageData.count <= 900_000 else {
                    await MainActor.run {
                        statusMessage = "התמונה גדולה מדי. נסה צילום חדש."
                        isUploading = false
                    }
                    return
                }

                let storagePath = try await uploadIdentityImage(userId: userId, imageData: compressedImageData)
                try await submitIdentityForReview(storagePath: storagePath, documentType: selectedDocumentType)

                await MainActor.run {
                    UserDefaults.standard.set(true, forKey: "identityDocumentSelected")
                    UserDefaults.standard.set("pending", forKey: "identityVerificationStatus")
                    UserDefaults.standard.set(true, forKey: "registrationPendingApproval")
                    UserDefaults.standard.set(locationManager.generalArea, forKey: "lastKnownArea")
                    locationManager.syncLastKnownArea()
                    UserAccountService.shared.markIdentitySubmittedLocally()
                    statusMessage = "המסמך נשלח לאישור. אפשר להיכנס לאפליקציה רק אחרי אישור מפעיל."
                    isUploading = false
                }
            } catch {
                await MainActor.run {
                    UserDefaults.standard.set("notSubmitted", forKey: "identityVerificationStatus")
                    statusMessage = "שגיאה בשליחה: \(IdentityUploadError.userMessage(for: error))"
                    isUploading = false
                }
            }
        }
    }

    private func uploadIdentityImage(userId: String, imageData: Data) async throws -> String {
        guard FirebaseApp.app() != nil else {
            throw UserAccountService.UserAccountError.firebaseUnavailable
        }

        guard Auth.auth().currentUser?.uid == userId else {
            throw IdentityUploadError.notSignedIn
        }

        _ = try await Auth.auth().currentUser?.getIDToken(forcingRefresh: true)

        let storagePath = "identity/\(userId)/document.jpg"
        let storageRef = Storage.storage().reference(withPath: storagePath)

        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"

        let uploadMetadata = try await storageRef.putDataAsync(imageData, metadata: metadata)
        guard uploadMetadata.size > 0 else {
            throw IdentityUploadError.emptyUpload
        }

        return storagePath
    }

    private func submitIdentityForReview(storagePath: String, documentType: IdentityDocumentType) async throws {
        guard FirebaseApp.app() != nil else {
            throw UserAccountService.UserAccountError.firebaseUnavailable
        }

        let callable = Functions.functions().httpsCallable("submitIdentityForReview")
        _ = try await callable.call([
            "storagePath": storagePath,
            "identityDocumentType": documentType.rawValue
        ])
    }
}

private enum IdentityUploadError: LocalizedError {
    case notSignedIn
    case emptyUpload

    static func userMessage(for error: Error) -> String {
        if let uploadError = error as? IdentityUploadError {
            return uploadError.localizedDescription ?? "שגיאה בהעלאה."
        }

        let message = error.localizedDescription.lowercased()
        if message.contains("does not exist") || message.contains("object") && message.contains("not exist") {
            return "ההעלאה לשרת נכשלה. ודא שיש חיבור אינטרנט ונסה שוב."
        }
        if message.contains("permission") || message.contains("unauthorized") || message.contains("forbidden") {
            return "אין הרשאה להעלות קובץ. התחבר מחדש ונסה שוב."
        }
        if message.contains("unauthenticated") || message.contains("not signed in") {
            return "יש להתחבר מחדש לפני שליחת המסמך."
        }
        if message.contains("network") || message.contains("internet") || message.contains("offline") {
            return "אין חיבור לרשת. בדוק אינטרנט ונסה שוב."
        }
        if message.contains("timeout") || message.contains("timed out") {
            return "החיבור לשרת נמשך יותר מדי. נסה שוב."
        }
        if message.contains("cancel") {
            return "ההעלאה בוטלה. נסה שוב."
        }
        return "שגיאה בהעלאה. נסה שוב או בחר תמונה אחרת."
    }

    var errorDescription: String? {
        switch self {
        case .notSignedIn:
            return "יש להתחבר מחדש לפני שליחת המסמך."
        case .emptyUpload:
            return "הקובץ לא הועלה לשרת. נסה תמונה אחרת."
        }
    }
}

#Preview {
    IdentityUploadView()
        .environmentObject(AppLocationManager())
        .environmentObject(UserAccountService.shared)
}
