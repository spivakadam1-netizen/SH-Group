import Contacts
import CoreLocation
import Foundation
import SwiftUI

extension Notification.Name {
    static let onboardingPermissionDidChange = Notification.Name("OnboardingPermissionDidChange")
    static let israelaUserApprovedForPresence = Notification.Name("IsraelaUserApprovedForPresence")
}

enum OnboardingPermissionNotifier {
    static func postChange() {
        NotificationCenter.default.post(name: .onboardingPermissionDidChange, object: nil)
    }
}

enum OnboardingGate {

    private static let completionKey = "onboardingPermissionsCompleted"

    static var isComplete: Bool {
        UserDefaults.standard.bool(forKey: completionKey)
    }

    static func isLiveComplete(
        pushManager: AppPushNotificationManager,
        locationManager: AppLocationManager,
        contactsManager: ContactsPermissionManager
    ) -> Bool {
        let ready =
            pushManager.canReceiveNotifications &&
            locationManager.isAlwaysAuthorized &&
            contactsManager.isOnboardingAuthorized

        UserDefaults.standard.set(ready, forKey: completionKey)
        return ready
    }

    static func refreshCompletion(
        pushManager: AppPushNotificationManager,
        locationManager: AppLocationManager,
        contactsManager: ContactsPermissionManager
    ) {
        let ready =
            pushManager.canReceiveNotifications &&
            locationManager.isAlwaysAuthorized &&
            contactsManager.isOnboardingAuthorized

        UserDefaults.standard.set(ready, forKey: completionKey)
    }
}

struct OnboardingPermissionsFlowView: View {

    @EnvironmentObject private var pushManager: AppPushNotificationManager
    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var contactsManager: ContactsPermissionManager

    @State private var step: OnboardingStep = .notifications

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                explanationPanel
                    .padding(.horizontal, 24)
                    .padding(.top, 28)

                Spacer(minLength: 24)

                Button {
                    handleApproveButtonTap()
                } label: {
                    Text(approveButtonTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(AppBrand.heroGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBrand.page)
            .navigationBarHidden(true)
            .onAppear {
                AppPushNotificationManager.shared.configureFirebaseMessagingIfAvailable()
                refreshStatuses()
                alignStepWithStoredProgress()
                evaluateAdvance()
            }
            .onReceive(NotificationCenter.default.publisher(for: .onboardingPermissionDidChange)) { _ in
                refreshStatuses()
                evaluateAdvance()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                refreshStatuses()
            }
            .onChange(of: pushManager.authorizationStatus) { _ in
                evaluateAdvance()
            }
            .onChange(of: locationManager.authorizationStatus) { _ in
                evaluateAdvance()
            }
            .onChange(of: contactsManager.authorizationStatus) { _ in
                evaluateAdvance()
            }
        }
    }

    private var explanationPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: step.iconName)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(AppBrand.deepBlue)
                    .frame(width: 44, height: 44)
                    .background(AppBrand.ice)
                    .clipShape(Circle())

                Text(step.title)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.deepBlue)
                    .multilineTextAlignment(.leading)
            }

            Text(step.bodyText)
                .font(.title3.weight(.medium))
                .foregroundStyle(AppBrand.navy)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppBrand.softBorder, lineWidth: 1)
        )
    }

    private var approveButtonTitle: String {
        if stepNeedsSettings {
            return step.settingsButtonTitle
        }
        return step.approveButtonTitle
    }

    private var stepNeedsSettings: Bool {
        switch step {
        case .notifications:
            return pushManager.authorizationStatus == .denied
        case .location:
            switch locationManager.authorizationStatus {
            case .denied, .restricted:
                return true
            default:
                return false
            }
        case .contacts:
            switch contactsManager.authorizationStatus {
            case .denied, .restricted:
                return true
            default:
                return false
            }
        }
    }

    private var isCurrentStepGranted: Bool {
        switch step {
        case .notifications:
            return pushManager.canReceiveNotifications
        case .location:
            return locationManager.isAlwaysAuthorized
        case .contacts:
            return contactsManager.isOnboardingAuthorized
        }
    }

    private func handleApproveButtonTap() {
        if stepNeedsSettings {
            openSettingsForCurrentStep()
            return
        }

        switch step {
        case .notifications:
            pushManager.requestAuthorizationForOnboarding()
        case .location:
            locationManager.requestOnboardingLocationAccess()
        case .contacts:
            contactsManager.requestAccess()
        }
    }

    private func openSettingsForCurrentStep() {
        switch step {
        case .notifications:
            pushManager.openSystemSettings()
        case .location:
            locationManager.openLocationSettings()
        case .contacts:
            contactsManager.openSettings()
        }
    }

    private func refreshStatuses() {
        pushManager.refreshAuthorizationStatus()
        locationManager.refreshAuthorizationStatus()
        contactsManager.refreshAuthorizationStatus()
    }

    private func alignStepWithStoredProgress() {
        if !pushManager.canReceiveNotifications {
            step = .notifications
        } else if !locationManager.isAlwaysAuthorized {
            step = .location
        } else if !contactsManager.isOnboardingAuthorized {
            step = .contacts
        }
    }

    private func evaluateAdvance() {
        OnboardingGate.refreshCompletion(
            pushManager: pushManager,
            locationManager: locationManager,
            contactsManager: contactsManager
        )

        guard isCurrentStepGranted else { return }

        if step == .contacts {
            OnboardingGate.refreshCompletion(
                pushManager: pushManager,
                locationManager: locationManager,
                contactsManager: contactsManager
            )
            return
        }

        if let next = step.next {
            step = next
        }
    }
}

private enum OnboardingStep: Int, CaseIterable {
    case notifications = 0
    case location = 1
    case contacts = 2

    var next: OnboardingStep? {
        OnboardingStep(rawValue: rawValue + 1)
    }

    var title: String {
        switch self {
        case .notifications:
            return "התראות ועדכונים"
        case .location:
            return "מיקום תמידי"
        case .contacts:
            return "אנשי קשר"
        }
    }

    var approveButtonTitle: String {
        switch self {
        case .notifications:
            return "אשר התראות"
        case .location:
            return "אשר מיקום תמידי"
        case .contacts:
            return "אשר אנשי קשר"
        }
    }

    var settingsButtonTitle: String {
        switch self {
        case .notifications:
            return "פתח הגדרות — התראות"
        case .location:
            return "פתח הגדרות — מיקום"
        case .contacts:
            return "פתח הגדרות — אנשי קשר"
        }
    }

    var iconName: String {
        switch self {
        case .notifications:
            return "bell.badge.fill"
        case .location:
            return "location.fill"
        case .contacts:
            return "person.2.crop.square.stack.fill"
        }
    }

    var bodyText: String {
        switch self {
        case .notifications:
            return "ישראלה תשלח עדכונים, אך רק במצבי חירום."
        case .location:
            return "ישראלה משתמשת במיקום כללי בלבד (עיר או אזור), כדי לחבר אותך לקהילה המקומית. נדרש «תמיד»."
        case .contacts:
            return "ישראלה בודקת מי מאנשי הקשר שלך כבר משתמש באפליקציה, כדי לחבר ביניכם."
        }
    }
}

#Preview {
    OnboardingPermissionsFlowView()
        .environmentObject(AppPushNotificationManager.shared)
        .environmentObject(AppLocationManager())
        .environmentObject(ContactsPermissionManager())
}
