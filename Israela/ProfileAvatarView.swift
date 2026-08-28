import SwiftUI
import UIKit

struct ProfileAvatarView: View {
    let imageData: Data?
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let imageData, let uiImage = UIImage(data: imageData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.44, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppBrand.heroGradient)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle()
                .stroke(Color.white, lineWidth: max(2, size * 0.04))
        )
    }

    static func imageData(from data: [String: Any]) -> Data? {
        guard let base64 = data["profileImageBase64"] as? String else { return nil }
        return Data(base64Encoded: base64)
    }
}

enum ProfilePhotoProcessor {
    static func prepareUpload(from image: UIImage) -> (preview: UIImage, data: Data)? {
        let scaled = scale(image, maxSide: 768)
        guard let data = scaled.jpegData(compressionQuality: 0.82) else { return nil }
        return compressIfNeeded(scaled, data: data)
    }

    static func prepareUpload(from data: Data) -> (preview: UIImage, data: Data)? {
        guard let image = UIImage(data: data) else { return nil }
        return prepareUpload(from: image)
    }

    private static func compressIfNeeded(_ preview: UIImage, data: Data) -> (preview: UIImage, data: Data)? {
        if data.count <= 220_000 {
            return (preview, data)
        }

        let scaled = scale(preview, maxSide: 512)
        let qualities: [CGFloat] = [0.68, 0.58, 0.48, 0.38, 0.28]

        for quality in qualities {
            if let compressed = scaled.jpegData(compressionQuality: quality), compressed.count <= 220_000 {
                let compressedPreview = UIImage(data: compressed) ?? scaled
                return (compressedPreview, compressed)
            }
        }

        return scaled.jpegData(compressionQuality: 0.22).map { compressed in
            (UIImage(data: compressed) ?? scaled, compressed)
        }
    }

    private static func scale(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxSide else { return image }

        let scale = maxSide / longest
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

struct ProfileImagePicker: UIViewControllerRepresentable {
    enum Source {
        case camera
        case photoLibrary
    }

    let source: Source
    let onImagePicked: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        switch source {
        case .camera:
            picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        case .photoLibrary:
            picker.sourceType = .photoLibrary
        }
        picker.delegate = context.coordinator
        picker.allowsEditing = true
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImagePicked: onImagePicked, dismiss: dismiss)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let onImagePicked: (UIImage) -> Void
        let dismiss: DismissAction

        init(onImagePicked: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onImagePicked = onImagePicked
            self.dismiss = dismiss
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            defer { dismiss() }
            if let edited = info[.editedImage] as? UIImage {
                onImagePicked(edited)
            } else if let original = info[.originalImage] as? UIImage {
                onImagePicked(original)
            }
        }
    }
}
