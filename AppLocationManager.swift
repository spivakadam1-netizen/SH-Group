import Combine
import CoreLocation
import FirebaseCore
import FirebaseFirestore
import MapKit
import SwiftUI
import UIKit

@MainActor
final class AppLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {

    @Published var authorizationStatus: CLAuthorizationStatus
    @Published var generalArea: String
    @Published private(set) var currentCoordinate: CLLocationCoordinate2D?
    @Published var locationGroupKey: String

    private let locationManager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var activeSOSAlertId: String?
    private var activeSOSExpiresAt: Date?
    private var isContinuousTrackingActive = false
    private var lastPersistedArea: String?
    private var lastPersistedGroupKey: String?
    private var lastPersistedCoordinate: CLLocationCoordinate2D?
    private var lastAreaPersistedAt: Date?
    private var lastMovementHistoryCoordinate: CLLocationCoordinate2D?
    private var lastMovementHistorySavedAt: Date?
    private var lastLiveSOSCoordinate: CLLocationCoordinate2D?
    private var lastLiveSOSUpdatedAt: Date?
    private var lastGeocodedCoordinate: CLLocationCoordinate2D?
    private var lastGeocodeStartedAt: Date?
    private var pendingGeocodeTask: Task<Void, Never>?
    private var isGeocodingInProgress = false
    private var lastPublishedCoordinate: CLLocationCoordinate2D?
    private var pushSyncTask: Task<Void, Never>?

