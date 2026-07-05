import CoreGraphics
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum IdentityPhotoLoader {
    struct LoadedPhoto {
        let previewImage: UIImage
        let uploadData: Data
    }

    static func load(from item: PhotosPickerItem) async -> LoadedPhoto? {
        if let transferable = try? await item.loadTransferable(type: IdentityPhotoTransferable.self) {
            return LoadedPhoto(
                previewImage: transferable.previewImage,
                uploadData: transferable.uploadData
            )
        }

        if let data = try? await item.loadTransferable(type: Data.self),
           let processed = IdentityImageProcessor.processRawData(data) {
            return LoadedPhoto(
                previewImage: processed.previewImage,
                uploadData: processed.uploadData
            )
        }

        return nil
    }
}

struct IdentityPhotoTransferable: Transferable {
    let previewImage: UIImage
    let uploadData: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { data in
            try IdentityPhotoTransferable.make(from: data)
        }

        DataRepresentation(importedContentType: .jpeg) { data in
            try IdentityPhotoTransferable.make(from: data)
        }

        DataRepresentation(importedContentType: .heic) { data in
            try IdentityPhotoTransferable.make(from: data)
        }

        DataRepresentation(importedContentType: .png) { data in
            try IdentityPhotoTransferable.make(from: data)
        }
    }

    private static func make(from data: Data) throws -> IdentityPhotoTransferable {
        guard let processed = IdentityImageProcessor.processRawData(data) else {
            throw IdentityPhotoTransferError.decodeFailed
        }
        return IdentityPhotoTransferable(
            previewImage: processed.previewImage,
            uploadData: processed.uploadData
        )
    }
}

enum IdentityPhotoTransferError: Error {
    case decodeFailed
}

enum IdentityImageProcessor {
    struct ProcessedImage {
        let previewImage: UIImage
        let uploadData: Data
    }

    static func processRawData(_ data: Data) -> ProcessedImage? {
        guard let normalized = normalizedUIImage(from: data) else { return nil }
        guard let uploadData = uploadReadyJPEG(fromImage: normalized) else { return nil }
        let preview = UIImage(data: uploadData) ?? normalized
        return ProcessedImage(previewImage: preview, uploadData: uploadData)
    }

    static func uploadReadyJPEG(from data: Data) -> Data? {
        guard let image = normalizedUIImage(from: data) else { return nil }
        return uploadReadyJPEG(fromImage: image)
    }

    static func uploadReadyJPEG(fromImage image: UIImage) -> Data? {
        let prepared = ensureMinimumDimensions(image, minimumLongestSide: 900, maximumLongestSide: 1_600)
        let qualities: [CGFloat] = [0.82, 0.72, 0.62, 0.52, 0.42, 0.32]

        for quality in qualities {
            if let data = prepared.jpegData(compressionQuality: quality), data.count <= 900_000 {
                return data
            }
        }

        return prepared.jpegData(compressionQuality: 0.28)
    }

    private static func normalizedUIImage(from data: Data) -> UIImage? {
        if let image = UIImage(data: data) {
            return image.fixedOrientation()
        }

        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        return UIImage(cgImage: cgImage).fixedOrientation()
    }

    private static func ensureMinimumDimensions(
        _ image: UIImage,
        minimumLongestSide: CGFloat,
        maximumLongestSide: CGFloat
    ) -> UIImage {
        let pixelSize = image.pixelSize
        let longest = max(pixelSize.width, pixelSize.height)

        let targetLongest: CGFloat
        if longest < minimumLongestSide {
            targetLongest = minimumLongestSide
        } else if longest > maximumLongestSide {
            targetLongest = maximumLongestSide
        } else {
            return image
        }

        let scale = targetLongest / max(longest, 1)
        let targetSize = CGSize(
            width: pixelSize.width * scale,
            height: pixelSize.height * scale
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

private extension UIImage {
    var pixelSize: CGSize {
        CGSize(
            width: size.width * scale,
            height: size.height * scale
        )
    }

    func fixedOrientation() -> UIImage {
        guard imageOrientation != .up else { return self }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
