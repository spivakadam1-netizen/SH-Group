import SwiftUI
import FirebaseAuth
import FirebaseCore

@main
struct IsraelaApp: App {

    @UIApplicationDelegateAdaptor(IsraelaAppDelegate.self) private var appDelegate
    @StateObject private var locationManager = AppLocationManager()
    @StateObject private var pushManager = AppPushNotificationManager.shared
    @StateObject private var accountService = UserAccountService.shared
    @StateObject private var contactsManager = ContactsPermissionManager()

    init() {
        UIView.appearance().semanticContentAttribute = .forceRightToLeft
        UINavigationBar.appearance().semanticContentAttribute = .forceRightToLeft
        AppAppearance.configureGlobalChrome()

        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
            Auth.auth().languageCode = "he"
            _ = Auth.auth()
            configurePhoneAuthForDevelopment()
            AppPushNotificationManager.shared.configureFirebaseMessagingIfAvailable()
        }
    }

    /// מאפשר אימות SMS בסימulator בלבד — רק עם מספרי בדיקה ב-Firebase Console.
    private func configurePhoneAuthForDevelopment() {
        #if DEBUG
        #if targetEnvironment(simulator)
        Auth.auth().settings?.isAppVerificationDisabledForTesting = true
        #endif
        #endif
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .environmentObject(locationManager)
                .environmentObject(pushManager)
                .environmentObject(accountService)
                .environmentObject(contactsManager)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he_IL"))
                .tint(AppBrand.deepBlue)
                .dismissKeyboardOnTapOutside()
                .overlay {
                    AuthPresentationAnchorView()
                        .frame(width: 1, height: 1)
                        .opacity(0)
                        .allowsHitTesting(false)
                }
                .onOpenURL { url in
                    guard FirebaseApp.app() != nil else { return }
                    if EmailAuthService.shared.handleIncomingLink(url) { return }
                    _ = Auth.auth().canHandle(url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    guard let url = activity.webpageURL else { return }
                    _ = EmailAuthService.shared.handleIncomingLink(url)
                }
        }
    }
}
