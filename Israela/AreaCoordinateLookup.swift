import CoreLocation
import Foundation

/// קואורדינטות לפי שם אזור — משותף למפת חברים ולמפת נוכחות.
enum AreaCoordinateLookup {

    /// מרכז גיאוגרפי של העיר (אם ידוע), אחרת fallback מעוגל.
    static func cityCenter(for area: String, fallback: CLLocationCoordinate2D? = nil) -> CLLocationCoordinate2D? {
        let normalized = normalizedAreaName(area)
        guard !normalized.isEmpty, normalized != "לא ידוע", normalized != "אזור נוכחי" else {
            return fallback.map { coordinate in
                CLLocationCoordinate2D(
                    latitude: (coordinate.latitude * 5).rounded() / 5,
                    longitude: (coordinate.longitude * 5).rounded() / 5
                )
            }
        }

        if let exact = coordinates[normalized] {
            return exact
        }

        if let match = coordinates.first(where: { $0.key.caseInsensitiveCompare(normalized) == .orderedSame }) {
            return match.value
        }

        if let match = coordinates.first(where: {
            normalized.localizedCaseInsensitiveContains($0.key)
                || $0.key.localizedCaseInsensitiveContains(normalized)
        }) {
            return match.value
        }

        return fallback.map { coordinate in
            CLLocationCoordinate2D(
                latitude: (coordinate.latitude * 5).rounded() / 5,
                longitude: (coordinate.longitude * 5).rounded() / 5
            )
        }
    }

    static func coordinate(for area: String) -> CLLocationCoordinate2D? {
        cityCenter(for: area)
    }

    static func coordinate(from data: [String: Any], area: String?) -> CLLocationCoordinate2D? {
        let resolvedArea = area ?? displayArea(from: data)
        let storedFallback: CLLocationCoordinate2D? = {
            if let latitude = data["lastAreaLatitude"] as? Double,
               let longitude = data["lastAreaLongitude"] as? Double {
                return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            }
            return nil
        }()

        if let resolvedArea {
            if let center = cityCenter(for: resolvedArea, fallback: storedFallback) {
                return center
            }
        }

        return storedFallback
    }

