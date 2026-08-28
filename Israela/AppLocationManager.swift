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
    private var isLiveGPSMode = false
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
    private var lastMovementHistoryArea: String?
    private var pushSyncTask: Task<Void, Never>?
    private var lastPresenceSyncedAt: Date?
    private var pendingAppOpenLocationRefresh = false
    private var appOpenRefreshFallbackTask: Task<Void, Never>?

    var isAlwaysAuthorized: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        authorizationStatus == .authorizedAlways
        #endif
    }

    private static let simulatorDemoArea = "קופנגן"
    private static let simulatorDemoCoordinate = CLLocationCoordinate2D(latitude: 9.7319, longitude: 100.0136)

    /// מדיניות מיקום: רק עיר — ללא רחוב, ללא GPS מדויק.
    private enum CityOnlyLocationPolicy {
        static let desiredAccuracy = kCLLocationAccuracyThreeKilometers
        /// עדכון GPS רק אחרי תזוזה משמעותית (~10 ק"מ).
        static let distanceFilter: CLLocationDistance = 10_000
        /// זיהוי עיר מחדש רק אחרי ~15 ק"מ או cooldown.
        static let geocodeMinimumMoveMeters: CLLocationDistance = 15_000
        static let geocodeCooldownSeconds: TimeInterval = 1_800
        /// כתיבה לענן — לכל היותר פעם בשעה אם העיר לא השתנתה.
        static let cloudResyncSeconds: TimeInterval = 3_600
    }

    /// SOS חי: GPS מדויק מהלחיצה ועד ביטול (עד שעה).
    private enum LiveSOSLocationPolicy {
        static let desiredAccuracy = kCLLocationAccuracyBestForNavigation
        static let distanceFilter: CLLocationDistance = 10
        static let minimumMoveMeters: CLLocationDistance = 15
        static let updateCooldownSeconds: TimeInterval = 15
        static let maxHorizontalAccuracy: CLLocationAccuracy = 120
    }

    var preferredMapCenter: CLLocationCoordinate2D? {
        let area = generalArea.trimmingCharacters(in: .whitespacesAndNewlines)
        if !area.isEmpty, area != "לא ידוע", area != "אזור נוכחי" {
            if let cityCenter = AreaCoordinateLookup.cityCenter(for: area, fallback: currentCoordinate) {
                return cityCenter
            }
        }

        if let currentCoordinate {
            return AreaCoordinateLookup.cityCenter(for: area, fallback: currentCoordinate) ?? currentCoordinate
        }

        let latitude = UserDefaults.standard.double(forKey: "lastKnownLatitude")
        let longitude = UserDefaults.standard.double(forKey: "lastKnownLongitude")
        guard latitude != 0, longitude != 0 else { return nil }
        let saved = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        return AreaCoordinateLookup.cityCenter(for: area, fallback: saved) ?? saved
    }

    var authorizationMessage: String {
        switch authorizationStatus {
        case .notDetermined:
            return "לחץ על הכפתור ובחר «תמיד» אם האפשרות מופיעה."
        case .authorizedWhenInUse:
            return "כרגע מאושר רק בעת שימוש. חובה לפתוח הגדרות ולבחור «תמיד»."
        case .denied, .restricted:
            return "הרשאת המיקום חסומה. פתח הגדרות ובחר «תמיד»."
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
        observePresenceApprovalNotifications()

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
        let area = UserDefaults.standard.string(forKey: "lastKnownArea") ?? generalArea
        let cityCoordinate = cityOnlyCoordinate(for: area, near: saved)
        currentCoordinate = cityCoordinate
        lastPublishedCoordinate = cityCoordinate
    }

    /// מבקש עדכון מיקום חד-פעמי ברזולוציה נמוכה — מספיק לזיהוי עיר.
    func refreshLocationNow() {
        #if targetEnvironment(simulator)
        applySimulatorDemoLocation()
        return
        #endif

        guard isAlwaysAuthorized else { return }

        applyMinimumLocationConfiguration()
        locationManager.requestLocation()
    }

    /// מיקום GPS חי ל-SOS — לא מעוגל לעיר.
    func ensureCoordinateForSOS(timeout: TimeInterval = 15) async -> CLLocationCoordinate2D? {
        isLiveGPSMode = true
        applyLiveSOSLocationConfiguration()
        locationManager.pausesLocationUpdatesAutomatically = false
        startContinuousLocationTracking()
        locationManager.requestLocation()

        let pollIntervalNanoseconds: UInt64 = 250_000_000
        let attempts = Int((timeout * 1_000_000_000) / Double(pollIntervalNanoseconds))
        for _ in 0..<attempts {
            if let live = currentCoordinate {
                return live
            }
            try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }

        return currentCoordinate ?? preferredMapCenter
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

    func syncLastKnownArea(force: Bool = false) {
        publishPublicPresenceNow(force: true)
        persistGeneralArea(
            generalArea,
            coordinate: currentCoordinate.map { makeGeneralCoordinate(from: $0) },
            forceCloudWrite: force
        )
    }

    /// בכל פתיחת אפליקציה — מיקום ועיר מתעדכנים מיד, לפני שאר הפעולות.
    func refreshLocationForAppOpen() {
        authorizationStatus = locationManager.authorizationStatus

        #if targetEnvironment(simulator)
        applySimulatorDemoLocation()
        syncLastKnownArea(force: true)
        #else
        guard isAlwaysAuthorized else {
            locationManager.stopUpdatingLocation()
            locationManager.stopMonitoringSignificantLocationChanges()
            currentCoordinate = nil
            return
        }

        pendingAppOpenLocationRefresh = true
        lastGeocodeStartedAt = nil

        appOpenRefreshFallbackTask?.cancel()
        appOpenRefreshFallbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let manager = self, manager.pendingAppOpenLocationRefresh else { return }
            manager.finishAppOpenLocationRefreshFallback()
        }

        startBackgroundLocationTracking()
        applyMinimumLocationConfiguration()
        locationManager.requestLocation()
        #endif
    }

    private func finishAppOpenLocationRefreshFallback() {
        pendingAppOpenLocationRefresh = false
        syncLastKnownArea(force: true)
    }

    private func completeAppOpenLocationRefreshIfNeeded() {
        guard pendingAppOpenLocationRefresh else { return }
        pendingAppOpenLocationRefresh = false
        appOpenRefreshFallbackTask?.cancel()
        appOpenRefreshFallbackTask = nil
    }

    /// מפרסם נוכחות למפת כל המשתמשים — גם כשכתיבת users נדחית.
    func publishPublicPresenceNow(force: Bool = false) {
        guard let userId = UserDefaults.standard.string(forKey: "currentUserId"),
              FirebaseApp.app() != nil else {
            return
        }

        let coordinate = currentCoordinate.map { makeGeneralCoordinate(from: $0) }
            ?? preferredMapCenter.map { makeGeneralCoordinate(from: $0) }
        let area = generalArea
        let groupKey = locationGroupKey.isEmpty
            ? Self.makeLocationGroupKey(area: area, coordinate: coordinate)
            : locationGroupKey

        publishPublicPresenceIfEligible(
            userId: userId,
            area: area,
            groupKey: groupKey,
            coordinate: coordinate,
            force: force
        )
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
        if pendingAppOpenLocationRefresh {
            finishAppOpenLocationRefreshFallback()
        }
    }

    private func handleLocationUpdates(_ locations: [CLLocation]) {
        if activeSOSAlertId != nil || isLiveGPSMode {
            handleLiveSOSLocationUpdates(locations)
            return
        }

        guard let location = locations.last(where: {
            $0.horizontalAccuracy >= 0 &&
            abs($0.timestamp.timeIntervalSinceNow) <= 600
        }) else {
            return
        }

        scheduleReverseGeocode(for: location)
    }

    private func handleLiveSOSLocationUpdates(_ locations: [CLLocation]) {
        guard let location = locations.last(where: {
            $0.horizontalAccuracy >= 0 &&
            $0.horizontalAccuracy <= LiveSOSLocationPolicy.maxHorizontalAccuracy &&
            abs($0.timestamp.timeIntervalSinceNow) <= 120
        }) else {
            return
        }

        let coordinate = location.coordinate
        currentCoordinate = coordinate
        lastPublishedCoordinate = coordinate
        updateLiveSOSLocation(coordinate)

        let movedEnough = hasMovedEnough(
            from: lastGeocodedCoordinate,
            to: coordinate,
            minimumMeters: CityOnlyLocationPolicy.geocodeMinimumMoveMeters
        )
        if movedEnough {
            scheduleReverseGeocode(for: location)
        }
    }

    private func scheduleReverseGeocode(for location: CLLocation) {
        let forceAppOpenRefresh = pendingAppOpenLocationRefresh
        let movedEnough = hasMovedEnough(
            from: lastGeocodedCoordinate,
            to: location.coordinate,
            minimumMeters: CityOnlyLocationPolicy.geocodeMinimumMoveMeters
        )
        let geocodedRecently = Date().timeIntervalSince(lastGeocodeStartedAt ?? .distantPast)
            < CityOnlyLocationPolicy.geocodeCooldownSeconds
        guard forceAppOpenRefresh || movedEnough || !geocodedRecently else { return }

        pendingGeocodeTask?.cancel()
        geocoder.cancelGeocode()
        lastGeocodeStartedAt = Date()
        lastGeocodedCoordinate = location.coordinate

        pendingGeocodeTask = Task { @MainActor [weak self] in
            if !forceAppOpenRefresh {
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
            guard !Task.isCancelled else { return }
            await self?.performReverseGeocode(for: location)
        }
    }

    private func performReverseGeocode(for location: CLLocation) async {
        guard !isGeocodingInProgress else { return }
        isGeocodingInProgress = true
        defer { isGeocodingInProgress = false }

        if #available(iOS 26.0, *) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let request = MKReverseGeocodingRequest(location: location)
                request?.getMapItems { [weak self] mapItems, _ in
                    Task { @MainActor in
                        defer { continuation.resume() }
                        guard let manager = self, let mapItem = mapItems?.first else { return }

                        let area = Self.resolveCityName(from: [
                            mapItem.addressRepresentations?.cityName,
                            mapItem.addressRepresentations?.regionName
                        ])

                        manager.applyResolvedCity(area, near: location.coordinate)
                    }
                }
            }
            return
        }

        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location)
            guard let placemark = placemarks.first else { return }

            let area = Self.resolveCityName(from: [
                placemark.locality,
                placemark.administrativeArea,
                placemark.country
            ])

            let coordinate = placemark.location?.coordinate ?? location.coordinate
            applyResolvedCity(area, near: coordinate)
        } catch {
            return
        }
    }

    private func applyResolvedCity(_ area: String, near coordinate: CLLocationCoordinate2D) {
        if activeSOSAlertId != nil {
            updateGeneralArea(area, coordinate: makeGeneralCoordinate(from: coordinate))
            return
        }

        let cityCoordinate = cityOnlyCoordinate(for: area, near: coordinate)
        currentCoordinate = cityCoordinate
        lastPublishedCoordinate = cityCoordinate
        updateGeneralArea(area, coordinate: cityCoordinate)
    }

    nonisolated private static func resolveCityName(from candidates: [String?]) -> String {
        candidates
            .compactMap { $0 }
            .map(cleanAreaName)
            .first { !$0.isEmpty } ?? "אזור נוכחי"
    }

    func startLiveSOS(alertId: String, expiresAt: Date) {
        activeSOSAlertId = alertId
        activeSOSExpiresAt = expiresAt
        isLiveGPSMode = true
        applyLiveSOSLocationConfiguration()
        locationManager.pausesLocationUpdatesAutomatically = false
        startContinuousLocationTracking()
        locationManager.requestLocation()

        if let coordinate = currentCoordinate ?? preferredMapCenter {
            updateLiveSOSLocation(coordinate)
        } else {
            refreshLocationNow()
        }
    }

    func endLiveSOSPreparation() {
        guard activeSOSAlertId == nil else { return }
        isLiveGPSMode = false
        locationManager.pausesLocationUpdatesAutomatically = true
        applyMinimumLocationConfiguration()
        stopContinuousLocationTracking()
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
        let mapCoordinate = coordinate.flatMap { cityOnlyCoordinate(for: area, near: $0) }
        let forceCloudWrite = pendingAppOpenLocationRefresh
        persistGeneralArea(area, coordinate: mapCoordinate, forceCloudWrite: forceCloudWrite)
        if forceCloudWrite {
            completeAppOpenLocationRefreshIfNeeded()
        }
    }

    nonisolated private static func cleanAreaName(_ area: String) -> String {
        area
            .replacingOccurrences(of: " District", with: "")
            .replacingOccurrences(of: " Municipality", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func persistGeneralArea(
        _ area: String,
        coordinate: CLLocationCoordinate2D?,
        forceCloudWrite: Bool = false
    ) {
        UserDefaults.standard.set(area, forKey: "lastKnownArea")
        let groupKey = Self.makeLocationGroupKey(area: area, coordinate: coordinate)
        locationGroupKey = groupKey
        UserDefaults.standard.set(groupKey, forKey: "lastLocationGroupKey")

        guard let userId = UserDefaults.standard.string(forKey: "currentUserId"),
              FirebaseApp.app() != nil else {
            return
        }

        publishPublicPresenceIfEligible(
            userId: userId,
            area: area,
            groupKey: groupKey,
            coordinate: coordinate,
            force: forceCloudWrite
        )

        if !forceCloudWrite && shouldSkipAreaCloudWrite(area: area, groupKey: groupKey, coordinate: coordinate) {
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

        saveMovementHistoryIfNeeded(userId: userId, area: area, groupKey: groupKey, coordinate: coordinate)

        scheduleDebouncedPushSync(area: area, locationGroupKey: groupKey)
    }

    private func publishPublicPresenceIfEligible(
        userId: String,
        area: String,
        groupKey: String,
        coordinate: CLLocationCoordinate2D?,
        force: Bool = false
    ) {
        guard UserAccountService.shared.canEnterApplication else { return }

        if !force {
            let recentlySynced = Date().timeIntervalSince(lastPresenceSyncedAt ?? .distantPast) < 60
            if recentlySynced { return }
        }

        lastPresenceSyncedAt = Date()
        syncPublicPresence(userId: userId, area: area, groupKey: groupKey, coordinate: coordinate)
    }

    private func syncPublicPresence(
        userId: String,
        area: String,
        groupKey: String,
        coordinate: CLLocationCoordinate2D?
    ) {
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
        guard area != lastMovementHistoryArea else { return }

        lastMovementHistoryArea = area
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
        let recentlySynced = Date().timeIntervalSince(lastAreaPersistedAt ?? .distantPast)
            < CityOnlyLocationPolicy.cloudResyncSeconds

        return !areaChanged && recentlySynced
    }

    private func shouldSendLiveSOSUpdate(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let movedEnough = hasMovedEnough(
            from: lastLiveSOSCoordinate,
            to: coordinate,
            minimumMeters: LiveSOSLocationPolicy.minimumMoveMeters
        )
        let sentRecently = Date().timeIntervalSince(lastLiveSOSUpdatedAt ?? .distantPast)
            < LiveSOSLocationPolicy.updateCooldownSeconds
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

    private func cityOnlyCoordinate(for area: String, near coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        AreaCoordinateLookup.cityCenter(for: area, fallback: coordinate)
            ?? coarseCityFallback(from: coordinate)
    }

    private func coarseCityFallback(from coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: (coordinate.latitude * 5).rounded() / 5,
            longitude: (coordinate.longitude * 5).rounded() / 5
        )
    }

    private func makeGeneralCoordinate(from coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        cityOnlyCoordinate(for: generalArea, near: coordinate)
    }

    static func makeLocationGroupKey(area: String, coordinate: CLLocationCoordinate2D?) -> String {
        let trimmedArea = area.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedArea.isEmpty, trimmedArea != "לא ידוע", trimmedArea != "אזור נוכחי" {
            return "area:\(trimmedArea.lowercased())"
        }

        if let coordinate {
            let latitude = (coordinate.latitude * 5).rounded() / 5
            let longitude = (coordinate.longitude * 5).rounded() / 5
            return "geo:\(latitude),\(longitude)"
        }

        return ""
    }

    private func clearLiveSOSState() {
        activeSOSAlertId = nil
        activeSOSExpiresAt = nil
        isLiveGPSMode = false
        lastLiveSOSCoordinate = nil
        lastLiveSOSUpdatedAt = nil
        locationManager.pausesLocationUpdatesAutomatically = true
        applyMinimumLocationConfiguration()
        stopContinuousLocationTracking()
    }

    private func observePresenceApprovalNotifications() {
        NotificationCenter.default.addObserver(
            forName: .israelaUserApprovedForPresence,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.publishPublicPresenceNow(force: true)
            }
        }
    }

    private func configureLocationManager() {
        applyMinimumLocationConfiguration()
        locationManager.activityType = .otherNavigation
        locationManager.pausesLocationUpdatesAutomatically = true

        #if !targetEnvironment(simulator)
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = false
        #endif
    }

    private func applyMinimumLocationConfiguration() {
        locationManager.desiredAccuracy = CityOnlyLocationPolicy.desiredAccuracy
        locationManager.distanceFilter = CityOnlyLocationPolicy.distanceFilter
    }

    private func applyLiveSOSLocationConfiguration() {
        locationManager.desiredAccuracy = LiveSOSLocationPolicy.desiredAccuracy
        locationManager.distanceFilter = LiveSOSLocationPolicy.distanceFilter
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
        let cityCoordinate = cityOnlyCoordinate(for: Self.simulatorDemoArea, near: Self.simulatorDemoCoordinate)
        currentCoordinate = cityCoordinate
        persistGeneralArea(Self.simulatorDemoArea, coordinate: cityCoordinate)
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
            } else if accountService.isRegistrationAwaitingPhone {
                NavigationStack {
                    RegistrationView(resumePhoneVerification: true)
                }
            } else if !accountService.hasFirestoreProfile {
                // שחזור נדיר: מחובר ב-Firebase אבל אין פרופיל (ללא טיוטה)
                registrationRecoveryFlow
            } else if !canEnterApplication {
                AccountAccessBlockedView()
            } else if !isOnboardingComplete {
                OnboardingPermissionsFlowView()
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

            locationManager.refreshLocationForAppOpen()

            accountService.startAuthStateListener()
            accountService.clearStaleRegistrationLockIfNeeded()
            openRegistrationIfPrefillAvailable()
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
        .onChange(of: accountService.reRegistrationPrefill?.email ?? "") { _ in
            openRegistrationIfPrefillAvailable()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            locationManager.refreshLocationForAppOpen()

            foregroundRefreshTask?.cancel()
            foregroundRefreshTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard !Task.isCancelled else { return }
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
        accountService.isFirebaseSignedIn
            && accountService.isFinishingLogin
            && accountService.activeAuthFlowPath == .login
    }

    /// הרשמה: אחרי אימות WhatsApp — שומר פרטים ונכנס לאפליקציה.
    private var shouldCompleteRegistration: Bool {
        accountService.isFirebaseSignedIn
            && !accountService.hasFirestoreProfile
            && accountService.activeAuthFlowPath == .registration
            && accountService.registrationPhoneVerified
            && (accountService.isFinishingRegistration || accountService.pendingRegistrationDraft != nil)
    }

    /// מסך בחירה → הרשמה או התחברות.
    private var postOnboardingAuthFlow: some View {
        NavigationStack {
            Group {
                switch authScreen {
                case .entry:
                    AuthEntryView(
                        onRegister: {
                            accountService.clearLoginFlowState()
                            authScreen = .register
                        },
                        onLogin: {
                            accountService.clearRegistrationFlowState()
                            authScreen = .login
                        }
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
                        onSwitchToLogin: { authScreen = .login },
                        onBackToEntry: { authScreen = .entry }
                    )
                }
            }
        }
    }

    private func openRegistrationIfPrefillAvailable() {
        guard accountService.reRegistrationPrefill != nil else { return }
        authScreen = .register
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
            RegistrationView(resumePhoneVerification: accountService.isRegistrationAwaitingPhone)
        }
    }
}

private struct AccountAccessBlockedView: View {

    @EnvironmentObject private var accountService: UserAccountService

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.system(size: 54))
                    .foregroundStyle(AppBrand.deepBlue)

                Text("החשבון לא פעיל")
                    .font(.title2)
                    .fontWeight(.bold)
                    .multilineTextAlignment(.center)

                Text("חשבון ישן או שלא הושלם. מחק/י את החשבון מהפרופיל והירשם/י מחדש — אימות WhatsApp בלבד.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("חזרה למסך כניסה") {
                    Task { @MainActor in
                        try? accountService.signOutForLoginOnly()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBrand.page)
            .navigationTitle("גישה חסומה")
            .navigationBarTitleDisplayMode(.inline)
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
            return "יוצר/ים את החשבון — מיד נכנסים לאפליקציה"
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
                    Text("אם סירבת בעבר, פתח את הגדרות האייפון ובחר «תמיד».")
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
