import Contacts
import ContactsUI
import FirebaseCore
import FirebaseFirestore
import MapKit
import SwiftUI

struct FriendsMapView: View {

    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var locationManager: AppLocationManager
    @State private var friends: [FriendMapPin] = []
    @State private var mapRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137),
        span: MKCoordinateSpan(latitudeDelta: 6.5, longitudeDelta: 6.5)
    )
    @State private var isLoading = false
    @State private var message = ""
    @State private var friendRequestsListener: ListenerRegistration?
    @State private var selectedAreaGroup: FriendAreaGroup?

    private var areaGroups: [FriendAreaGroup] {
        Dictionary(grouping: friends, by: \.area)
            .map { area, friends in
                FriendAreaGroup(area: area, friends: friends.sorted { $0.sortName < $1.sortName })
            }
            .sorted { $0.friends.count > $1.friends.count }
    }

    var body: some View {
        ZStack {
            Map(coordinateRegion: $mapRegion, annotationItems: areaGroups) { group in
                MapAnnotation(coordinate: group.coordinate) {
                    Button {
                        selectedAreaGroup = group
                    } label: {
                        VStack(spacing: 6) {
                            Text(group.area)
                                .font(.caption2.bold())
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.thinMaterial)
                                .clipShape(Capsule())

                        ZStack {
                            Circle()
                                .fill(AppBrand.deepBlue.gradient)
                                    .frame(width: group.markerSize, height: group.markerSize)
                                .overlay(Circle().stroke(.white, lineWidth: 3))
                                .shadow(color: .black.opacity(0.22), radius: 7, y: 4)

                                Text("\(group.friends.count)")
                                    .font(.system(size: group.numberFontSize, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                        }

                            Text(group.peopleText)
                            .font(.caption.bold())
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.thinMaterial)
                            .clipShape(Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(group.area), \(group.peopleText)")
                }
            }

            if isLoading {
                ProgressView("טוען חברים")
                    .padding()
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if friends.isEmpty {
                Text(message.isEmpty ? "אין עדיין חברים להצגה במפה" : message)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 24)
            }
        }
        .navigationTitle("מפת חברים")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            centerMapOnCurrentUser()
            startListeningToFriends()
        }
        .onReceive(locationManager.$currentCoordinate) { _ in
            centerMapOnCurrentUser()
        }
        .onDisappear {
            friendRequestsListener?.remove()
            friendRequestsListener = nil
        }
        .sheet(item: $selectedAreaGroup) { group in
            FriendsInAreaSheet(group: group)
        }
    }

    private func startListeningToFriends() {
        guard FirebaseApp.app() != nil else {
            message = "Firebase לא מחובר"
            return
        }

        guard let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            message = "אין משתמש מחובר"
            return
        }

        isLoading = true
        message = ""

        friendRequestsListener?.remove()
        friendRequestsListener = Firestore.firestore()
            .collection("friendRequests")
            .whereField("participants", arrayContains: currentUserId)
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        finishLoading(friends: [], message: FirestoreErrorMessages.friendly(error))
                        return
                    }

                    let friendIds = (snapshot?.documents ?? [])
                        .compactMap { document -> String? in
                            let data = document.data()
                            guard data["status"] as? String == "accepted",
                                  let participants = data["participants"] as? [String] else {
                                return nil
                            }

                            return participants.first { $0 != currentUserId }
                        }

                    loadUserPins(friendIds: Array(Set(friendIds)))
                }
            }
    }

    private func loadUserPins(friendIds: [String]) {
        var pins: [FriendMapPin] = []

        if let currentProfile = accountService.currentProfile,
           let selfPin = FriendMapPin.selfPin(profile: currentProfile) {
            pins.append(selfPin)
        }

        guard !friendIds.isEmpty else {
            finishLoading(friends: pins, message: pins.isEmpty ? "אין עדיין חברים להצגה במפה" : "")
            return
        }

        let group = DispatchGroup()
        var loadedPins = [FriendMapPin?](repeating: nil, count: friendIds.count)

        friendIds.enumerated().forEach { index, friendId in
            group.enter()
            Firestore.firestore()
                .collection("users")
                .document(friendId)
                .getDocument { snapshot, _ in
                    defer { group.leave() }
                    guard let data = snapshot?.data(),
                          let pin = FriendMapPin(id: friendId, data: data) else {
                        return
                    }
                    loadedPins[index] = pin
                }
        }

        group.notify(queue: .main) {
            pins.append(contentsOf: loadedPins.compactMap { $0 })
            finishLoading(
                friends: pins.sorted { $0.sortName < $1.sortName },
                message: pins.isEmpty ? "לחברים עדיין אין מיקום כללי" : ""
            )
        }
    }

    private func finishLoading(friends: [FriendMapPin], message: String) {
        DispatchQueue.main.async {
            self.friends = friends
            self.message = message
            self.isLoading = false

            if let userCoordinate = locationManager.preferredMapCenter {
                self.mapRegion = MKCoordinateRegion(
                    center: userCoordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.7, longitudeDelta: 0.7)
                )
            } else if let first = friends.first {
                self.mapRegion = MKCoordinateRegion(
                    center: first.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.7, longitudeDelta: 0.7)
                )
            }
        }
    }

    private func centerMapOnCurrentUser() {
        guard let coordinate = locationManager.preferredMapCenter else { return }
        mapRegion = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.7, longitudeDelta: 0.7)
        )
    }
}

