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
                    .appHebrewSecondaryText()
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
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
            message = "אין חיבור לשרת"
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
                .getDocument { snapshot, error in
                    defer { group.leave() }
                    if let error {
                        DispatchQueue.main.async {
                            if self.message.isEmpty {
                                self.message = FirestoreErrorMessages.friendly(error)
                            }
                        }
                        return
                    }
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

    @State private var phone = ""
    @State private var isSending = false
    @State private var searchMessage = ""
    @State private var isShowingContactPicker = false

    @State private var incomingRequests: [FriendRequestRow] = []
    @State private var incomingMessage = ""
    @State private var showsIncomingRequests = false
    @State private var incomingListener: ListenerRegistration?

    @State private var friends: [FriendListRow] = []
    @State private var friendsMessage = ""
    @State private var friendsListener: ListenerRegistration?

    private var normalizedPhone: String {
        UserAccountService.normalizedPhone(phone)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                searchSection
                friendsSection
            }
            .padding(18)
        }
        .appReadableFormSurface()
        .background(AppBrand.page)
        .navigationTitle("חברים")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startListeningToIncomingRequests()
            startListeningToFriends()
            if !incomingRequests.isEmpty {
                showsIncomingRequests = true
            }
        }
        .onDisappear {
            incomingListener?.remove()
            incomingListener = nil
            friendsListener?.remove()
            friendsListener = nil
        }
        .sheet(isPresented: $isShowingContactPicker) {
            ContactPhonePicker { selectedPhone in
                phone = PhoneNumberFormatter.display(selectedPhone)
            }
        }
    }

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("הצעת חברות")
                .font(.headline)
                .appHebrewHeadline()

            AppFormTextField(
                placeholder: "מספר טלפון",
                text: $phone,
                kind: .latin,
                keyboardType: .phonePad,
                textContentType: .telephoneNumber
            )
            .onChange(of: phone) { newValue in
                    let formatted = PhoneNumberFormatter.display(newValue)
                    if formatted != newValue {
                        phone = formatted
                    }
                }

            HStack(spacing: 10) {
                Button {
                    sendFriendRequest()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.badge.plus")
                            .font(.body.bold())
                        Text("שלח הצעה")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(normalizedPhone.isEmpty || isSending)
                .overlay {
                    if isSending {
                        ProgressView()
                    }
                }

                Button {
                    isShowingContactPicker = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.body.bold())
                        Text("אנשי קשר")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("בחר מאנשי קשר")
            }
            .environment(\.layoutDirection, .rightToLeft)

            if !searchMessage.isEmpty {
                Text(searchMessage)
                    .font(.callout)
                    .foregroundStyle(searchMessage.contains("נשלחה") ? .green : .red)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
            }

            VStack(spacing: 0) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showsIncomingRequests.toggle()
                    }
                } label: {
                    HStack(spacing: 12) {
                        Text("בקשות חברות")
                            .font(.headline)
                            .foregroundStyle(AppTypography.body)
                            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

                        if !incomingRequests.isEmpty {
                            Text("\(incomingRequests.count)")
                                .font(.subheadline.bold())
                                .foregroundStyle(.white)
                                .frame(minWidth: 26, minHeight: 26)
                                .background(Color.red)
                                .clipShape(Circle())
                        }

                        Image(systemName: showsIncomingRequests ? "chevron.up" : "chevron.down")
                            .font(.subheadline.bold())
                            .foregroundStyle(AppTypography.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.plain)

                if showsIncomingRequests {
                    Divider()
                        .padding(.horizontal, 14)

                    if incomingRequests.isEmpty {
                        Text(incomingMessage.isEmpty ? "אין הצעות חדשות" : incomingMessage)
                            .font(.callout)
                            .appHebrewSecondaryText()
                            .padding(14)
                    } else {
                        ForEach(incomingRequests) { request in
                            IncomingFriendRequestRowView(
                                request: request,
                                onApprove: { approveIncomingRequest(request) },
                                onReject: { rejectIncomingRequest(request) }
                            )

                            if request.id != incomingRequests.last?.id {
                                Divider()
                                    .padding(.horizontal, 14)
                            }
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(AppBrand.softBorder, lineWidth: 1)
            )
        }
        .friendsHubCard()
    }

    private var friendsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("החברים שלי")
                .font(.headline)
                .appHebrewHeadline()
                .padding(.horizontal, 2)

            if friends.isEmpty {
                Text(friendsMessage.isEmpty ? "אין עדיין חברים" : friendsMessage)
                    .font(.callout)
                    .appHebrewSecondaryText()
                    .friendsHubCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(friends) { friend in
                        NavigationLink {
                            FriendChatView(
                                friendId: friend.id,
                                friendDisplayName: friend.chatDisplayName
                            )
                        } label: {
                            FriendHubPersonRow(
                                name: friend.chatDisplayName,
                                subtitle: "כינוי: \(friend.nicknameDisplay) · \(friend.area)",
                                imageData: friend.profileImageData
                            ) {
                                Image(systemName: "bubble.left.and.bubble.right.fill")
                                    .foregroundStyle(AppBrand.deepBlue.opacity(0.75))
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                removeFriend(friend)
                            } label: {
                                Label("הסר חבר", systemImage: "person.crop.circle.badge.xmark")
                            }
                        }

                        if friend.id != friends.last?.id {
                            Divider()
                                .padding(.horizontal, 14)
                        }
                    }
                }
                .friendsHubCard()
            }
        }
    }

    private func startListeningToIncomingRequests() {
        guard FirebaseApp.app() != nil,
              let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            incomingMessage = "אין משתמש מחובר"
            return
        }

        incomingMessage = ""
        incomingListener?.remove()
        incomingListener = Firestore.firestore()
            .collection("friendRequests")
            .whereField("toUserId", isEqualTo: currentUserId)
            .whereField("status", isEqualTo: "pending")
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        finishIncomingRequests([], message: FirestoreErrorMessages.friendly(error))
                        return
                    }

                    loadIncomingRows(documents: snapshot?.documents ?? [])
                }
            }
    }

    private func loadIncomingRows(documents: [QueryDocumentSnapshot]) {
        guard !documents.isEmpty else {
            finishIncomingRequests([], message: "אין הצעות חדשות")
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
                        data: data
                    )
                }
        }

        group.notify(queue: .main) {
            let loadedRows = rows.compactMap { $0 }.sorted { $0.fullName < $1.fullName }
            finishIncomingRequests(loadedRows, message: loadedRows.isEmpty ? "אין הצעות חדשות" : "")
        }
    }

    private func finishIncomingRequests(_ rows: [FriendRequestRow], message: String) {
        incomingRequests = rows
        incomingMessage = message
        if !rows.isEmpty {
            showsIncomingRequests = true
        }
    }

    private func approveIncomingRequest(_ request: FriendRequestRow) {
        Firestore.firestore()
            .collection("friendRequests")
            .document(request.id)
            .setData(["status": "accepted", "acceptedAt": Timestamp()], merge: true)
    }

    private func rejectIncomingRequest(_ request: FriendRequestRow) {
        Firestore.firestore()
            .collection("friendRequests")
            .document(request.id)
            .setData(["status": "rejected", "rejectedAt": Timestamp()], merge: true)
    }

    private func startListeningToFriends() {
        guard FirebaseApp.app() != nil,
              let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            friendsMessage = "אין משתמש מחובר"
            return
        }

        friendsListener?.remove()
        friendsListener = Firestore.firestore()
            .collection("friendRequests")
            .whereField("participants", arrayContains: currentUserId)
            .addSnapshotListener { snapshot, error in
                Task { @MainActor in
                    if let error {
                        finishFriends([], message: FirestoreErrorMessages.friendly(error))
                        return
                    }

                    let friendRequests = (snapshot?.documents ?? [])
                        .compactMap { document -> (requestId: String, friendId: String)? in
                            guard document.data()["status"] as? String == "accepted",
                                  let participants = document.data()["participants"] as? [String],
                                  let friendId = participants.first(where: { $0 != currentUserId }) else {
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
            finishFriends([], message: "אין עדיין חברים")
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
                    guard let data = snapshot?.data() else { return }
                    loaded[index] = FriendListRow(
                        requestId: request.requestId,
                        userId: request.friendId,
                        data: data
                    )
                }
        }

        group.notify(queue: .main) {
            let loadedFriends = loaded.compactMap { $0 }.sorted { $0.fullName < $1.fullName }
            finishFriends(loadedFriends, message: loadedFriends.isEmpty ? "אין עדיין חברים" : "")
        }
    }

    private func finishFriends(_ rows: [FriendListRow], message: String) {
        friends = rows
        friendsMessage = message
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
                        friendsMessage = "שגיאה בהסרת חבר: \(error.localizedDescription)"
                    }
                }
            }
    }

    private func sendFriendRequest() {
        guard FirebaseApp.app() != nil else {
            searchMessage = "אין חיבור לשרת"
            return
        }

        guard let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            searchMessage = "אין משתמש מחובר"
            return
        }

        isSending = true
        searchMessage = ""

        Task { @MainActor in
            defer { isSending = false }

            do {
                guard let target = try await UserAccountService.searchApprovedUserByPhone(normalizedPhone) else {
                    searchMessage = "לא נמצא משתמש עם המספר הזה"
                    return
                }

                try await FriendRequestWriter.send(
                    from: currentUserId,
                    to: target.userId,
                    phone: normalizedPhone
                )
                searchMessage = "הצעת החברות נשלחה"
                phone = ""
            } catch {
                searchMessage = friendRequestErrorMessage(error)
            }
        }
    }
}

