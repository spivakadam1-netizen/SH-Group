import FirebaseAuth
import Foundation

enum FirestoreErrorMessages {
    static func friendly(_ error: Error) -> String {
        let text = error.localizedDescription.lowercased()
        if text.contains("permission") || text.contains("insufficient") {
            if Auth.auth().currentUser == nil {
                return "אין חיבור לשרת — לא מחובר/ת ל-Firebase. השלם/י התחברות."
            }
            return "אין הרשאה לשרת. ודא/י שהחשבון מאושר ושכללי Firestore עודכנו (firebase deploy --only firestore:rules)."
        }
        if text.contains("unavailable") || text.contains("network") || text.contains("offline") {
            return "אין חיבור לשרת. בדוק/י אינטרנט ונסה/י שוב."
        }
        return error.localizedDescription
    }

    static var hasFirebaseAuthSession: Bool {
        Auth.auth().currentUser != nil
    }
}
