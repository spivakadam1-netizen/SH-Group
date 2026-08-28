import Combine
import FirebaseAuth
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
    @State private var showOwnSOSActive = false
    @State private var sosListener: ListenerRegistration?
    @State private var sosListenerGroupKey = ""
    @State private var sosListenerRestartTask: Task<Void, Never>?
    @State private var selectedTab: HomeTab = .peopleMap
    @Namespace private var tabBarNamespace

    private var isLiveSOSActive: Bool {
        guard let activeSOSExpiresAt else { return false }
        return Date() < activeSOSExpiresAt
    }

    private var remainingSeconds: Int {
        guard let activeSOSExpiresAt else { return 0 }
        return max(0, Int(activeSOSExpiresAt.timeIntervalSinceNow))
    }

    private var hasActiveIncomingEmergency: Bool {
        guard let alert = incomingSOSAlert else { return false }
        return alert.expiresAt > Date()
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
            .overlay(alignment: .bottom) {
                emergencyActionBar
                    .padding(.bottom, 108)
                    .background(Color.clear)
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
            .fullScreenCover(isPresented: $showOwnSOSActive) {
                if let activeOwnSOSAlert {
                    OwnEmergencyActiveView(
                        alert: activeOwnSOSAlert,
                        onCancel: {
                            cancelSOSAlert(showMessage: true)
                            showOwnSOSActive = false
                        },
                        onExpired: {
                            cancelSOSAlert(showMessage: false)
                            showOwnSOSActive = false
                        }
                    )
                    .environmentObject(locationManager)
                }
            }
            .onAppear {
                locationManager.refreshLocationForAppOpen()
                startSOSListener()
                refreshEmergencyIndicator()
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
                showOwnSOSActive = false
                cancelSOSAlert(showMessage: false)
            }
            .onChange(of: pushManager.pendingSOSAlertId) { alertId in
                guard let alertId else { return }
                openSOSAlertFromNotification(alertId: alertId)
            }
            .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
                refreshEmergencyIndicator()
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
            Text("לא מחובר/ת לשרת — חלק מהפיצ'רים לא יעבדו")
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
            Spacer(minLength: 0)

            VStack(spacing: 2) {
                ZStack(alignment: .topTrailing) {
                    Text("ישראלה")
                        .font(.system(size: 38, weight: .heavy, design: .rounded))
                        .foregroundStyle(AppBrand.deepBlue)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)

                    if hasActiveIncomingEmergency {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 13, height: 13)
                            .overlay(Circle().stroke(Color.white, lineWidth: 2))
                            .offset(x: 10, y: -4)
                            .accessibilityLabel("מקרה חירום פעיל בעיר שלך")
                    }
                }

                Text("ישראלים ללא גבולות")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppBrand.navy.opacity(0.62))
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var activeTabContent: some View {
        switch selectedTab {
        case .profile:
            ProfileView()
        case .peopleMap:
            PeopleMapView(showsBuiltInHeader: false)
        case .friends:
            FriendsHubView()
        case .friendsMap:
            FriendsMapView()
        }
    }

    private var emergencyActionBar: some View {
        HStack(spacing: 12) {
            emergencySOSButton
                .frame(maxWidth: .infinity)

            if hasActiveIncomingEmergency, let incomingSOSAlert {
                Button {
                    selectedSOSAlert = incomingSOSAlert
                    showSelectedSOSAlert = true
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 20, weight: .bold))
                        Text("לעזור")
                            .font(.system(size: 14, weight: .heavy))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 92)
                    .background(Color.red.gradient)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.38), lineWidth: 1)
                    )
                    .shadow(color: Color.red.opacity(0.35), radius: 16, y: 8)
                    .shadow(color: Color.black.opacity(0.12), radius: 6, y: 3)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 22)
        .background(Color.clear)
    }

    private var emergencySOSButton: some View {
        Button {
            guard !isProcessingSOS else { return }
            if isLiveSOSActive {
                showOwnSOSActive = true
            } else {
                showSOSConfirmation = true
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(isLiveSOSActive ? AnyShapeStyle(Color.red.gradient) : AnyShapeStyle(AppBrand.heroGradient))

                if isSendingSOS {
                    HStack(spacing: 12) {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.1)
                        Text("שולח SOS...")
                            .font(.system(size: 20, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                    }
                } else if isLiveSOSActive {
                    CompactSOSCountdownLabel(
                        expiresAt: activeSOSExpiresAt ?? Date(),
                        onExpired: {
                            cancelSOSAlert(showMessage: false)
                        }
                    )
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                } else {
                    HStack(spacing: 0) {
                        Text("SOS")
                            .font(.system(size: 26, weight: .black, design: .rounded))
                            .frame(maxWidth: .infinity)

                        MagenDavidWatermark(size: 72, opacity: 0.44)

                        Text("חירום")
                            .font(.system(size: 26, weight: .black, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                }
            }
            .frame(height: 92)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.white.opacity(0.38), lineWidth: 1.5)
            )
            .shadow(color: AppBrand.deepBlue.opacity(0.34), radius: 22, y: 12)
            .shadow(color: Color.black.opacity(0.14), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
        .disabled(isSendingSOS || isProcessingSOS)
    }

    private var bottomBanner: some View {
        HStack(spacing: 0) {
            tabButton(.profile, icon: "person.fill", title: "פרופיל")
            tabButton(.friendsMap, icon: "map.fill", title: "מפת\nחברים")
            tabButton(.friends, icon: "person.2.fill", title: "חברים")
            tabButton(.peopleMap, icon: "globe.europe.africa.fill", title: "המפה")
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 6)
        .frame(height: 80)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .stroke(Color.white.opacity(0.65), lineWidth: 1)
        )
        .shadow(color: AppBrand.deepBlue.opacity(0.20), radius: 26, y: 16)
        .shadow(color: AppBrand.navy.opacity(0.08), radius: 4, y: 2)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
    }

    private func tabButton(_ tab: HomeTab, icon: String, title: String) -> some View {
        Button {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                selectedTab = tab
            }
        } label: {
            BottomBannerItem(
                icon: icon,
                title: title,
                isSelected: selectedTab == tab,
                namespace: tabBarNamespace
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title.replacingOccurrences(of: "\n", with: " "))
    }
}

private struct CompactSOSCountdownLabel: View {
    let expiresAt: Date
    let onExpired: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, Int(expiresAt.timeIntervalSince(context.date)))
            let minutes = remaining / 60
            let seconds = remaining % 60

            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 18, weight: .bold))

                Text("SOS פעיל · \(String(format: "%02d:%02d", minutes, seconds))")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))

                Text("לחץ לפתיחה")
                    .font(.system(size: 14, weight: .semibold))
                    .opacity(0.9)
            }
            .onChange(of: remaining) { value in
                if value == 0 {
                    onExpired()
                }
            }
        }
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

                    Text("לחץ לפתיחה")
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
                locationManager.endLiveSOSPreparation()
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

            let userId = Auth.auth().currentUser?.uid
                ?? UserDefaults.standard.string(forKey: "currentUserId")
                ?? "unknown"
            let message = "ישראלי/ת בצרה בואו לעזור!"
            let notificationBody = "לחץ לפתיחת מפת העזרה"
            let createdAt = Date()
            let expiresAt = Date().addingTimeInterval(60 * 60)
            let profile = UserAccountService.shared.currentProfile
            let creatorFullName = profile?.fullName ?? ""
            let creatorNickname = profile?.nickname ?? ""
            let creatorPhone = profile?.resolvedPhone ?? ""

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
            let data: [String: Any] = [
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
                "liveLocationUpdatedAt": Timestamp(),
                "creatorFullName": creatorFullName,
                "creatorNickname": creatorNickname,
                "creatorPhone": creatorPhone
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
                if activeSOSAlertId == nil {
                    locationManager.endLiveSOSPreparation()
                }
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
        showOwnSOSActive = true
    }

    private func cancelSOSAlert(showMessage: Bool) {
        guard !isProcessingSOS else { return }
        isProcessingSOS = true
        locationManager.stopLiveSOS()
        showOwnSOSActive = false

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
            refreshEmergencyIndicator()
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

                    refreshEmergencyIndicator()

                    if let incomingSOSAlert {
                        pushManager.presentLocalSOSNotificationIfNeeded(
                            alertId: incomingSOSAlert.id,
                            area: incomingSOSAlert.area
                        )
                    }
                }
            }
    }

    private func refreshEmergencyIndicator() {
        if let alert = incomingSOSAlert, alert.expiresAt <= Date() {
            incomingSOSAlert = nil
        }
        pushManager.syncEmergencyBadge(hasActiveEmergency: hasActiveIncomingEmergency)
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
                        refreshEmergencyIndicator()
                        return
                    }

                    let currentUserId = UserDefaults.standard.string(forKey: "currentUserId")
                    guard alert.createdByUserId != currentUserId,
                          isSOSAlertInCurrentArea(alert) else {
                        refreshEmergencyIndicator()
                        return
                    }

                    incomingSOSAlert = alert
                    refreshEmergencyIndicator()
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
    case profile
    case peopleMap
    case friends
    case friendsMap
}

