import AppKit
import AVFoundation
import AVKit
import Foundation
import ImageIO
import MacExplorerCore
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Media Classification

enum PreviewMediaKind: Equatable, Sendable {
    case image
    case video
    case audio
    case other

    static func classify(item: FileItem) -> PreviewMediaKind {
        if item.isNavigableDirectory || item.isPackage {
            return .other
        }

        let ext = item.url.pathExtension.lowercased()
        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .image) {
                return .image
            }
            if type.conforms(to: .movie) || type.conforms(to: .video) {
                return .video
            }
            if type.conforms(to: .audio) {
                return .audio
            }
        }

        if let values = try? item.url.resourceValues(forKeys: [.contentTypeKey]),
           let contentType = values.contentType {
            if contentType.conforms(to: .image) { return .image }
            if contentType.conforms(to: .movie) || contentType.conforms(to: .video) { return .video }
            if contentType.conforms(to: .audio) { return .audio }
        }

        return .other
    }
}

// MARK: - Preview Metadata

private struct PreviewMediaMetadata: Equatable, Sendable {
    var pixelWidth: Int? = nil
    var pixelHeight: Int? = nil
    var durationSeconds: Double? = nil

    var dimensionsText: String? {
        guard let w = pixelWidth, let h = pixelHeight, w > 0, h > 0 else { return nil }
        return "\(w) × \(h)"
    }

    var durationText: String? {
        guard let seconds = durationSeconds, seconds.isFinite, seconds >= 0 else { return nil }
        let totalSeconds = Int(seconds.rounded())
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let secs = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}

// MARK: - Native Animated Image View (supports PNG, JPG, HEIC, GIF, WebP, etc.)

private struct PreviewImageCanvas: NSViewRepresentable {
    let image: NSImage
    let zoomToActualSize: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let imageView = NSImageView()
        imageView.animates = true
        imageView.imageAlignment = .alignCenter
        imageView.imageScaling = .scaleProportionallyDown
        imageView.translatesAutoresizingMaskIntoConstraints = true
        scrollView.documentView = imageView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let imageView = scrollView.documentView as? NSImageView else { return }
        if imageView.image !== image {
            imageView.image = image
        }

        let clipSize = scrollView.contentView.bounds.size
        if zoomToActualSize {
            let natural = image.size
            let targetWidth = max(natural.width, clipSize.width)
            let targetHeight = max(natural.height, clipSize.height)
            imageView.imageScaling = .scaleNone
            imageView.frame = NSRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        } else {
            imageView.imageScaling = .scaleProportionallyDown
            imageView.frame = NSRect(origin: .zero, size: clipSize)
            imageView.autoresizingMask = [.width, .height]
        }
    }
}

// MARK: - Native Inline AVPlayerView (for Video & Audio)

private struct PreviewVideoPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let playerView = AVPlayerView()
        playerView.controlsStyle = .inline
        playerView.showsFullScreenToggleButton = true
        playerView.allowsPictureInPicturePlayback = false
        playerView.player = player
        return playerView
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

// MARK: - Right-Side Preview Pane

struct PreviewPaneView: View {
    let selectedItems: [FileItem]
    let themeStyle: AppThemeStyle
    let accessManager: AccessManager
    @Binding var panelWidth: CGFloat
    let minWidth: CGFloat
    let maxWidth: CGFloat
    let onOpen: ([FileItem]) -> Void
    let onQuickLook: ([URL]) -> Void
    let onClose: () -> Void

    @Environment(\.appTheme) private var appTheme
    @State private var loadedImage: NSImage? = nil
    @State private var loadedThumbnail: NSImage? = nil
    @State private var activePlayer: AVPlayer? = nil
    @State private var activeAccessScope: AccessScope? = nil
    @State private var metadata = PreviewMediaMetadata()
    @State private var isLoading: Bool = false
    @State private var loadError: String? = nil
    @State private var zoomToActualSize: Bool = false
    @State private var loadTask: Task<Void, Never>? = nil

    @State private var dragStartWidth: CGFloat? = nil
    @State private var isHoveringResizeHandle: Bool = false
    @State private var didPushResizeCursor: Bool = false

    private var primaryItem: FileItem? {
        selectedItems.first
    }

    private var mediaKind: PreviewMediaKind {
        guard let item = primaryItem else { return .other }
        return PreviewMediaKind.classify(item: item)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        HStack(spacing: 0) {
            resizeHandle

            VStack(spacing: 0) {
                headerBar
                Divider()

                if let item = primaryItem {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 14) {
                            mediaStage(for: item)
                            metadataSection(for: item)
                            actionBar(for: item)
                        }
                        .padding(12)
                    }
                } else {
                    emptyState
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(appTheme.commandStripBackground)
        }
        .frame(width: panelWidth)
        .onAppear {
            loadPreview(for: primaryItem)
        }
        .onChange(of: primaryItem?.url) { _, _ in
            zoomToActualSize = false
            loadPreview(for: primaryItem)
        }
        .onChange(of: themeStyle) { _, _ in
            if let item = primaryItem, PreviewMediaKind.classify(item: item) == .other {
                loadPreview(for: item)
            }
        }
        .onDisappear {
            teardownMedia()
            if didPushResizeCursor {
                NSCursor.pop()
                didPushResizeCursor = false
            }
        }
    }