struct FriendsHubView: View {

    @State private var pendingIncomingCount = 0
    @State private var pendingListener: ListenerRegistration?
    @State private var statusMessage = ""

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 5) {
                Text("החברים שלי")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.navy)

                Text("הזמנות, אישורים ומפת חברים")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)

                if pendingIncomingCount > 0 {
                    Label(pendingIncomingText, systemImage: "bell.badge.fill")
                        .font(.callout.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.red)
                        .clipShape(Capsule())
                        .padding(.top, 5)
                } else if !statusMessage.isEmpty {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 8)

            NavigationLink {
                AddFriendByPhoneView()
            } label: {
                FriendsActionBanner(icon: "phone.badge.plus", title: "הצעת חברות", subtitle: "לפי מספר טלפון")
            }

            NavigationLink {
                IncomingFriendRequestsView()
            } label: {
                FriendsActionBanner(
                    icon: "person.crop.circle.badge.checkmark",
                    title: "אישור הצעות",
                    subtitle: pendingIncomingCount > 0 ? pendingIncomingText : "אנשים ששלחו לך",
                    badgeCount: pendingIncomingCount
                )
            }

            NavigationLink {
                FriendsListView()
            } label: {
                FriendsActionBanner(icon: "person.2.fill", title: "החברים שלי", subtitle: "רשימת החברים")
            }

            Spacer()
        }
        .padding(18)
        .background(AppBrand.page)
        .navigationTitle("חברים")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startListeningForPendingRequests()
        }
        .onDisappear {
            pendingListener?.remove()
            pendingListener = nil
        }
    }

    private var pendingIncomingText: String {
        pendingIncomingCount == 1 ? "הצעה אחת ממתינה" : "\(pendingIncomingCount) הצעות ממתינות"
    }

    private func startListeningForPendingRequests() {
        guard FirebaseApp.app() != nil else {
            statusMessage = "Firebase לא מחובר"
            return
        }

        guard let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            statusMessage = "אין משתמש מחובר"
            return
        }

        statusMessage = ""
        pendingListener?.remove()
        pendingListener = Firestore.firestore()
            .collection("friendRequests")
            .whereField("toUserId", isEqualTo: currentUserId)
            .whereField("status", isEqualTo: "pending")
            .addSnapshotListener { snapshot, error in
                DispatchQueue.main.async {
                    if let error {
                        statusMessage = "שגיאה בטעינת הצעות: \(FirestoreErrorMessages.friendly(error))"
                        pendingIncomingCount = 0
                    } else {
                        statusMessage = ""
                        pendingIncomingCount = snapshot?.documents.count ?? 0
                    }
                }
            }
    }
}

struct AddFriendByPhoneView: View {

