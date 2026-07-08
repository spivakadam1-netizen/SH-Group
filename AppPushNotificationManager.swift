import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseMessaging
import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class AppPushNotificationManager: NSObject, ObservableObject {

    static let shared = AppPushNotificationManager()

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var fcmToken: String?
    @Published private(set) var hasAPNSToken = false
    @Published var pendingSOSAlertId: String?

    private var didAskForAuthorization = false
    private var lastSyncedPushSignature = ""
    private var lastSyncedPushAt: Date?
    private var presentedSOSAlertIds = Set<String>()
    private var pendingAPNSToken: Data?

    var canReceiveNotifications: Bool {
        authorizationStatus == .authorized ||
        authorizationStatus == .provisional ||
        authorizationStatus == .ephemeral
    }

    private override init() {
        super.init()
        refreshAuthorizationStatus()
    }

    func configureFirebaseMessagingIfAvailable() {
        UNUserNotificationCenter.current().delegate = self

        guard FirebaseApp.app() != nil else { return }
        Messaging.messaging().isAutoInitEnabled = true
        Messaging.messaging().delegate = self
        requestFCMToken()
    }

    func requestAuthorizationOnLaunch() {
        guard !didAskForAuthorization else { return }
        didAskForAuthorization = true
        requestAuthorizationForOnboarding()
    }

    func requestAuthorizationForOnboarding() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                guard let self else { return }

                self.authorizationStatus = settings.authorizationStatus

                guard settings.authorizationStatus == .notDetermined else {
                    OnboardingPermissionNotifier.postChange()
                    return
                }

                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                    DispatchQueue.main.async {
                        self.authorizationStatus = granted ? .authorized : .denied

                        if granted {
                            UIApplication.shared.registerForRemoteNotifications()
                        }

                        self.syncCurrentUserPushState()
                        OnboardingPermissionNotifier.postChange()
                    }
                }
            }
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func refreshAuthorizationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                let previous = self?.authorizationStatus
                self?.authorizationStatus = settings.authorizationStatus
                if self?.canReceiveNotifications == true {
                    UIApplication.shared.registerForRemoteNotifications()
                    self?.requestFCMToken()
                }
                self?.syncCurrentUserPushState()
                if previous != settings.authorizationStatus {
                    OnboardingPermissionNotifier.postChange()
                }
            }
        }
    }

    func didRegisterForRemoteNotifications(deviceToken: Data) {
        guard FirebaseApp.app() != nil else { return }

        pendingAPNSToken = deviceToken
        hasAPNSToken = true

        // Auth APNs token is set by FirebaseAppDelegateProxy — never call setAPNSToken manually (crashes if Auth isn't ready).
        Messaging.messaging().apnsToken = deviceToken
        requestFCMToken()
    }

    /// Best-effort APNs setup before phone auth. Does not block SMS — Firebase can use reCAPTCHA instead.
    func prepareForPhoneAuthBestEffort() async {
        #if targetEnvironment(simulator)
        return
        #endif

        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus

        guard canReceiveNotifications else { return }

        if hasAPNSToken {
            return
        }

        UIApplication.shared.registerForRemoteNotifications()

        for _ in 0..<24 {
            if hasAPNSToken {
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    /// Deprecated blocking check — kept for callers that still need strict push readiness.
    func ensureRemoteNotificationsReadyForPhoneAuth(timeout: TimeInterval = 15) async throws {
        #if targetEnvironment(simulator)
        return
        #endif

        if hasAPNSToken {
            return
        }

        var settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus

        if settings.authorizationStatus == .notDetermined {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .badge, .sound]
            )
            authorizationStatus = granted ? .authorized : .denied
            settings = await UNUserNotificationCenter.current().notificationSettings()
            authorizationStatus = settings.authorizationStatus
        }

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        case .denied:
            throw PhoneAuthError.notificationsDenied
        case .notDetermined:
            throw PhoneAuthError.pushNotificationsNotConfigured
        @unknown default:
            throw PhoneAuthError.pushNotificationsNotConfigured
        }

        UIApplication.shared.registerForRemoteNotifications()

        let pollIntervalNanoseconds: UInt64 = 250_000_000
        let attempts = Int((timeout * 1_000_000_000) / Double(pollIntervalNanoseconds))
        for _ in 0..<attempts {
            if hasAPNSToken {
                return
            }
            try await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }

        throw PhoneAuthError.apnsTokenNotReady
    }

    func syncCurrentUserPushState(area: String? = nil, locationGroupKey: String? = nil) {
        guard FirebaseApp.app() != nil,
              let userId = UserDefaults.standard.string(forKey: "currentUserId") else {
            return
        }

        var data: [String: Any] = [
            "notificationsAuthorized": canReceiveNotifications,
            "canReceiveSOS": canReceiveNotifications,
            "pushUpdatedAt": Timestamp()
        ]

        if let fcmToken {
            data["fcmToken"] = fcmToken
        }

        let savedArea = area ?? UserDefaults.standard.string(forKey: "lastKnownArea")
        if let savedArea,
           !savedArea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           savedArea != "לא ידוע" {
            data["pushArea"] = savedArea
        }

        let savedGroupKey = locationGroupKey ?? UserDefaults.standard.string(forKey: "lastLocationGroupKey")
        if let savedGroupKey,
           !savedGroupKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            data["pushAreaKey"] = savedGroupKey
        }

        let signature = [
            userId,
            fcmToken ?? "",
            "\(canReceiveNotifications)",
            data["pushArea"] as? String ?? "",
            data["pushAreaKey"] as? String ?? ""
        ].joined(separator: "|")

        if signature == lastSyncedPushSignature,
           Date().timeIntervalSince(lastSyncedPushAt ?? .distantPast) < 120 {
            return
        }

        lastSyncedPushSignature = signature
        lastSyncedPushAt = Date()

        Firestore.firestore()
            .collection("users")
            .document(userId)
            .setData(data, merge: true)
    }

    func presentLocalSOSNotificationIfNeeded(alertId: String, area: String) {
        guard canReceiveNotifications,
              !presentedSOSAlertIds.contains(alertId) else {
            return
        }

        presentedSOSAlertIds.insert(alertId)

        let content = UNMutableNotificationContent()
        content.title = "ישראלי/ת בצרה בואו לעזור!"
        content.body = area.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "לחץ לפתיחת מפת העזרה" : "אזור: \(area)"
        content.sound = .default
        content.badge = 1
        content.userInfo = [
            "type": "sos",
            "alertId": alertId
        ]

        let request = UNNotificationRequest(
            identifier: "sos-\(alertId)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        )

        UNUserNotificationCenter.current().add(request)
    }

    private func setFCMToken(_ token: String) {
        fcmToken = token
        syncCurrentUserPushState()
    }

    private func requestFCMToken() {
        guard FirebaseApp.app() != nil else { return }

        Messaging.messaging().token { [weak self] token, error in
            DispatchQueue.main.async {
                if let token {
                    self?.setFCMToken(token)
                } else if let error {
                    self?.savePushRegistrationError(error.localizedDescription)
                }
            }
        }
    }

    func savePushRegistrationError(_ message: String) {
        guard FirebaseApp.app() != nil,
              let userId = UserDefaults.standard.string(forKey: "currentUserId") else {
            return
        }

        Firestore.firestore()
            .collection("users")
            .document(userId)
            .setData(
                [
                    "pushRegistrationError": message,
                    "pushRegistrationErrorAt": Timestamp()
                ],
                merge: true
            )
    }
}

