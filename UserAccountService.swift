import Combine
import CoreLocation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
import Foundation

enum IdentityVerificationStatus: String {
    case notSubmitted
    case pending
    case approved
    case rejected

    var hebrewTitle: String {
        switch self {
        case .notSubmitted:
            return "טרם הועלה מסמך"
        case .pending:
            return "ממתין לאישור"
        case .approved:
            return "מאושר"
        case .rejected:
            return "נדחה"
        }
    }
}

struct RegisteredUserProfile: Identifiable {
    let id: String
    let firstName: String
    let lastName: String
    let displayTitle: String
    let nickname: String
    let phone: String
    let email: String
    let loginPhone: String
    let loginEmail: String
    let lastKnownArea: String
    let pushArea: String
    let locationPrecision: String
    let lastAreaLatitude: Double?
    let lastAreaLongitude: Double?
    let identityStatus: IdentityVerificationStatus
    let identityDocumentSelected: Bool
    let canEnterApplication: Bool
    let canReceiveSOS: Bool
    let notificationsAuthorized: Bool
    let emailVerified: Bool
    let phoneVerified: Bool
    let authProvider: String
    let createdAt: Date?
    let identitySubmittedAt: Date?
    let identityApprovedAt: Date?
    let identityRejectedAt: Date?
    let identityUpdatedAt: Date?
    let identityReviewedAt: Date?
    let lastLocationUpdatedAt: Date?
    let pushUpdatedAt: Date?

    var fullName: String {
        let composedName = "\(firstName) \(lastName)".trimmingCharacters(in: .whitespacesAndNewlines)
        return composedName.isEmpty ? "משתמש" : composedName
    }

    var mapDisplayName: String {
        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedNickname.isEmpty ? fullName : trimmedNickname
    }

    var waitingTimeText: String {
        guard identityStatus == .pending,
              let identitySubmittedAt else {
            return "אין זמן המתנה פעיל"
        }

        let seconds = max(0, Int(Date().timeIntervalSince(identitySubmittedAt)))
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60

        if hours > 0 {
            return "\(hours) שעות ו-\(minutes) דקות"
        }

        return "\(minutes) דקות"
    }

    var isOperator: Bool {
        false
    }

    init(id: String, data: [String: Any]) {
        self.id = id
        firstName = data["firstName"] as? String ?? ""
        lastName = data["lastName"] as? String ?? ""
        displayTitle = data["displayTitle"] as? String ?? ""
        nickname = data["nickname"] as? String ?? ""
        phone = data["phone"] as? String ?? ""
        email = data["email"] as? String ?? ""
        loginPhone = data["loginPhone"] as? String ?? ""
        loginEmail = data["loginEmail"] as? String ?? ""
        lastKnownArea = data["lastKnownArea"] as? String ?? "לא ידוע"
        pushArea = data["pushArea"] as? String ?? ""
        locationPrecision = data["locationPrecision"] as? String ?? ""
        lastAreaLatitude = data["lastAreaLatitude"] as? Double
        lastAreaLongitude = data["lastAreaLongitude"] as? Double
        identityStatus = IdentityVerificationStatus(
            rawValue: data["identityVerificationStatus"] as? String ?? ""
        ) ?? .notSubmitted
        identityDocumentSelected = data["identityDocumentSelected"] as? Bool ?? false
        canEnterApplication = data["canEnterApplication"] as? Bool ?? false
        canReceiveSOS = data["canReceiveSOS"] as? Bool ?? false
        notificationsAuthorized = data["notificationsAuthorized"] as? Bool ?? false
        emailVerified = data["emailVerified"] as? Bool ?? false
        phoneVerified = data["phoneVerified"] as? Bool ?? false
        authProvider = data["authProvider"] as? String ?? ""
        createdAt = (data["createdAt"] as? Timestamp)?.dateValue()
        identitySubmittedAt = (data["identitySubmittedAt"] as? Timestamp)?.dateValue()
        identityApprovedAt = (data["identityApprovedAt"] as? Timestamp)?.dateValue()
        identityRejectedAt = (data["identityRejectedAt"] as? Timestamp)?.dateValue()
        identityUpdatedAt = (data["identityUpdatedAt"] as? Timestamp)?.dateValue()
        identityReviewedAt = (data["identityReviewedAt"] as? Timestamp)?.dateValue()
        lastLocationUpdatedAt = (data["lastLocationUpdatedAt"] as? Timestamp)?.dateValue()
        pushUpdatedAt = (data["pushUpdatedAt"] as? Timestamp)?.dateValue()
    }
}

