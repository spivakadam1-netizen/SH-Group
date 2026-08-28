import AVFoundation
import AVKit
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseStorage
import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum SOSSituationQuickTag: String, CaseIterable, Identifiable, Hashable {
    case violence = "אלימות"
    case threats = "איומים"
    case antisemitism = "אנטישמיות"
    case discomfort = "תחושת אי נוחות"

    var id: String { rawValue }

    static func fromStored(_ values: [String]) -> Set<SOSSituationQuickTag> {
        Set(values.compactMap(SOSSituationQuickTag.init(rawValue:)))
    }
}

enum SOSSituationSync {
    static let maxTextLength = 500
    static let maxVideoDuration: TimeInterval = 30

    @MainActor
    @discardableResult
    static func saveText(alertId: String, text: String) async -> Bool {
        guard FirebaseApp.app() != nil, !isLocalAlert(alertId) else { return false }

        let trimmed = String(text.prefix(maxTextLength))
        do {
            try await Firestore.firestore()
                .collection("sosAlerts")
                .document(alertId)
                .setData([
                    "situationText": trimmed,
                    "situationTextUpdatedAt": Timestamp(date: Date())
                ], merge: true)
            return true
        } catch {
            return false
        }
    }

    @MainActor
    @discardableResult
    static func saveQuickTags(alertId: String, tags: [String]) async -> Bool {
        guard FirebaseApp.app() != nil, !isLocalAlert(alertId) else { return false }

        let allowed = Set(SOSSituationQuickTag.allCases.map(\.rawValue))
        let sanitized = tags.filter { allowed.contains($0) }

        do {
            try await Firestore.firestore()
                .collection("sosAlerts")
                .document(alertId)
                .setData([
                    "situationQuickTags": sanitized,
                    "situationQuickTagsUpdatedAt": Timestamp(date: Date())
                ], merge: true)
            return true
        } catch {
            return false
        }
    }

    @MainActor
    static func uploadVideo(alertId: String, localURL: URL) async throws -> URL {
        guard FirebaseApp.app() != nil, !isLocalAlert(alertId) else {
            throw SOSSituationError.offline
        }

        guard Auth.auth().currentUser != nil else {
            throw SOSSituationError.notAuthenticated
        }

        let stableURL = try copyVideoToTemporaryStorage(from: localURL)
        defer {
            try? FileManager.default.removeItem(at: stableURL)
        }

        let fileExtension = stableURL.pathExtension.lowercased()
        let storageFileName = fileExtension.isEmpty ? "situation.mp4" : "situation.\(fileExtension)"
        let storageRef = Storage.storage()
            .reference()
            .child("sosVideos/\(alertId)/\(storageFileName)")

        let metadata = StorageMetadata()
        metadata.contentType = videoContentType(for: stableURL)

        do {
            try await putFile(storageRef, from: stableURL, metadata: metadata)
        } catch {
            let nsError = error as NSError
            if nsError.domain == StorageErrorDomain,
               StorageErrorCode(rawValue: nsError.code) == .unauthorized {
                throw SOSSituationError.uploadForbidden
            }
            throw error
        }

        let downloadURL = try await downloadURL(for: storageRef)

        try await Firestore.firestore()
            .collection("sosAlerts")
            .document(alertId)
            .setData([
                "situationVideoURL": downloadURL.absoluteString,
                "situationVideoUpdatedAt": Timestamp(date: Date())
            ], merge: true)

        return downloadURL
    }

    private static func videoContentType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mov":
            return "video/quicktime"
        case "m4v":
            return "video/x-m4v"
        default:
            return "video/mp4"
        }
    }

    static func copyVideoToTemporaryStorage(from sourceURL: URL) throws -> URL {
        let didStartAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("sos-video-\(UUID().uuidString).\(sourceURL.pathExtension.isEmpty ? "mov" : sourceURL.pathExtension)")

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }

        try FileManager.default.copyItem(at: sourceURL, to: destination)
        return destination
    }

    private static func isLocalAlert(_ alertId: String) -> Bool {
        alertId.hasPrefix("local-")
    }

    private static func putFile(
        _ reference: StorageReference,
        from url: URL,
        metadata: StorageMetadata
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            reference.putFile(from: url, metadata: metadata) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private static func downloadURL(for reference: StorageReference) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            reference.downloadURL { url, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: SOSSituationError.missingDownloadURL)
                }
            }
        }
    }
}

enum SOSVideoThumbnail {
    @MainActor
    static func generate(from url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 400, height: 400)