    @State private var phone = ""
    @State private var isSending = false
    @State private var message = ""
    @State private var isShowingContactPicker = false
    @State private var outgoingRequests: [OutgoingFriendRequestRow] = []
    @State private var outgoingMessage = ""
    @State private var outgoingListener: ListenerRegistration?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                searchCard
                outgoingRequestsSection
                Spacer(minLength: 16)
            }
            .padding(24)
        }
        .background(AppBrand.page)
        .navigationTitle("הצעת חברות")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startListeningToOutgoingRequests()
        }
        .onDisappear {
            outgoingListener?.remove()
            outgoingListener = nil
        }
        .sheet(isPresented: $isShowingContactPicker) {
            ContactPhonePicker { selectedPhone in
                phone = PhoneNumberFormatter.display(selectedPhone)
            }
        }
    }

    private var normalizedPhone: String {
        UserAccountService.normalizedPhone(phone)
    }

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("חיפוש איש קשר")
                .font(.headline)
                .foregroundStyle(AppBrand.navy)

            TextField("מספר טלפון", text: $phone)
                .keyboardType(.phonePad)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.leading)
                .environment(\.layoutDirection, .rightToLeft)
                .onChange(of: phone) { newValue in
                    let formatted = PhoneNumberFormatter.display(newValue)
                    if formatted != newValue {
                        phone = formatted
                    }
                }

            HStack(spacing: 10) {
                Button {
                    sendRequest()
                } label: {
                    if isSending {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                    } else {
                        Label("שלח הצעה", systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(normalizedPhone.isEmpty || isSending)

                Button {
                    isShowingContactPicker = true
                } label: {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.title3.bold())
                        .frame(width: 54, height: 50)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("בחר מאנשי קשר")
            }

            if !message.isEmpty {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(message.contains("נשלחה") || message.contains("בוטלה") ? .green : .red)
                    .multilineTextAlignment(.center)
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

    private var outgoingRequestsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("בקשות ששלחתי")
                .font(.headline)
                .foregroundStyle(AppBrand.navy)

            if outgoingRequests.isEmpty {
                Text(outgoingMessage.isEmpty ? "אין בקשות ממתינות" : outgoingMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(outgoingRequests) { request in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(request.recipientName)
                                .font(.headline)
                                .foregroundStyle(.primary)

                            Text(request.phone)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button(role: .destructive) {
                            cancelOutgoingRequest(request)
                        } label: {
                            Label("בטל", systemImage: "xmark.circle.fill")
                                .labelStyle(.iconOnly)
                                .font(.title3)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("בטל הצעת חברות")
                    }
                    .padding(.vertical, 8)

                    if request.id != outgoingRequests.last?.id {
                        Divider()
                    }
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
    }

    private func startListeningToOutgoingRequests() {
        guard FirebaseApp.app() != nil else {
            outgoingMessage = "Firebase לא מחובר"
            return
        }

        guard let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            outgoingMessage = "אין משתמש מחובר"
            return
        }

        outgoingMessage = ""
        outgoingListener?.remove()
        outgoingListener = Firestore.firestore()
            .collection("friendRequests")
            .whereField("fromUserId", isEqualTo: currentUserId)
            .whereField("status", isEqualTo: "pending")
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        finishOutgoingRequests([], message: FirestoreErrorMessages.friendly(error))
                        return
                    }

                    loadOutgoingRows(documents: snapshot?.documents ?? [])
                }
            }
    }

    private func loadOutgoingRows(documents: [QueryDocumentSnapshot]) {
        guard !documents.isEmpty else {
            finishOutgoingRequests([], message: "אין בקשות ממתינות")
            return
        }

        let group = DispatchGroup()
        var rows = [OutgoingFriendRequestRow?](repeating: nil, count: documents.count)

        documents.enumerated().forEach { index, document in
            let data = document.data()
            guard let recipientId = data["toUserId"] as? String else { return }

            group.enter()
            Firestore.firestore()
                .collection("users")
                .document(recipientId)
                .getDocument { snapshot, _ in
                    defer { group.leave() }
                    let userData = snapshot?.data() ?? [:]
                    let fallbackPhone = data["phone"] as? String ?? ""
                    rows[index] = OutgoingFriendRequestRow(
                        id: document.documentID,
                        recipientName: FriendNames.name(from: userData),
                        phone: userData["phone"] as? String ?? fallbackPhone
                    )
                }
        }

        group.notify(queue: .main) {
            let loadedRows = rows.compactMap { $0 }.sorted { $0.recipientName < $1.recipientName }
            finishOutgoingRequests(
                loadedRows,
                message: loadedRows.isEmpty ? "אין בקשות ממתינות" : ""
            )
        }
    }

    private func cancelOutgoingRequest(_ request: OutgoingFriendRequestRow) {
        Firestore.firestore()
            .collection("friendRequests")
            .document(request.id)
            .setData(
                [
                    "status": "cancelled",
                    "cancelledAt": Timestamp()
                ],
                merge: true
            ) { error in
                if let error {
                    finish(message: "שגיאה בביטול: \(error.localizedDescription)")
                } else {
                    finish(message: "ההצעה בוטלה")
                }
            }
    }

    private func finishOutgoingRequests(_ rows: [OutgoingFriendRequestRow], message: String) {
        DispatchQueue.main.async {
            self.outgoingRequests = rows
            self.outgoingMessage = message
        }
    }

    private func sendRequest() {
        guard FirebaseApp.app() != nil else {
            message = "Firebase לא מחובר"
            return
        }

        guard let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            message = "אין משתמש מחובר"
            return
        }

        isSending = true
        message = ""

        Firestore.firestore()
            .collection("users")
            .whereField("authPhoneNormalized", isEqualTo: normalizedPhone)
            .limit(to: 1)
            .getDocuments { snapshot, error in
                if let error {
                    finish(message: "שגיאה בחיפוש: \(error.localizedDescription)")
                    return
                }

                if let target = snapshot?.documents.first {
                    createFriendRequest(currentUserId: currentUserId, target: target)
                } else {
                    searchBySavedPhone(currentUserId: currentUserId)
                }
            }
    }

    private func searchBySavedPhone(currentUserId: String) {
        Firestore.firestore()
            .collection("users")
            .whereField("phone", isEqualTo: normalizedPhone)
            .limit(to: 1)
            .getDocuments { snapshot, error in
                if let error {
                    finish(message: "שגיאה בחיפוש: \(error.localizedDescription)")
                    return
                }

                guard let target = snapshot?.documents.first else {
                    finish(message: "לא נמצא משתמש עם המספר הזה. נסה לכתוב אותו כך: \(PhoneNumberFormatter.display(normalizedPhone))")
                    return
                }

                createFriendRequest(currentUserId: currentUserId, target: target)
            }
    }

    private func createFriendRequest(currentUserId: String, target: QueryDocumentSnapshot) {
        guard target.documentID != currentUserId else {
            finish(message: "אי אפשר לשלוח הצעה לעצמך")
            return
        }

        let requestId = [currentUserId, target.documentID].sorted().joined(separator: "_")
        Firestore.firestore()
            .collection("friendRequests")
            .document(requestId)
            .setData(
                [
                    "fromUserId": currentUserId,
                    "toUserId": target.documentID,
                    "participants": [currentUserId, target.documentID],
                    "status": "pending",
                    "phone": normalizedPhone,
                    "createdAt": Timestamp()
                ],
                merge: true
            ) { error in
                if let error {
                    finish(message: "שגיאה בשליחה: \(error.localizedDescription)")
                } else {
                    finish(message: "הצעת החברות נשלחה")
                }
            }
    }

    private func finish(message: String) {
        DispatchQueue.main.async {
            self.message = message
            self.isSending = false
        }
    }
}

