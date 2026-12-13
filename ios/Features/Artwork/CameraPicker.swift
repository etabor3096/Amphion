import AVFoundation
import SwiftUI
import UIKit

/// May the app use the camera? Asked only when the user chooses Take Photo, never before (RC-17, POLICY.md). The reason
/// iOS shows is `NSCameraUsageDescription`.
enum CameraAccess {
    enum Outcome: Equatable {
        case allowed
        /// Turned off for Amphion, now or earlier, or by a restriction on the phone.
        case denied
        /// This device has no camera, such as the simulator.
        case unavailable

        var message: String? {
            switch self {
            case .allowed: nil
            case .denied:
                String(localized: "Amphion isn't allowed to use the camera. You can allow it in the Settings app under Amphion, or choose a photo instead.")
            case .unavailable: String(localized: "This device has no camera Amphion can use. Choose a photo instead.")
            }
        }
    }

    @MainActor
    static func request() async -> Outcome {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return .unavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .allowed
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
        default: return .denied
        }
    }
}

/// The system camera, for one photo. Hands back the photo as a JPEG, so it goes through the same checks, crop and
/// compression as one chosen from Photos (`ArtworkImage`).
struct CameraPicker: UIViewControllerRepresentable {
    let onPhoto: (Data) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let photo = info[.originalImage] as? UIImage, let data = photo.jpegData(compressionQuality: 0.9) {
                parent.onPhoto(data)
            } else {
                parent.onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCancel()
        }
    }
}