    var isAlwaysAuthorized: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        authorizationStatus == .authorizedAlways
        #endif
    }

    private static let simulatorDemoArea = "קופנגן"
    private static let simulatorDemoCoordinate = CLLocationCoordinate2D(latitude: 9.7319, longitude: 100.0136)

    var preferredMapCenter: CLLocationCoordinate2D? {
        if let currentCoordinate {
            return currentCoordinate
        }

        let latitude = UserDefaults.standard.double(forKey: "lastKnownLatitude")
        let longitude = UserDefaults.standard.double(forKey: "lastKnownLongitude")
        guard latitude != 0, longitude != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var authorizationMessage: String {
        switch authorizationStatus {
        case .notDetermined:
            return "לחץ על הכפתור ובחר Always אם האפשרות מופיעה."
        case .authorizedWhenInUse:
            return "כרגע מאושר רק בעת שימוש. חובה לפתוח הגדרות ולבחור Always."
        case .denied, .restricted:
            return "הרשאת המיקום חסומה. פתח הגדרות ובחר Always."
        case .authorizedAlways:
            return "מיקום תמידי מאושר."
        @unknown default:
            return "נדרש אישור מיקום תמידי."
        }
    }

    override init() {
        authorizationStatus = locationManager.authorizationStatus
        generalArea = UserDefaults.standard.string(forKey: "lastKnownArea") ?? "לא ידוע"
        locationGroupKey = UserDefaults.standard.string(forKey: "lastLocationGroupKey") ?? ""

        super.init()

        locationManager.delegate = self
        configureLocationManager()
        restoreSavedCoordinateIfAvailable()

        #if targetEnvironment(simulator)
        applySimulatorDemoLocation()
        #else
        if isAlwaysAuthorized {
            startBackgroundLocationTracking()
            refreshLocationNow()
            syncLastKnownArea()
        }
        #endif
    }

    private func restoreSavedCoordinateIfAvailable() {
        let latitude = UserDefaults.standard.double(forKey: "lastKnownLatitude")
        let longitude = UserDefaults.standard.double(forKey: "lastKnownLongitude")
        guard latitude != 0, longitude != 0 else { return }
        let saved = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        currentCoordinate = saved
        lastPublishedCoordinate = saved
    }

    /// מבקש מיקום מיידי — חשוב לכפתור SOS כשהמשתמש לא זז מספיק ל-significant-change.
    func refreshLocationNow() {
        #if targetEnvironment(simulator)
        applySimulatorDemoLocation()
        return
        #endif

        guard isAlwaysAuthorized else { return }

        locationManager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        locationManager.distanceFilter = kCLDistanceFilterNone
        startContinuousLocationTracking()
        locationManager.requestLocation()
    }

    func ensureCoordinateForSOS(timeout: TimeInterval = 10) async -> CLLocationCoordinate2D? {
        if let currentCoordinate {
            return currentCoordinate
        }

        if let saved = preferredMapCenter {
            currentCoordinate = saved
            return saved
        }

        refreshLocationNow()

        let pollIntervalNanoseconds: UInt64 = 250_000_000
        let attempts = Int((timeout * 1_000_000_000) / Double(pollIntervalNanoseconds))
        for _ in 0..<attempts {
            if let currentCoordinate {
                return currentCoordinate
            }
            try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }

        return preferredMapCenter
    }

    func requestAlwaysAuthorization() {
        #if targetEnvironment(simulator)
        applySimulatorDemoLocation()
        #else
        switch authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        case .denied, .restricted:
            openLocationSettings()
        case .authorizedAlways:
            startBackgroundLocationTracking()
        @unknown default:
            break
        }
        #endif
    }

    func requestOnboardingLocationAccess() {
        requestAlwaysAuthorization()
    }

    func refreshAuthorizationStatus() {
        authorizationStatus = locationManager.authorizationStatus
    }

    func syncLastKnownArea() {
        persistGeneralArea(generalArea, coordinate: currentCoordinate.map { makeGeneralCoordinate(from: $0) })
    }

    func refreshLocationForAppOpen() {
        authorizationStatus = locationManager.authorizationStatus

        #if targetEnvironment(simulator)
        applySimulatorDemoLocation()
        syncLastKnownArea()
        #else
        guard isAlwaysAuthorized else {
            locationManager.stopUpdatingLocation()
            locationManager.stopMonitoringSignificantLocationChanges()
            currentCoordinate = nil
            return
        }

        startBackgroundLocationTracking()
        refreshLocationNow()
        syncLastKnownArea()
        #endif
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange(manager)
        }
    }

    private func handleAuthorizationChange(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        OnboardingPermissionNotifier.postChange()

        #if targetEnvironment(simulator)
        applySimulatorDemoLocation()
        syncLastKnownArea()
        #else
        if authorizationStatus == .authorizedAlways {
            startBackgroundLocationTracking()
            refreshLocationNow()
            syncLastKnownArea()
        } else {
            manager.stopUpdatingLocation()
            manager.stopMonitoringSignificantLocationChanges()
        }
        #endif
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            self?.handleLocationUpdates(locations)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.handleLocationFailure(error)
        }
    }

    private func handleLocationFailure(_ error: Error) {
        guard (error as NSError).code != CLError.denied.rawValue else { return }
        if currentCoordinate == nil, let saved = preferredMapCenter {
            currentCoordinate = saved
        }
    }

    private func handleLocationUpdates(_ locations: [CLLocation]) {
        guard let location = locations.last(where: {
            $0.horizontalAccuracy >= 0 &&
            abs($0.timestamp.timeIntervalSinceNow) <= 300
        }) else {
            return
        }

        let coordinate = location.coordinate
        let generalCoordinate = makeGeneralCoordinate(from: coordinate)

        currentCoordinate = coordinate
        lastPublishedCoordinate = coordinate

        if activeSOSAlertId == nil, isContinuousTrackingActive {
            locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
            locationManager.distanceFilter = 500
            stopContinuousLocationTracking()
        }

        let currentArea = generalArea == "לא ידוע" ? "אזור נוכחי" : generalArea
        persistGeneralArea(currentArea, coordinate: generalCoordinate)
        updateLiveSOSLocation(coordinate)
        scheduleReverseGeocode(for: location, generalCoordinate: generalCoordinate)
    }

    private func scheduleReverseGeocode(for location: CLLocation, generalCoordinate: CLLocationCoordinate2D) {
        let movedEnough = hasMovedEnough(from: lastGeocodedCoordinate, to: location.coordinate, minimumMeters: 1_000)
        let geocodedRecently = Date().timeIntervalSince(lastGeocodeStartedAt ?? .distantPast) < 600
        guard movedEnough || !geocodedRecently else { return }

        pendingGeocodeTask?.cancel()
        geocoder.cancelGeocode()
        lastGeocodeStartedAt = Date()
        lastGeocodedCoordinate = location.coordinate

        pendingGeocodeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await self?.performReverseGeocode(for: location, generalCoordinate: generalCoordinate)
        }
    }

    private func performReverseGeocode(
        for location: CLLocation,
        generalCoordinate: CLLocationCoordinate2D
    ) async {
        guard !isGeocodingInProgress else { return }
        isGeocodingInProgress = true
        defer { isGeocodingInProgress = false }

        if #available(iOS 26.0, *) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let request = MKReverseGeocodingRequest(location: location)
                request?.getMapItems { [weak self] mapItems, _ in
                    Task { @MainActor in
                        defer { continuation.resume() }
                        guard let self, let mapItem = mapItems?.first else { return }

                        let area = [
                            mapItem.addressRepresentations?.cityName,
                            mapItem.addressRepresentations?.cityWithContext,
                            mapItem.addressRepresentations?.regionName,
                            mapItem.address?.shortAddress
                        ]
                        .compactMap { $0 }
                        .map(Self.cleanAreaName)
                        .first { !$0.isEmpty } ?? "אזור נוכחי"

                        self.updateGeneralArea(area, coordinate: generalCoordinate)
                    }
                }
            }
            return
        }

        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location)
            guard let placemark = placemarks.first else { return }

            let area = [
                placemark.locality,
                placemark.subLocality,
                placemark.subAdministrativeArea,
                placemark.administrativeArea,
                placemark.country
            ]
            .compactMap { $0 }
            .map(Self.cleanAreaName)
            .first { !$0.isEmpty } ?? "אזור נוכחי"

            let coordinate = placemark.location?.coordinate ?? location.coordinate
            updateGeneralArea(area, coordinate: makeGeneralCoordinate(from: coordinate))
        } catch {
            return
        }
    }

    func startLiveSOS(alertId: String, expiresAt: Date) {
        activeSOSAlertId = alertId
        activeSOSExpiresAt = expiresAt
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 15
        startContinuousLocationTracking()

        if let coordinate = currentCoordinate {
            updateLiveSOSLocation(coordinate)
        }
    }

    func stopLiveSOS() {
        guard let alertId = activeSOSAlertId,
              FirebaseApp.app() != nil else {
            clearLiveSOSState()
            return
        }

        Firestore.firestore()
            .collection("sosAlerts")
            .document(alertId)
            .setData(
                [
                    "status": "cancelled",
                    "endedAt": Timestamp()
                ],
                merge: true
            )

        clearLiveSOSState()
    }

    private func keepSavedArea(coordinate: CLLocationCoordinate2D? = nil) {
        let savedArea = UserDefaults.standard.string(forKey: "lastKnownArea") ?? "אזור נוכחי"
        generalArea = savedArea == "לא ידוע" ? "אזור נוכחי" : savedArea

        if let coordinate {
            persistGeneralArea(generalArea, coordinate: makeGeneralCoordinate(from: coordinate))
        }
    }

    private func updateGeneralArea(_ area: String, coordinate: CLLocationCoordinate2D?) {
        generalArea = area
        persistGeneralArea(area, coordinate: coordinate)
    }

    nonisolated private static func cleanAreaName(_ area: String) -> String {
        area
            .replacingOccurrences(of: " District", with: "")
            .replacingOccurrences(of: " Municipality", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func persistGeneralArea(_ area: String, coordinate: CLLocationCoordinate2D?) {
        UserDefaults.standard.set(area, forKey: "lastKnownArea")
        let groupKey = Self.makeLocationGroupKey(area: area, coordinate: coordinate)
        locationGroupKey = groupKey
        UserDefaults.standard.set(groupKey, forKey: "lastLocationGroupKey")

        guard let userId = UserDefaults.standard.string(forKey: "currentUserId"),
              FirebaseApp.app() != nil else {
            return
        }

        if shouldSkipAreaCloudWrite(area: area, groupKey: groupKey, coordinate: coordinate) {
            return
        }

        lastPersistedArea = area
        lastPersistedGroupKey = groupKey
        lastPersistedCoordinate = coordinate
        lastAreaPersistedAt = Date()

        var data: [String: Any] = [
            "lastKnownArea": area,
            "locationGroupKey": groupKey,
            "lastLocationUpdatedAt": Timestamp(),
            "locationPrecision": "areaOnly"
        ]

        if let coordinate {
            data["lastAreaLatitude"] = coordinate.latitude
            data["lastAreaLongitude"] = coordinate.longitude
            UserDefaults.standard.set(coordinate.latitude, forKey: "lastKnownLatitude")
            UserDefaults.standard.set(coordinate.longitude, forKey: "lastKnownLongitude")
        }

        Firestore.firestore()
            .collection("users")
            .document(userId)
            .setData(data, merge: true)

        syncPublicPresence(userId: userId, area: area, groupKey: groupKey, coordinate: coordinate)

        saveMovementHistoryIfNeeded(userId: userId, area: area, groupKey: groupKey, coordinate: coordinate)

        scheduleDebouncedPushSync(area: area, locationGroupKey: groupKey)
    }

    private func syncPublicPresence(
        userId: String,
        area: String,
        groupKey: String,
        coordinate: CLLocationCoordinate2D?
    ) {
        let canEnter = UserAccountService.shared.canEnterApplication

        guard canEnter else { return }

        var presence: [String: Any] = [
            "userId": userId,
            "lastKnownArea": area,
            "locationGroupKey": groupKey,
            "updatedAt": Timestamp()
        ]

        if let coordinate {
            presence["lastAreaLatitude"] = coordinate.latitude
            presence["lastAreaLongitude"] = coordinate.longitude
        }

        Firestore.firestore()
            .collection("publicPresence")
            .document(userId)
            .setData(presence, merge: true)
    }

    private func scheduleDebouncedPushSync(area: String, locationGroupKey: String) {
        pushSyncTask?.cancel()
        pushSyncTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            AppPushNotificationManager.shared.syncCurrentUserPushState(
                area: area,
                locationGroupKey: locationGroupKey
            )
        }
    }

    private func saveMovementHistoryIfNeeded(
        userId: String,
        area: String,
        groupKey: String,
        coordinate: CLLocationCoordinate2D?
    ) {
        guard let coordinate else { return }

        let movedEnough = hasMovedEnough(from: lastMovementHistoryCoordinate, to: coordinate, minimumMeters: 500)
        let savedRecently = Date().timeIntervalSince(lastMovementHistorySavedAt ?? .distantPast) < 600
        guard movedEnough || !savedRecently else { return }

        lastMovementHistoryCoordinate = coordinate
        lastMovementHistorySavedAt = Date()

        Firestore.firestore()
            .collection("users")
            .document(userId)
            .collection("movementHistory")
            .addDocument(data: [
                "area": area,
                "locationGroupKey": groupKey,
                "latitude": coordinate.latitude,
                "longitude": coordinate.longitude,
                "recordedAt": Timestamp()
            ])
    }

    private func updateLiveSOSLocation(_ coordinate: CLLocationCoordinate2D) {
        guard let alertId = activeSOSAlertId,
              let expiresAt = activeSOSExpiresAt else {
            return
        }

        guard Date() < expiresAt else {
            stopLiveSOS()
            return
        }

        guard FirebaseApp.app() != nil else { return }
        guard shouldSendLiveSOSUpdate(coordinate) else { return }

        lastLiveSOSCoordinate = coordinate
        lastLiveSOSUpdatedAt = Date()

        Firestore.firestore()
            .collection("sosAlerts")
            .document(alertId)
            .setData(
                [
                    "liveLatitude": coordinate.latitude,
                    "liveLongitude": coordinate.longitude,
                    "liveLocationUpdatedAt": Timestamp(),
                    "expiresAt": Timestamp(date: expiresAt)
                ],
                merge: true
            )
    }

    private func shouldSkipAreaCloudWrite(area: String, groupKey: String, coordinate: CLLocationCoordinate2D?) -> Bool {
        let areaChanged = area != lastPersistedArea || groupKey != lastPersistedGroupKey
        let movedEnough = hasMovedEnough(from: lastPersistedCoordinate, to: coordinate, minimumMeters: 1_000)
        let recentlySynced = Date().timeIntervalSince(lastAreaPersistedAt ?? .distantPast) < 300

        return !areaChanged && !movedEnough && recentlySynced
    }

    private func shouldSendLiveSOSUpdate(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let movedEnough = hasMovedEnough(from: lastLiveSOSCoordinate, to: coordinate, minimumMeters: 15)
        let sentRecently = Date().timeIntervalSince(lastLiveSOSUpdatedAt ?? .distantPast) < 5
        return movedEnough || !sentRecently
    }

    private func hasMovedEnough(
        from oldCoordinate: CLLocationCoordinate2D?,
        to newCoordinate: CLLocationCoordinate2D?,
        minimumMeters: CLLocationDistance
    ) -> Bool {
        guard let oldCoordinate, let newCoordinate else { return true }

        let oldLocation = CLLocation(latitude: oldCoordinate.latitude, longitude: oldCoordinate.longitude)
        let newLocation = CLLocation(latitude: newCoordinate.latitude, longitude: newCoordinate.longitude)
        return oldLocation.distance(from: newLocation) >= minimumMeters
    }

    private func makeGeneralCoordinate(from coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: (coordinate.latitude * 20).rounded() / 20,
            longitude: (coordinate.longitude * 20).rounded() / 20
        )
    }

    static func makeLocationGroupKey(area: String, coordinate: CLLocationCoordinate2D?) -> String {
        let trimmedArea = area.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedArea.isEmpty, trimmedArea != "לא ידוע", trimmedArea != "אזור נוכחי" {
            return "area:\(trimmedArea.lowercased())"
        }

        if let coordinate {
            let latitude = (coordinate.latitude * 20).rounded() / 20
            let longitude = (coordinate.longitude * 20).rounded() / 20
            return "geo:\(latitude),\(longitude)"
        }

        return ""
    }

    private func clearLiveSOSState() {
        activeSOSAlertId = nil
        activeSOSExpiresAt = nil
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        locationManager.distanceFilter = 500
        stopContinuousLocationTracking()
    }

    private func configureLocationManager() {
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
        locationManager.distanceFilter = 500
        locationManager.activityType = .otherNavigation
        locationManager.pausesLocationUpdatesAutomatically = true

        #if !targetEnvironment(simulator)
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = false
        #endif
    }

    private func startBackgroundLocationTracking() {
        guard isAlwaysAuthorized else { return }
        locationManager.startMonitoringSignificantLocationChanges()
    }

    private func startContinuousLocationTracking() {
        guard isAlwaysAuthorized else { return }
        guard !isContinuousTrackingActive else { return }
        isContinuousTrackingActive = true
        locationManager.startUpdatingLocation()
    }

    private func stopContinuousLocationTracking() {
        guard isContinuousTrackingActive else { return }
        isContinuousTrackingActive = false
        locationManager.stopUpdatingLocation()
        if isAlwaysAuthorized {
            locationManager.startMonitoringSignificantLocationChanges()
        }
    }

    private func applySimulatorDemoLocation() {
        authorizationStatus = .authorizedAlways
        generalArea = Self.simulatorDemoArea
        currentCoordinate = Self.simulatorDemoCoordinate
        persistGeneralArea(Self.simulatorDemoArea, coordinate: makeGeneralCoordinate(from: Self.simulatorDemoCoordinate))
    }

    func openLocationSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