private struct BottomBannerItem: View {

    let icon: String
    let title: String
    let isSelected: Bool
    let namespace: Namespace.ID

    var body: some View {
        ZStack {
            if isSelected {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(AppBrand.heroGradient.opacity(0.20))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.55), lineWidth: 1)
                    )
                    .padding(4)
                    .matchedGeometryEffect(id: "selectedTabBubble", in: namespace)
            }

            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(isSelected ? AppBrand.deepBlue : AppBrand.navy.opacity(0.5))

                Text(title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isSelected ? AppBrand.deepBlue : AppBrand.navy.opacity(0.5))
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct OwnEmergencyActiveView: View {
    let alert: SOSAlert
    let onCancel: () -> Void
    let onExpired: () -> Void

    @EnvironmentObject private var locationManager: AppLocationManager

    @State private var israelisInCity: Int?
    @State private var liveCoordinate: CLLocationCoordinate2D
    @State private var mapRegion: MKCoordinateRegion
    @State private var presenceListener: ListenerRegistration?
    @State private var alertListener: ListenerRegistration?
    @State private var situationText: String
    @State private var situationQuickTags: [String]
    @State private var situationVideoURL: URL?

    init(
        alert: SOSAlert,
        onCancel: @escaping () -> Void,
        onExpired: @escaping () -> Void
    ) {
        self.alert = alert
        self.onCancel = onCancel
        self.onExpired = onExpired
        _liveCoordinate = State(initialValue: alert.coordinate)
        _situationText = State(initialValue: alert.situationText)
        _situationQuickTags = State(initialValue: alert.situationQuickTags)
        _situationVideoURL = State(initialValue: alert.situationVideoURL)
        _mapRegion = State(
            initialValue: MKCoordinateRegion(
                center: alert.coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
            )
        )
    }

    var body: some View {
        ZStack {
            AppBrand.page
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    DoubleTapRoundCancelButton(onCancel: onCancel)
                    Spacer()
                }
                .padding(.top, 28)
                .padding(.horizontal, 24)

                VStack(spacing: 10) {
                    Text(alert.area)
                        .font(.system(size: 34, weight: .heavy))
                        .foregroundStyle(AppBrand.navy)
                        .multilineTextAlignment(.center)

                    Text(israelisCountText)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppBrand.deepBlue.opacity(0.82))
                }
                .padding(.top, 20)
                .padding(.horizontal, 24)

                SOSSituationEditorPanel(
                    alertId: alert.id,
                    situationText: $situationText,
                    situationQuickTags: $situationQuickTags,
                    situationVideoURL: $situationVideoURL,
                    initialVideoURL: alert.situationVideoURL
                )
                .padding(.horizontal, 16)
                .padding(.top, 16)

                Spacer(minLength: 12)

                Map(
                    coordinateRegion: $mapRegion,
                    annotationItems: [OwnEmergencyMapPin(coordinate: liveCoordinate)]
                ) { pin in
                    MapAnnotation(coordinate: pin.coordinate) {
                        Image(systemName: "location.circle.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(AppBrand.danger)
                            .background(Circle().fill(.white))
                    }
                }
                .frame(height: 220)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(AppBrand.softBorder, lineWidth: 1)
                )
                .padding(.horizontal, 20)
                .padding(.bottom, 36)
            }
        }
        .overlay(alignment: .bottom) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(alert.expiresAt.timeIntervalSince(context.date)))
                Color.clear
                    .frame(width: 0, height: 0)
                    .onChange(of: remaining) { value in
                        if value == 0 {
                            onExpired()
                        }
                    }
            }
        }
        .onAppear {
            startPresenceListener()
            startAlertListener()
            if let coordinate = locationManager.currentCoordinate ?? locationManager.preferredMapCenter {
                updateMapCenter(coordinate)
            }
        }
        .onDisappear {
            presenceListener?.remove()
            alertListener?.remove()
        }
        .onChange(of: locationManager.currentCoordinate?.latitude) { _ in
            guard let coordinate = locationManager.currentCoordinate else { return }
            updateMapCenter(coordinate)
        }
    }

    private var israelisCountText: String {
        guard let israelisInCity else {
            return "טוען..."
        }

        if israelisInCity == 1 {
            return "ישראלי/ת 1 בעיר"
        }

        return "\(israelisInCity) ישראלים בעיר"
    }

    private func updateMapCenter(_ coordinate: CLLocationCoordinate2D) {
        liveCoordinate = coordinate
        mapRegion = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
        )
    }

    private func startPresenceListener() {
        guard FirebaseApp.app() != nil else {
            israelisInCity = 1
            return
        }

        presenceListener = Firestore.firestore()
            .collection("publicPresence")
            .addSnapshotListener { snapshot, _ in
                Task { @MainActor in
                    let documents = snapshot?.documents ?? []
                    let count = countIsraelisInCity(from: documents)
                    israelisInCity = max(1, count)
                }
            }
    }

    private func countIsraelisInCity(from documents: [QueryDocumentSnapshot]) -> Int {
        let targetKey = alert.notificationTargetKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetArea = alert.area.trimmingCharacters(in: .whitespacesAndNewlines)

        let matched = documents.filter { document in
            if document.documentID.hasPrefix("operator-") {
                return false
            }

            let data = document.data()

            if !targetKey.isEmpty {
                let groupKey = (data["locationGroupKey"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if groupKey == targetKey {
                    return true
                }
            }

            let area = (data["lastKnownArea"] as? String ?? data["pushArea"] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return !targetArea.isEmpty && area == targetArea
        }

        if matched.isEmpty, !targetArea.isEmpty {
            return 1
        }

        return matched.count
    }

    private func startAlertListener() {
        guard FirebaseApp.app() != nil else { return }

        alertListener = Firestore.firestore()
            .collection("sosAlerts")
            .document(alert.id)
            .addSnapshotListener { snapshot, _ in
                Task { @MainActor in
                    guard let snapshot,
                          let updatedAlert = SOSAlert(document: snapshot) else {
                        return
                    }

                    if !updatedAlert.situationText.isEmpty {
                        situationText = updatedAlert.situationText
                    }
                    if !updatedAlert.situationQuickTags.isEmpty {
                        situationQuickTags = updatedAlert.situationQuickTags
                    }
                    if let videoURL = updatedAlert.situationVideoURL {
                        situationVideoURL = videoURL
                    }
                    updateMapCenter(updatedAlert.coordinate)
                }
            }
    }
}

private struct OwnEmergencyMapPin: Identifiable {
    let id = "me"
    let coordinate: CLLocationCoordinate2D
}

private struct DoubleTapRoundCancelButton: View {
    let onCancel: () -> Void

    @State private var awaitingSecondTap = false
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            if awaitingSecondTap {
                resetTask?.cancel()
                awaitingSecondTap = false
                onCancel()
            } else {
                awaitingSecondTap = true
                resetTask?.cancel()
                resetTask = Task {
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    await MainActor.run {
                        awaitingSecondTap = false
                    }
                }
            }
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(awaitingSecondTap ? AppBrand.danger : .white)
                        .frame(width: 72, height: 72)
                        .overlay(
                            Circle()
                                .stroke(awaitingSecondTap ? AppBrand.danger : AppBrand.softBorder, lineWidth: 1)
                        )
                        .shadow(color: AppBrand.deepBlue.opacity(0.12), radius: 10, y: 5)

                    Image(systemName: "xmark")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(awaitingSecondTap ? .white : AppBrand.danger)
                }

                Text(awaitingSecondTap ? "לחץ שוב לביטול" : "ביטול")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(awaitingSecondTap ? AppBrand.danger : AppBrand.navy.opacity(0.72))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(awaitingSecondTap ? "לחץ שוב לביטול קריאת SOS" : "ביטול קריאת SOS")
    }
}

