import FirebaseCore
import FirebaseFirestore
import SwiftUI
import UIKit

struct AdminApprovalsView: View {

    @EnvironmentObject private var accountService: UserAccountService

    @State private var pendingReviews: [PendingIdentityReview] = []
    @State private var isLoading = false
    @State private var statusMessage = ""
    @State private var listener: ListenerRegistration?

    var body: some View {
        List {
            if !canUseAdminApprovals {
                Section {
                    Label("אין הרשאה לעמוד מפעיל", systemImage: "lock.fill")
                        .foregroundStyle(.red)
                }
            } else if pendingReviews.isEmpty && !isLoading {
                Section {
                    Text("אין משתמשים שממתינים לאישור כרגע")
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(pendingReviews) { review in
                    Section {
                        userDetails(for: review)

                        if let imageData = review.imageData,
                           let image = UIImage(data: imageData) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 280)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else if let imageURL = review.imageURL {
                            AsyncImage(url: imageURL) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxHeight: 280)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                case .failure:
                                    Label("לא ניתן לטעון את תמונת המסמך", systemImage: "photo.badge.exclamationmark")
                                        .foregroundStyle(.red)
                                default:
                                    ProgressView("טוען תמונה")
                                }
                            }
                        } else {
                            Label("לא נמצאה תמונת מסמך", systemImage: "photo.badge.exclamationmark")
                                .foregroundStyle(.red)
                        }

                        HStack {
                            Button {
                                reviewUser(review, approved: true)
                            } label: {
                                Label("אשר", systemImage: "checkmark.circle.fill")
                            }
                            .buttonStyle(.borderedProminent)

                            Button(role: .destructive) {
                                reviewUser(review, approved: false)
                            } label: {
                                Label("דחה", systemImage: "xmark.circle.fill")
                            }
                            .buttonStyle(.bordered)
                        }
                    } header: {
                        Text(review.profile.fullName.isEmpty ? "משתמש ללא שם" : review.profile.fullName)
                    }
                }
            }

            if !statusMessage.isEmpty {
                Section {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("אישורי משתמשים")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if isLoading {
                ProgressView("טוען בקשות")
                    .padding()
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .task {
            startListeningToPendingReviews()
        }
        .onDisappear {
            listener?.remove()
            listener = nil
        }
    }

    private func userDetails(for review: PendingIdentityReview) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("שם: \(review.profile.fullName)")
            Text("טלפון: \(review.profile.phone)")
            Text("אימייל: \(review.profile.email)")
            Text("אזור אחרון: \(review.profile.lastKnownArea)")
            Text("זמן המתנה: \(review.profile.waitingTimeText)")
        }
        .font(.subheadline)
        .textSelection(.enabled)
    }

    private func startListeningToPendingReviews() {
        guard canUseAdminApprovals else {
            pendingReviews = []
            statusMessage = "העמוד זמין רק למפעיל המורשה."
            return
        }

        guard FirebaseApp.app() != nil else {
            statusMessage = "Firebase לא מחובר."
            return
        }

        isLoading = true
        statusMessage = ""
        listener?.remove()

        listener = Firestore.firestore()
            .collection("users")
            .whereField("identityVerificationStatus", isEqualTo: "pending")
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    isLoading = false

                    if let error {
                        statusMessage = "שגיאה בטעינת בקשות: \(error.localizedDescription)"
                        return
                    }

                    pendingReviews = snapshot?.documents
                        .map { PendingIdentityReview(id: $0.documentID, data: $0.data()) }
                        .sorted {
                            ($0.profile.identitySubmittedAt ?? .distantPast) <
                            ($1.profile.identitySubmittedAt ?? .distantPast)
                        } ?? []
                }
            }
    }

    private func reviewUser(_ review: PendingIdentityReview, approved: Bool) {
        guard canUseAdminApprovals else {
            return
        }

        Task { @MainActor in
            do {
                try await accountService.reviewIdentity(userId: review.id, approved: approved)
                pendingReviews.removeAll { $0.id == review.id }
                statusMessage = approved ? "המשתמש אושר." : "המשתמש נדחה."
            } catch {
                statusMessage = "שגיאה בעדכון: \(error.localizedDescription)"
            }
        }
    }

    private var canUseAdminApprovals: Bool {
        accountService.isOperatorAuthenticated
    }
}

#Preview {
    NavigationStack {
        AdminApprovalsView()
            .environmentObject(UserAccountService.shared)
    }
}