private struct ContactPhonePicker: UIViewControllerRepresentable {

    let onSelectPhone: (String) -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        return picker
    }

    func updateUIViewController(_ uiViewController: CNContactPickerViewController, context: Context) {
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelectPhone: onSelectPhone)
    }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onSelectPhone: (String) -> Void

        init(onSelectPhone: @escaping (String) -> Void) {
            self.onSelectPhone = onSelectPhone
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contactProperty: CNContactProperty) {
            if let phoneNumber = contactProperty.value as? CNPhoneNumber {
                onSelectPhone(phoneNumber.stringValue)
            }
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            guard let phoneNumber = contact.phoneNumbers.first?.value else { return }
            onSelectPhone(phoneNumber.stringValue)
        }
    }
}

private enum PhoneNumberFormatter {
    static func display(_ value: String) -> String {
        let limited = UserAccountService.normalizedPhone(value)

        if limited.count <= 3 {
            return limited
        }

        if limited.count <= 6 {
            let prefix = limited.prefix(3)
            let rest = limited.dropFirst(3)
            return "\(prefix)-\(rest)"
        }

        let prefix = limited.prefix(3)
        let middle = limited.dropFirst(3).prefix(3)
        let suffix = limited.dropFirst(6)
        return "\(prefix)-\(middle)-\(suffix)"
    }
}

