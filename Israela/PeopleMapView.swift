import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import MapKit
import SwiftUI

struct PeopleMapView: View {

    var showsBuiltInHeader: Bool = true

    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var locationManager: AppLocationManager
    @State private var rawAreaCounts: [AreaCount] = []
    @State private var areaCounts: [AreaCount] = []
    @State private var isLoading = false
    @State private var errorMessage = ""
    @State private var listener: ListenerRegistration?
    @State private var mapRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137),
        span: MKCoordinateSpan(latitudeDelta: 6.5, longitudeDelta: 6.5)
    )
    @State private var lastMapCenterUpdateAt: Date = .distantPast
    @State private var snapshotDebounceTask: Task<Void, Never>?

    private var stableMapStatsText: String {
        PeopleMapClustering.stableStatsText(for: rawAreaCounts)
    }

    private var currentUserAreaLabel: String? {
        let area = locationManager.generalArea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard accountService.canEnterApplication,
              !area.isEmpty,
              area != "לא ידוע" else {
            return nil
        }
        return area
    }

    var body: some View {
        ZStack {
            Map(coordinateRegion: $mapRegion, annotationItems: areaCounts) { areaCount in
                MapAnnotation(coordinate: areaCount.coordinate) {
                    mapMarker(for: areaCount)
                        .accessibilityLabel("\(areaCount.area), \(areaCount.peopleText)")
                }
            }

            if isLoading {
                ProgressView("טוען נתונים")
                    .padding()
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if !showsBuiltInHeader {
                mapStatsOverlay
            }
        }
        .safeAreaInset(edge: .top) {
            if showsBuiltInHeader {
                headerView
            }
        }
        .navigationTitle("מפה")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    centerMapOnCurrentUser(force: true)
                    locationManager.publishPublicPresenceNow(force: true)
                    startListeningToAreaCounts()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("רענן מפה")
            }
        }
        .task {
            centerMapOnCurrentUser(force: true)
            locationManager.publishPublicPresenceNow(force: true)
            startListeningToAreaCounts()
        }
        .onChange(of: mapRegion.center.latitude) { _ in
            refreshClusteredCounts()
        }
        .onChange(of: mapRegion.center.longitude) { _ in
            refreshClusteredCounts()
        }
        .onChange(of: mapRegion.span.latitudeDelta) { _ in
            refreshClusteredCounts()
        }
        .onChange(of: mapRegion.span.longitudeDelta) { _ in
            refreshClusteredCounts()
        }
        .onDisappear {
            listener?.remove()
            listener = nil
            snapshotDebounceTask?.cancel()
        }
    }

    private func mapCityFontSize(for name: String) -> CGFloat {
        switch name.count {
        case ...4: return 20
        case ...8: return 18
        case ...12: return 16
        default: return 14
        }
    }

    @ViewBuilder
    private func mapMarker(for areaCount: AreaCount) -> some View {
        switch areaCount.displayMode {
        case .city:
            VStack(spacing: 7) {
                Text(areaCount.area)
                    .font(.system(size: areaCount.areaLabelFontSize, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.thinMaterial)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)

                countCircle(for: areaCount, showsCountryName: false)

                Text(areaCount.peopleText)
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.thinMaterial)
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            }

        case .cityMerged, .continent:
            countCircle(for: areaCount, showsCountryName: false)

        case .country:
            countCircle(for: areaCount, showsCountryName: true)
        }
    }

    private func countCircle(for areaCount: AreaCount, showsCountryName: Bool) -> some View {
        ZStack {
            Circle()
                .fill(AppBrand.deepBlue.gradient)
                .frame(width: areaCount.markerSize, height: areaCount.markerSize)
                .overlay(
                    Circle()
                        .stroke(Color.white, lineWidth: 4)
                )
                .shadow(color: .black.opacity(0.24), radius: 10, y: 5)

            if showsCountryName {
                VStack(spacing: 2) {
                    Text(areaCount.area)
                        .font(.system(size: areaCount.countryLabelFontSize, weight: .bold))
                        .minimumScaleFactor(0.55)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)

                    Text("\(areaCount.count)")
                        .font(.system(size: areaCount.numberFontSize, weight: .heavy, design: .rounded))
                        .minimumScaleFactor(0.55)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                }
                .frame(width: areaCount.markerSize - 16, height: areaCount.markerSize - 16)
            } else {
                Text("\(areaCount.count)")
                    .font(.system(size: areaCount.numberFontSize, weight: .heavy, design: .rounded))
                    .minimumScaleFactor(0.55)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .frame(width: areaCount.markerSize - 14, height: areaCount.markerSize - 14)
            }
        }
    }

    private var mapStatsOverlay: some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: "location.fill")
                    .foregroundStyle(AppBrand.deepBlue)

                VStack(alignment: .leading, spacing: 3) {
                    if !rawAreaCounts.isEmpty {
                        Text(stableMapStatsText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppBrand.navy)
                    } else {
                        Text("טוען נוכחות...")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppBrand.navy.opacity(0.72))
                    }

                    if let currentUserAreaLabel {
                        Text(currentUserAreaLabel)
                            .font(.system(size: mapCityFontSize(for: currentUserAreaLabel), weight: .bold))
                            .foregroundStyle(AppBrand.deepBlue)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.top, 8)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var headerView: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe.europe.africa.fill")
                .foregroundStyle(AppBrand.deepBlue)

            VStack(alignment: .leading, spacing: 2) {
                Text("מפת נוכחות")
                    .font(.headline)
                    .foregroundStyle(AppBrand.navy)

                if !rawAreaCounts.isEmpty {
                    Text(stableMapStatsText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let currentUserAreaLabel {
                    Text("את/ה נספר/ת באזור \(currentUserAreaLabel)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                }

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(AppBrand.danger)
                }
            }

            Spacer()
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .overlay(
            Rectangle()
                .fill(AppBrand.softBorder)
                .frame(height: 1),
            alignment: .bottom
        )
    }

    private func startListeningToAreaCounts() {
        isLoading = true
        errorMessage = ""
        listener?.remove()

        guard FirebaseApp.app() != nil else {
            let fallback = AreaCount.localFallbackWithTestUsers()
            rawAreaCounts = fallback
            areaCounts = fallback
            errorMessage = "אין חיבור לשרת, מוצג מידע מקומי בלבד"
            isLoading = false
            return
        }

        listener = Firestore.firestore()
            .collection("publicPresence")
            .addSnapshotListener { snapshot, error in
                snapshotDebounceTask?.cancel()
                snapshotDebounceTask = Task {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled else { return }

                    let payload = recordsIncludingLocalUser(
                        from: (snapshot?.documents ?? []).map {
                            PeopleMapUserRecord(id: $0.documentID, data: $0.data())
                        }
                    )
                    let aggregated = PeopleMapAggregator.aggregate(documents: payload)

                    await MainActor.run {
                        isLoading = false

                        if let error {
                            areaCounts = []
                            errorMessage = FirestoreErrorMessages.friendly(error)
                            return
                        }

                        areaCounts = aggregated
                        rawAreaCounts = aggregated
                        refreshClusteredCounts()
                        if aggregated.isEmpty {
                            errorMessage = "אין עדיין משתמשים עם מיקום כללי"
                        } else {
                            errorMessage = ""
                        }

                        centerMapOnCurrentUser(force: false)
                    }
                }
            }
    }

    private func recordsIncludingLocalUser(from documents: [PeopleMapUserRecord]) -> [PeopleMapUserRecord] {
        guard accountService.canEnterApplication,
              let userId = Auth.auth().currentUser?.uid else {
            return documents
        }

        if documents.contains(where: { $0.id == userId }) {
            return documents
        }

        let area = locationManager.generalArea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !area.isEmpty, area != "לא ידוע" else {
            return documents
        }

        var data: [String: Any] = [
            "lastKnownArea": area,
            "locationGroupKey": locationManager.locationGroupKey
        ]

        if let coordinate = locationManager.preferredMapCenter {
            data["lastAreaLatitude"] = coordinate.latitude
            data["lastAreaLongitude"] = coordinate.longitude
        }

        return documents + [PeopleMapUserRecord(id: userId, data: data)]
    }

    private func refreshClusteredCounts() {
        areaCounts = PeopleMapClustering.cluster(rawAreaCounts, span: mapRegion.span)
    }

    private func centerMapOnCurrentUser(force: Bool) {
        guard let coordinate = locationManager.preferredMapCenter else { return }
        let recentlyUpdated = Date().timeIntervalSince(lastMapCenterUpdateAt) < 30
        guard force || !recentlyUpdated else { return }
        lastMapCenterUpdateAt = Date()
        mapRegion = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.7, longitudeDelta: 0.7)
        )
    }
}