extension AppPushNotificationManager: UNUserNotificationCenterDelegate {

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        let alertId = userInfo["alertId"] as? String

        await MainActor.run {
            pendingSOSAlertId = alertId
        }
    }
}

extension AppPushNotificationManager: MessagingDelegate {

    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        Task { @MainActor in
            setFCMToken(fcmToken)
        }
    }
}

final class IsraelaAppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        AppPushNotificationManager.shared.configureFirebaseMessagingIfAvailable()
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        AppPushNotificationManager.shared.didRegisterForRemoteNotifications(deviceToken: deviceToken)
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) {
        guard FirebaseApp.app() != nil else { return }
        if Auth.auth().canHandleNotification(userInfo) {
            return
        }
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        if FirebaseApp.app() != nil,
           Auth.auth().canHandleNotification(userInfo) {
            completionHandler(.noData)
            return
        }
        completionHandler(.noData)
    }

    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        guard FirebaseApp.app() != nil else { return false }
        if EmailAuthService.shared.handleIncomingLink(url) {
            return true
        }
        return Auth.auth().canHandle(url)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Task { @MainActor in
            AppPushNotificationManager.shared.savePushRegistrationError(error.localizedDescription)
            AppPushNotificationManager.shared.syncCurrentUserPushState()
        }
    }
}
