import Combine
import FirebaseCore
import FirebaseFirestore
import MapKit
import SwiftUI
import UIKit

struct HomeView: View {

    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var pushManager: AppPushNotificationManager

    @State private var isSendingSOS = false
    @State private var isProcessingSOS = false
    @State private var statusMessage = ""
    @State private var showSOSConfirmation = false
    @State private var showResultAlert = false
    @State private var activeSOSAlertId: String?
    @State private var activeSOSExpiresAt: Date?
    @State private var activeOwnSOSAlert: SOSAlert?
    @State private var incomingSOSAlert: SOSAlert?
    @State private var selectedSOSAlert: SOSAlert?
    @State private var showSelectedSOSAlert = false
    @State private var sosListener: ListenerRegistration?
    @State private var sosListenerGroupKey = ""
    @State private var sosListenerRestartTask: Task<Void, Never>?
    @State private var selectedTab: HomeTab = .home

    private var isLiveSOSActive: Bool {
        guard let activeSOSExpiresAt else { return false }
        return Date() < activeSOSExpiresAt
    }

    private var remainingSeconds: Int {
        guard let activeSOSExpiresAt else { return 0 }
        return max(0, Int(activeSOSExpiresAt.timeIntervalSinceNow))
    }

    private var activeAssistAlert: SOSAlert? {
        incomingSOSAlert ?? activeOwnSOSAlert
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppBrand.page
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar

                    if showServerWarning {
                        serverConnectionBanner
                            .padding(.horizontal, 16)
                            .padding(.bottom, 6)
                    }

                    activeTabContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    bottomBanner
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .confirmationDialog("לשלוח קריאת SOS?", isPresented: $showSOSConfirmation, titleVisibility: .visible) {
                Button("שלח SOS עכשיו", role: .destructive) {
                    sendSOSAlert()
                }

                Button("ביטול", role: .cancel) {}
            } message: {
                Text("ישראלי/ת בצרה, בואו לעזור")
            }
            .alert("SOS", isPresented: $showResultAlert) {
                Button("אישור", role: .cancel) {}
            } message: {
                Text(statusMessage)
            }
            .navigationDestination(isPresented: $showSelectedSOSAlert) {
                if let selectedSOSAlert {
                    EmergencyAssistView(alert: selectedSOSAlert)
                }
            }
            .onAppear {
                locationManager.refreshLocationNow()
                startSOSListener()
            }
            .onDisappear {
                sosListener?.remove()
                sosListenerRestartTask?.cancel()
            }
            .onChange(of: locationManager.locationGroupKey) { newKey in
                scheduleSOSListenerRestart(for: newKey)
            }
            .onChange(of: activeSOSExpiresAt) { expiresAt in
                guard expiresAt != nil, remainingSeconds == 0 else { return }
                cancelSOSAlert(showMessage: false)
            }
            .onChange(of: pushManager.pendingSOSAlertId) { alertId in
                guard let alertId else { return }
                openSOSAlertFromNotification(alertId: alertId)
            }
        }
    }

    private var showServerWarning: Bool {
        !FirestoreErrorMessages.hasFirebaseAuthSession
    }

    private var serverConnectionBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("לא מחובר/ת ל-Firebase — חלק מהפיצ'רים לא יעבדו")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var topBar: some View {
        HStack {
            NavigationLink {
                PeopleMapView()
            } label: {
                AppIconButton(icon: "globe.europe.africa.fill")
            }
            .accessibilityLabel("מפת כמות אנשים")

            Spacer()

            VStack(spacing: 0) {
                Text("ישראלה")
                    .font(.system(size: 38, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.deepBlue)
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)

                Text("ישראלים ללא גבולות")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppBrand.navy.opacity(0.62))
            }

            Spacer()

            NavigationLink {
                ProfileView()
            } label: {
                AppIconButton(icon: "person.fill")
            }
            .accessibilityLabel("פרטי הפרופיל")
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .frame(height: 92)
    }

    @ViewBuilder
    private var activeTabContent: some View {
        switch selectedTab {
        case .friendsMap:
            FriendsMapView()
        case .home:
            homeTabContent
        case .friends:
            FriendsHubView()
        }
    }

    private var homeTabContent: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 18)

            welcomeBlock

            sosButton

            assistButton

            Spacer(minLength: 22)
        }
        .padding(.horizontal, 22)
    }

    private var welcomeBlock: some View {
        AppCard {
            VStack(spacing: 10) {
                Text("מיקום")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.navy)
                    .frame(maxWidth: .infinity, alignment: .center)

                HStack(spacing: 8) {
                    Image(systemName: "location.fill")
                        .foregroundStyle(AppBrand.deepBlue)

                    Text(locationManager.generalArea)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(AppBrand.deepBlue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(AppBrand.ice)
                .clipShape(Capsule())
            }
            .multilineTextAlignment(.center)
        }
    }

    private var sosButton: some View {
        Button {
            guard !isProcessingSOS else { return }
            if isLiveSOSActive {
                cancelSOSAlert(showMessage: true)
            } else {
                showSOSConfirmation = true
            }
        } label: {
            ZStack {
                if isSendingSOS {
                    Circle()
                        .fill(AppBrand.heroGradient)
                        .frame(width: 238, height: 238)

                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.35)
                } else if isLiveSOSActive {
                    SOSCountdownButtonContent(
                        expiresAt: activeSOSExpiresAt ?? Date(),
                        onExpired: {
                            cancelSOSAlert(showMessage: false)
                        }
                    )
                } else {
                    ZStack {
                        Circle()
                            .fill(.white)
                            .frame(width: 252, height: 252)
                            .overlay(Circle().stroke(AppBrand.softBorder, lineWidth: 1))
                            .shadow(color: AppBrand.deepBlue.opacity(0.16), radius: 22, y: 12)

                        LogoMarkView(size: 226, showsBackground: true)
                            .shadow(color: AppBrand.deepBlue.opacity(0.18), radius: 10, y: 6)

                        Text("SOS")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(AppBrand.danger)
                            .clipShape(Capsule())
                            .offset(y: 92)
                    }
                }
            }
            .frame(width: 270, height: 270)
        }
        .disabled(isSendingSOS || isProcessingSOS)
    }

    private var assistButton: some View {
        Button {
            guard let activeAssistAlert else { return }
            selectedSOSAlert = activeAssistAlert
            showSelectedSOSAlert = true
        } label: {
            HStack(spacing: 10) {
                Text("בואו לעזור!")
                    .font(.system(size: 22, weight: .heavy))

                if activeAssistAlert != nil {
                    Image(systemName: "location.fill")
                        .font(.headline)
                }
            }
            .foregroundStyle(activeAssistAlert == nil ? AppBrand.navy.opacity(0.52) : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .background(assistButtonColor)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(AppBrand.softBorder, lineWidth: activeAssistAlert == nil ? 1 : 0)
            )
        }
        .disabled(activeAssistAlert == nil)
        .accessibilityHint(activeAssistAlert == nil ? "אין כרגע קריאת עזרה באזור שלך" : "פותח את מפת קריאת העזרה עם Google Maps ו-Waze")
    }

    private var assistButtonColor: Color {
        activeAssistAlert == nil ? .white : .red
    }

    private var bottomBanner: some View {
        HStack(spacing: 0) {
            Button {
                selectedTab = .friendsMap
            } label: {
                BottomBannerItem(icon: "globe.americas.fill", title: "מפת\nחברים", isSelected: selectedTab == .friendsMap)
            }
            .buttonStyle(.plain)

            Button {
                selectedTab = .home
            } label: {
                BottomBannerItem(icon: "house.fill", title: "בית", isSelected: selectedTab == .home)
            }
            .buttonStyle(.plain)

            Button {
                selectedTab = .friends
            } label: {
                BottomBannerItem(icon: "person.2.fill", title: "חברים", isSelected: selectedTab == .friends)
            }
            .buttonStyle(.plain)
        }
        .frame(height: 76)
        .background(Color.white)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(AppBrand.softBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: AppBrand.deepBlue.opacity(0.10), radius: 16, y: 8)
        .padding(.horizontal, 18)
        .padding(.bottom, 12)
    }
}