struct PendingIdentityReview: Identifiable {
    let id: String
    let profile: RegisteredUserProfile
    let imageData: Data?
    let imageURL: URL?

    init(id: String, data: [String: Any]) {
        self.id = id
        profile = RegisteredUserProfile(id: id, data: data)

        if let urlString = data["identityImageURL"] as? String,
           let url = URL(string: urlString) {
            imageURL = url
            imageData = nil
        } else if data["identityImageBase64"] is String {
            imageURL = nil
            imageData = nil
        } else {
            imageURL = nil
            imageData = nil
        }
    }
}

@MainActor
final class UserAccountService: ObservableObject {

    static let shared = UserAccountService()

    @Published private(set) var currentProfile: RegisteredUserProfile?
    @Published private(set) var identityStatus: IdentityVerificationStatus = .notSubmitted
    @Published private(set) var isLoadingProfile = false
    @Published private(set) var isOperatorAuthenticated = false
    @Published private(set) var isFirebaseSignedIn = false
    @Published private(set) var hasFirestoreProfile = false
    @Published private(set) var hasActiveSession = false

    /// טיוטת הרשמה — נשמרת לפני אימות כדי לשמור סדר: פרטים → אימות → ת.ז.
    struct RegistrationDraft: Equatable {
        let fullName: String
        let nickname: String
        let email: String
        let phone: String

        fileprivate var persistedFields: [String: String] {
            [
                "fullName": fullName,
                "nickname": nickname,
                "email": email,
                "phone": phone
            ]
        }

        fileprivate init(
            fullName: String,
            nickname: String,
            email: String,
            phone: String
        ) {
            self.fullName = fullName
            self.nickname = nickname
            self.email = email
            self.phone = phone
        }

        fileprivate init?(persistedFields: [String: String]) {
            guard let fullName = persistedFields["fullName"],
                  let nickname = persistedFields["nickname"],
                  let email = persistedFields["email"],
                  let phone = persistedFields["phone"] else {
                return nil
            }
            self.init(fullName: fullName, nickname: nickname, email: email, phone: phone)
        }
    }

    @Published private(set) var pendingRegistrationDraft: RegistrationDraft?
    @Published private(set) var isFinishingRegistration = false
    @Published private(set) var isFinishingLogin = false

    struct LoginDraft: Equatable {
        let email: String
        let phone: String

        fileprivate var persistedFields: [String: String] {
            ["email": email, "phone": phone]
        }

        fileprivate init(email: String, phone: String) {
            self.email = email
            self.phone = phone
        }

        fileprivate init?(persistedFields: [String: String]) {
            guard let email = persistedFields["email"],
                  let phone = persistedFields["phone"] else {
                return nil
            }
            self.init(email: email, phone: phone)
        }
    }

    @Published private(set) var pendingLoginDraft: LoginDraft?

    private var listener: ListenerRegistration?
    private var authStateListener: AuthStateDidChangeListenerHandle?
    private var listeningUserId: String?
    private var lastPersistedProfileSignature = ""

    private static let pendingRegistrationDraftKey = "pendingRegistrationDraft"
    private static let pendingLoginDraftKey = "pendingLoginDraft"
    private static let finishingRegistrationKey = "isFinishingRegistration"
    private static let finishingLoginKey = "isFinishingLogin"

    private init() {
        restorePersistedFlowState()
    }

    /// איפוס חד-פעמי לבדיקת מסכי התחברות/הרשמה. שומר הרשאות (onboarding).
    func resetForFreshAuthFlow() {
        stopListening()
        currentProfile = nil
        identityStatus = .notSubmitted
        isOperatorAuthenticated = false
        isFirebaseSignedIn = false
        hasFirestoreProfile = false
        hasActiveSession = false

        if FirebaseApp.app() != nil {
            try? Auth.auth().signOut()
        }

        UserDefaults.standard.removeObject(forKey: "isRegistered")
        UserDefaults.standard.removeObject(forKey: "currentUserId")
        UserDefaults.standard.removeObject(forKey: "registeredUser")
        UserDefaults.standard.removeObject(forKey: Self.registrationPendingApprovalKey)
        UserDefaults.standard.set("notSubmitted", forKey: "identityVerificationStatus")
        clearPersistedFlowState()
    }

    func beginRegistrationDraft(
        fullName: String,
        nickname: String,
        email: String,
        phone: String
    ) {
        pendingRegistrationDraft = RegistrationDraft(
            fullName: fullName.trimmingCharacters(in: .whitespacesAndNewlines),
            nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            phone: phone
        )
        isFinishingRegistration = true
        persistFlowState()
    }