        let time = CMTime(seconds: 0.4, preferredTimescale: 600)
        return await withCheckedContinuation { continuation in
            generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, image, _, _, _ in
                if let image {
                    continuation.resume(returning: UIImage(cgImage: image))
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

/// TextEditor שסוגר את המקלדת בלחיצה על Enter / סיום.
struct SOSDismissableTextEditor: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.font = .preferredFont(forTextStyle: .subheadline)
        textView.textColor = .black
        textView.backgroundColor = .clear
        textView.returnKeyType = .done
        textView.textAlignment = .right
        textView.semanticContentAttribute = .forceRightToLeft
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 4, bottom: 8, right: 4)
        textView.tintColor = UIColor(AppBrand.deepBlue)
        textView.text = text
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        @Binding var text: String

        init(text: Binding<String>) {
            _text = text
        }

        func textViewDidChange(_ textView: UITextView) {
            text = textView.text
        }

        func textView(
            _ textView: UITextView,
            shouldChangeTextIn range: NSRange,
            replacementText replacement: String
        ) -> Bool {
            if replacement == "\n" {
                textView.resignFirstResponder()
                return false
            }
            return true
        }
    }
}

enum SOSSituationError: LocalizedError {
    case offline
    case missingDownloadURL
    case videoCopyFailed
    case notAuthenticated
    case uploadForbidden

    var errorDescription: String? {
        switch self {
        case .offline:
            return "אין חיבור לשרת — הסרטון לא נשמר."
        case .missingDownloadURL:
            return "לא ניתן לקבל קישור לסרטון."
        case .videoCopyFailed:
            return "לא ניתן לשמור את הסרטון. נסה/י שוב."
        case .notAuthenticated:
            return "יש להתחבר מחדש לפני העלאת סרטון."
        case .uploadForbidden:
            return "אין הרשאה להעלות סרטון. ודא/י ש-SOS פעיל, ושכללי Firebase Storage נפרסו בשרת."
        }
    }
}

struct SOSVideoRecorderPicker: UIViewControllerRepresentable {
    let onVideoRecorded: (URL) -> Void

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.videoMaximumDuration = SOSSituationSync.maxVideoDuration
        picker.videoQuality = .typeMedium
        picker.mediaTypes = [UTType.movie.identifier]

        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
            picker.cameraCaptureMode = .video
        } else {
            picker.sourceType = .photoLibrary
        }

        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onVideoRecorded: onVideoRecorded, dismiss: dismiss)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onVideoRecorded: (URL) -> Void
        let dismiss: DismissAction

        init(onVideoRecorded: @escaping (URL) -> Void, dismiss: DismissAction) {
            self.onVideoRecorded = onVideoRecorded
            self.dismiss = dismiss
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard let mediaURL = info[.mediaURL] as? URL else {
                dismiss()
                return
            }

            let stableURL: URL?
            do {
                stableURL = try SOSSituationSync.copyVideoToTemporaryStorage(from: mediaURL)
            } catch {
                stableURL = nil
            }

            dismiss()

            guard let stableURL else { return }

            Task { @MainActor in
                onVideoRecorded(stableURL)
            }
        }
    }
}

struct SOSVideoPlayerSheet: View {
    let videoURL: URL

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            Group {
                if let player {
                    VideoPlayer(player: player)
                } else {
                    ProgressView("טוען סרטון...")
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("סרטון מהמקום")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                player = AVPlayer(url: videoURL)
            }
            .onDisappear {
                player?.pause()
                player = nil
            }
        }
    }
}

struct SOSSituationEditorPanel: View {
    let alertId: String
    @Binding var situationText: String
    @Binding var situationQuickTags: [String]
    @Binding var situationVideoURL: URL?
    var initialVideoURL: URL?