private struct SOSCountdownButtonContent: View {
    let expiresAt: Date
    let onExpired: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, Int(expiresAt.timeIntervalSince(context.date)))
            let minutes = remaining / 60
            let seconds = remaining % 60

            ZStack {
                Circle()
                    .fill(Color.red.gradient)
                    .frame(width: 238, height: 238)
                    .shadow(color: .black.opacity(0.18), radius: 9, y: 5)

                VStack(spacing: 10) {
                    Text(String(format: "%02d:%02d", minutes, seconds))
                        .font(.system(size: 42, weight: .heavy))
                        .foregroundStyle(.white)

                    Text("לחץ לביטול")
                        .font(.headline)
                        .foregroundStyle(.white)
                }
            }
            .onChange(of: remaining) { value in
                if value == 0 {
                    onExpired()
                }
            }
        }
    }
}

private extension HomeView {
    private func sendSOSAlert() {
        guard !isSendingSOS, !isProcessingSOS else { return }

        Task { @MainActor in
            isSendingSOS = true
            defer { isSendingSOS = false }

            guard let coordinate = await locationManager.ensureCoordinateForSOS() else {
                statusMessage = "לא נמצא מיקום. ודא שהרשאת מיקום «תמיד» פעילה בהגדרות → ישראלה → מיקום."
                showResultAlert = true
                return
            }

            let rawArea = locationManager.generalArea.trimmingCharacters(in: .whitespacesAndNewlines)
            let area = rawArea.isEmpty || rawArea == "לא ידוע" ? "אזור נוכחי" : rawArea
            let locationGroupKey = AppLocationManager.makeLocationGroupKey(
                area: area,
                coordinate: CLLocationCoordinate2D(
                    latitude: (coordinate.latitude * 20).rounded() / 20,
                    longitude: (coordinate.longitude * 20).rounded() / 20
                )
            )

            statusMessage = ""

            let userId = UserDefaults.standard.string(forKey: "currentUserId") ?? "unknown"
            let message = "ישראלי/ת בצרה בואו לעזור!"
            let notificationBody = "לחץ לפתיחת מפת העזרה"
            let createdAt = Date()
            let expiresAt = Date().addingTimeInterval(60 * 60)

            guard FirebaseApp.app() != nil else {
                saveSOSLocally(area: area, message: message, userId: userId)
                activeSOSExpiresAt = expiresAt
                openOwnSOSMap(
                    alertId: "local-\(Int(createdAt.timeIntervalSince1970))",
                    message: message,
                    area: area,
                    userId: userId,
                    createdAt: createdAt,
                    expiresAt: expiresAt,
                    notificationTargetKey: locationGroupKey,
                    coordinate: coordinate
                )
                return
            }

            let alertReference = Firestore.firestore().collection("sosAlerts").document()
            var data: [String: Any] = [
                "id": alertReference.documentID,
                "message": message,
                "notificationTitle": message,
                "notificationBody": notificationBody,
                "area": area,
                "createdByUserId": userId,
                "createdAt": Timestamp(date: createdAt),
                "expiresAt": Timestamp(date: expiresAt),
                "status": "active",
                "target": "sameArea",
                "notificationTargetArea": area,
                "notificationTargetKey": locationGroupKey,
                "soundType": "emergency",
                "requiresPush": true,
                "liveLatitude": coordinate.latitude,
                "liveLongitude": coordinate.longitude,
                "liveLocationUpdatedAt": Timestamp()
            ]

            do {
                try await alertReference.setData(data)
                activeSOSAlertId = alertReference.documentID
                activeSOSExpiresAt = expiresAt
                locationManager.startLiveSOS(alertId: alertReference.documentID, expiresAt: expiresAt)
                openOwnSOSMap(
                    alertId: alertReference.documentID,
                    message: message,
                    area: area,
                    userId: userId,
                    createdAt: createdAt,
                    expiresAt: expiresAt,
                    notificationTargetKey: locationGroupKey,
                    coordinate: coordinate
                )
            } catch {
                statusMessage = "שגיאה בשליחת SOS: \(error.localizedDescription)"
                showResultAlert = true
            }
        }
    }