    func clearRegistrationFlowState() {
        pendingRegistrationDraft = nil
        isFinishingRegistration = false
        persistFlowState()
    }

    func beginLoginFlow(email: String, phone: String) {
        pendingLoginDraft = LoginDraft(
            email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            phone: phone
        )
        isFinishingLogin = true
        persistFlowState()
    }

    func clearLoginFlowState() {
        isFinishingLogin = false
        pendingLoginDraft = nil
        persistFlowState()
    }

    private func restorePersistedFlowState() {
        let defaults = UserDefaults.standard
        isFinishingRegistration = defaults.bool(forKey: Self.finishingRegistrationKey)
        isFinishingLogin = defaults.bool(forKey: Self.finishingLoginKey)

        if let registrationFields = defaults.dictionary(forKey: Self.pendingRegistrationDraftKey) as? [String: String] {
            pendingRegistrationDraft = RegistrationDraft(persistedFields: registrationFields)
        }

        if let loginFields = defaults.dictionary(forKey: Self.pendingLoginDraftKey) as? [String: String] {
            pendingLoginDraft = LoginDraft(persistedFields: loginFields)
        }
    }

    private func persistFlowState() {
        let defaults = UserDefaults.standard
        defaults.set(isFinishingRegistration, forKey: Self.finishingRegistrationKey)
        defaults.set(isFinishingLogin, forKey: Self.finishingLoginKey)

        if let draft = pendingRegistrationDraft {
            defaults.set(draft.persistedFields, forKey: Self.pendingRegistrationDraftKey)
        } else {
            defaults.removeObject(forKey: Self.pendingRegistrationDraftKey)
        }

        if let draft = pendingLoginDraft {
            defaults.set(draft.persistedFields, forKey: Self.pendingLoginDraftKey)
        } else {
            defaults.removeObject(forKey: Self.pendingLoginDraftKey)
        }
    }