private struct PeopleMapUserRecord {
    let id: String
    let data: [String: Any]

    init(id: String, data: [String: Any]) {
        self.id = id
        self.data = data
    }
}

private enum PeopleMapAggregator {
    static func aggregate(documents: [PeopleMapUserRecord]) -> [AreaCount] {
        var countsByArea: [String: Int] = [:]

        documents.forEach { document in
            if document.id.hasPrefix("operator-") {
                return
            }

            guard let area = AreaResolver.displayArea(from: document.data) else {
                return
            }

            countsByArea[area, default: 0] += 1
        }

        let defaultCoordinate = CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137)

        return countsByArea
            .map { area, count in
                AreaCount(
                    area: area,
                    count: count,
                    coordinate: AreaCoordinateLookup.cityCenter(for: area) ?? defaultCoordinate
                )
            }
            .sorted { $0.count > $1.count }
    }
}

private enum MapMarkerDisplayMode {
    case city
    case cityMerged
    case country
    case continent
}

private struct AreaCount: Identifiable {
    let area: String
    let count: Int
    let coordinate: CLLocationCoordinate2D
    var displayMode: MapMarkerDisplayMode = .city

    var markerSize: CGFloat {
        switch displayMode {
        case .country:
            return min(128, 78 + CGFloat(count) * 6)
        case .continent:
            return min(118, 68 + CGFloat(count) * 7)
        default:
            return min(106, 58 + CGFloat(count) * 8)
        }
    }