struct AppRootView: View {

    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var pushManager: AppPushNotificationManager
    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var contactsManager: ContactsPermissionManager

    @State private var didBootstrap = false
    @State private var authScreen: AuthScreen = .entry

    private enum AuthScreen {
        case entry
        case login
        case register
    }
    @State private var foregroundRefreshTask: Task<Void, Never>?

    private var isOnboardingComplete: Bool {
        OnboardingGate.isLiveComplete(
            pushManager: pushManager,
            locationManager: locationManager,
            contactsManager: contactsManager
        )
    }

    var body: some View {
        Group {
            if shouldCompleteLogin {
                AuthFlowCompletionView(
                    mode: .login,
                    onRecovery: handleAuthRecovery
                )
            } else if shouldCompleteRegistration {
                AuthFlowCompletionView(
                    mode: .registration,
                    onRecovery: handleAuthRecovery
                )
            } else if !accountService.isFirebaseSignedIn {
                // עמוד 1: בחירה הרשמה/התחברות — עד שהמשתמש לא מחובר
                postOnboardingAuthFlow
            } else if !accountService.hasFirestoreProfile {
                // שחזור נדיר: מחובר ב-Firebase אבל אין פרופיל (ללא טיוטה)
                registrationRecoveryFlow
            } else if !canEnterApplication {
                // הרשמה: אחרי שמירת פרטים → ת.ז./דרכון → המתנה לאישור
                identityGateView
            } else if !isOnboardingComplete {
                OnboardingPermissionsFlowView()
            } else if accountService.isOperatorAuthenticated {
                OperatorRootView()
            } else if !locationManager.isAlwaysAuthorized {
                LocationRequiredView()
            } else if !contactsManager.isOnboardingAuthorized {
                ContactsPermissionView()
            } else {
                // התחברות: אחרי אימות → כניסה ישירה לעמוד הבית
                HomeView()
            }
        }
        .onAppear {
            guard !didBootstrap else { return }
            didBootstrap = true

            accountService.startAuthStateListener()
            accountService.clearStaleRegistrationLockIfNeeded()
            pushManager.refreshAuthorizationStatus()
            contactsManager.refreshAuthorizationStatus()
            OnboardingGate.refreshCompletion(
                pushManager: pushManager,
                locationManager: locationManager,
                contactsManager: contactsManager
            )

            if accountService.isFirebaseSignedIn && accountService.hasFirestoreProfile {
                accountService.startListeningToCurrentUser()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            foregroundRefreshTask?.cancel()
            foregroundRefreshTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard !Task.isCancelled else { return }
                locationManager.refreshLocationForAppOpen()
                pushManager.refreshAuthorizationStatus()
                contactsManager.refreshAuthorizationStatus()
                OnboardingGate.refreshCompletion(
                    pushManager: pushManager,
                    locationManager: locationManager,
                    contactsManager: contactsManager
                )
            }
        }
    }

