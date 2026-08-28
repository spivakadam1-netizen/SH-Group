import Combine
import Contacts
import SwiftUI

@MainActor
final class ContactsPermissionManager: ObservableObject {

    @Published private(set) var authorizationStatus: CNAuthorizationStatus
    @Published private(set) var isRequestingAccess = false

    private let store = CNContactStore()

    init() {
        authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorized
    }

    /// מספיק גם גישה מוגבלת כדי להמשיך מה-onboarding.
    var isOnboardingAuthorized: Bool {
        if authorizationStatus == .authorized {
            return true
        }
        if #available(iOS 18.0, *), authorizationStatus == .limited {
            return true
        }
        return false
    }

    var canAskForAccess: Bool {
        authorizationStatus == .notDetermined
    }

    var statusMessage: String {
        switch authorizationStatus {
        case .notDetermined:
            return "כדי למצוא חברים שכבר משתמשים בישראל'ה, אשר גישה לאנשי הקשר."
        case .authorized:
            return "אנשי קשר מאושרים."
        case .denied, .restricted:
            return "הגישה לאנשי קשר חסומה. אפשר לפתוח הגדרות ולאשר אותה."
        case .limited:
            return "אושרה גישה חלקית לאנשי קשר."
        @unknown default:
            return "סטטוס אנשי הקשר לא ידוע."
        }
    }

    func refreshAuthorizationStatus() {
        authorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    }

    func requestAccess() {
        refreshAuthorizationStatus()

        guard authorizationStatus == .notDetermined else {
            return
        }

        isRequestingAccess = true
        store.requestAccess(for: .contacts) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.isRequestingAccess = false
                self?.refreshAuthorizationStatus()
                OnboardingPermissionNotifier.postChange()
            }
        }
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