    static func displayArea(from data: [String: Any]) -> String? {
        [
            data["lastKnownArea"] as? String,
            data["pushArea"] as? String
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first { !$0.isEmpty && $0 != "לא ידוע" }
    }

    static func normalizedAreaName(_ area: String) -> String {
        area
            .replacingOccurrences(of: " District", with: "")
            .replacingOccurrences(of: " Municipality", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static let coordinates: [String: CLLocationCoordinate2D] = [
        "תל אביב": CLLocationCoordinate2D(latitude: 32.0853, longitude: 34.7818),
        "תל אביב-יפו": CLLocationCoordinate2D(latitude: 32.0853, longitude: 34.7818),
        "Tel Aviv": CLLocationCoordinate2D(latitude: 32.0853, longitude: 34.7818),
        "Tel Aviv-Yafo": CLLocationCoordinate2D(latitude: 32.0853, longitude: 34.7818),
        "ירושלים": CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137),
        "Jerusalem": CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137),
        "חיפה": CLLocationCoordinate2D(latitude: 32.7940, longitude: 34.9896),
        "Haifa": CLLocationCoordinate2D(latitude: 32.7940, longitude: 34.9896),
        "באר שבע": CLLocationCoordinate2D(latitude: 31.2529, longitude: 34.7915),
        "אשדוד": CLLocationCoordinate2D(latitude: 31.8014, longitude: 34.6435),
        "אשקלון": CLLocationCoordinate2D(latitude: 31.6688, longitude: 34.5743),
        "נתניה": CLLocationCoordinate2D(latitude: 32.3215, longitude: 34.8532),
        "ראשון לציון": CLLocationCoordinate2D(latitude: 31.9730, longitude: 34.7925),
        "פתח תקווה": CLLocationCoordinate2D(latitude: 32.0840, longitude: 34.8878),
        "רמת גן": CLLocationCoordinate2D(latitude: 32.0684, longitude: 34.8248),
        "בני ברק": CLLocationCoordinate2D(latitude: 32.0807, longitude: 34.8338),
        "חולון": CLLocationCoordinate2D(latitude: 32.0158, longitude: 34.7874),
        "בת ים": CLLocationCoordinate2D(latitude: 32.0132, longitude: 34.7480),
        "הרצליה": CLLocationCoordinate2D(latitude: 32.1663, longitude: 34.8433),
        "כפר סבא": CLLocationCoordinate2D(latitude: 32.1782, longitude: 34.9076),
        "רעננה": CLLocationCoordinate2D(latitude: 32.1848, longitude: 34.8713),
        "חדרה": CLLocationCoordinate2D(latitude: 32.4340, longitude: 34.9196),
        "מודיעין": CLLocationCoordinate2D(latitude: 31.8980, longitude: 35.0104),
        "מודיעין-מכבים-רעות": CLLocationCoordinate2D(latitude: 31.8980, longitude: 35.0104),
        "בית שמש": CLLocationCoordinate2D(latitude: 31.7470, longitude: 34.9881),
        "נצרת": CLLocationCoordinate2D(latitude: 32.6996, longitude: 35.3035),
        "טבריה": CLLocationCoordinate2D(latitude: 32.7940, longitude: 35.5308),
        "עפולה": CLLocationCoordinate2D(latitude: 32.6091, longitude: 35.2890),
        "נהריה": CLLocationCoordinate2D(latitude: 33.0085, longitude: 35.0981),
        "עכו": CLLocationCoordinate2D(latitude: 32.9236, longitude: 35.0708),
        "קריית שמונה": CLLocationCoordinate2D(latitude: 33.2073, longitude: 35.5708),
        "דימונה": CLLocationCoordinate2D(latitude: 31.0708, longitude: 35.0327),
        "ערד": CLLocationCoordinate2D(latitude: 31.2588, longitude: 35.2137),
        "אילת": CLLocationCoordinate2D(latitude: 29.5577, longitude: 34.9519),
        "קופנגן": CLLocationCoordinate2D(latitude: 9.7319, longitude: 100.0136),
        "Ko Pha-Ngan": CLLocationCoordinate2D(latitude: 9.7319, longitude: 100.0136),
        "Ko Pha-Ngan District": CLLocationCoordinate2D(latitude: 9.7319, longitude: 100.0136),
        "Bangkok": CLLocationCoordinate2D(latitude: 13.7563, longitude: 100.5018),
        "בנגקוק": CLLocationCoordinate2D(latitude: 13.7563, longitude: 100.5018),
        "London": CLLocationCoordinate2D(latitude: 51.5074, longitude: -0.1278),
        "לונדון": CLLocationCoordinate2D(latitude: 51.5074, longitude: -0.1278),
        "New York": CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060),
        "ניו יורק": CLLocationCoordinate2D(latitude: 40.7128, longitude: -74.0060),
        "Berlin": CLLocationCoordinate2D(latitude: 52.5200, longitude: 13.4050),
        "ברלין": CLLocationCoordinate2D(latitude: 52.5200, longitude: 13.4050),
        "Paris": CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
        "פריז": CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
        "Amsterdam": CLLocationCoordinate2D(latitude: 52.3676, longitude: 4.9041),
        "אמסטרדם": CLLocationCoordinate2D(latitude: 52.3676, longitude: 4.9041),
        "Los Angeles": CLLocationCoordinate2D(latitude: 34.0522, longitude: -118.2437),
        "לוס אנג'לס": CLLocationCoordinate2D(latitude: 34.0522, longitude: -118.2437),
        "Miami": CLLocationCoordinate2D(latitude: 25.7617, longitude: -80.1918),
        "מיאמי": CLLocationCoordinate2D(latitude: 25.7617, longitude: -80.1918)
    ]
}