struct IncomingFriendRequestsView: View {

    @State private var requests: [FriendRequestRow] = []
    @State private var message = ""
    @State private var listener: ListenerRegistration?

    var body: some View {
        List {
            if requests.isEmpty {
                Text(message.isEmpty ? "אין הצעות חדשות" : message)
                    .foregroundStyle(.secondary)
            }

            ForEach(requests) { request in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(request.senderName)
                            .font(.headline)
                        Text(request.phone)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button("אשר") {
                        approve(request)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 6)
            }
        }
        .navigationTitle("אישור הצעות")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startListeningToRequests()
        }
        .onDisappear {
            listener?.remove()
            listener = nil
        }
    }

    private func startListeningToRequests() {
        guard FirebaseApp.app() != nil,
              let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            message = "אין משתמש מחובר"
            return
        }

        listener?.remove()
        listener = Firestore.firestore()
            .collection("friendRequests")
            .whereField("toUserId", isEqualTo: currentUserId)
            .whereField("status", isEqualTo: "pending")
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        finish(rows: [], message: FirestoreErrorMessages.friendly(error))
                        return
                    }

                    loadSenderRows(documents: snapshot?.documents ?? [])
                }
            }
    }

    private func loadSenderRows(documents: [QueryDocumentSnapshot]) {
        guard !documents.isEmpty else {
            finish(rows: [], message: "אין הצעות חדשות")
            return
        }

        let group = DispatchGroup()
        var rows = [FriendRequestRow?](repeating: nil, count: documents.count)

        documents.enumerated().forEach { index, document in
            guard let senderId = document.data()["fromUserId"] as? String else { return }

            group.enter()
            Firestore.firestore()
                .collection("users")
                .document(senderId)
                .getDocument { snapshot, _ in
                    defer { group.leave() }
                    let data = snapshot?.data() ?? [:]
                    rows[index] = FriendRequestRow(
                        id: document.documentID,
                        senderName: FriendNames.name(from: data),
                        phone: data["phone"] as? String ?? ""
                    )
                }
        }

        group.notify(queue: .main) {
            let loadedRows = rows.compactMap { $0 }.sorted { $0.senderName < $1.senderName }
            finish(rows: loadedRows, message: loadedRows.isEmpty ? "אין הצעות חדשות" : "")
        }
    }

    private func approve(_ request: FriendRequestRow) {
        Firestore.firestore()
            .collection("friendRequests")
            .document(request.id)
            .setData(["status": "accepted", "acceptedAt": Timestamp()], merge: true)
    }

    private func finish(rows: [FriendRequestRow], message: String) {
        DispatchQueue.main.async {
            self.requests = rows
            self.message = message
        }
    }
}

struct FriendsListView: View {

    @State private var friends: [FriendListRow] = []
    @State private var message = ""
    @State private var listener: ListenerRegistration?

    var body: some View {
        List {
            if friends.isEmpty {
                Text(message.isEmpty ? "אין עדיין חברים" : message)
                    .foregroundStyle(.secondary)
            }

            ForEach(friends) { friend in
                NavigationLink {
                    FriendChatView(
                        friendId: friend.id,
                        friendDisplayName: friend.chatDisplayName
                    )
                } label: {
                    HStack {
                        Image(systemName: "person.circle.fill")
                            .font(.title2)
                            .foregroundStyle(AppBrand.deepBlue)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(friend.chatDisplayName)
                                .font(.headline)

                            Text("כינוי: \(friend.nicknameDisplay)")
                                .font(.subheadline)
                                .foregroundStyle(.primary)

                            Text("מיקום: \(friend.area)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .foregroundStyle(AppBrand.deepBlue.opacity(0.7))
                    }
                    .padding(.vertical, 6)
                }
                .swipeActions(edge: .leading) {
                    Button(role: .destructive) {
                        removeFriend(friend)
                    } label: {
                        Label("הסר", systemImage: "person.crop.circle.badge.xmark")
                    }
                }
            }
        }
        .navigationTitle("החברים שלי")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startListeningToFriends()
        }
        .onDisappear {
            listener?.remove()
            listener = nil
        }
    }

    private func startListeningToFriends() {
        guard FirebaseApp.app() != nil,
              let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            message = "אין משתמש מחובר"
            return
        }