    private func clearPersistedFlowState() {
        pendingRegistrationDraft = nil
        isFinishingRegistration = false
        isFinishingLogin = false
        pendingLoginDraft = nil

        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.pendingRegistrationDraftKey)
        defaults.removeObject(forKey: Self.pendingLoginDraftKey)
        defaults.set(false, forKey: Self.finishingRegistrationKey)
        defaults.set(false, forKey: Self.finishingLoginKey)
    }

    func finishPendingLoginIfNeeded(locationManager: AppLocationManager) async throws {
        guard let draft = pendingLoginDraft else { return }
        isFinishingLogin = true
        defer { isFinishingLogin = false }

        try await completeLogin(
            email: draft.email,
            phone: draft.phone,
            locationManager: locationManager
        )
        clearLoginFlowState()
    }

    /// מסיים הרשמה אחרי אימות — נקרא גם מ-AppRootView אם המסך הוחלף לפני השמירה.
    func finishPendingRegistrationIfNeeded(locationManager: AppLocationManager) async throws {
        guard let draft = pendingRegistrationDraft else { return }
        isFinishingRegistration = true
        defer { isFinishingRegistration = false }

        try await completeRegistration(
            fullName: draft.fullName,
            nickname: draft.nickname,
            email: draft.email,
            phone: draft.phone,
            locationManager: locationManager
        )
        clearRegistrationFlowState()
    }

    var canEnterApplication: Bool {
        identityStatus == .approved && (currentProfile?.canEnterApplication ?? false)
    }

    var isRegistrationLocked: Bool {
        UserDefaults.standard.bool(forKey: Self.registrationPendingApprovalKey)
    }

    /// Clears stale local auth/profile keys when Firebase session is gone.
    func clearStaleRegistrationLockIfNeeded() {
        guard FirebaseApp.app() != nil else { return }

        if Auth.auth().currentUser == nil {
            UserDefaults.standard.removeObject(forKey: "currentUserId")
            UserDefaults.standard.set(false, forKey: "isRegistered")
            isFirebaseSignedIn = false
            hasFirestoreProfile = false
        }

        guard !hasActiveSession else { return }

        let isRegistered = UserDefaults.standard.bool(forKey: "isRegistered")
        let hasSavedUserId = UserDefaults.standard.string(forKey: "currentUserId") != nil
        guard !isRegistered, !hasSavedUserId, isRegistrationLocked else { return }

        UserDefaults.standard.set(false, forKey: Self.registrationPendingApprovalKey)
    }

    private static let registrationPendingApprovalKey = "registrationPendingApproval"

    var isCurrentUserOperator: Bool {
        isOperatorAuthenticated
    }

    func verifyAuthPhoneMatchesEntered(_ phone: String) throws {
        guard let authPhone = Auth.auth().currentUser?.phoneNumber else { return }
        let normalizedAuth = AuthValidation.normalizedPhoneFromE164(authPhone)
        guard normalizedAuth == Self.normalizedPhone(phone) else {
            throw UserAccountError.phoneMismatch
        }
    }

    func verifyAuthEmailMatchesEntered(_ email: String) throws {
        guard let authEmail = Auth.auth().currentUser?.email else { return }
        guard Self.normalizedEmail(authEmail) == Self.normalizedEmail(email) else {
            throw UserAccountError.emailMismatch
        }
    }

    private var usesEmailAuth: Bool {
        Auth.auth().currentUser?.email != nil && Auth.auth().currentUser?.phoneNumber == nil
    }

    func ensureAuthenticatedUserId() async throws -> String {
        if FirebaseApp.app() == nil {
            throw UserAccountError.firebaseUnavailable
        }

        guard let currentUser = Auth.auth().currentUser else {
            throw UserAccountError.notSignedIn
        }

        UserDefaults.standard.set(currentUser.uid, forKey: "currentUserId")
        await refreshOperatorStatus()
        return currentUser.uid
    }

    func startAuthStateListener() {
        guard FirebaseApp.app() != nil else { return }

        authStateListener.map { Auth.auth().removeStateDidChangeListener($0) }
        authStateListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                guard let self else { return }
                self.isFirebaseSignedIn = user != nil
                if let user {
                    await self.syncFirestoreProfileState(userId: user.uid)
                    await self.refreshOperatorStatus()
                } else {
                    self.stopListening()
                    self.isOperatorAuthenticated = false
                    self.hasFirestoreProfile = false
                    self.hasActiveSession = false
                    self.currentProfile = nil
                }
            }
        }
        isFirebaseSignedIn = Auth.auth().currentUser != nil
        if let userId = Auth.auth().currentUser?.uid {
            Task { @MainActor in
                await syncFirestoreProfileState(userId: userId)
            }
        } else {
            refreshActiveSession(firebaseUser: nil)
        }
    }

    func syncFirestoreProfileState(userId: String) async {
        guard FirebaseApp.app() != nil else { return }

        do {
            let snapshot = try await Firestore.firestore()
                .collection("users")
                .document(userId)
                .getDocument()

            if let data = snapshot.data() {
                applyLoadedProfile(userId: userId, data: data)
                hasFirestoreProfile = true
                hasActiveSession = true
                startListeningToCurrentUser()
            } else {
                hasFirestoreProfile = false
                hasActiveSession = false
                currentProfile = nil
                identityStatus = .notSubmitted
            }
        } catch {
            hasFirestoreProfile = false
            hasActiveSession = false
        }

        isFirebaseSignedIn = Auth.auth().currentUser != nil
    }

    private func applyLoadedProfile(userId: String, data: [String: Any]) {
        let profile = RegisteredUserProfile(id: userId, data: data)
        currentProfile = profile
        identityStatus = profile.identityStatus
        UserDefaults.standard.set(userId, forKey: "currentUserId")
        UserDefaults.standard.set(true, forKey: "isRegistered")
        UserDefaults.standard.set(profile.identityStatus.rawValue, forKey: "identityVerificationStatus")
        if profile.identityStatus == .approved && profile.canEnterApplication {
            UserDefaults.standard.set(false, forKey: Self.registrationPendingApprovalKey)
        } else if profile.identityStatus == .pending || profile.identityStatus == .notSubmitted || profile.identityStatus == .rejected {
            UserDefaults.standard.set(true, forKey: Self.registrationPendingApprovalKey)
        }
        persistProfileLocallyIfNeeded(profile)
    }

    private func refreshActiveSession(firebaseUser: User?) {
        isFirebaseSignedIn = firebaseUser != nil
        if firebaseUser == nil {
            hasFirestoreProfile = false
            hasActiveSession = false
            return
        }
        hasActiveSession = hasFirestoreProfile && isFirebaseSignedIn
    }

    func markFirebaseSignedIn() {
        guard Auth.auth().currentUser != nil else { return }
        isFirebaseSignedIn = true
        if let uid = Auth.auth().currentUser?.uid {
            UserDefaults.standard.set(uid, forKey: "currentUserId")
        }
    }

    /// אחרי אימות SMS/מייל — טוען פרופיל קיים או ממשיך להשלמת הרשמה.
    func finalizeAuthenticationAfterVerify(
        email: String,
        phone: String,
        locationManager: AppLocationManager,
        requireExistingProfile: Bool = false
    ) async throws {
        guard FirebaseApp.app() != nil,
              let userId = Auth.auth().currentUser?.uid else {
            throw UserAccountError.notSignedIn
        }

        markFirebaseSignedIn()
        try verifyAuthPhoneMatchesEntered(phone)
        try verifyAuthEmailMatchesEntered(email)

        let snapshot: DocumentSnapshot
        do {
            snapshot = try await Firestore.firestore()
                .collection("users")
                .document(userId)
                .getDocument()
        } catch {
            hasFirestoreProfile = false
            hasActiveSession = false
            if requireExistingProfile {
                try? Auth.auth().signOut()
                isFirebaseSignedIn = false
                throw UserAccountError.accountNotFound
            }
            return
        }

        guard let data = snapshot.data() else {
            hasFirestoreProfile = false
            hasActiveSession = false
            if requireExistingProfile {
                try? Auth.auth().signOut()
                isFirebaseSignedIn = false
                throw UserAccountError.accountNotFound
            }
            return
        }

        let profileEmail = Self.normalizedEmail(data["email"] as? String ?? data["loginEmail"] as? String ?? "")
        let profilePhone = Self.normalizedPhone(data["phone"] as? String ?? data["loginPhone"] as? String ?? "")

        guard profileEmail == Self.normalizedEmail(email) else {
            throw UserAccountError.emailMismatch
        }

        if !profilePhone.isEmpty,
           profilePhone != Self.normalizedPhone(phone) {
            throw UserAccountError.phoneMismatch
        }

        applyLoadedProfile(userId: userId, data: data)
        hasFirestoreProfile = true
        hasActiveSession = true

        locationManager.syncLastKnownArea()
        AppPushNotificationManager.shared.syncCurrentUserPushState(
            area: locationManager.generalArea,
            locationGroupKey: locationManager.locationGroupKey
        )
        startListeningToCurrentUser()
    }

    func completeRegistration(
        fullName: String,
        nickname: String,
        email: String,
        phone: String,
        locationManager: AppLocationManager
    ) async throws {
        guard FirebaseApp.app() != nil,
              let userId = Auth.auth().currentUser?.uid else {
            throw UserAccountError.notSignedIn
        }

        let trimmedFullName = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameParts = Self.splitFullName(trimmedFullName)
        let firstName = nameParts.firstName
        let lastName = nameParts.lastName
        let displayTitle = trimmedFullName.isEmpty ? "\(firstName) \(lastName)".trimmingCharacters(in: .whitespacesAndNewlines) : trimmedFullName
        let identityVerificationStatus = "notSubmitted"
        let canEnterApplication = false
        let identityDocumentSelected = false

        let userReference = Firestore.firestore().collection("users").document(userId)
        let existing = try await userReference.getDocument()
        if existing.exists {
            try Auth.auth().signOut()
            throw UserAccountError.accountAlreadyExists
        }

        try verifyAuthPhoneMatchesEntered(phone)
        try verifyAuthEmailMatchesEntered(email)

        var userData: [String: Any] = [
            "userId": userId,
            "fullName": displayTitle,
            "firstName": firstName,
            "lastName": lastName,
            "displayTitle": displayTitle,
            "nickname": trimmedNickname,
            "phone": phone,
            "email": email,
            "lastKnownArea": locationManager.generalArea,
            "lastLocationUpdatedAt": Timestamp(),
            "locationPrecision": "areaOnly",
            "identityDocumentSelected": identityDocumentSelected,
            "identityVerificationStatus": identityVerificationStatus,
            "canEnterApplication": canEnterApplication,
            "phoneVerified": !usesEmailAuth,
            "emailVerified": usesEmailAuth,
            "authProvider": usesEmailAuth ? "email" : "phone",
            "createdAt": Timestamp()
        ]
        .merging(authScaffoldFields(email: email, phone: phone, provider: usesEmailAuth ? "email" : "phone")) { current, _ in current }

        if let coordinate = locationManager.currentCoordinate {
            userData["lastAreaLatitude"] = (coordinate.latitude * 20).rounded() / 20
            userData["lastAreaLongitude"] = (coordinate.longitude * 20).rounded() / 20
        }

        try await Firestore.firestore()
            .collection("users")
            .document(userId)
            .setData(userData)

        UserDefaults.standard.set(userId, forKey: "currentUserId")
        UserDefaults.standard.set(true, forKey: "isRegistered")
        UserDefaults.standard.set(true, forKey: Self.registrationPendingApprovalKey)
        UserDefaults.standard.set(identityVerificationStatus, forKey: "identityVerificationStatus")
        hasFirestoreProfile = true
        hasActiveSession = true
        isFirebaseSignedIn = true

        locationManager.syncLastKnownArea()
        AppPushNotificationManager.shared.syncCurrentUserPushState(
            area: locationManager.generalArea,
            locationGroupKey: locationManager.locationGroupKey
        )
        startListeningToCurrentUser()
        clearRegistrationFlowState()
    }

    func signOutForLoginOnly() throws {
        guard FirebaseApp.app() != nil else {
            throw UserAccountError.firebaseUnavailable
        }

        try Auth.auth().signOut()
        stopListening()
        currentProfile = nil
        identityStatus = .notSubmitted
        isOperatorAuthenticated = false
        hasActiveSession = false
        clearRegistrationFlowState()
        clearLoginFlowState()
    }

    func completeLogin(
        email: String,
        phone: String,
        locationManager: AppLocationManager
    ) async throws {
        try await finalizeAuthenticationAfterVerify(
            email: email,
            phone: phone,
            locationManager: locationManager,
            requireExistingProfile: true
        )
        clearLoginFlowState()
    }

    func refreshOperatorStatus() async {
        guard FirebaseApp.app() != nil,
              let currentUser = Auth.auth().currentUser else {
            isOperatorAuthenticated = false
            return
        }

        do {
            let tokenResult = try await currentUser.getIDTokenResult()
            isOperatorAuthenticated = tokenResult.claims["operator"] as? Bool == true
        } catch {
            isOperatorAuthenticated = false
        }
    }

    func authenticateOperator(email: String, phone: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw UserAccountError.firebaseUnavailable
        }

        guard Auth.auth().currentUser != nil else {
            throw UserAccountError.notSignedIn
        }

        let callable = Functions.functions().httpsCallable("authenticateOperator")
        _ = try await callable.call([:])

        _ = try await Auth.auth().currentUser?.getIDTokenResult(forcingRefresh: true)
        await refreshOperatorStatus()

        guard isOperatorAuthenticated else {
            throw UserAccountError.operatorAuthenticationFailed
        }

        if let userId = Auth.auth().currentUser?.uid {
            UserDefaults.standard.set(userId, forKey: "currentUserId")
            UserDefaults.standard.set(true, forKey: "isRegistered")
        }

        loadLocalProfile()
        startListeningToCurrentUser()
    }

    func reviewIdentity(userId: String, approved: Bool) async throws {
        guard FirebaseApp.app() != nil else {
            throw UserAccountError.firebaseUnavailable
        }

        let callable = Functions.functions().httpsCallable("reviewIdentity")
        _ = try await callable.call([
            "userId": userId,
            "approved": approved
        ])
    }

    enum AuthRecoveryDestination {
        case none
        case login
        case register
    }

    enum UserAccountError: LocalizedError {
        case firebaseUnavailable
        case operatorAuthenticationFailed
        case notSignedIn
        case accountNotFound
        case accountAlreadyExists
        case credentialsMismatch
        case phoneMismatch
        case emailMismatch

        var errorDescription: String? {
            switch self {
            case .firebaseUnavailable:
                return "Firebase לא מחובר."
            case .operatorAuthenticationFailed:
                return "כניסת מפעיל נכשלה."
            case .notSignedIn:
                return "יש להשלים אימות לפני המשך."
            case .accountNotFound:
                return "משתמש לא קיים במערכת. יש ליצור חשבון חדש."
            case .accountAlreadyExists:
                return "פרופיל קיים כבר במערכת. השתמש/י בהתחברות."
            case .credentialsMismatch:
                return "האימייל או הטלפון לא תואמים לחשבון."
            case .phoneMismatch:
                return "מספר הטלפון לא תואם לאימות SMS."
            case .emailMismatch:
                return "כתובת האימייל לא תואמת לאימות המייל."
            }
        }

        var recoveryDestination: AuthRecoveryDestination {
            switch self {
            case .accountNotFound:
                return .register
            case .accountAlreadyExists:
                return .login
            default:
                return .none
            }
        }
    }

    /// בדיקת פרופיל — רק אחרי אימות Firebase (לא לפני OTP, מניעת enumeration).
    func profileExistsForCurrentAuthUser() async -> Bool {
        guard FirebaseApp.app() != nil,
              Auth.auth().currentUser?.uid != nil else {
            return false
        }

        do {
            let snapshot = try await Firestore.firestore()
                .collection("users")
                .document(Auth.auth().currentUser!.uid)
                .getDocument()
            return snapshot.exists && snapshot.data() != nil
        } catch {
            return false
        }
    }

    static func isOperator(email: String, phone: String) -> Bool {
        _ = email
        _ = phone
        return false
    }

    func startListeningToCurrentUser() {
        guard FirebaseApp.app() != nil else {
            loadLocalProfile()
            return
        }

        guard Auth.auth().currentUser != nil else {
            stopListening()
            loadLocalProfile()
            return
        }

        let userId: String
        if let currentUserId = UserDefaults.standard.string(forKey: "currentUserId") {
            userId = currentUserId
        } else if let authUserId = Auth.auth().currentUser?.uid {
            userId = authUserId
            UserDefaults.standard.set(authUserId, forKey: "currentUserId")
        } else {
            loadLocalProfile()
            return
        }

        if listeningUserId == userId, listener != nil {
            return
        }

        listener?.remove()
        listeningUserId = userId
        attachProfileListener(userId: userId)
    }

    private func attachProfileListener(userId: String) {
        isLoadingProfile = true
        listener = Firestore.firestore()
            .collection("users")
            .document(userId)
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self, self.listeningUserId == userId else { return }

                    self.isLoadingProfile = false

                    if error != nil {
                        return
                    }

                    guard let snapshot,
                          let data = snapshot.data() else {
                        self.loadLocalProfile()
                        return
                    }

                    let profile = RegisteredUserProfile(id: snapshot.documentID, data: data)
                    self.currentProfile = profile
                    self.identityStatus = profile.identityStatus
                    self.hasActiveSession = true
                    if profile.identityStatus == .approved && profile.canEnterApplication {
                        UserDefaults.standard.set(false, forKey: Self.registrationPendingApprovalKey)
                    } else if profile.identityStatus == .pending || profile.identityStatus == .notSubmitted || profile.identityStatus == .rejected {
                        UserDefaults.standard.set(true, forKey: Self.registrationPendingApprovalKey)
                    }
                    self.persistProfileLocallyIfNeeded(profile)
                    await self.refreshOperatorStatus()
                }
            }
    }

    func stopListening() {
        listener?.remove()
        listener = nil
        listeningUserId = nil
    }

    func loadLocalProfile() {
        guard let localData = UserDefaults.standard.dictionary(forKey: "registeredUser"),
              let userId = localData["userId"] as? String else {
            currentProfile = nil
            identityStatus = .notSubmitted
            return
        }

        let profile = RegisteredUserProfile(id: userId, data: localData)
        currentProfile = profile
        identityStatus = profile.identityStatus
    }

    func markIdentitySubmittedLocally() {
        identityStatus = .pending
        UserDefaults.standard.set("pending", forKey: "identityVerificationStatus")
        updateLocalRegisteredUser(values: [
            "identityVerificationStatus": "pending",
            "identitySubmittedAtLocal": ISO8601DateFormatter().string(from: Date())
        ])
    }

    func approveSimulatorDemoIdentityIfNeeded() {
        #if DEBUG
        #if targetEnvironment(simulator)
        UserDefaults.standard.set(true, forKey: "identityDocumentSelected")
        UserDefaults.standard.set("approved", forKey: "identityVerificationStatus")
        updateLocalRegisteredUser(values: [
            "identityDocumentSelected": true,
            "identityVerificationStatus": "approved",
            "canEnterApplication": true
        ])
        loadLocalProfile()
        #endif
        #endif
    }

    func signInOperatorLocally(email: String, phone: String) -> Bool {
        guard Self.isOperator(email: email, phone: phone) else { return false }

        Task { @MainActor in
            do {
                try await authenticateOperator(email: email, phone: phone)
            } catch {
                #if DEBUG
                signInOperatorOffline(email: email, phone: phone)
                #endif
            }
        }

        return true
    }

    #if DEBUG
    private func signInOperatorOffline(email: String, phone: String) {
        let userId = "operator-\(Self.normalizedPhone(phone).isEmpty ? Self.normalizedEmail(email) : Self.normalizedPhone(phone))"
        let profileData: [String: String] = [
            "userId": userId,
            "firstName": "מפעיל",
            "lastName": "ישראלה",
            "displayTitle": "מפעיל ישראלה",
            "phone": phone,
            "email": email,
            "lastKnownArea": "מפעיל",
            "identityVerificationStatus": "approved"
        ]

        UserDefaults.standard.set(userId, forKey: "currentUserId")
        UserDefaults.standard.set(true, forKey: "isRegistered")
        UserDefaults.standard.set("approved", forKey: "identityVerificationStatus")
        UserDefaults.standard.set(profileData, forKey: "registeredUser")
        isOperatorAuthenticated = true
        loadLocalProfile()
    }
    #endif

    func authScaffoldFields(email: String, phone: String, provider: String = "phone") -> [String: Any] {
        [
            "loginEmail": email,
            "loginPhone": phone,
            "authEmailNormalized": Self.normalizedEmail(email),
            "authPhoneNormalized": Self.normalizedPhone(phone),
            "authMethodsPrepared": ["email", "phone"],
            "emailVerified": provider == "email",
            "phoneVerified": provider == "phone",
            "authProvider": provider
        ]
    }

    func updateNickname(_ nickname: String) {
        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)

        updateLocalRegisteredUser(values: ["nickname": trimmedNickname])

        if let currentProfile {
            var data = [
                "userId": currentProfile.id,
                "firstName": currentProfile.firstName,
                "lastName": currentProfile.lastName,
                "displayTitle": currentProfile.displayTitle,
                "nickname": trimmedNickname,
                "phone": currentProfile.phone,
                "email": currentProfile.email,
                "loginPhone": currentProfile.loginPhone,
                "loginEmail": currentProfile.loginEmail,
                "lastKnownArea": currentProfile.lastKnownArea,
                "identityVerificationStatus": currentProfile.identityStatus.rawValue
            ]
            data["nicknameUpdatedAtLocal"] = ISO8601DateFormatter().string(from: Date())
            UserDefaults.standard.set(data, forKey: "registeredUser")
            loadLocalProfile()
        }

        guard FirebaseApp.app() != nil,
              let userId = UserDefaults.standard.string(forKey: "currentUserId") else {
            return
        }

        Firestore.firestore()
            .collection("users")
            .document(userId)
            .setData(
                [
                    "nickname": trimmedNickname,
                    "nicknameUpdatedAt": Timestamp()
                ],
                merge: true
            )
    }

    private func persistProfileLocallyIfNeeded(_ profile: RegisteredUserProfile) {
        let signature = [
            profile.id,
            profile.identityStatus.rawValue,
            profile.lastKnownArea,
            profile.nickname,
            profile.email,
            profile.phone
        ].joined(separator: "|")

        guard signature != lastPersistedProfileSignature else { return }
        lastPersistedProfileSignature = signature
        persistProfileLocally(profile)
    }

    private func persistProfileLocally(_ profile: RegisteredUserProfile) {
        UserDefaults.standard.set(profile.identityStatus.rawValue, forKey: "identityVerificationStatus")
        UserDefaults.standard.set(profile.lastKnownArea, forKey: "lastKnownArea")
        UserDefaults.standard.set([
            "userId": profile.id,
            "firstName": profile.firstName,
            "lastName": profile.lastName,
            "displayTitle": profile.displayTitle,
            "nickname": profile.nickname,
            "phone": profile.phone,
            "email": profile.email,
            "loginPhone": profile.loginPhone,
            "loginEmail": profile.loginEmail,
            "lastKnownArea": profile.lastKnownArea,
            "identityVerificationStatus": profile.identityStatus.rawValue
        ], forKey: "registeredUser")
    }

    private func updateLocalRegisteredUser(values: [String: Any]) {
        var data = UserDefaults.standard.dictionary(forKey: "registeredUser") ?? [:]
        values.forEach { key, value in
            data[key] = value
        }
        UserDefaults.standard.set(data, forKey: "registeredUser")
    }

    private static func normalizedEmail(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func normalizedPhone(_ phone: String) -> String {
        var digits = phone.filter(\.isNumber)

        if digits.hasPrefix("972") {
            digits = "0" + digits.dropFirst(3)
        }

        if digits.hasPrefix("00972") {
            digits = "0" + digits.dropFirst(5)
        }

        return String(digits.prefix(10))
    }

    static func splitFullName(_ fullName: String) -> (firstName: String, lastName: String) {
        let trimmed = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ("", "")
        }

        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        let firstName = String(parts.first ?? "")
        let lastName = parts.count > 1 ? String(parts[1]) : ""
        return (firstName, lastName)
    }
}