    private func openOwnSOSMap(
        alertId: String,
        message: String,
        area: String,
        userId: String,
        createdAt: Date,
        expiresAt: Date,
        notificationTargetKey: String,
        coordinate: CLLocationCoordinate2D
    ) {
        guard let alert = SOSAlert(
            id: alertId,
            message: message,
            area: area,
            notificationTargetKey: notificationTargetKey,
            createdByUserId: userId,
            createdAt: createdAt,
            expiresAt: expiresAt,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        ) else {
            return
        }

        activeOwnSOSAlert = alert
        selectedSOSAlert = alert
        showSelectedSOSAlert = true
    }

    private func cancelSOSAlert(showMessage: Bool) {
        guard !isProcessingSOS else { return }
        isProcessingSOS = true
        locationManager.stopLiveSOS()

        if let alertId = activeSOSAlertId, FirebaseApp.app() != nil {
            Firestore.firestore()
                .collection("sosAlerts")
                .document(alertId)
                .setData(["status": "cancelled"], merge: true)
        }

        activeSOSAlertId = nil
        activeSOSExpiresAt = nil
        activeOwnSOSAlert = nil

        if showMessage {
            statusMessage = "קריאת SOS בוטלה ושיתוף המיקום הופסק."
            showResultAlert = true
        }

        isProcessingSOS = false
    }