struct EmergencyAssistView: View {
    @State private var alert: SOSAlert
    @State private var mapRegion: MKCoordinateRegion
    @State private var listener: ListenerRegistration?
    @State private var creatorFullName = ""
    @State private var creatorNickname = ""
    @State private var creatorPhone = ""
    @State private var creatorImageData: Data?
    @State private var isLoadingCreator = false
    @State private var showSituationVideo = false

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
                            .font(.system(size: 34))
                            .foregroundStyle(.red)
                            .background(Circle().fill(.white))

                        Text("צריך עזרה")
                            .font(.caption2)
                            .fontWeight(.bold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.thinMaterial)
                            .clipShape(Capsule())
                    }
                }
            }
            .layoutPriority(1)

            VStack(spacing: 8) {
                if !alert.situationQuickTags.isEmpty || !alert.situationText.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("תיאור האירוע")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppBrand.navy)

                        if !alert.situationQuickTags.isEmpty {
                            LazyVGrid(
                                columns: [
                                    GridItem(.flexible(), spacing: 8),
                                    GridItem(.flexible(), spacing: 8)
                                ],
                                spacing: 8
                            ) {
                                ForEach(alert.situationQuickTags, id: \.self) { tag in
                                    Text(tag)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 8)
                                        .background(AppBrand.danger.gradient)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }

                        if !alert.situationText.isEmpty {
                            Text(alert.situationText)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(AppBrand.softBorder, lineWidth: 1)
                                )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if alert.situationVideoURL != nil {
                    Button {
                        showSituationVideo = true
                    } label: {
                        Label("צפייה בסרטון מהמקום", systemImage: "video.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppBrand.danger)
                }

                Text(alert.message)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .multilineTextAlignment(.center)

                Text("אזור: \(alert.area)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 10) {
                    Button {
                        openWaze()
                    } label: {
                        Label("Waze", systemImage: "arrow.triangle.turn.up.right.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppBrand.deepBlue)

                    Button {
                        openGoogleMaps()
                    } label: {
                        Label("Google Maps", systemImage: "map.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(AppBrand.deepBlue)
                }

                if isLoadingCreator {
                    ProgressView("טוען פרטי קשר...")
                        .font(.caption2)
                } else if hasCreatorContactDetails {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("פרטי מי שצריך עזרה")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppBrand.navy)

                        HStack(alignment: .top, spacing: 12) {
                            ProfileAvatarView(imageData: creatorImageData, size: 72)

                            VStack(alignment: .leading, spacing: 4) {
                                if !creatorFullName.isEmpty {
                                    Text(creatorFullName)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(2)
                                }

                                if !creatorNickname.isEmpty {
                                    Text("כינוי: \(creatorNickname)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                if !creatorPhone.isEmpty {
                                    Text("טלפון: \(formattedCreatorPhone(creatorPhone))")
                                        .font(.caption)
                                        .lineLimit(1)
                                }
                            }
                        }

                        if let whatsAppURL = whatsAppChatURL(for: creatorPhone) {
                            Link(destination: whatsAppURL) {
                                Label("שיחה בוואטסאפ", systemImage: "message.fill")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .tint(Color(red: 0.15, green: 0.68, blue: 0.38))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(AppBrand.page)
        }
        .navigationTitle("עזרה בדרך")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            applyCreatorDetails(from: alert)
            startLiveListener()
            loadCreatorProfile()
        }
        .onDisappear {
            listener?.remove()
        }
        .sheet(isPresented: $showSituationVideo) {
            if let videoURL = alert.situationVideoURL {
                SOSVideoPlayerSheet(videoURL: videoURL)
            }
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
                    applyCreatorDetails(from: updatedAlert)
                    mapRegion = MKCoordinateRegion(
                        center: updatedAlert.coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018)
                    )
                }
            }
    }

    private var hasCreatorContactDetails: Bool {
        creatorImageData != nil ||
        !creatorFullName.isEmpty ||
        !creatorNickname.isEmpty ||
        !creatorPhone.isEmpty
    }

    private func applyCreatorDetails(from alert: SOSAlert) {
        if !alert.creatorFullName.isEmpty {
            creatorFullName = alert.creatorFullName
        }
        if !alert.creatorNickname.isEmpty {
            creatorNickname = alert.creatorNickname
        }
        if !alert.creatorPhone.isEmpty {
            creatorPhone = alert.creatorPhone
        }
    }

    private func loadCreatorProfile() {
        let userId = alert.createdByUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userId.isEmpty, userId != "unknown", FirebaseApp.app() != nil else { return }

        isLoadingCreator = true
        Firestore.firestore()
            .collection("users")
            .document(userId)
            .getDocument { snapshot, _ in
                Task { @MainActor in
                    isLoadingCreator = false
                    guard let data = snapshot?.data() else { return }

                    let profile = RegisteredUserProfile(id: userId, data: data)
                    creatorImageData = profile.profileImageData
                    if creatorFullName.isEmpty {
                        creatorFullName = profile.fullName
                    }
                    if creatorNickname.isEmpty {
                        creatorNickname = profile.nickname
                    }
                    if creatorPhone.isEmpty {
                        creatorPhone = profile.resolvedPhone
                    }
                }
            }
    }

    private func formattedCreatorPhone(_ phone: String) -> String {
        let trimmed = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "—" }

        let digits = UserAccountService.normalizedPhone(trimmed)
        guard digits.count == 10, digits.hasPrefix("0") else {
            return trimmed.hasPrefix("+") ? trimmed : trimmed
        }

        let prefix = digits.prefix(3)
        let middle = digits.dropFirst(3).prefix(3)
        let suffix = digits.dropFirst(6)
        return "\(prefix)-\(middle)-\(suffix)"
    }

    private func whatsAppChatURL(for phone: String) -> URL? {
        var digits = phone.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }

        if digits.hasPrefix("00972") {
            digits = String(digits.dropFirst(2))
        } else if digits.hasPrefix("0") {
            digits = "972" + digits.dropFirst()
        }

        guard digits.hasPrefix("972"), digits.count >= 11 else { return nil }

        let message = "ראיתי את קריאת ה-SOS שלך, אני בדרך לעזור"
        guard let encodedMessage = message.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return URL(string: "https://wa.me/\(digits)")
        }

        return URL(string: "https://wa.me/\(digits)?text=\(encodedMessage)")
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
    let creatorFullName: String
    let creatorNickname: String
    let creatorPhone: String
    let situationText: String
    let situationQuickTags: [String]
    let situationVideoURL: URL?

    init?(
        id: String,
        message: String,
        area: String,
        notificationTargetKey: String = "",
        createdByUserId: String,
        createdAt: Date,
        expiresAt: Date,
        latitude: Double,
        longitude: Double,
        creatorFullName: String = "",
        creatorNickname: String = "",
        creatorPhone: String = "",
        situationText: String = "",
        situationQuickTags: [String] = [],
        situationVideoURL: URL? = nil
    ) {
        self.id = id
        self.message = message
        self.area = area
        self.notificationTargetKey = notificationTargetKey
        self.createdByUserId = createdByUserId
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        self.creatorFullName = creatorFullName
        self.creatorNickname = creatorNickname
        self.creatorPhone = creatorPhone
        self.situationText = situationText
        self.situationQuickTags = situationQuickTags
        self.situationVideoURL = situationVideoURL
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
        let creatorFullName = data["creatorFullName"] as? String ?? ""
        let creatorNickname = data["creatorNickname"] as? String ?? ""
        let creatorPhone = data["creatorPhone"] as? String ?? ""
        let situationText = data["situationText"] as? String ?? ""
        let situationQuickTags = data["situationQuickTags"] as? [String] ?? []
        let situationVideoURL = (data["situationVideoURL"] as? String).flatMap(URL.init(string:))

        self.init(
            id: document.documentID,
            message: message,
            area: area,
            notificationTargetKey: notificationTargetKey,
            createdByUserId: createdByUserId,
            createdAt: createdAt,
            expiresAt: expiresAt,
            latitude: latitude,
            longitude: longitude,
            creatorFullName: creatorFullName,
            creatorNickname: creatorNickname,
            creatorPhone: creatorPhone,
            situationText: situationText,
            situationQuickTags: situationQuickTags,
            situationVideoURL: situationVideoURL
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
        lhs.creatorFullName == rhs.creatorFullName &&
        lhs.creatorNickname == rhs.creatorNickname &&
        lhs.creatorPhone == rhs.creatorPhone &&
        lhs.situationText == rhs.situationText &&
        lhs.situationQuickTags == rhs.situationQuickTags &&
        lhs.situationVideoURL == rhs.situationVideoURL &&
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
        hasher.combine(creatorFullName)
        hasher.combine(creatorNickname)
        hasher.combine(creatorPhone)
        hasher.combine(situationText)
        hasher.combine(situationQuickTags)
        hasher.combine(situationVideoURL?.absoluteString)
        hasher.combine(coordinate.latitude)
        hasher.combine(coordinate.longitude)
    }
}

#Preview {
    HomeView()
        .environmentObject(AppLocationManager())
}