    var numberFontSize: CGFloat {
        switch displayMode {
        case .country:
            return min(40, 24 + CGFloat(count) * 2.5)
        default:
            return min(46, 28 + CGFloat(count) * 3)
        }
    }

    var id: String {
        switch displayMode {
        case .cityMerged:
            return String(format: "cluster-%.4f-%.4f-%d", coordinate.latitude, coordinate.longitude, count)
        case .country, .continent:
            return "\(displayMode)-\(area)-\(count)"
        case .city:
            return area
        }
    }

    var peopleText: String {
        count == 1 ? "אדם 1" : "\(count) אנשים"
    }

    var countryLabelFontSize: CGFloat {
        let length = area.count
        switch length {
        case ...6:
            return 13
        case ...10:
            return 11
        case ...14:
            return 10
        default:
            return 9
        }
    }

    var areaLabelFontSize: CGFloat {
        let length = area.count
        switch length {
        case ...4:
            return 17
        case ...8:
            return 15
        case ...12:
            return 13
        default:
            return 12
        }
    }

    static func localFallbackWithTestUsers() -> [AreaCount] {
        let defaultCoordinate = CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137)
        var fallback: [AreaCount] = [
            AreaCount(
                area: "תל אביב",
                count: 14,
                coordinate: CoordinateLookup.coordinate(for: "תל אביב") ?? defaultCoordinate
            ),
            AreaCount(
                area: "ירושלים",
                count: 9,
                coordinate: CoordinateLookup.coordinate(for: "ירושלים") ?? defaultCoordinate
            ),
            AreaCount(
                area: "חיפה",
                count: 6,
                coordinate: CoordinateLookup.coordinate(for: "חיפה") ?? defaultCoordinate
            )
        ]

        if let savedArea = UserDefaults.standard.string(forKey: "lastKnownArea"),
           !savedArea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           savedArea != "לא ידוע",
           let coordinate = CoordinateLookup.coordinate(for: savedArea),
           !fallback.contains(where: { $0.area == savedArea }) {
            fallback.append(
                AreaCount(
                    area: savedArea,
                    count: 1,
                    coordinate: coordinate
                )
            )
        }