    private func scheduleSOSListenerRestart(for groupKey: String) {
        let trimmedKey = groupKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedKey != sosListenerGroupKey else { return }

        sosListenerRestartTask?.cancel()
        sosListenerRestartTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            sosListenerGroupKey = trimmedKey
            startSOSListener()
        }
    }

    private func startSOSListener() {
        sosListener?.remove()

        let area = locationManager.generalArea.trimmingCharacters(in: .whitespacesAndNewlines)
        let groupKey = locationManager.locationGroupKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard FirebaseApp.app() != nil,
              (!area.isEmpty || !groupKey.isEmpty) else {
            incomingSOSAlert = nil
            return
        }

        sosListenerGroupKey = groupKey

        var query: Query = Firestore.firestore()
            .collection("sosAlerts")
            .whereField("status", isEqualTo: "active")

        if !groupKey.isEmpty {
            query = query.whereField("notificationTargetKey", isEqualTo: groupKey)
        } else {
            query = query.whereField("notificationTargetArea", isEqualTo: area)
        }

        sosListener = query
            .addSnapshotListener { snapshot, _ in
                Task { @MainActor in
                    let currentUserId = UserDefaults.standard.string(forKey: "currentUserId")
                    let alerts = snapshot?.documents.compactMap(SOSAlert.init(document:)) ?? []

                    incomingSOSAlert = alerts
                        .filter { $0.createdByUserId != currentUserId }
                        .filter { $0.expiresAt > Date() }
                        .filter { isSOSAlertInCurrentArea($0) }
                        .sorted { $0.createdAt > $1.createdAt }
                        .first

                    if let incomingSOSAlert {
                        pushManager.presentLocalSOSNotificationIfNeeded(
                            alertId: incomingSOSAlert.id,
                            area: incomingSOSAlert.area
                        )
                    }
                }
            }
    }

    private func isSOSAlertInCurrentArea(_ alert: SOSAlert) -> Bool {
        if !alert.notificationTargetKey.isEmpty,
           !locationManager.locationGroupKey.isEmpty,
           alert.notificationTargetKey == locationManager.locationGroupKey {
            return true
        }

        let currentArea = locationManager.generalArea.trimmingCharacters(in: .whitespacesAndNewlines)
        return !currentArea.isEmpty &&
        currentArea != "לא ידוע" &&
        alert.area == currentArea
    }

    private func openSOSAlertFromNotification(alertId: String) {
        guard FirebaseApp.app() != nil else { return }

        Firestore.firestore()
            .collection("sosAlerts")
            .document(alertId)
            .getDocument { snapshot, _ in
                Task { @MainActor in
                    guard let snapshot,
                          let alert = SOSAlert(document: snapshot),
                          alert.expiresAt > Date() else {
                        return
                    }

                    incomingSOSAlert = alert
                    selectedSOSAlert = alert
                    showSelectedSOSAlert = true
                    pushManager.pendingSOSAlertId = nil
                }
            }
    }

    private func saveSOSLocally(area: String, message: String, userId: String) {
        let localAlert: [String: String] = [
            "message": message,
            "area": area,
            "createdByUserId": userId,
            "status": "active",
            "target": "sameArea",
            "soundType": "emergency"
        ]

        UserDefaults.standard.set(localAlert, forKey: "lastLocalSOSAlert")
    }
}

