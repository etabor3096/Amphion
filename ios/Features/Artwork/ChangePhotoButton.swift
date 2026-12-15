import PhotosUI
import SwiftUI

/// Change Photo on the Song screen (US-18, RC-17): choose from Photos, take a photo, or reset to the generated art. A
/// chosen or taken photo goes through the square crop step, then shows at once while it is saved to the cloud.
///
/// Choosing uses the system photo picker, which runs outside the app, so Amphion never asks for the photo library. The
/// camera permission is asked only when the user picks Take Photo (POLICY.md, Photos and camera).
struct ChangePhotoButton: View {
    let song: Song
    @Environment(SongsModel.self) private var songs
    @State private var choosing = false
    @State private var pickingPhoto = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var usingCamera = false
    @State private var opening = false
    @State private var cropping: PhotoToCrop?
    @State private var problem: ArtworkProblem?

    private var saving: Bool { songs.savingArtwork.contains(song.id) }

    var body: some View {
        Button { choosing = true } label: {
            HStack(spacing: 8) {
                if saving || opening {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "camera").accessibilityHidden(true)
                }
                Text(saving ? "Saving photo…" : "Change Photo")
            }
            .amphionType(.label)
            .foregroundStyle(ColorToken.text.color)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(ColorToken.surfaceRaised.color, in: Capsule())
            .overlay(Capsule().strokeBorder(ColorToken.border.color))
        }
        .buttonStyle(.plain)
        .disabled(saving || opening)
        .accessibilityIdentifier("change-photo")
        .confirmationDialog("Change Photo", isPresented: $choosing, titleVisibility: .visible) {
            Button("Choose from Photos") { choosePhoto() }
                .accessibilityIdentifier("choose-photo")
            Button("Take Photo") { Task { await takePhoto() } }
                .accessibilityIdentifier("take-photo")
            if song.artworkUpdatedAt != nil {
                Button("Reset to Default", role: .destructive) { songs.resetArtwork(of: song.id) }
                    .accessibilityIdentifier("reset-photo")
            }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $pickedItem, matching: .images, preferredItemEncoding: .current)
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            pickedItem = nil
            Task { await load(item) }
        }
        .fullScreenCover(isPresented: $usingCamera) {
            CameraPicker(
                onPhoto: { data in
                    usingCamera = false
                    Task { await open(data) }
                },
                onCancel: { usingCamera = false }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $cropping) { photo in
            ArtworkCropScreen(
                image: photo.image,
                onUse: { jpeg in
                    cropping = nil
                    Task { await save(jpeg) }
                },
                onCancel: { cropping = nil },
                onProblem: { rejection in
                    cropping = nil
                    problem = .rejected(rejection)
                })
        }
        .alert(
            problem?.title ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }),
            presenting: problem
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem.message)
        }
    }

    private func choosePhoto() {
        #if DEBUG
        if let data = StandInPhotos.requested {
            Task { await open(data) }
            return
        }
        #endif
        pickingPhoto = true
    }

    private func takePhoto() async {
        let access = await CameraAccess.request()
        if let message = access.message {
            problem = .camera(message)
        } else {
            usingCamera = true
        }
    }

    /// The picker hands over the photo file as it is stored, so its type can be checked (RC-17).
    private func load(_ item: PhotosPickerItem) async {
        opening = true
        defer { opening = false }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            problem = .rejected(.unreadable)
            return
        }
        await open(data)
    }

    /// Checks the photo and opens it for the crop step, away from the main thread, as a big photo takes a moment.
    private func open(_ data: Data) async {
        opening = true
        defer { opening = false }
        let result = await Task.detached(priority: .userInitiated) {
            Result { () throws(ArtworkRejection) -> CGImage in try ArtworkImage.open(data) }
        }.value
        switch result {
        case .success(let image): cropping = PhotoToCrop(image: image)
        case .failure(let rejection): problem = .rejected(rejection)
        }
    }

    private func save(_ jpeg: Data) async {
        if await songs.setArtwork(jpeg, for: song.id) != nil {
            problem = .notSaved
        }
    }
}

/// A photo waiting in the crop step.
private struct PhotoToCrop: Identifiable {
    let id = UUID()
    let image: CGImage
}

/// What went wrong, in words a beginner can act on (POLICY.md, User-facing language).
private enum ArtworkProblem {
    case rejected(ArtworkRejection)
    case camera(String)
    case notSaved

    var title: String {
        switch self {
        case .rejected: String(localized: "Can't use this photo")
        case .camera: String(localized: "Can't open the camera")
        case .notSaved: String(localized: "Photo not saved")
        }
    }

    var message: String {
        switch self {
        case .rejected(let rejection): rejection.message
        case .camera(let message): message
        case .notSaved:
            String(localized: "Amphion couldn't save the new photo, so the song keeps its old picture. Check your connection and try again.")
        }
    }
}