    private var canEnterApplication: Bool {
        accountService.canEnterApplication
    }

    /// התחברות: אחרי OTP — טוען פרופיל ונכנס לאפליקציה (בלי ת.ז. מחדש).
    private var shouldCompleteLogin: Bool {
        accountService.isFirebaseSignedIn && accountService.isFinishingLogin
    }

    /// הרשמה: אחרי OTP — שומר פרטים וממשיך לת.ז./דרכון.
    private var shouldCompleteRegistration: Bool {
        accountService.isFirebaseSignedIn
            && !accountService.hasFirestoreProfile
            && (accountService.isFinishingRegistration || accountService.pendingRegistrationDraft != nil)
    }

    @ViewBuilder
    private var identityGateView: some View {
        switch accountService.identityStatus {
        case .pending:
            IdentityWaitingApprovalView()
        case .rejected:
            IdentityRejectedView()
        case .notSubmitted:
            IdentityUploadView()
        case .approved:
            IdentityWaitingApprovalView()
        }
    }

    /// מסך בחירה → הרשמה או התחברות.
    private var postOnboardingAuthFlow: some View {
        NavigationStack {
            Group {
                switch authScreen {
                case .entry:
                    AuthEntryView(
                        onRegister: { authScreen = .register },
                        onLogin: { authScreen = .login }
                    )
                case .login:
                    LoginView(
                        showsBackToRegistration: true,
                        onBack: { authScreen = .entry },
                        onSwitchToRegister: { authScreen = .register }
                    )
                case .register:
                    RegistrationView(
                        allowSwitchToLogin: true,
                        onSwitchToLogin: { authScreen = .login }
                    )
                }
            }
        }
    }