private enum HomeTab {
    case friendsMap
    case home
    case friends
}

private struct BottomBannerItem: View {

    let icon: String
    let title: String
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(isSelected ? .white : AppBrand.deepBlue)
                .frame(width: 38, height: 38)
                .background(isSelected ? AppBrand.heroGradient : LinearGradient(colors: [.clear], startPoint: .top, endPoint: .bottom))
                .clipShape(Circle())

            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isSelected ? AppBrand.deepBlue : AppBrand.navy.opacity(0.72))
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isSelected ? AppBrand.ice.opacity(0.7) : Color.white)
    }
}

struct EmergencyAssistView: View {

    @State private var alert: SOSAlert
    @State private var mapRegion: MKCoordinateRegion
    @State private var listener: ListenerRegistration?

    init(alert: SOSAlert) {
        _alert = State(initialValue: alert)
        _mapRegion = State(
            initialValue: MKCoordinateRegion(
                center: alert.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(coordinateRegion: $mapRegion, annotationItems: [alert]) { alert in
                MapAnnotation(coordinate: alert.coordinate) {
                    VStack(spacing: 4) {
                        Image(systemName: "cross.circle.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(.red)
                            .background(Circle().fill(.white))

                        Text("צריך עזרה")
                            .font(.caption)
                            .fontWeight(.bold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.thinMaterial)
                            .clipShape(Capsule())
                    }
                }
            }

            VStack(spacing: 12) {
                Text(alert.message)
                    .font(.headline)
                    .multilineTextAlignment(.center)

                Text("אזור: \(alert.area)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Button {
                        openWaze()
                    } label: {
                        Label("Waze", systemImage: "arrow.triangle.turn.up.right.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        openGoogleMaps()
                    } label: {
                        Label("Google Maps", systemImage: "map.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(18)
            .background(Color(.systemBackground))
        }
        .navigationTitle("עזרה בדרך")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            startLiveListener()
        }
        .onDisappear {
            listener?.remove()
        }
    }

    private func startLiveListener() {
        guard FirebaseApp.app() != nil else { return }

        listener = Firestore.firestore()
            .collection("sosAlerts")
            .document(alert.id)
            .addSnapshotListener { snapshot, _ in
                Task { @MainActor in
                    guard let snapshot,
                          let updatedAlert = SOSAlert(document: snapshot) else {
                        return
                    }

                    alert = updatedAlert
                    mapRegion = MKCoordinateRegion(
                        center: updatedAlert.coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
                    )
                }
            }
    }

    private func openWaze() {
        let coordinate = alert.coordinate
        let appURL = URL(string: "waze://?ll=\(coordinate.latitude),\(coordinate.longitude)&navigate=yes")
        let webURL = URL(string: "https://waze.com/ul?ll=\(coordinate.latitude),\(coordinate.longitude)&navigate=yes")
        openPreferredURL(appURL: appURL, webURL: webURL)
    }

    private func openGoogleMaps() {
        let coordinate = alert.coordinate
        let appURL = URL(string: "comgooglemaps://?daddr=\(coordinate.latitude),\(coordinate.longitude)&directionsmode=driving")
        let webURL = URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(coordinate.latitude),\(coordinate.longitude)")
        openPreferredURL(appURL: appURL, webURL: webURL)
    }

    private func openPreferredURL(appURL: URL?, webURL: URL?) {
        if let appURL {
            UIApplication.shared.open(appURL, options: [:]) { didOpen in
                if !didOpen, let webURL {
                    UIApplication.shared.open(webURL)
                }
            }
        } else if let webURL {
            UIApplication.shared.open(webURL)
        }
    }
}

struct SOSAlert: Identifiable, Equatable, Hashable {
    let id: String
    let message: String
    let area: String
    let notificationTargetKey: String
    let createdByUserId: String
    let createdAt: Date
    let expiresAt: Date
    let coordinate: CLLocationCoordinate2D

    init?(
        id: String,
        message: String,
        area: String,
        notificationTargetKey: String = "",
        createdByUserId: String,
        createdAt: Date,
        expiresAt: Date,
        latitude: Double,
        longitude: Double
    ) {
        self.id = id
        self.message = message
        self.area = area
        self.notificationTargetKey = notificationTargetKey
        self.createdByUserId = createdByUserId
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init?(document: DocumentSnapshot) {
        let data = document.data() ?? [:]

        guard let area = data["area"] as? String,
              let createdByUserId = data["createdByUserId"] as? String,
              let latitude = data["liveLatitude"] as? Double,
              let longitude = data["liveLongitude"] as? Double else {
            return nil
        }

        let message = data["message"] as? String ?? "ישראלי/ת בצרה, בואו לעזור"
        let notificationTargetKey = data["notificationTargetKey"] as? String ?? ""
        let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
        let expiresAt = (data["expiresAt"] as? Timestamp)?.dateValue() ?? createdAt.addingTimeInterval(60 * 60)

        self.init(
            id: document.documentID,
            message: message,
            area: area,
            notificationTargetKey: notificationTargetKey,
            createdByUserId: createdByUserId,
            createdAt: createdAt,
            expiresAt: expiresAt,
            latitude: latitude,
            longitude: longitude
        )
    }

    static func == (lhs: SOSAlert, rhs: SOSAlert) -> Bool {
        lhs.id == rhs.id &&
        lhs.message == rhs.message &&
        lhs.area == rhs.area &&
        lhs.notificationTargetKey == rhs.notificationTargetKey &&
        lhs.createdByUserId == rhs.createdByUserId &&
        lhs.createdAt == rhs.createdAt &&
        lhs.expiresAt == rhs.expiresAt &&
        lhs.coordinate.latitude == rhs.coordinate.latitude &&
        lhs.coordinate.longitude == rhs.coordinate.longitude
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(message)
        hasher.combine(area)
        hasher.combine(notificationTargetKey)
        hasher.combine(createdByUserId)
        hasher.combine(createdAt)
        hasher.combine(expiresAt)
        hasher.combine(coordinate.latitude)
        hasher.combine(coordinate.longitude)
    }
}

#Preview {
    HomeView()
        .environmentObject(AppLocationManager())
}
