import FirebaseCore
import FirebaseFirestore
import MapKit
import SwiftUI

struct PeopleMapView: View {

    @EnvironmentObject private var locationManager: AppLocationManager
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

    private var totalUsers: Int {
        areaCounts.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        ZStack {
            Map(coordinateRegion: $mapRegion, annotationItems: areaCounts) { areaCount in
                MapAnnotation(coordinate: areaCount.coordinate) {
                    VStack(spacing: 7) {
                        Text(areaCount.area)
                            .font(.caption)
                            .fontWeight(.bold)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.thinMaterial)
                            .clipShape(Capsule())
                            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)

                        ZStack {
                            Circle()
                                .fill(AppBrand.deepBlue.gradient)
                                .frame(width: areaCount.markerSize, height: areaCount.markerSize)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: 4)
                                )
                                .shadow(color: .black.opacity(0.24), radius: 10, y: 5)

                            Text("\(areaCount.count)")
                                .font(.system(size: areaCount.numberFontSize, weight: .heavy, design: .rounded))
                                .minimumScaleFactor(0.55)
                                .lineLimit(1)
                                .foregroundStyle(.white)
                                .frame(width: areaCount.markerSize - 14, height: areaCount.markerSize - 14)
                        }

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
                    .accessibilityLabel("\(areaCount.area), \(areaCount.peopleText)")
                }
            }

            if isLoading {
                ProgressView("טוען נתונים")
                    .padding()
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .safeAreaInset(edge: .top) {
            headerView
        }
        .navigationTitle("מפה")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    centerMapOnCurrentUser(force: true)
                    startListeningToAreaCounts()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("רענן מפה")
            }
        }
        .task {
            centerMapOnCurrentUser(force: true)
            startListeningToAreaCounts()
        }
        .onDisappear {
            listener?.remove()
            listener = nil
            snapshotDebounceTask?.cancel()
        }
    }

    private var headerView: some View {
        HStack(spacing: 10) {
            Image(systemName: "globe.europe.africa.fill")
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 2) {
                Text("מפת נוכחות")
                    .font(.headline)

                if totalUsers > 0 {
                    Text("סה\"כ \(totalUsers) משתמשים ב-\(areaCounts.count) ערים")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Spacer()
        }
        .padding(12)
        .background(.ultraThinMaterial)
    }

    private func startListeningToAreaCounts() {
        isLoading = true
        errorMessage = ""
        listener?.remove()

        guard FirebaseApp.app() != nil else {
            areaCounts = AreaCount.localFallbackWithTestUsers()
            errorMessage = "Firebase לא מחובר, מוצג מידע מקומי בלבד"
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

                    let payload = (snapshot?.documents ?? []).map {
                        PeopleMapUserRecord(id: $0.documentID, data: $0.data())
                    }
                    let aggregated = PeopleMapAggregator.aggregate(documents: payload)

                    await MainActor.run {
                        isLoading = false

                        if let error {
                            areaCounts = []
                            errorMessage = FirestoreErrorMessages.friendly(error)
                            return
                        }

                        areaCounts = aggregated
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
        var knownAreaByCoordinate: [String: String] = [:]
        documents.forEach { document in
            let data = document.data
            guard let area = AreaResolver.displayArea(from: data),
                  let coordinate = AreaResolver.coordinate(from: data, area: area) else {
                return
            }

            knownAreaByCoordinate[AreaResolver.coordinateKey(for: coordinate), default: area] = area
        }

        var groupedAreas: [String: [CLLocationCoordinate2D]] = [:]

        documents.forEach { document in
            if document.id.hasPrefix("operator-") {
                return
            }

            let data = document.data
            let displayArea = AreaResolver.displayArea(from: data)
            let coordinate = AreaResolver.coordinate(from: data, area: displayArea)

            guard let coordinate else { return }

            let area = displayArea ??
            knownAreaByCoordinate[AreaResolver.coordinateKey(for: coordinate)] ??
            AreaResolver.coordinateAreaName(for: coordinate)

            groupedAreas[area, default: []].append(coordinate)
        }

        return groupedAreas
            .map { area, coordinates in
                AreaCount(
                    area: area,
                    count: coordinates.count,
                    coordinate: CoordinateLookup.average(coordinates)
                )
            }
            .sorted { $0.count > $1.count }
    }
}

private struct AreaCount: Identifiable {
    let area: String
    let count: Int
    let coordinate: CLLocationCoordinate2D

    var markerSize: CGFloat {
        min(106, 58 + CGFloat(count) * 8)
    }

    var numberFontSize: CGFloat {
        min(46, 28 + CGFloat(count) * 3)
    }

    var id: String {
        area
    }

    var peopleText: String {
        count == 1 ? "אדם 1" : "\(count) אנשים"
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

    static func average(_ coordinates: [CLLocationCoordinate2D]) -> CLLocationCoordinate2D {
        guard !coordinates.isEmpty else {
            return CLLocationCoordinate2D(latitude: 31.7683, longitude: 35.2137)
        }

        let latitude = coordinates.map(\.latitude).reduce(0, +) / Double(coordinates.count)
        let longitude = coordinates.map(\.longitude).reduce(0, +) / Double(coordinates.count)

        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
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
        if let latitude = data["lastAreaLatitude"] as? Double,
           let longitude = data["lastAreaLongitude"] as? Double {
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }

        if let area {
            return CoordinateLookup.coordinate(for: area)
        }

        return nil
    }

    static func coordinateKey(for coordinate: CLLocationCoordinate2D) -> String {
        "\(coordinate.latitude.rounded(toPlaces: 2)),\(coordinate.longitude.rounded(toPlaces: 2))"
    }

    static func coordinateAreaName(for coordinate: CLLocationCoordinate2D) -> String {
        "אזור \(coordinate.latitude.rounded(toPlaces: 2)), \(coordinate.longitude.rounded(toPlaces: 2))"
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let divisor = pow(10.0, Double(places))
        return (self * divisor).rounded() / divisor
    }
}

#Preview {
    NavigationStack {
        PeopleMapView()
    }
}
