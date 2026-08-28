import Combine
import CoreLocation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
import Foundation

enum ProfileContactField: String {
    case email
    case phone
}

enum IdentityVerificationStatus: String {
    case notSubmitted
    case pending
    case approved
    case rejected

    var hebrewTitle: String {
        switch self {
        case .notSubmitted:
            return "הרשמה לא הושלמה"
        case .pending:
            return "ממתין להשלמה"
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
    let profileImageBase64: String?
    let profileImageContentType: String?
    let fullNameStored: String
    let authPhoneNormalized: String
    let authEmailNormalized: String

    var profileImageData: Data? {
        guard let profileImageBase64,
              let data = Data(base64Encoded: profileImageBase64) else {
            return nil
        }
        return data
    }

    var fullName: String {
        let composedName = "\(firstName) \(lastName)".trimmingCharacters(in: .whitespacesAndNewlines)
        if !composedName.isEmpty { return composedName }

        let title = displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { return title }

        let stored = fullNameStored.trimmingCharacters(in: .whitespacesAndNewlines)
        if !stored.isEmpty { return stored }

        return "משתמש"
    }

    var resolvedPhone: String {
        for candidate in [phone, loginPhone, authPhoneNormalized] {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return Auth.auth().currentUser?.phoneNumber ?? ""
    }

    var resolvedEmail: String {
        for candidate in [email, loginEmail, authEmailNormalized] {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return Auth.auth().currentUser?.email ?? ""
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
        firstName = Self.stringValue(data["firstName"])
        lastName = Self.stringValue(data["lastName"])
        displayTitle = Self.stringValue(data["displayTitle"])
        nickname = Self.stringValue(data["nickname"])
        phone = Self.stringValue(data["phone"])
        email = Self.stringValue(data["email"])
        loginPhone = Self.stringValue(data["loginPhone"])
        loginEmail = Self.stringValue(data["loginEmail"])
        lastKnownArea = Self.stringValue(data["lastKnownArea"]).isEmpty ? "לא ידוע" : Self.stringValue(data["lastKnownArea"])
        pushArea = Self.stringValue(data["pushArea"])
        locationPrecision = Self.stringValue(data["locationPrecision"])
        lastAreaLatitude = data["lastAreaLatitude"] as? Double
        lastAreaLongitude = data["lastAreaLongitude"] as? Double
        identityStatus = IdentityVerificationStatus(
            rawValue: Self.stringValue(data["identityVerificationStatus"])
        ) ?? .notSubmitted
        identityDocumentSelected = data["identityDocumentSelected"] as? Bool ?? false
        canEnterApplication = data["canEnterApplication"] as? Bool ?? false
        canReceiveSOS = data["canReceiveSOS"] as? Bool ?? false
        notificationsAuthorized = data["notificationsAuthorized"] as? Bool ?? false
        emailVerified = data["emailVerified"] as? Bool ?? false
        phoneVerified = data["phoneVerified"] as? Bool ?? false
        authProvider = Self.stringValue(data["authProvider"])
        createdAt = (data["createdAt"] as? Timestamp)?.dateValue()
        identitySubmittedAt = (data["identitySubmittedAt"] as? Timestamp)?.dateValue()
        identityApprovedAt = (data["identityApprovedAt"] as? Timestamp)?.dateValue()
        identityRejectedAt = (data["identityRejectedAt"] as? Timestamp)?.dateValue()
        identityUpdatedAt = (data["identityUpdatedAt"] as? Timestamp)?.dateValue()
        identityReviewedAt = (data["identityReviewedAt"] as? Timestamp)?.dateValue()
        lastLocationUpdatedAt = (data["lastLocationUpdatedAt"] as? Timestamp)?.dateValue()
        pushUpdatedAt = (data["pushUpdatedAt"] as? Timestamp)?.dateValue()
        profileImageBase64 = data["profileImageBase64"] as? String
        profileImageContentType = data["profileImageContentType"] as? String ?? "image/jpeg"
        fullNameStored = Self.stringValue(data["fullName"]).isEmpty
            ? Self.stringValue(data["name"])
            : Self.stringValue(data["fullName"])
        authPhoneNormalized = Self.stringValue(data["authPhoneNormalized"])
        authEmailNormalized = Self.stringValue(data["authEmailNormalized"])
    }

    static func stringValue(_ value: Any?) -> String {
        switch value {
        case let string as String:
            return string.trimmingCharacters(in: .whitespacesAndNewlines)
        case let number as NSNumber:
            return number.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        case let int as Int:
            return String(int)
        case let double as Double where double.rounded(.towardZero) == double:
            return String(Int(double))
        default:
            return ""
        }
    }

    func merging(_ values: [String: Any]) -> RegisteredUserProfile {
        var merged = profileDictionary()
        values.forEach { merged[$0.key] = $0.value }
        return RegisteredUserProfile(id: id, data: merged)
    }

    func profileDictionary() -> [String: Any] {
        var data: [String: Any] = [
            "userId": id,
            "firstName": firstName,
            "lastName": lastName,
            "displayTitle": displayTitle,
            "fullName": fullNameStored.isEmpty ? fullName : fullNameStored,
            "nickname": nickname,
            "phone": phone,
            "email": email,
            "loginPhone": loginPhone,
            "loginEmail": loginEmail,
            "authPhoneNormalized": authPhoneNormalized,
            "authEmailNormalized": authEmailNormalized,
            "lastKnownArea": lastKnownArea,
            "pushArea": pushArea,
            "locationPrecision": locationPrecision,
            "identityVerificationStatus": identityStatus.rawValue,
            "identityDocumentSelected": identityDocumentSelected,
            "canEnterApplication": canEnterApplication,
            "canReceiveSOS": canReceiveSOS,
            "notificationsAuthorized": notificationsAuthorized,
            "emailVerified": emailVerified,
            "phoneVerified": phoneVerified,
            "authProvider": authProvider
        ]

        if let lastAreaLatitude { data["lastAreaLatitude"] = lastAreaLatitude }
        if let lastAreaLongitude { data["lastAreaLongitude"] = lastAreaLongitude }
        if let profileImageBase64 { data["profileImageBase64"] = profileImageBase64 }
        if let profileImageContentType { data["profileImageContentType"] = profileImageContentType }

        return data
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

    /// טיוטת הרשמה — נשמרת לפני אימות מייל ו-WhatsApp.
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
    @Published private(set) var registrationEmailVerified = false
    @Published private(set) var registrationPhoneVerified = false
    private(set) var registrationConsentsAccepted = false
    @Published private(set) var reRegistrationPrefill: RegistrationDraft?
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

    /// מסלול פעיל — קובע אם אחרי OTP ממשיכים להרשמה (ת.ז.) או להתחברות (בית).
    enum AuthFlowPath: String, Equatable {
        case none
        case login
        case registration
    }

    @Published private(set) var activeAuthFlowPath: AuthFlowPath = .none

    private var listener: ListenerRegistration?
    private var authStateListener: AuthStateDidChangeListenerHandle?
    private var listeningUserId: String?
    private var lastPersistedProfileSignature = ""

    private static let pendingRegistrationDraftKey = "pendingRegistrationDraft"
    private static let registrationEmailVerifiedKey = "registrationEmailVerified"
    private static let registrationPhoneVerifiedKey = "registrationPhoneVerified"
    private static let registrationConsentsAcceptedKey = "registrationConsentsAccepted"
    private static let pendingLoginDraftKey = "pendingLoginDraft"
    private static let authContactSnapshotKey = "authContactSnapshot"
    private static let finishingRegistrationKey = "isFinishingRegistration"
    private static let finishingLoginKey = "isFinishingLogin"
    private static let activeAuthFlowPathKey = "activeAuthFlowPath"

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
        reRegistrationPrefill = nil

        if FirebaseApp.app() != nil {
            try? Auth.auth().signOut()
        }

        clearAllLocalUserState()
        clearPersistedFlowState()
        EmailAuthService.shared.resetVerificationState()
        PhoneAuthService.shared.resetVerificationState()
    }

    func consumeReRegistrationPrefill() -> RegistrationDraft? {
        defer { reRegistrationPrefill = nil }
        return reRegistrationPrefill
    }

    private func clearAllLocalUserState() {
        let defaults = UserDefaults.standard
        [
            "isRegistered",
            "currentUserId",
            "registeredUser",
            Self.registrationPendingApprovalKey,
            Self.authContactSnapshotKey,
            "identityVerificationStatus",
            "lastKnownArea",
            "lastKnownLatitude",
            "lastKnownLongitude",
            "lastLocationGroupKey",
            "pendingEmailSignIn",
            "pendingEmailDeliveryMode",
            "pendingPhoneSignIn"
        ].forEach { defaults.removeObject(forKey: $0) }
        defaults.set("notSubmitted", forKey: "identityVerificationStatus")
    }

    func deleteAccountPermanently() async throws {
        guard FirebaseApp.app() != nil else {
            throw UserAccountError.firebaseUnavailable
        }

        let prefill = makeReRegistrationPrefill(from: currentProfile)

        let idToken = try await ensureFreshIDTokenForCloudCall()

        do {
            _ = try await Functions.functions(region: "us-central1")
                .httpsCallable("deleteUserAccount")
                .call(["idToken": idToken])
        } catch {
            throw UserAccountError.accountDeletionFailed
        }

        resetForFreshAuthFlow()
        reRegistrationPrefill = prefill
    }

    private func makeReRegistrationPrefill(from profile: RegisteredUserProfile?) -> RegistrationDraft? {
        guard let profile else { return nil }

        let fullName = profile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let nickname = profile.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = profile.resolvedEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let phone = profile.resolvedPhone.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !email.isEmpty || !phone.isEmpty else { return nil }

        return RegistrationDraft(
            fullName: fullName == "משתמש" ? "" : fullName,
            nickname: nickname,
            email: email,
            phone: phone
        )
    }

    func beginRegistrationDraft(
        fullName: String,
        nickname: String,
        email: String,
        phone: String,
        consentsAccepted: Bool
    ) throws {
        guard consentsAccepted else {
            throw UserAccountError.registrationConsentsRequired
        }

        clearLoginFlowState()
        pendingRegistrationDraft = RegistrationDraft(
            fullName: fullName.trimmingCharacters(in: .whitespacesAndNewlines),
            nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            phone: phone
        )
        registrationConsentsAccepted = true
        isFinishingRegistration = true
        activeAuthFlowPath = .registration
        persistFlowState()
    }

    func clearRegistrationFlowState() {
        pendingRegistrationDraft = nil
        registrationEmailVerified = false
        registrationPhoneVerified = false
        registrationConsentsAccepted = false
        isFinishingRegistration = false
        persistFlowState()
    }

    func markRegistrationEmailVerified() {
        registrationEmailVerified = true
        persistFlowState()
    }

    func markRegistrationPhoneVerified() {
        registrationPhoneVerified = true
        persistFlowState()
    }

    var isRegistrationAwaitingPhone: Bool {
        activeAuthFlowPath == .registration
            && registrationConsentsAccepted
            && !registrationPhoneVerified
            && pendingRegistrationDraft != nil
    }

    func beginLoginFlow(email: String, phone: String) {
        clearRegistrationFlowState()
        pendingLoginDraft = LoginDraft(
            email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            phone: phone
        )
        persistAuthContactSnapshot(email: email, phone: phone, fullName: "")
        isFinishingLogin = true
        activeAuthFlowPath = .login
        persistFlowState()
    }

    func clearLoginFlowState() {
        isFinishingLogin = false
        pendingLoginDraft = nil
        if activeAuthFlowPath == .login {
            activeAuthFlowPath = .none
        }
        persistFlowState()
    }

    private func restorePersistedFlowState() {
        let defaults = UserDefaults.standard
        isFinishingRegistration = defaults.bool(forKey: Self.finishingRegistrationKey)
        isFinishingLogin = defaults.bool(forKey: Self.finishingLoginKey)

        if let registrationFields = defaults.dictionary(forKey: Self.pendingRegistrationDraftKey) as? [String: String] {
            pendingRegistrationDraft = RegistrationDraft(persistedFields: registrationFields)
        }

        registrationEmailVerified = defaults.bool(forKey: Self.registrationEmailVerifiedKey)
        registrationPhoneVerified = defaults.bool(forKey: Self.registrationPhoneVerifiedKey)
        registrationConsentsAccepted = defaults.bool(forKey: Self.registrationConsentsAcceptedKey)

        if let loginFields = defaults.dictionary(forKey: Self.pendingLoginDraftKey) as? [String: String] {
            pendingLoginDraft = LoginDraft(persistedFields: loginFields)
        }

        if let rawPath = defaults.string(forKey: Self.activeAuthFlowPathKey),
           let path = AuthFlowPath(rawValue: rawPath) {
            activeAuthFlowPath = path
        }
    }

    private func persistFlowState() {
        let defaults = UserDefaults.standard
        defaults.set(isFinishingRegistration, forKey: Self.finishingRegistrationKey)
        defaults.set(isFinishingLogin, forKey: Self.finishingLoginKey)
        defaults.set(activeAuthFlowPath.rawValue, forKey: Self.activeAuthFlowPathKey)

        if let draft = pendingRegistrationDraft {
            defaults.set(draft.persistedFields, forKey: Self.pendingRegistrationDraftKey)
        } else {
            defaults.removeObject(forKey: Self.pendingRegistrationDraftKey)
        }

        defaults.set(registrationEmailVerified, forKey: Self.registrationEmailVerifiedKey)
        defaults.set(registrationPhoneVerified, forKey: Self.registrationPhoneVerifiedKey)
        defaults.set(registrationConsentsAccepted, forKey: Self.registrationConsentsAcceptedKey)

        if let draft = pendingLoginDraft {
            defaults.set(draft.persistedFields, forKey: Self.pendingLoginDraftKey)
        } else {
            defaults.removeObject(forKey: Self.pendingLoginDraftKey)
        }
    }

    private func clearPersistedFlowState() {
        pendingRegistrationDraft = nil
        registrationEmailVerified = false
        registrationPhoneVerified = false
        registrationConsentsAccepted = false
        isFinishingRegistration = false
        isFinishingLogin = false
        pendingLoginDraft = nil
        activeAuthFlowPath = .none

        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.pendingRegistrationDraftKey)
        defaults.removeObject(forKey: Self.registrationEmailVerifiedKey)
        defaults.removeObject(forKey: Self.registrationPhoneVerifiedKey)
        defaults.removeObject(forKey: Self.registrationConsentsAcceptedKey)
        defaults.removeObject(forKey: Self.pendingLoginDraftKey)
        defaults.set(false, forKey: Self.finishingRegistrationKey)
        defaults.set(false, forKey: Self.finishingLoginKey)
        defaults.removeObject(forKey: Self.activeAuthFlowPathKey)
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
        guard identityStatus == .approved else { return false }
        // התחברות / סשן פעיל: משתמש מאושר נכנס גם אם canEnterApplication חסר ב-Firestore.
        if activeAuthFlowPath == .login || hasActiveSession {
            return currentProfile?.canEnterApplication != false
        }
        return currentProfile?.canEnterApplication ?? false
    }

    /// העלאת מסמך — הוסרה; אישור אוטומטי אחרי אימות מייל + WhatsApp.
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

    /// מחזיר ID token טרי לקריאות Cloud Functions (גם כשה-SDK לא מצרף auth אוטומטית).
    func ensureFreshIDTokenForCloudCall() async throws -> String {
        if FirebaseApp.app() == nil {
            throw UserAccountError.firebaseUnavailable
        }

        guard let currentUser = Auth.auth().currentUser else {
            throw UserAccountError.notSignedIn
        }

        do {
            try await currentUser.reload()
        } catch {
            // Session may still be valid even if reload fails offline.
        }

        return try await currentUser.getIDToken(forcingRefresh: true)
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
        let enriched = enrichedProfileData(data)
        let profile = RegisteredUserProfile(id: userId, data: enriched)
        currentProfile = profile
        identityStatus = profile.identityStatus
        UserDefaults.standard.set(userId, forKey: "currentUserId")
        UserDefaults.standard.set(true, forKey: "isRegistered")
        UserDefaults.standard.set(profile.identityStatus.rawValue, forKey: "identityVerificationStatus")
        if profile.identityStatus == .approved && profile.canEnterApplication {
            UserDefaults.standard.set(false, forKey: Self.registrationPendingApprovalKey)
            activeAuthFlowPath = .none
            NotificationCenter.default.post(name: .israelaUserApprovedForPresence, object: nil)
        } else if profile.identityStatus == .pending || profile.identityStatus == .notSubmitted || profile.identityStatus == .rejected {
            UserDefaults.standard.set(true, forKey: Self.registrationPendingApprovalKey)
        }
        persistProfileLocally(profile)
        lastPersistedProfileSignature = ""
        persistProfileLocallyIfNeeded(profile)
    }

    private func enrichedProfileData(_ data: [String: Any]) -> [String: Any] {
        var enriched = data

        func fillIfEmpty(_ key: String, value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if RegisteredUserProfile.stringValue(enriched[key]).isEmpty {
                enriched[key] = trimmed
            }
        }

        if let user = Auth.auth().currentUser {
            if let email = user.email {
                fillIfEmpty("loginEmail", value: email)
                fillIfEmpty("email", value: email)
                fillIfEmpty("authEmailNormalized", value: Self.normalizedEmail(email))
            }
            if let phone = user.phoneNumber {
                let normalized = Self.normalizedPhone(phone)
                fillIfEmpty("loginPhone", value: normalized)
                fillIfEmpty("phone", value: normalized)
                fillIfEmpty("authPhoneNormalized", value: normalized)
            }
        }

        let defaults = UserDefaults.standard
        if let login = defaults.dictionary(forKey: Self.pendingLoginDraftKey) as? [String: String] {
            fillIfEmpty("loginEmail", value: login["email"] ?? "")
            fillIfEmpty("email", value: login["email"] ?? "")
            fillIfEmpty("loginPhone", value: login["phone"] ?? "")
            fillIfEmpty("phone", value: login["phone"] ?? "")
            if let phone = login["phone"] {
                fillIfEmpty("authPhoneNormalized", value: Self.normalizedPhone(phone))
            }
        }

        if let registration = defaults.dictionary(forKey: Self.pendingRegistrationDraftKey) as? [String: String] {
            let fullName = registration["fullName"] ?? ""
            fillIfEmpty("fullName", value: fullName)
            fillIfEmpty("displayTitle", value: fullName)
            let parts = Self.splitFullName(fullName)
            fillIfEmpty("firstName", value: parts.firstName)
            fillIfEmpty("lastName", value: parts.lastName)
            fillIfEmpty("loginEmail", value: registration["email"] ?? "")
            fillIfEmpty("email", value: registration["email"] ?? "")
            fillIfEmpty("loginPhone", value: registration["phone"] ?? "")
            fillIfEmpty("phone", value: registration["phone"] ?? "")
            fillIfEmpty("nickname", value: registration["nickname"] ?? "")
            if let phone = registration["phone"] {
                fillIfEmpty("authPhoneNormalized", value: Self.normalizedPhone(phone))
            }
        }

        if let local = defaults.dictionary(forKey: "registeredUser") {
            for key in [
                "fullName", "firstName", "lastName", "displayTitle",
                "phone", "loginPhone", "email", "loginEmail",
                "nickname", "authPhoneNormalized", "authEmailNormalized"
            ] {
                fillIfEmpty(key, value: RegisteredUserProfile.stringValue(local[key]))
            }
        }

        if let snapshot = defaults.dictionary(forKey: Self.authContactSnapshotKey) {
            fillIfEmpty("loginEmail", value: RegisteredUserProfile.stringValue(snapshot["email"]))
            fillIfEmpty("email", value: RegisteredUserProfile.stringValue(snapshot["email"]))
            fillIfEmpty("loginPhone", value: RegisteredUserProfile.stringValue(snapshot["phone"]))
            fillIfEmpty("phone", value: RegisteredUserProfile.stringValue(snapshot["phone"]))
            fillIfEmpty("fullName", value: RegisteredUserProfile.stringValue(snapshot["fullName"]))
            fillIfEmpty("displayTitle", value: RegisteredUserProfile.stringValue(snapshot["fullName"]))
            let fullName = RegisteredUserProfile.stringValue(snapshot["fullName"])
            if !fullName.isEmpty {
                let parts = Self.splitFullName(fullName)
                fillIfEmpty("firstName", value: parts.firstName)
                fillIfEmpty("lastName", value: parts.lastName)
            }
            let snapshotPhone = RegisteredUserProfile.stringValue(snapshot["phone"])
            if !snapshotPhone.isEmpty {
                fillIfEmpty("authPhoneNormalized", value: Self.normalizedPhone(snapshotPhone))
            }
        }

        return enriched
    }

    private func persistAuthContactSnapshot(email: String, phone: String, fullName: String) {
        UserDefaults.standard.set(
            [
                "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
                "phone": phone.trimmingCharacters(in: .whitespacesAndNewlines),
                "fullName": fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            ],
            forKey: Self.authContactSnapshotKey
        )
    }

    func ensureProfileListenerRunning() {
        startListeningToCurrentUser()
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
        persistAuthContactSnapshot(
            email: email,
            phone: phone,
            fullName: currentProfile?.fullName ?? ""
        )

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
        let trimmedEmail = Self.normalizedEmail(email)
        let normalizedPhone = Self.normalizedPhone(phone)
        let locationGroupKey = AppLocationManager.makeLocationGroupKey(
            area: locationManager.generalArea,
            coordinate: locationManager.preferredMapCenter
        )

        try await ensureRegistrationContactAvailable(email: trimmedEmail, phone: normalizedPhone)
        try verifyAuthPhoneMatchesEntered(normalizedPhone)
        try verifyAuthEmailMatchesEntered(trimmedEmail)

        guard registrationConsentsAccepted else {
            throw UserAccountError.registrationConsentsRequired
        }

        var payload: [String: Any] = [
            "fullName": trimmedFullName,
            "nickname": trimmedNickname,
            "email": trimmedEmail,
            "phone": normalizedPhone,
            "lastKnownArea": locationManager.generalArea,
            "locationGroupKey": locationGroupKey,
            "termsAccepted": true
        ]

        if let coordinate = locationManager.preferredMapCenter {
            payload["lastAreaLatitude"] = coordinate.latitude
            payload["lastAreaLongitude"] = coordinate.longitude
        }

        _ = try await Functions.functions(region: "us-central1")
            .httpsCallable("finalizeRegistration")
            .call(payload)

        let snapshot = try await Firestore.firestore()
            .collection("users")
            .document(userId)
            .getDocument()

        guard let data = snapshot.data() else {
            throw UserAccountError.notSignedIn
        }

        applyLoadedProfile(userId: userId, data: data)
        persistAuthContactSnapshot(email: trimmedEmail, phone: normalizedPhone, fullName: trimmedFullName)
        persistProfileLocallyIfNeeded(RegisteredUserProfile(id: userId, data: data))

        UserDefaults.standard.set(userId, forKey: "currentUserId")
        UserDefaults.standard.set(true, forKey: "isRegistered")
        UserDefaults.standard.set(false, forKey: Self.registrationPendingApprovalKey)
        UserDefaults.standard.set("approved", forKey: "identityVerificationStatus")
        identityStatus = .approved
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
        activeAuthFlowPath = .none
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
        activeAuthFlowPath = .none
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
        case userAlreadyRegistered
        case credentialsMismatch
        case registrationIncomplete
        case phoneMismatch
        case emailMismatch
        case accountDeletionFailed
        case registrationConsentsRequired

        var errorDescription: String? {
            switch self {
            case .firebaseUnavailable:
                return "אין חיבור לשרת."
            case .operatorAuthenticationFailed:
                return "כניסת מפעיל נכשלה."
            case .notSignedIn:
                return "יש להשלים אימות לפני המשך."
            case .accountNotFound:
                return "לא נמצא חשבון עם המייל ומספר הטלפון שהזנת. אם עדיין לא נרשמת, לחץ/י על «הרשמה»."
            case .accountAlreadyExists, .userAlreadyRegistered:
                return "קיים משתמש. השתמש/י בהתחברות."
            case .credentialsMismatch:
                return "קיים חשבון עם המייל או מספר הטלפון שהזנת, אך הפרטים לא תואמים לאותו משתמש. בדוק/י את הנתונים ונסה/י שוב."
            case .registrationIncomplete:
                return "ההרשמה לא הושלמה. חזור/י ל«הרשמה» והשלם/י אימות WhatsApp."
            case .phoneMismatch:
                return "מספר הטלפון לא תואם לאימות WhatsApp."
            case .emailMismatch:
                return "כתובת האימייל לא תואמת לאימות המייל."
            case .accountDeletionFailed:
                return "לא הצלחנו למחוק את החשבון. נסה/י שוב."
            case .registrationConsentsRequired:
                return "יש לאשר את תנאי השימוש ולסמן «אני לא רובוט» לפני המשך."
            }
        }

        var recoveryDestination: AuthRecoveryDestination {
            switch self {
            case .accountNotFound, .registrationIncomplete:
                return .register
            case .accountAlreadyExists, .userAlreadyRegistered:
                return .login
            default:
                return .none
            }
        }
    }

    func ensureRegistrationContactAvailable(email: String, phone: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw UserAccountError.firebaseUnavailable
        }

        let callable = Functions.functions(region: "us-central1").httpsCallable("checkRegistrationAvailability")
        let result = try await callable.call([
            "email": Self.normalizedEmail(email),
            "phone": Self.normalizedPhone(phone),
            "excludeUserId": Auth.auth().currentUser?.uid ?? ""
        ])

        guard let data = result.data as? [String: Any],
              data["available"] as? Bool == false else {
            return
        }

        throw UserAccountError.userAlreadyRegistered
    }

    func ensureLoginCredentialsValid(email: String, phone: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw UserAccountError.firebaseUnavailable
        }

        do {
            let callable = Functions.functions(region: "us-central1").httpsCallable("verifyLoginCredentials")
            _ = try await callable.call([
                "email": Self.normalizedEmail(email),
                "phone": Self.normalizedPhone(phone)
            ])
        } catch {
            throw mapLoginVerificationError(error)
        }
    }

    private func mapLoginVerificationError(_ error: Error) -> Error {
        let nsError = error as NSError
        let message = (nsError.userInfo[FunctionsErrorDetailsKey] as? String ?? error.localizedDescription).lowercased()

        if nsError.domain == FunctionsErrorDomain {
            switch FunctionsErrorCode(rawValue: nsError.code) {
            case .notFound:
                return UserAccountError.accountNotFound
            case .failedPrecondition:
                if message.contains("לא הושלמה") || message.contains("הרשמה") {
                    return UserAccountError.registrationIncomplete
                }
                return UserAccountError.credentialsMismatch
            default:
                break
            }
        }

        if message.contains("לא נמצא חשבון") {
            return UserAccountError.accountNotFound
        }
        if message.contains("לא הושלמה") {
            return UserAccountError.registrationIncomplete
        }
        if message.contains("לא תואמים") {
            return UserAccountError.credentialsMismatch
        }

        return error
    }

    struct FriendPhoneLookupResult {
        let userId: String
        let fullName: String
        let nickname: String
        let phone: String
    }

    static func searchApprovedUserByPhone(_ phone: String) async throws -> FriendPhoneLookupResult? {
        guard FirebaseApp.app() != nil else {
            throw UserAccountError.firebaseUnavailable
        }

        let callable = Functions.functions(region: "us-central1").httpsCallable("searchUserByPhone")
        let result = try await callable.call([
            "phone": normalizedPhone(phone)
        ])

        guard let data = result.data as? [String: Any],
              data["found"] as? Bool == true,
              let userId = data["userId"] as? String else {
            return nil
        }

        return FriendPhoneLookupResult(
            userId: userId,
            fullName: data["fullName"] as? String ?? "",
            nickname: data["nickname"] as? String ?? "",
            phone: data["phone"] as? String ?? phone
        )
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

                    self.applyLoadedProfile(userId: snapshot.documentID, data: data)
                    self.hasActiveSession = true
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
        let phoneOnly = provider == "phone"
        return [
            "loginEmail": email,
            "loginPhone": phone,
            "authEmailNormalized": Self.normalizedEmail(email),
            "authPhoneNormalized": Self.normalizedPhone(phone),
            "authMethodsPrepared": phoneOnly ? ["phone"] : ["email", "phone"],
            "emailVerified": !phoneOnly && provider == "email",
            "phoneVerified": phoneOnly || provider == "phone",
            "authProvider": provider
        ]
    }

    func refreshCurrentProfileFromServer() async {
        guard FirebaseApp.app() != nil,
              let userId = Auth.auth().currentUser?.uid else {
            return
        }
        await syncFirestoreProfileState(userId: userId)
        ensureProfileListenerRunning()
    }

    func updateNickname(_ nickname: String) {
        let trimmedNickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)

        if let currentProfile {
            let updated = currentProfile.merging(["nickname": trimmedNickname])
            self.currentProfile = updated
            persistProfileLocally(updated)
        } else {
            updateLocalRegisteredUser(values: ["nickname": trimmedNickname])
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

    func applyProfileContactUpdate(field: ProfileContactField, value: String) {
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedValue.isEmpty else { return }

        var updates: [String: Any] = [:]
        switch field {
        case .email:
            let normalized = Self.normalizedEmail(trimmedValue)
            updates = [
                "email": normalized,
                "loginEmail": normalized,
                "authEmailNormalized": normalized,
                "emailVerified": true
            ]
        case .phone:
            let normalized = Self.normalizedPhone(trimmedValue)
            updates = [
                "phone": normalized,
                "loginPhone": normalized,
                "authPhoneNormalized": normalized,
                "phoneVerified": true
            ]
        }

        if let currentProfile {
            let updated = currentProfile.merging(updates)
            self.currentProfile = updated
            persistProfileLocally(updated)
        } else {
            updateLocalRegisteredUser(values: updates)
        }

        guard FirebaseApp.app() != nil,
              let userId = UserDefaults.standard.string(forKey: "currentUserId") else {
            return
        }

        var firestoreUpdates = updates
        firestoreUpdates["contactUpdatedAt"] = Timestamp()

        Firestore.firestore()
            .collection("users")
            .document(userId)
            .setData(firestoreUpdates, merge: true)
    }

    func updateProfilePhoto(_ uploadData: Data) {
        let base64 = uploadData.base64EncodedString()

        if let currentProfile {
            let updated = currentProfile.merging([
                "profileImageBase64": base64,
                "profileImageContentType": "image/jpeg",
                "profileImageUpdatedAtLocal": ISO8601DateFormatter().string(from: Date())
            ])
            self.currentProfile = updated
            persistProfileLocally(updated)
        } else {
            updateLocalRegisteredUser(values: [
                "profileImageBase64": base64,
                "profileImageContentType": "image/jpeg",
                "profileImageUpdatedAtLocal": ISO8601DateFormatter().string(from: Date())
            ])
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
                    "profileImageBase64": base64,
                    "profileImageContentType": "image/jpeg",
                    "profileImageUpdatedAt": Timestamp()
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
            profile.fullName,
            profile.resolvedPhone,
            profile.resolvedEmail,
            profile.profileImageBase64 ?? ""
        ].joined(separator: "|")

        guard signature != lastPersistedProfileSignature else { return }
        lastPersistedProfileSignature = signature
        persistProfileLocally(profile)
    }

    private func persistProfileLocally(_ profile: RegisteredUserProfile) {
        UserDefaults.standard.set(profile.identityStatus.rawValue, forKey: "identityVerificationStatus")
        UserDefaults.standard.set(profile.lastKnownArea, forKey: "lastKnownArea")
        UserDefaults.standard.set(profile.profileDictionary(), forKey: "registeredUser")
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