    private func handleAuthRecovery(_ destination: UserAccountService.AuthRecoveryDestination) {
        try? accountService.signOutForLoginOnly()
        accountService.clearRegistrationFlowState()
        accountService.clearLoginFlowState()

        switch destination {
        case .register:
            authScreen = .register
        case .login:
            authScreen = .login
        case .none:
            authScreen = .entry
        }
    }

    /// שחזור הרשמה כשאין טיוטה שמורה (למשל אחרי קריסה לפני שמירת הפרופיל).
    private var registrationRecoveryFlow: some View {
        NavigationStack {
            RegistrationView(resumeAfterAuth: true)
        }
    }
}

private enum AuthFlowCompletionMode {
    case login
    case registration
}

/// מסך ביניים: שומר את סדר הפעולות אחרי אימות Firebase.
private struct AuthFlowCompletionView: View {

    let mode: AuthFlowCompletionMode
    var onRecovery: ((UserAccountService.AuthRecoveryDestination) -> Void)?

    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var locationManager: AppLocationManager

    @State private var errorMessage = ""
    @State private var recoveryDestination: UserAccountService.AuthRecoveryDestination = .none
    @State private var isWorking = true

    var body: some View {
        VStack(spacing: 20) {
            if isWorking {
                ProgressView()
            }

            Text(isWorking ? statusTitle : errorTitle)
                .font(.headline)
                .multilineTextAlignment(.center)

            if isWorking {
                Text(statusSubtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)

                if recoveryDestination == .register {
                    Button("עבור להרשמה") {
                        onRecovery?(.register)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if recoveryDestination == .login {
                    Button("עבור להתחברות") {
                        onRecovery?(.login)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if recoveryDestination == .none {
                    Button("חזרה למסך כניסה") {
                        onRecovery?(.none)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBrand.page)
        .task {
            await completeFlow()
        }
    }

    private var errorTitle: String {
        switch recoveryDestination {
        case .register:
            return "משתמש לא קיים"
        case .login:
            return "פרופיל קיים"
        case .none:
            return "לא הצלחנו להמשיך"
        }
    }

    private var statusTitle: String {
        switch mode {
        case .login:
            return "מתחבר/ת…"
        case .registration:
            return "שומר/ת את החשבון…"
        }
    }

    private var statusSubtitle: String {
        switch mode {
        case .login:
            return "אימות הצליח — פותחים את האפליקציה"
        case .registration:
            return "יוצר/ים את החשבון — מיד ממשיכים להעלאת ת.ז. או דרכון"
        }
    }

    private func completeFlow() async {
        do {
            switch mode {
            case .login:
                try await accountService.finishPendingLoginIfNeeded(
                    locationManager: locationManager
                )
            case .registration:
                try await accountService.finishPendingRegistrationIfNeeded(
                    locationManager: locationManager
                )
            }
        } catch {
            isWorking = false
            if let accountError = error as? UserAccountService.UserAccountError {
                recoveryDestination = accountError.recoveryDestination
            }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

private struct OperatorRootView: View {

    var body: some View {
        NavigationStack {
            AdminApprovalsView()
        }
    }
}

private struct IdentityWaitingApprovalView: View {

    @EnvironmentObject private var accountService: UserAccountService

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "person.text.rectangle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.blue)

                Text("המסמך ממתין לאישור")
                    .font(.title2)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                Text("אפשר להיכנס לישראלה רק אחרי שהמפעיל מאשר את המסמך. אפשר לחזור למסך ההתחברות — החשבון יישאר בתהליך אישור.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if let profile = accountService.currentProfile {
                    Text("זמן המתנה: \(profile.waitingTimeText)")
                        .font(.headline)
                }

                ProgressView()

                if accountService.isCurrentUserOperator {
                    NavigationLink {
                        AdminApprovalsView()
                    } label: {
                        Label("דף מפעיל", systemImage: "checkmark.shield.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 8)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("ממתין לאישור")
            .navigationBarTitleDisplayMode(.inline)
            .authBackToolbar {
                Task { @MainActor in
                    try? accountService.signOutForLoginOnly()
                }
            }
        }
    }
}

private struct IdentityRejectedView: View {

    @State private var showResubmit = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image(systemName: "xmark.seal.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(AppBrand.danger)

                Text("הבקשה לא אושרה")
                    .font(.title2)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                Text("משתמש יקר, לא אושרת בגלל חוסר התאמה בפרטים. מוזמן/ת להגיש אישור מחדש.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button {
                    showResubmit = true
                } label: {
                    Text("הגש אישור מחדש")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(AppBrand.heroGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBrand.page)
            .navigationTitle("לא אושר")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showResubmit) {
                IdentityUploadView()
            }
        }
    }
}

private struct LocationRequiredView: View {

    @EnvironmentObject private var locationManager: AppLocationManager
    @State private var didOpenSettingsAutomatically = false

    var body: some View {
        NavigationStack {
            ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.94, green: 0.97, blue: 1.0),
                    Color(red: 0.86, green: 0.92, blue: 0.98)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 22) {
                Image(systemName: "location.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.blue)

                Text("נדרש אישור מיקום תמידי")
                    .font(.title)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                Text("כדי להשתמש בישראלה חייבים לאשר מיקום תמידי. נשמור רק אזור כללי כמו עיר, כפר או אזור קרוב, לא כתובת מדויקת.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Text(locationManager.authorizationMessage)
                    .font(.caption)
                    .foregroundStyle(locationManager.isAlwaysAuthorized ? .green : .red)
                    .multilineTextAlignment(.center)

                Button(actionButtonTitle) {
                    locationManager.requestAlwaysAuthorization()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if locationManager.authorizationStatus == .denied ||
                    locationManager.authorizationStatus == .restricted {
                    Text("אם סירבת בעבר, פתח את הגדרות האייפון ובחר Always.")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(28)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            openSettingsAutomaticallyIfNeeded()
        }
        .onChange(of: locationManager.authorizationStatus) { _ in
            openSettingsAutomaticallyIfNeeded()
        }
    }

    private var actionButtonTitle: String {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            return "אשר מיקום תמידי"
        default:
            return "פתח הגדרות ובחר תמיד"
        }
    }

    private func openSettingsAutomaticallyIfNeeded() {
        guard !didOpenSettingsAutomatically else { return }

        switch locationManager.authorizationStatus {
        case .authorizedWhenInUse, .denied, .restricted:
            didOpenSettingsAutomatically = true
            locationManager.openLocationSettings()
        default:
            break
        }
    }
}
