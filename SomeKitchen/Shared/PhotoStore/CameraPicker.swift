import AVFoundation
import SwiftUI
import UIKit

public enum CameraAvailability: Sendable, Equatable {
    case available
    case permissionDenied
    case unavailable
}

@MainActor
public enum CameraPermissionHelper {
    public static func availability() -> CameraAvailability {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            return .unavailable
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized, .notDetermined:
            return .available
        case .denied, .restricted:
            return .permissionDenied
        @unknown default:
            return .unavailable
        }
    }

    public static func requestAccessIfNeeded() async -> Bool {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            return false
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }
}

public struct CameraPickerView: UIViewControllerRepresentable {
    private let compressionQuality: CGFloat
    private let onCapture: (Data?) -> Void
    @Environment(\.dismiss) private var dismiss

    public init(
        compressionQuality: CGFloat = 0.9,
        onCapture: @escaping (Data?) -> Void
    ) {
        self.compressionQuality = min(max(compressionQuality, 0.1), 1.0)
        self.onCapture = onCapture
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            compressionQuality: compressionQuality,
            onCapture: onCapture,
            dismiss: dismiss
        )
    }

    public func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
        } else {
            picker.sourceType = .photoLibrary
        }
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    public final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let compressionQuality: CGFloat
        private let onCapture: (Data?) -> Void
        private let dismiss: DismissAction
        private var hasCompleted = false

        init(
            compressionQuality: CGFloat,
            onCapture: @escaping (Data?) -> Void,
            dismiss: DismissAction
        ) {
            self.compressionQuality = compressionQuality
            self.onCapture = onCapture
            self.dismiss = dismiss
        }

        public func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard !hasCompleted else { return }
            hasCompleted = true

            let image = info[.originalImage] as? UIImage
            let jpegData = image?.jpegData(compressionQuality: compressionQuality)
            onCapture(jpegData)
            dismiss()
        }

        public func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            guard !hasCompleted else { return }
            hasCompleted = true

            onCapture(nil)
            dismiss()
        }
    }
}

public struct StoredPhotoView: View {
    private struct LoadKey: Equatable {
        let relativePath: String?
        let useThumbnail: Bool
        let maxThumbnailDimension: Int
    }

    private let relativePath: String?
    private let photoStore: PhotoStore
    private let useThumbnail: Bool
    private let maxThumbnailDimension: Int
    private let contentMode: ContentMode
    private let placeholderSystemImage: String
    private let accessibilityLabelText: String?

    @State private var loadedImage: UIImage?
    @State private var hasAttemptedLoad = false

    public init(
        relativePath: String?,
        photoStore: PhotoStore,
        useThumbnail: Bool = true,
        maxThumbnailDimension: Int = 360,
        contentMode: ContentMode = .fill,
        placeholderSystemImage: String = "photo",
        accessibilityLabel: String? = nil
    ) {
        self.relativePath = relativePath
        self.photoStore = photoStore
        self.useThumbnail = useThumbnail
        self.maxThumbnailDimension = maxThumbnailDimension
        self.contentMode = contentMode
        self.placeholderSystemImage = placeholderSystemImage
        self.accessibilityLabelText = accessibilityLabel
    }

    private var loadKey: LoadKey {
        LoadKey(
            relativePath: relativePath,
            useThumbnail: useThumbnail,
            maxThumbnailDimension: maxThumbnailDimension
        )
    }

    public var body: some View {
        Group {
            if let loadedImage {
                Image(uiImage: loadedImage)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholderView
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText ?? "")
        .accessibilityAddTraits(accessibilityLabelText == nil ? [] : .isImage)
        .accessibilityHidden(accessibilityLabelText == nil)
        .task(id: loadKey) {
            await loadPhoto()
        }
    }

    private var placeholderView: some View {
        ZStack {
            Rectangle()
                .fill(Color(uiColor: .secondarySystemFill))
            if hasAttemptedLoad || relativePath == nil {
                Image(systemName: placeholderSystemImage)
                    .font(.title3)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
    }

    private func loadPhoto() async {
        guard let relativePath, !relativePath.isEmpty else {
            loadedImage = nil
            hasAttemptedLoad = true
            return
        }

        let decoded = await Self.decodeImageOffMainThread(
            photoStore: photoStore,
            relativePath: relativePath,
            useThumbnail: useThumbnail,
            maxThumbnailDimension: maxThumbnailDimension
        )

        guard !Task.isCancelled else { return }
        loadedImage = decoded
        hasAttemptedLoad = true
    }

    nonisolated private static func decodeImageOffMainThread(
        photoStore: PhotoStore,
        relativePath: String,
        useThumbnail: Bool,
        maxThumbnailDimension: Int
    ) async -> UIImage? {
        do {
            let data: Data
            if useThumbnail {
                data = try await photoStore.loadThumbnailData(
                    relativePath: relativePath,
                    maxPixelDimension: maxThumbnailDimension
                )
            } else {
                data = try await photoStore.loadImageData(relativePath: relativePath)
            }
            guard !Task.isCancelled else { return nil }
            guard let image = UIImage(data: data) else { return nil }
            return await image.byPreparingForDisplay() ?? image
        } catch {
            return nil
        }
    }
}