        listener?.remove()
        listener = Firestore.firestore()
            .collection("friendRequests")
            .whereField("participants", arrayContains: currentUserId)
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        finish(friends: [], message: FirestoreErrorMessages.friendly(error))
                        return
                    }

                    let friendRequests = (snapshot?.documents ?? [])
                        .compactMap { document -> (requestId: String, friendId: String)? in
                            guard document.data()["status"] as? String == "accepted",
                                  let participants = document.data()["participants"] as? [String] else {
                                return nil
                            }
                            guard let friendId = participants.first(where: { $0 != currentUserId }) else {
                                return nil
                            }
                            return (document.documentID, friendId)
                        }

                    loadFriendProfiles(requests: friendRequests)
                }
            }
    }

    private func loadFriendProfiles(requests: [(requestId: String, friendId: String)]) {
        guard !requests.isEmpty else {
            finish(friends: [], message: "אין עדיין חברים")
            return
        }

        let group = DispatchGroup()
        var loaded = [FriendListRow?](repeating: nil, count: requests.count)

        requests.enumerated().forEach { index, request in
            group.enter()
            Firestore.firestore()
                .collection("users")
                .document(request.friendId)
                .getDocument { snapshot, _ in
                    defer { group.leave() }
                    guard let data = snapshot?.data() else {
                        return
                    }
                    loaded[index] = FriendListRow(
                        requestId: request.requestId,
                        userId: request.friendId,
                        data: data
                    )
                }
        }

        group.notify(queue: .main) {
            let friends = loaded.compactMap { $0 }.sorted { $0.fullName < $1.fullName }
            finish(friends: friends, message: friends.isEmpty ? "אין עדיין חברים" : "")
        }
    }

    private func removeFriend(_ friend: FriendListRow) {
        let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") ?? ""

        Firestore.firestore()
            .collection("friendRequests")
            .document(friend.requestId)
            .setData(
                [
                    "status": "removed",
                    "removedAt": Timestamp(),
                    "removedByUserId": currentUserId
                ],
                merge: true
            ) { error in
                DispatchQueue.main.async {
                    if let error {
                        message = "שגיאה בהסרת חבר: \(error.localizedDescription)"
                    } else {
                        message = "החבר הוסר"
                    }
                }
            }
    }

    private func finish(friends: [FriendListRow], message: String) {
        DispatchQueue.main.async {
            self.friends = friends
            self.message = message
        }
    }
}

private struct FriendsActionBanner: View {
    let icon: String
    let title: String
    let subtitle: String
    var badgeCount: Int = 0

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(AppBrand.heroGradient)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title3.bold())
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            HStack(spacing: 10) {
                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                        .frame(minWidth: 34, minHeight: 34)
                        .background(Color.red)
                        .clipShape(Circle())
                        .accessibilityLabel("\(badgeCount) הצעות ממתינות")
                }

                Image(systemName: "chevron.left")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AppBrand.softBorder, lineWidth: 1)
        )
        .shadow(color: AppBrand.deepBlue.opacity(0.05), radius: 12, y: 7)
    }
}

private struct FriendMapPin: Identifiable {
    let id: String
    let name: String
    let area: String
    let coordinate: CLLocationCoordinate2D
    let sortName: String

    init?(id: String, data: [String: Any]) {
        let area = FriendAreaResolver.displayArea(from: data)
        guard let coordinate = FriendAreaResolver.coordinate(from: data, area: area) else {
            return nil
        }

        self.id = id
        self.name = FriendNames.name(from: data)
        self.area = area ?? "מיקום כללי"
        self.coordinate = coordinate
        self.sortName = self.name
    }

    private init(id: String, name: String, area: String, coordinate: CLLocationCoordinate2D, sortName: String) {
        self.id = id
        self.name = name
        self.area = area
        self.coordinate = coordinate
        self.sortName = sortName
    }