    // MARK: - Resize Handle

    private var resizeHandle: some View {
        ZStack {
            Rectangle()
                .fill(isHoveringResizeHandle || dragStartWidth != nil
                    ? appTheme.accentColor.opacity(0.7)
                    : Color(nsColor: .separatorColor))
                .frame(width: isHoveringResizeHandle || dragStartWidth != nil ? 2 : 1)
        }
        .frame(width: 6)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHoveringResizeHandle = hovering
            if hovering {
                if !didPushResizeCursor {
                    NSCursor.resizeLeftRight.push()
                    didPushResizeCursor = true
                }
            } else if didPushResizeCursor {
                NSCursor.pop()
                didPushResizeCursor = false
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartWidth == nil {
                        dragStartWidth = panelWidth
                    }
                    let proposed = (dragStartWidth ?? panelWidth) - value.translation.width
                    panelWidth = min(max(proposed, minWidth), maxWidth)
                }
                .onEnded { _ in
                    dragStartWidth = nil
                }
        )
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 6) {
            Image(systemName: headerIcon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(appTheme.accentColor)

            Text("Preview")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary)

            if selectedItems.count > 1 {
                Text("\(selectedItems.count) selected")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                    )
            }

            Spacer()

            if mediaKind == .image && loadedImage != nil {
                Button {
                    zoomToActualSize.toggle()
                } label: {
                    Image(systemName: zoomToActualSize ? "arrow.down.right.and.arrow.up.left" : "1.magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(zoomToActualSize ? appTheme.accentColor : .secondary)
                        .frame(width: 22, height: 20)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(zoomToActualSize ? appTheme.selectionFill : Color.clear)
                        )
                }
                .buttonStyle(.plain)
                .help(zoomToActualSize ? "Fit Image to Pane" : "Actual Size (100%)")
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
            }
            .buttonStyle(.plain)
            .help("Hide Preview Pane (⌘⇧P)")
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(appTheme.topBarBackground)
    }

    private var headerIcon: String {
        switch mediaKind {
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .other: "eye"
        }
    }

    // MARK: - Media Stage

    @ViewBuilder
    private func mediaStage(for item: FileItem) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(stageBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
                )

            switch mediaKind {
            case .image:
                if let image = loadedImage {
                    PreviewImageCanvas(image: image, zoomToActualSize: zoomToActualSize)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .padding(4)
                } else if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    mediaErrorPlaceholder(loadError ?? "Unable to load image")
                }

            case .video:
                if let player = activePlayer {
                    PreviewVideoPlayerView(player: player)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    mediaErrorPlaceholder(loadError ?? "Unable to load video")
                }

            case .audio:
                VStack(spacing: 12) {
                    Image(systemName: "music.note")
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(appTheme.accentColor)
                    if let player = activePlayer {
                        PreviewVideoPlayerView(player: player)
                            .frame(height: 44)
                            .padding(.horizontal, 8)
                    }
                }
                .padding(.vertical, 16)

            case .other:
                if let thumb = loadedThumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 180, maxHeight: 180)
                        .shadow(color: Color.black.opacity(0.14), radius: 6, y: 2)
                        .padding(14)
                } else {
                    Image(nsImage: ThemedIconProvider.shared.icon(for: item, theme: themeStyle, size: 96))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 96, height: 96)
                        .padding(16)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: stageHeight)
    }

    private var stageHeight: CGFloat {
        switch mediaKind {
        case .image: return max(200, min(320, panelWidth * 0.85))
        case .video: return max(190, min(280, panelWidth * 0.68))
        case .audio: return 130
        case .other: return 180
        }
    }

    private var stageBackground: Color {
        switch mediaKind {
        case .video:
            return Color.black
        case .image, .audio, .other:
            return Color(nsColor: .textBackgroundColor).opacity(0.75)
        }
    }

    private func mediaErrorPlaceholder(_ message: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
    }

    // MARK: - Metadata Section

    private func metadataSection(for item: FileItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.name)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .textSelection(.enabled)

            if !item.tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(item.tags) { tag in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(nsColor: tag.nsColor))
                                .frame(width: 7, height: 7)
                            Text(tag.finderName)
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.07))
                        )
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                metadataRow("Kind", value: item.kindDescription)

                if let dims = metadata.dimensionsText {
                    metadataRow("Dimensions", value: dims)
                }

                if let duration = metadata.durationText {
                    metadataRow("Duration", value: duration)
                }

                if let size = item.size {
                    metadataRow("Size", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                }

                if let modified = item.modifiedDate {
                    metadataRow("Modified", value: Self.dateFormatter.string(from: modified))
                }

                metadataRow(
                    "Where",
                    value: item.url.deletingLastPathComponent().path(percentEncoded: false)
                )
            }
        }
    }

    private func metadataRow(_ label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 68, alignment: .trailing)

            Text(value)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)

            Spacer(minLength: 0)
        }
    }

    // MARK: - Action Bar

    private func actionBar(for item: FileItem) -> some View {
        HStack(spacing: 8) {
            Button {
                onOpen(selectedItems)
            } label: {
                Label("Open", systemImage: "arrow.up.forward.app")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)

            Button {
                onQuickLook(selectedItems.map(\.url))
            } label: {
                Label("Quick Look", systemImage: "eye")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.small)
            .buttonStyle(.bordered)
        }
        .padding(.top, 2)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No Selection")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Select an image, video, or file to preview it here.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Loading & Lifecycle

    private func teardownMedia() {
        loadTask?.cancel()
        loadTask = nil
        activePlayer?.pause()
        activePlayer?.replaceCurrentItem(with: nil)
        activePlayer = nil
        loadedImage = nil
        loadedThumbnail = nil
        metadata = PreviewMediaMetadata()
        loadError = nil
        isLoading = false
        activeAccessScope?.endAccess()
        activeAccessScope = nil
    }

    private func loadPreview(for item: FileItem?) {
        teardownMedia()
        guard let item else { return }

        let targetURL = item.url.standardizedFileURL
        let scope = accessManager.beginAccess(to: targetURL)
        activeAccessScope = scope

        let kind = PreviewMediaKind.classify(item: item)
        isLoading = true

        switch kind {
        case .image:
            loadTask = Task {
                let result = await Task.detached(priority: .userInitiated) { () -> (Data?, PreviewMediaMetadata) in
                    var meta = PreviewMediaMetadata()
                    if let source = CGImageSourceCreateWithURL(targetURL as CFURL, nil),
                       let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                        let w = props[kCGImagePropertyPixelWidth] as? Int
                        let h = props[kCGImagePropertyPixelHeight] as? Int
                        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
                        if orientation >= 5 && orientation <= 8 {
                            meta.pixelWidth = h
                            meta.pixelHeight = w
                        } else {
                            meta.pixelWidth = w
                            meta.pixelHeight = h
                        }
                    }
                    let data = try? Data(contentsOf: targetURL, options: [.mappedIfSafe])
                    return (data, meta)
                }.value

                guard !Task.isCancelled else { return }
                isLoading = false
                metadata = result.1
                if let data = result.0, let img = NSImage(data: data) {
                    loadedImage = img
                } else if let fallbackImg = NSImage(contentsOf: targetURL) {
                    loadedImage = fallbackImg
                } else {
                    loadError = "Could not decode image"
                }
            }

        case .video, .audio:
            let asset = AVURLAsset(url: targetURL)
            let playerItem = AVPlayerItem(asset: asset)
            let player = AVPlayer(playerItem: playerItem)
            activePlayer = player
            isLoading = false

            loadTask = Task {
                var meta = PreviewMediaMetadata()
                if let duration = try? await asset.load(.duration) {
                    let secs = CMTimeGetSeconds(duration)
                    if secs.isFinite && secs > 0 {
                        meta.durationSeconds = secs
                    }
                }
                if kind == .video,
                   let tracks = try? await asset.loadTracks(withMediaType: .video),
                   let track = tracks.first {
                    if let naturalSize = try? await track.load(.naturalSize),
                       let transform = try? await track.load(.preferredTransform) {
                        let transformed = naturalSize.applying(transform)
                        meta.pixelWidth = Int(abs(transformed.width).rounded())
                        meta.pixelHeight = Int(abs(transformed.height).rounded())
                    }
                }
                guard !Task.isCancelled else { return }
                metadata = meta
            }

        case .other:
            if item.isNavigableDirectory && themeStyle != .macOS {
                loadedThumbnail = ThemedIconProvider.shared.icon(for: item, theme: themeStyle, size: 128)
                isLoading = false
                return
            }

            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            let request = QLThumbnailGenerator.Request(
                fileAt: targetURL,
                size: CGSize(width: 240, height: 240),
                scale: scale,
                representationTypes: .all
            )

            loadTask = Task {
                do {
                    let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
                    guard !Task.isCancelled else { return }
                    loadedThumbnail = representation.nsImage
                } catch {
                    guard !Task.isCancelled else { return }
                    loadedThumbnail = ThemedIconProvider.shared.icon(for: item, theme: themeStyle, size: 128)
                }
                isLoading = false
            }
        }
    }
}