        return fallback.sorted { $0.count > $1.count }
    }
}

private enum CoordinateLookup {
    static func coordinate(for area: String) -> CLLocationCoordinate2D? {
        AreaCoordinateLookup.coordinate(for: area)
    }
}

private enum AreaResolver {
    static func displayArea(from data: [String: Any]) -> String? {
        let candidates = [
            data["lastKnownArea"] as? String,
            data["pushArea"] as? String
        ]

        return candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && $0 != "לא ידוע" }
    }

    static func coordinate(from data: [String: Any], area: String?) -> CLLocationCoordinate2D? {
        AreaCoordinateLookup.coordinate(from: data, area: area)
    }
}

private enum PeopleMapClustering {
    static func stableStatsText(for areas: [AreaCount]) -> String {
        let total = areas.reduce(0) { $0 + $1.count }
        let cityCount = areas.count
        guard total > 0 else { return "טוען נוכחות..." }

        let countryGroups = Dictionary(grouping: areas) {
            countryName(for: $0.area, coordinate: $0.coordinate)
        }
        let countryParts = countryGroups
            .map { (country: $0.key, count: $0.value.reduce(0) { $0 + $1.count }) }
            .sorted { $0.count > $1.count }

        if countryParts.count == 1, let only = countryParts.first {
            return "\(only.count) ישראלים ב\(only.country) · \(cityCount) ערים"
        }

        let breakdown = countryParts.map { "\($0.count) ב\($0.country)" }.joined(separator: ", ")
        return "\(total) ישראלים (\(breakdown)) · \(cityCount) ערים"
    }

    static func cluster(_ areas: [AreaCount], span: MKCoordinateSpan) -> [AreaCount] {
        guard !areas.isEmpty else { return [] }

        var clusters = areas
        let threshold = max(0.05, span.latitudeDelta * 0.10)
        var didMerge = true

        while didMerge {
            didMerge = false
            var next: [AreaCount] = []
            var consumed = Set<String>()

            for index in clusters.indices {
                let left = clusters[index]
                if consumed.contains(left.id) { continue }

                var merged = left
                for inner in (index + 1)..<clusters.count {
                    let right = clusters[inner]
                    if consumed.contains(right.id) { continue }

                    let separation = coordinateDistance(merged.coordinate, right.coordinate)
                    let overlapLimit = threshold
                        + markerRadiusDegrees(merged, span: span)
                        + markerRadiusDegrees(right, span: span)
                    guard separation <= overlapLimit else { continue }

                    merged = merge(merged, with: right)
                    consumed.insert(right.id)
                    didMerge = true
                }

                next.append(merged)
            }

            clusters = next
        }

        if span.latitudeDelta > 35 {
            return continentClusters(from: clusters)
        }

        if span.latitudeDelta > 12 {
            return countryClusters(from: clusters)
        }

        return clusters.sorted { $0.count > $1.count }
    }

    private static func markerRadiusDegrees(_ area: AreaCount, span: MKCoordinateSpan) -> Double {
        (Double(area.markerSize) / 390.0) * span.latitudeDelta * 0.45
    }

    private static func coordinateDistance(_ lhs: CLLocationCoordinate2D, _ rhs: CLLocationCoordinate2D) -> Double {
        let deltaLat = lhs.latitude - rhs.latitude
        let deltaLon = lhs.longitude - rhs.longitude
        return sqrt((deltaLat * deltaLat) + (deltaLon * deltaLon))
    }