    static func selfPin(profile: RegisteredUserProfile) -> FriendMapPin? {
        var data: [String: Any] = [
            "lastKnownArea": profile.lastKnownArea,
            "pushArea": profile.pushArea
        ]

        if let latitude = profile.lastAreaLatitude {
            data["lastAreaLatitude"] = latitude
        }

        if let longitude = profile.lastAreaLongitude {
            data["lastAreaLongitude"] = longitude
        }

        let area = FriendAreaResolver.displayArea(from: data) ?? profile.lastKnownArea
        guard let coordinate = FriendAreaResolver.coordinate(from: data, area: area) else {
            return nil
        }

        return FriendMapPin(
            id: "self-\(profile.id)",
            name: "אני",
            area: area.isEmpty ? "מיקום כללי" : area,
            coordinate: coordinate,
            sortName: "000"
        )
    }
}

private struct FriendAreaGroup: Identifiable {
    let area: String
    let friends: [FriendMapPin]

    var id: String {
        area
    }

    var coordinate: CLLocationCoordinate2D {
        CoordinateAveraging.average(friends.map(\.coordinate))
    }

    var peopleText: String {
        friends.count == 1 ? "חבר אחד" : "\(friends.count) חברים"
    }

    var markerSize: CGFloat {
        min(92, 56 + CGFloat(friends.count) * 8)
    }

    var numberFontSize: CGFloat {
        min(40, 26 + CGFloat(friends.count) * 3)
    }
}

private struct FriendsInAreaSheet: View {
    let group: FriendAreaGroup

    var body: some View {
        NavigationStack {
            List(group.friends) { friend in
                HStack(spacing: 12) {
                    Image(systemName: friend.id.hasPrefix("self-") ? "person.fill.checkmark" : "person.fill")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(AppBrand.deepBlue.gradient)
                        .clipShape(Circle())

                    VStack(alignment: .leading, spacing: 4) {
                        Text(friend.name)
                            .font(.headline)

                        Text(group.area)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            .navigationTitle(group.peopleText)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

private enum CoordinateAveraging {
    static func average(_ coordinates: [CLLocationCoordinate2D]) -> CLLocationCoordinate2D {
        guard !coordinates.isEmpty else {
            return CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137)
        }

        let latitude = coordinates.map(\.latitude).reduce(0, +) / Double(coordinates.count)
        let longitude = coordinates.map(\.longitude).reduce(0, +) / Double(coordinates.count)
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

private struct FriendListRow: Identifiable {
    let id: String
    let requestId: String
    let fullName: String
    let nickname: String
    let phone: String
    let area: String

    init(requestId: String, userId: String, data: [String: Any]) {
        self.id = userId
        self.requestId = requestId

        let composedName = [
            data["firstName"] as? String,
            data["lastName"] as? String
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")

        self.fullName = composedName.isEmpty ? "חבר" : composedName
        self.nickname = (data["nickname"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self.phone = data["phone"] as? String ?? ""
        self.area = FriendAreaResolver.displayArea(from: data) ?? "אין מיקום"
    }

    var nicknameDisplay: String {
        nickname.isEmpty ? "----" : nickname
    }

    var chatDisplayName: String {
        if !nickname.isEmpty { return nickname }
        return fullName
    }
}

private struct FriendRequestRow: Identifiable {
    let id: String
    let senderName: String
    let phone: String
}

private struct OutgoingFriendRequestRow: Identifiable {
    let id: String
    let recipientName: String
    let phone: String
}

private enum FriendNames {
    static func name(from data: [String: Any]) -> String {
        if let nickname = data["nickname"] as? String {
            let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedNickname.isEmpty {
                return trimmedNickname
            }
        }

        let fullName = [
            data["firstName"] as? String,
            data["lastName"] as? String
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")

        return fullName.isEmpty ? "חבר" : fullName
    }
}

private enum FriendAreaResolver {
    static func displayArea(from data: [String: Any]) -> String? {
        [
            data["lastKnownArea"] as? String,
            data["pushArea"] as? String
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first { !$0.isEmpty && $0 != "לא ידוע" }
    }

    static func coordinate(from data: [String: Any], area: String?) -> CLLocationCoordinate2D? {
        if let latitude = data["lastAreaLatitude"] as? Double,
           let longitude = data["lastAreaLongitude"] as? Double {
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }

        switch area {
        case "Ko Pha-Ngan District":
            return CLLocationCoordinate2D(latitude: 9.75, longitude: 100.0)
        case "תל אביב", "תל אביב-יפו":
            return CLLocationCoordinate2D(latitude: 32.0853, longitude: 34.7818)
        case "ירושלים":
            return CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137)
        default:
            return nil
        }
    }
}
