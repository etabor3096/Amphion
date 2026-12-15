import SwiftUI

/// The square crop step (US-18, demo `07-song-screen` "Move and scale"): drag to move the photo and pinch to scale it.
/// The photo always fills the square. Use Photo crops and compresses it (`ArtworkImage`) and hands back the JPEG.
struct ArtworkCropScreen: View {
    let image: CGImage
    let onUse: (Data) -> Void
    let onCancel: () -> Void
    /// Shown when the photo can't be made small enough, which a real photo never hits.
    let onProblem: (ArtworkRejection) -> Void

    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @State private var working = false

    private var imageSize: CGSize { CGSize(width: image.width, height: image.height) }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let side = max(1, min(geometry.size.width - 32, 420))
                VStack(spacing: 18) {
                    Spacer(minLength: 0)
                    stage(side: side)
                    Text("Your photo will fill the square.")
                        .amphionType(.body)
                        .foregroundStyle(ColorToken.muted.color)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                            .accessibilityIdentifier("crop-cancel")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        if working {
                            ProgressView()
                        } else {
                            Button("Use Photo") { use(side: side) }
                                .accessibilityIdentifier("crop-use-photo")
                        }
                    }
                }
            }
            .background(ColorToken.background.color.ignoresSafeArea())
            .navigationTitle("Move and scale")
            .navigationBarTitleDisplayMode(.inline)
            .opaqueNavigationBar()
        }
        .interactiveDismissDisabled(working)
    }

    private func crop(side: CGFloat) -> ArtworkCrop {
        ArtworkCrop(
            imageSize: imageSize, side: side, zoom: zoom * pinch,
            offset: CGSize(width: offset.width + drag.width, height: offset.height + drag.height)
        ).clamped()
    }

    private func stage(side: CGFloat) -> some View {
        let crop = crop(side: side)
        let shown = crop.displayedSize
        return Image(decorative: image, scale: 1)
            .resizable()
            .frame(width: shown.width, height: shown.height)
            .offset(crop.offset)
            .frame(width: side, height: side)
            .clipped()
            .overlay(Rectangle().strokeBorder(Color.white.opacity(0.9), lineWidth: 2))
            .contentShape(Rectangle())
            .gesture(
                DragGesture()
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        commit(side: side, offset: CGSize(
                            width: offset.width + value.translation.width,
                            height: offset.height + value.translation.height))
                    }
                    .simultaneously(
                        with: MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { value in commit(side: side, zoom: zoom * value.magnification) })
            )
            .accessibilityElement()
            .accessibilityLabel("Photo for the song")
            .accessibilityValue("Zoom \(Int((crop.zoom * 100).rounded())) percent")
            .accessibilityHint("Swipe up or down to zoom.")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: commit(side: side, zoom: zoom + 0.5)
                case .decrement: commit(side: side, zoom: zoom - 0.5)
                @unknown default: break
                }
            }
            .accessibilityIdentifier("crop-stage")
    }

    private func commit(side: CGFloat, zoom: CGFloat? = nil, offset: CGSize? = nil) {
        let crop = ArtworkCrop(imageSize: imageSize, side: side, zoom: zoom ?? self.zoom, offset: offset ?? self.offset)
            .clamped()
        self.zoom = crop.zoom
        self.offset = crop.offset
    }

    private func use(side: CGFloat) {
        let rect = crop(side: side).rect
        let image = image
        working = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { () throws(ArtworkRejection) -> Data in try ArtworkImage.artwork(from: image, crop: rect) }
            }.value
            working = false
            switch result {
            case .success(let jpeg): onUse(jpeg)
            case .failure(let rejection): onProblem(rejection)
            }
        }
    }
}