    private static func merge(
        _ left: AreaCount,
        with right: AreaCount,
        preferredLabel: String? = nil,
        displayMode: MapMarkerDisplayMode? = nil
    ) -> AreaCount {
        let total = left.count + right.count
        let leftWeight = Double(left.count) / Double(total)
        let rightWeight = Double(right.count) / Double(total)

        let mergedCoordinate = CLLocationCoordinate2D(
            latitude: left.coordinate.latitude * leftWeight + right.coordinate.latitude * rightWeight,
            longitude: left.coordinate.longitude * leftWeight + right.coordinate.longitude * rightWeight
        )

        let mergedLabel: String
        if let preferredLabel, !preferredLabel.isEmpty {
            mergedLabel = preferredLabel
        } else if left.area == right.area {
            mergedLabel = left.area
        } else if left.count >= right.count {
            mergedLabel = left.area
        } else {
            mergedLabel = right.area
        }

        let mergedDisplayMode: MapMarkerDisplayMode
        if let displayMode {
            mergedDisplayMode = displayMode
        } else if preferredLabel != nil {
            mergedDisplayMode = left.displayMode == .continent || right.displayMode == .continent ? .continent : .country
        } else if left.area != right.area || left.displayMode == .cityMerged || right.displayMode == .cityMerged {
            mergedDisplayMode = .cityMerged
        } else {
            mergedDisplayMode = .city
        }

        return AreaCount(
            area: mergedLabel,
            count: total,
            coordinate: mergedCoordinate,
            displayMode: mergedDisplayMode
        )
    }

    private static func countryClusters(from areas: [AreaCount]) -> [AreaCount] {
        let grouped = Dictionary(grouping: areas) {
            countryName(for: $0.area, coordinate: $0.coordinate)
        }
        return grouped.map { country, members in
            let merged = members.dropFirst().reduce(members[0]) { partial, member in
                merge(partial, with: member, preferredLabel: country, displayMode: .country)
            }
            guard members.count == 1 else { return merged }

            let only = members[0]
            return AreaCount(
                area: country,
                count: only.count,
                coordinate: only.coordinate,
                displayMode: .country
            )
        }
        .sorted { $0.count > $1.count }
    }

    private static func continentClusters(from areas: [AreaCount]) -> [AreaCount] {
        let grouped = Dictionary(grouping: areas) {
            continentName(for: $0.coordinate)
        }
        return grouped.map { continent, members in
            let merged = members.dropFirst().reduce(members[0]) { partial, member in
                merge(partial, with: member, preferredLabel: continent, displayMode: .continent)
            }
            guard members.count == 1 else { return merged }

            let only = members[0]
            return AreaCount(
                area: continent,
                count: only.count,
                coordinate: only.coordinate,
                displayMode: .continent
            )
        }
        .sorted { $0.count > $1.count }
    }

    private static func countryName(for areaName: String, coordinate: CLLocationCoordinate2D) -> String {
        let israeliCities: Set<String> = [
            "תל אביב", "תל אביב-יפו", "ירושלים", "חיפה", "באר שבע", "אשדוד", "אשקלון",
            "נתניה", "ראשון לציון", "פתח תקווה", "רמת גן", "בני ברק", "חולון", "בת ים",
            "הרצליה", "כפר סבא", "רעננה", "חדרה", "מודיעין", "מודיעין-מכבים-רעות",
            "בית שמש", "נצרת", "טבריה", "עפולה", "נהריה", "עכו", "קריית שמונה", "דימונה", "ערד", "אילת"
        ]

        if israeliCities.contains(areaName) || areaName == "ישראל" {
            return "ישראל"
        }

        if coordinate.latitude > 35 && coordinate.longitude > -25 && coordinate.longitude < 40 {
            return "אירופה"
        }

        if coordinate.longitude < -30 {
            return "אמריקה"
        }

        if coordinate.longitude > 95 {
            return "אסיה"
        }

        return areaName
    }

    private static func continentName(for coordinate: CLLocationCoordinate2D) -> String {
        let lat = coordinate.latitude
        let lon = coordinate.longitude

        if lat > 15 && lon > -30 && lon < 60 {
            return "אירופה / המזרח התיכון"
        }
        if lat < 15 && lon > -25 && lon < 55 {
            return "אפריקה"
        }
        if lon < -30 {
            return "אמריקה"
        }
        if lon > 95 {
            return "אסיה / אוקיאניה"
        }
        return "עולם"
    }
}

#Preview {
    NavigationStack {
        PeopleMapView()
            .environmentObject(UserAccountService.shared)
            .environmentObject(AppLocationManager())
    }
}