private struct IncomingFriendRequestRowView: View {
    let request: FriendRequestRow
    let onApprove: () -> Void
    let onReject: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ProfileAvatarView(imageData: request.profileImageData, size: 44)

            Text(request.displayTitle)
                .font(.headline)
                .foregroundStyle(AppTypography.body)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                .lineLimit(2)

            HStack(spacing: 8) {
                Button(action: onApprove) {
                    Image(systemName: "checkmark")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.green.gradient)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("אשר")

                Button(action: onReject) {
                    Image(systemName: "xmark")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.red.gradient)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("דחה")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

private struct FriendHubPersonRow<Trailing: View>: View {
    let name: String
    let subtitle: String
    var imageData: Data? = nil
    @ViewBuilder let trailing: () -> Trailing

    private var isPhoneSubtitle: Bool {
        subtitle.filter(\.isNumber).count >= 9
    }

    var body: some View {
        HStack(spacing: 12) {
            ProfileAvatarView(imageData: imageData, size: 44)

            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.headline)
                    .foregroundStyle(AppTypography.body)
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, .rightToLeft)
                    .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTypography.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: isPhoneSubtitle ? AppPhysicalAlignment.latin : AppPhysicalAlignment.hebrew)
                    .environment(\.layoutDirection, isPhoneSubtitle ? .leftToRight : .rightToLeft)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

private extension View {
    func friendsHubCard() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
            .appSurfaceCard()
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
        FixedScreenLayout(alignment: .top) {
            VStack(spacing: 12) {
                searchCard
                outgoingRequestsSection
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .appReadableFormSurface()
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
                .appHebrewHeadline()

            AppFormTextField(
                placeholder: "מספר טלפון",
                text: $phone,
                kind: .latin,
                keyboardType: .phonePad,
                textContentType: .telephoneNumber
            )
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
            .environment(\.layoutDirection, .rightToLeft)

            if !message.isEmpty {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(message.contains("נשלחה") || message.contains("בוטלה") ? .green : .red)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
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
    }

    private var outgoingRequestsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("בקשות ששלחתי")
                .font(.headline)
                .appHebrewHeadline()

            if outgoingRequests.isEmpty {
                Text(outgoingMessage.isEmpty ? "אין בקשות ממתינות" : outgoingMessage)
                    .font(.callout)
                    .appHebrewSecondaryText()
                    .padding(.vertical, 8)
            } else {
                ForEach(outgoingRequests) { request in
                    FriendHubPersonRow(
                        name: request.recipientName,
                        subtitle: request.phone,
                        imageData: nil
                    ) {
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

                    if request.id != outgoingRequests.last?.id {
                        Divider()
                    }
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
    }

    private func startListeningToOutgoingRequests() {
        guard FirebaseApp.app() != nil else {
            outgoingMessage = "אין חיבור לשרת"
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
            message = "אין חיבור לשרת"
            return
        }

        guard let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") else {
            message = "אין משתמש מחובר"
            return
        }

        isSending = true
        message = ""

        Task { @MainActor in
            defer { isSending = false }

            do {
                guard let target = try await UserAccountService.searchApprovedUserByPhone(normalizedPhone) else {
                    message = "לא נמצא משתמש עם המספר הזה. נסה לכתוב אותו כך: \(PhoneNumberFormatter.display(normalizedPhone))"
                    return
                }

                try await FriendRequestWriter.send(
                    from: currentUserId,
                    to: target.userId,
                    phone: normalizedPhone
                )
                message = "הצעת החברות נשלחה"
                phone = ""
            } catch {
                message = friendRequestErrorMessage(error)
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
                    .appHebrewSecondaryText()
            }

            ForEach(requests) { request in
                IncomingFriendRequestRowView(
                    request: request,
                    onApprove: { approve(request) },
                    onReject: { reject(request) }
                )
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }
        }
        .appReadableFormSurface()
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
                        data: data
                    )
                }
        }

        group.notify(queue: .main) {
            let loadedRows = rows.compactMap { $0 }.sorted { $0.fullName < $1.fullName }
            finish(rows: loadedRows, message: loadedRows.isEmpty ? "אין הצעות חדשות" : "")
        }
    }

    private func approve(_ request: FriendRequestRow) {
        Firestore.firestore()
            .collection("friendRequests")
            .document(request.id)
            .setData(["status": "accepted", "acceptedAt": Timestamp()], merge: true)
    }

    private func reject(_ request: FriendRequestRow) {
        Firestore.firestore()
            .collection("friendRequests")
            .document(request.id)
            .setData(["status": "rejected", "rejectedAt": Timestamp()], merge: true)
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
                    .appHebrewSecondaryText()
            }

            ForEach(friends) { friend in
                NavigationLink {
                    FriendChatView(
                        friendId: friend.id,
                        friendDisplayName: friend.chatDisplayName
                    )
                } label: {
                    FriendHubPersonRow(
                        name: friend.chatDisplayName,
                        subtitle: "כינוי: \(friend.nicknameDisplay) · \(friend.area)",
                        imageData: friend.profileImageData
                    ) {
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .foregroundStyle(AppBrand.deepBlue.opacity(0.75))
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .swipeActions(edge: .leading) {
                    Button(role: .destructive) {
                        removeFriend(friend)
                    } label: {
                        Label("הסר", systemImage: "person.crop.circle.badge.xmark")
                    }
                }
            }
        }
        .appReadableFormSurface()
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
                    .foregroundStyle(AppTypography.body)
                    .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                Text(subtitle)
                    .font(.callout)
                    .appHebrewSecondaryText()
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
                    .foregroundStyle(AppTypography.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .environment(\.layoutDirection, .rightToLeft)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AppBrand.softBorder, lineWidth: 1)
        )
        .shadow(color: AppBrand.cardShadow, radius: 12, y: 7)
    }
}

private struct FriendMapPin: Identifiable {
    let id: String
    let name: String
    let area: String
    let coordinate: CLLocationCoordinate2D
    let sortName: String
    let profileImageData: Data?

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
        self.profileImageData = ProfileAvatarView.imageData(from: data)
    }

