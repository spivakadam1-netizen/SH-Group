import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import SwiftUI

struct FriendChatView: View {

    let friendId: String
    let friendDisplayName: String

    @State private var messages: [FriendChatMessage] = []
    @State private var draft = ""
    @State private var errorMessage = ""
    @State private var listener: ListenerRegistration?

    private var chatId: String? {
        guard let currentUserId = Auth.auth().currentUser?.uid
            ?? UserDefaults.standard.string(forKey: "currentUserId") else {
            return nil
        }
        return FriendChatService.chatId(between: currentUserId, and: friendId)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(messages) { message in
                            FriendChatBubble(message: message)
                                .id(message.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last {
                        withAnimation {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }

            HStack(spacing: 10) {
                TextField("הודעה...", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .environment(\.layoutDirection, .rightToLeft)

                Button {
                    sendMessage()
                } label: {
                    Image(systemName: "paperplane.fill")
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(AppBrand.deepBlue)
                        .clipShape(Circle())
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding()
            .background(.ultraThinMaterial)
        }
        .background(AppBrand.page)
        .navigationTitle(friendDisplayName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            ensureChatDocument()
            startListening()
        }
        .onDisappear {
            listener?.remove()
            listener = nil
        }
    }

    private func ensureChatDocument() {
        guard FirebaseApp.app() != nil,
              let chatId,
              let currentUserId = Auth.auth().currentUser?.uid
            ?? UserDefaults.standard.string(forKey: "currentUserId") else {
            return
        }

        Firestore.firestore()
            .collection("chats")
            .document(chatId)
            .setData(
                [
                    "participants": [currentUserId, friendId].sorted(),
                    "updatedAt": Timestamp()
                ],
                merge: true
            )
    }

    private func startListening() {
        guard FirebaseApp.app() != nil, let chatId else {
            errorMessage = "אין משתמש מחובר"
            return
        }

        listener?.remove()
        listener = Firestore.firestore()
            .collection("chats")
            .document(chatId)
            .collection("messages")
            .order(by: "createdAt", descending: false)
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        errorMessage = error.localizedDescription
                        return
                    }
                    errorMessage = ""
                    messages = (snapshot?.documents ?? []).compactMap {
                        FriendChatMessage(id: $0.documentID, data: $0.data())
                    }
                }
            }
    }

    private func sendMessage() {
        guard FirebaseApp.app() != nil,
              let chatId,
              let currentUserId = Auth.auth().currentUser?.uid
            ?? UserDefaults.standard.string(forKey: "currentUserId") else {
            errorMessage = "אין משתמש מחובר"
            return
        }

        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        draft = ""
        errorMessage = ""

        let payload: [String: Any] = [
            "senderId": currentUserId,
            "text": text,
            "createdAt": Timestamp()
        ]

        let db = Firestore.firestore()
        db.collection("chats").document(chatId).collection("messages").addDocument(data: payload)
        db.collection("chats").document(chatId).setData(["updatedAt": Timestamp()], merge: true)
    }
}

struct FriendChatMessage: Identifiable {
    let id: String
    let senderId: String
    let text: String
    let createdAt: Date?

    init?(id: String, data: [String: Any]) {
        guard let text = data["text"] as? String,
              let senderId = data["senderId"] as? String else {
            return nil
        }
        self.id = id
        self.text = text
        self.senderId = senderId
        self.createdAt = (data["createdAt"] as? Timestamp)?.dateValue()
    }

    func isMine(currentUserId: String) -> Bool {
        senderId == currentUserId
    }
}

private struct FriendChatBubble: View {
    let message: FriendChatMessage

    private var currentUserId: String {
        Auth.auth().currentUser?.uid
            ?? UserDefaults.standard.string(forKey: "currentUserId")
            ?? ""
    }

    var body: some View {
        HStack {
            if message.isMine(currentUserId: currentUserId) {
                Spacer(minLength: 40)
            }

            Text(message.text)
                .font(.body)
                .foregroundStyle(message.isMine(currentUserId: currentUserId) ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    message.isMine(currentUserId: currentUserId)
                        ? AppBrand.deepBlue
                        : Color(.systemGray5)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            if !message.isMine(currentUserId: currentUserId) {
                Spacer(minLength: 40)
            }
        }
    }
}

enum FriendChatService {
    static func chatId(between userA: String, and userB: String) -> String {
        [userA, userB].sorted().joined(separator: "_")
    }
}