    @State private var isUploadingVideo = false
    @State private var videoErrorMessage = ""
    @State private var showVideoRecorder = false
    @State private var showVideoPlayer = false
    @State private var saveTextTask: Task<Void, Never>?
    @State private var isTextSynced = false
    @State private var isSavingText = false
    @State private var areTagsSynced = false
    @State private var isSavingTags = false
    @State private var selectedQuickTags: Set<SOSSituationQuickTag> = []
    @State private var isVideoSynced = false
    @State private var pendingLocalVideoURL: URL?
    @State private var videoThumbnail: UIImage?
    @FocusState private var isTextFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            textSection
            videoSection
        }
        .environment(\.layoutDirection, .rightToLeft)
        .padding(14)
        .background(AppBrand.ice.opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppBrand.softBorder, lineWidth: 1)
        )
        .onAppear {
            if situationVideoURL == nil, let initialVideoURL {
                situationVideoURL = initialVideoURL
            }
            selectedQuickTags = SOSSituationQuickTag.fromStored(situationQuickTags)
            if !situationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                isTextSynced = true
            }
            if !selectedQuickTags.isEmpty {
                areTagsSynced = true
            }
            if situationVideoURL != nil {
                isVideoSynced = true
            }
            loadVideoThumbnail(from: situationVideoURL)
        }
        .onChange(of: situationQuickTags) { newValue in
            selectedQuickTags = SOSSituationQuickTag.fromStored(newValue)
        }
        .fullScreenCover(isPresented: $showVideoRecorder) {
            SOSVideoRecorderPicker { localURL in
                handleRecordedVideo(localURL)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showVideoPlayer) {
            if let playbackURL = pendingLocalVideoURL ?? situationVideoURL {
                SOSVideoPlayerSheet(videoURL: playbackURL)
            }
        }
    }

    private var textSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if showsSituationSyncCheckmark {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(AppBrand.success)
                        .accessibilityLabel("התיאור עלה למשתמשים")
                }

                if isSavingText || isSavingTags {
                    ProgressView()
                        .controlSize(.small)
                }

                Text("תיאור האירוע")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppBrand.navy)
            }
            .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

            quickTagsSection

            SOSDismissableTextEditor(text: $situationText)
                .frame(minHeight: 110, maxHeight: 140)
                .focused($isTextFocused)
                .onChange(of: situationText) { newValue in
                    if newValue.count > SOSSituationSync.maxTextLength {
                        situationText = String(newValue.prefix(SOSSituationSync.maxTextLength))
                    }
                    isTextSynced = false
                    scheduleTextSave()
                }
                .environment(\.layoutDirection, .rightToLeft)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppBrand.softBorder, lineWidth: 1)
                )
                .colorScheme(.light)
        }
        .frame(maxWidth: .infinity)
    }

    private var quickTagsSection: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ],
            spacing: 8
        ) {
            ForEach(SOSSituationQuickTag.allCases) { tag in
                Button {
                    toggleQuickTag(tag)
                } label: {
                    Text(tag.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(selectedQuickTags.contains(tag) ? .white : AppBrand.navy)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .background(
                            selectedQuickTags.contains(tag)
                                ? AnyShapeStyle(AppBrand.danger.gradient)
                                : AnyShapeStyle(Color.white)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(
                                    selectedQuickTags.contains(tag) ? AppBrand.danger : AppBrand.softBorder,
                                    lineWidth: selectedQuickTags.contains(tag) ? 0 : 1
                                )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selectedQuickTags.contains(tag) ? .isSelected : [])
            }
        }
    }

    private var showsSituationSyncCheckmark: Bool {
        let hasText = !situationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasTags = !selectedQuickTags.isEmpty

        if hasTags && hasText {
            return areTagsSynced && isTextSynced
        }
        if hasTags {
            return areTagsSynced
        }
        if hasText {
            return isTextSynced
        }
        return false
    }

    private func toggleQuickTag(_ tag: SOSSituationQuickTag) {
        if selectedQuickTags.contains(tag) {
            selectedQuickTags.remove(tag)
        } else {
            selectedQuickTags.insert(tag)
        }

        situationQuickTags = SOSSituationQuickTag.allCases
            .filter { selectedQuickTags.contains($0) }
            .map(\.rawValue)

        areTagsSynced = false
        saveQuickTagsNow()
    }

    private func saveQuickTagsNow() {
        isSavingTags = true
        let tagsToSave = situationQuickTags

        Task { @MainActor in
            let didSave = await SOSSituationSync.saveQuickTags(alertId: alertId, tags: tagsToSave)
            isSavingTags = false
            if didSave, tagsToSave == situationQuickTags {
                areTagsSynced = true
            }
        }
    }

    private var videoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isVideoSynced {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppBrand.success)
                    Text("הסרטון עלה")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppBrand.success)
                }
                .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }

            Text("סרטון")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(AppBrand.navy)
                .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

            Button {
                if pendingLocalVideoURL != nil || situationVideoURL != nil {
                    showVideoPlayer = true
                } else {
                    showVideoRecorder = true
                }
            } label: {
                ZStack(alignment: .center) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppBrand.deepBlue.opacity(0.10))
                        .frame(width: 104, height: 118)

                    if let videoThumbnail {
                        Image(uiImage: videoThumbnail)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 104, height: 118)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Color.black.opacity(0.22)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .frame(width: 104, height: 118)

                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.white)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "video.fill")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundStyle(AppBrand.deepBlue)

                            Text("צילום")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppBrand.deepBlue)
                        }
                    }

                    if isUploadingVideo {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.black.opacity(0.45))
                            .frame(width: 104, height: 118)
                        ProgressView()
                            .tint(.white)
                    }

                    if isVideoSynced {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(AppBrand.success)
                            .background(Circle().fill(.white).padding(-2))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                            .padding(6)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isUploadingVideo)

            if pendingLocalVideoURL != nil, !isVideoSynced, !isUploadingVideo {
                Button {
                    uploadPendingVideo()
                } label: {
                    Text("נסה שוב")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 104, height: 34)
                        .background(AppBrand.heroGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if isUploadingVideo {
                Text("מעלה סרטון…")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppBrand.deepBlue)
                    .frame(width: 104, alignment: .center)
            } else if !isVideoSynced {
                Button {
                    showVideoRecorder = true
                } label: {
                    Text("צילום")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                        .frame(width: 104, height: 34)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(AppBrand.softBorder, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isUploadingVideo)
            } else {
                Button {
                    showVideoRecorder = true
                } label: {
                    Text("החלף")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                }
                .buttonStyle(.plain)
                .disabled(isUploadingVideo)
            }

            if !videoErrorMessage.isEmpty {
                Text(videoErrorMessage)
                    .font(.caption2)
                    .foregroundStyle(AppBrand.danger)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 104, alignment: AppPhysicalAlignment.hebrew)
            }
        }
        .frame(width: 108)
        .animation(.easeInOut(duration: 0.25), value: isVideoSynced)
    }

    private func scheduleTextSave() {
        saveTextTask?.cancel()
        isSavingText = true
        saveTextTask = Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else {
                await MainActor.run { isSavingText = false }
                return
            }
            let savedText = situationText
            let didSave = await SOSSituationSync.saveText(alertId: alertId, text: savedText)
            await MainActor.run {
                isSavingText = false
                if didSave, savedText == situationText {
                    isTextSynced = true
                }
            }
        }
    }

    private func handleRecordedVideo(_ localURL: URL) {
        videoErrorMessage = ""
        isVideoSynced = false
        situationVideoURL = nil
        pendingLocalVideoURL = localURL
        loadVideoThumbnail(from: localURL)
        uploadVideo(from: localURL)
    }

    private func uploadPendingVideo() {
        guard let localURL = pendingLocalVideoURL else {
            showVideoRecorder = true
            return
        }
        uploadVideo(from: localURL)
    }

    private func loadVideoThumbnail(from url: URL?) {
        guard let url else {
            videoThumbnail = nil
            return
        }

        Task { @MainActor in
            videoThumbnail = await SOSVideoThumbnail.generate(from: url)
        }
    }

    private func uploadVideo(from localURL: URL) {
        isUploadingVideo = true
        videoErrorMessage = ""
        isVideoSynced = false

        Task { @MainActor in
            defer { isUploadingVideo = false }
            do {
                let remoteURL = try await SOSSituationSync.uploadVideo(alertId: alertId, localURL: localURL)
                situationVideoURL = remoteURL
                pendingLocalVideoURL = nil
                isVideoSynced = true
                loadVideoThumbnail(from: remoteURL)
            } catch {
                videoErrorMessage = friendlyVideoUploadError(error)
                isVideoSynced = false
            }
        }
    }

    private func friendlyVideoUploadError(_ error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }

        let nsError = error as NSError
        if nsError.domain == StorageErrorDomain {
            switch StorageErrorCode(rawValue: nsError.code) {
            case .unauthorized:
                return SOSSituationError.uploadForbidden.errorDescription ?? "אין הרשאה להעלות סרטון."
            case .objectNotFound:
                return "לא נמצא אחסון לסרטון בשרת."
            case .quotaExceeded:
                return "אחסון הסרטונים מלא בשרת."
            default:
                break
            }
        }

        if (error as NSError).domain == NSURLErrorDomain {
            return "אין חיבור לאינטרנט — הסרטון לא עלה."
        }

        return "העלאת הסרטון נכשלה. נסה/י שוב."
    }
}