    private init(id: String, name: String, area: String, coordinate: CLLocationCoordinate2D, sortName: String, profileImageData: Data?) {
        self.id = id
        self.name = name
        self.area = area
        self.coordinate = coordinate
        self.sortName = sortName
        self.profileImageData = profileImageData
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

        if let profileImageBase64 = profile.profileImageBase64 {
            data["profileImageBase64"] = profileImageBase64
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
            sortName: "000",
            profileImageData: profile.profileImageData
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
        AreaCoordinateLookup.cityCenter(for: area)
            ?? CoordinateAveraging.average(friends.map(\.coordinate))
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
                FriendHubPersonRow(
                    name: friend.name,
                    subtitle: group.area,
                    imageData: friend.profileImageData
                ) {
                    EmptyView()
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }
            .appReadableFormSurface()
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
    let profileImageData: Data?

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
        self.profileImageData = ProfileAvatarView.imageData(from: data)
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
    let fullName: String
    let nickname: String?
    let phone: String
    let profileImageData: Data?

    var displayTitle: String {
        FriendNames.displayTitle(fullName: fullName, nickname: nickname)
    }

    init(id: String, data: [String: Any]) {
        self.id = id
        self.fullName = FriendNames.fullName(from: data)
        self.nickname = FriendNames.nickname(from: data)
        self.phone = data["phone"] as? String ?? ""
        self.profileImageData = ProfileAvatarView.imageData(from: data)
    }
}

private struct OutgoingFriendRequestRow: Identifiable {
    let id: String
    let recipientName: String
    let phone: String
}

private enum FriendRequestWriter {
    static func send(from currentUserId: String, to targetUserId: String, phone: String) async throws {
        guard targetUserId != currentUserId else {
            throw FriendRequestError.selfRequest
        }

        let requestId = [currentUserId, targetUserId].sorted().joined(separator: "_")
        try await Firestore.firestore()
            .collection("friendRequests")
            .document(requestId)
            .setData(
                [
                    "fromUserId": currentUserId,
                    "toUserId": targetUserId,
                    "participants": [currentUserId, targetUserId],
                    "status": "pending",
                    "phone": phone,
                    "createdAt": Timestamp()
                ],
                merge: true
            )
    }
}

private enum FriendRequestError: LocalizedError {
    case selfRequest

    var errorDescription: String? {
        switch self {
        case .selfRequest:
            return "אי אפשר לשלוח הצעה לעצמך"
        }
    }
}

private func friendRequestErrorMessage(_ error: Error) -> String {
    if let localized = error as? LocalizedError,
       let description = localized.errorDescription,
       !description.isEmpty {
        return description
    }

    let message = error.localizedDescription
    if message.contains("NOT FOUND") || message.contains("not-found") {
        return "לא נמצא משתמש עם המספר הזה"
    }

    return "שגיאה: \(message)"
}

private enum FriendNames {
    static func fullName(from data: [String: Any]) -> String {
        let fullName = [
            data["firstName"] as? String,
            data["lastName"] as? String
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")

        return fullName.isEmpty ? "חבר" : fullName
    }

    static func nickname(from data: [String: Any]) -> String? {
        guard let nickname = data["nickname"] as? String else { return nil }
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func displayTitle(fullName: String, nickname: String?) -> String {
        guard let nickname, !nickname.isEmpty else { return fullName }
        return "\(fullName) (\(nickname))"
    }

    static func name(from data: [String: Any]) -> String {
        if let nickname = nickname(from: data) {
            return nickname
        }
        return fullName(from: data)
    }
}

private enum FriendAreaResolver {
    static func displayArea(from data: [String: Any]) -> String? {
        AreaCoordinateLookup.displayArea(from: data)
    }

    static func coordinate(from data: [String: Any], area: String?) -> CLLocationCoordinate2D? {
        AreaCoordinateLookup.coordinate(from: data, area: area)
    }
}
