import AppKit
import Foundation
import MacExplorerCore
import SwiftUI

// MARK: - Appearance Mode -> SwiftUI ColorScheme

extension AppearanceMode {
    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

// MARK: - App Theme Palette

struct AppTheme: Equatable, Sendable {
    let style: AppThemeStyle
    let colorScheme: ColorScheme

    var isDark: Bool { colorScheme == .dark }

    var accentColor: Color {
        switch style {
        case .macOS:
            return Color.accentColor
        case .windows:
            return isDark
                ? Color(red: 0.376, green: 0.804, blue: 1.0)    // Fluent Dark Blue #60CDFF
                : Color(red: 0.0, green: 0.404, blue: 0.753)    // Fluent Blue #0067C0
        case .ubuntu:
            return isDark
                ? Color(red: 1.0, green: 0.431, blue: 0.227)    // Yaru Bright Orange #FF6E3A
                : Color(red: 0.914, green: 0.329, blue: 0.125)  // Ubuntu Orange #E95420
        }
    }

    var folderAccentColor: Color {
        switch style {
        case .macOS:
            return Color(nsColor: .systemBlue)
        case .windows:
            return isDark
                ? Color(red: 0.98, green: 0.82, blue: 0.34)
                : Color(red: 0.87, green: 0.65, blue: 0.12)
        case .ubuntu:
            return isDark
                ? Color(red: 0.96, green: 0.46, blue: 0.27)
                : Color(red: 0.914, green: 0.329, blue: 0.125)
        }
    }

    var topBarBackground: Color {
        switch style {
        case .macOS:
            return Color(nsColor: .windowBackgroundColor)
        case .windows:
            return isDark
                ? Color(red: 0.125, green: 0.125, blue: 0.125)  // #202020
                : Color(red: 0.953, green: 0.953, blue: 0.953)  // #F3F3F3
        case .ubuntu:
            return isDark
                ? Color(red: 0.173, green: 0.133, blue: 0.157)  // #2C2228 Aubergine dark
                : Color(red: 0.965, green: 0.961, blue: 0.957)  // #F6F5F4 Yaru warm light
        }
    }

    var commandStripBackground: Color {
        switch style {
        case .macOS:
            return Color(nsColor: .controlBackgroundColor).opacity(0.65)
        case .windows:
            return isDark
                ? Color(red: 0.153, green: 0.153, blue: 0.153)  // #272727
                : Color(red: 0.976, green: 0.976, blue: 0.976)  // #F9F9F9
        case .ubuntu:
            return isDark
                ? Color(red: 0.204, green: 0.161, blue: 0.188)  // #342930
                : Color(red: 0.937, green: 0.925, blue: 0.922)  // #EFECEB
        }
    }

    var addressBarBackground: Color {
        switch style {
        case .macOS:
            return Color(nsColor: .textBackgroundColor)
        case .windows:
            return isDark
                ? Color(red: 0.176, green: 0.176, blue: 0.176)  // #2D2D2D
                : Color.white
        case .ubuntu:
            return isDark
                ? Color(red: 0.231, green: 0.184, blue: 0.216)  // #3B2F37
                : Color.white
        }
    }

    var statusBarBackground: Color {
        switch style {
        case .macOS:
            return Color(nsColor: .windowBackgroundColor)
        case .windows:
            return isDark
                ? Color(red: 0.11, green: 0.11, blue: 0.11)
                : Color(red: 0.953, green: 0.953, blue: 0.953)
        case .ubuntu:
            return isDark
                ? Color(red: 0.149, green: 0.114, blue: 0.133)
                : Color(red: 0.937, green: 0.925, blue: 0.922)
        }
    }

    var selectionFill: Color {
        accentColor.opacity(isDark ? 0.24 : 0.15)
    }

    var hoverFill: Color {
        Color.primary.opacity(isDark ? 0.08 : 0.06)
    }

    var controlCornerRadius: CGFloat {
        switch style {
        case .macOS: 5
        case .windows: 4
        case .ubuntu: 6
        }
    }

    var addressBarCornerRadius: CGFloat {
        switch style {
        case .macOS: 6
        case .windows: 4
        case .ubuntu: 7
        }
    }

    func sidebarSymbol(for defaultSymbol: String) -> String {
        switch style {
        case .macOS:
            return defaultSymbol
        case .windows:
            switch defaultSymbol {
            case "house": return "house.fill"
            case "folder": return "folder.fill"
            case "doc": return "doc.text.fill"
            case "arrow.down.circle": return "arrow.down.to.line.compact"
            case "photo": return "photo.fill"
            case "music.note": return "music.note"
            case "menubar.dock.rectangle": return "desktopcomputer"
            case "internaldrive": return "externaldrive.fill"
            case "app.badge": return "square.grid.2x2.fill"
            default: return defaultSymbol
            }
        case .ubuntu:
            switch defaultSymbol {
            case "house": return "house.circle.fill"
            case "folder": return "folder.fill"
            case "doc": return "doc.richtext.fill"
            case "arrow.down.circle": return "arrow.down.circle.fill"
            case "photo": return "photo.on.rectangle.angled"
            case "music.note": return "music.quarternote.3"
            case "menubar.dock.rectangle": return "display"
            case "internaldrive": return "internaldrive.fill"
            case "app.badge": return "circle.grid.3x3.fill"
            default: return defaultSymbol
            }
        }
    }

    func sidebarIconColor(for defaultSymbol: String, isSelected: Bool) -> Color {
        if isSelected {
            return accentColor
        }
        switch style {
        case .macOS:
            return .secondary
        case .windows:
            if defaultSymbol == "folder" || defaultSymbol == "folder.fill" {
                return folderAccentColor
            }
            if defaultSymbol == "arrow.down.circle" {
                return isDark ? Color(red: 0.376, green: 0.804, blue: 1.0) : Color(red: 0.0, green: 0.45, blue: 0.82)
            }
            if defaultSymbol == "photo" {
                return isDark ? Color(red: 0.46, green: 0.82, blue: 0.72) : Color(red: 0.06, green: 0.56, blue: 0.48)
            }
            if defaultSymbol == "music.note" {
                return isDark ? Color(red: 0.96, green: 0.52, blue: 0.68) : Color(red: 0.82, green: 0.24, blue: 0.48)
            }
            return .secondary
        case .ubuntu:
            if defaultSymbol == "folder" || defaultSymbol == "folder.fill" || defaultSymbol == "house" {
                return folderAccentColor
            }
            return isDark ? Color(red: 0.86, green: 0.78, blue: 0.74) : Color(red: 0.46, green: 0.36, blue: 0.34)
        }
    }

    enum ToolbarSymbolRole {
        case back, forward, up, terminal, editor, filter, filterActive
    }

    func toolbarSymbol(for role: ToolbarSymbolRole) -> String {
        switch style {
        case .macOS:
            switch role {
            case .back: "chevron.left"
            case .forward: "chevron.right"
            case .up: "arrow.up"
            case .terminal: "terminal"
            case .editor: "chevron.left.forwardslash.chevron.right"
            case .filter: "line.3.horizontal.decrease.circle"
            case .filterActive: "line.3.horizontal.decrease.circle.fill"
            }
        case .windows:
            switch role {
            case .back: "arrow.left"
            case .forward: "arrow.right"
            case .up: "arrow.up"
            case .terminal: "apple.terminal"
            case .editor: "curlybraces.square"
            case .filter: "magnifyingglass"
            case .filterActive: "magnifyingglass.circle.fill"
            }
        case .ubuntu:
            switch role {
            case .back: "chevron.backward.circle"
            case .forward: "chevron.forward.circle"
            case .up: "arrow.up.circle"
            case .terminal: "terminal.fill"
            case .editor: "doc.text.magnifyingglass"
            case .filter: "line.3.horizontal.decrease.circle"
            case .filterActive: "line.3.horizontal.decrease.circle.fill"
            }
        }
    }
}

// MARK: - SwiftUI Environment Key

private struct AppThemeEnvironmentKey: EnvironmentKey {
    static let defaultValue = AppTheme(style: .macOS, colorScheme: .light)
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeEnvironmentKey.self] }
        set { self[AppThemeEnvironmentKey.self] = newValue }
    }
}

// MARK: - Themed Folder Icon Renderer (Windows Yellow / Ubuntu Yaru Orange / macOS Native)

@MainActor
final class ThemedIconProvider {
    static let shared = ThemedIconProvider()

    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 128
    }

    func icon(for item: FileItem, theme: AppThemeStyle, size: CGFloat) -> NSImage {
        if item.isNavigableDirectory, theme != .macOS {
            return themedFolderIcon(theme: theme, size: size)
        }
        let native = NSWorkspace.shared.icon(forFile: item.url.path(percentEncoded: false))
        native.size = NSSize(width: size, height: size)
        return native
    }

    func previewFolderIcon(theme: AppThemeStyle, size: CGFloat) -> NSImage {
        if theme == .macOS {
            let native = NSWorkspace.shared.icon(for: .folder)
            native.size = NSSize(width: size, height: size)
            return native
        }
        return themedFolderIcon(theme: theme, size: size)
    }

    private func themedFolderIcon(theme: AppThemeStyle, size: CGFloat) -> NSImage {
        let pixelBucket = Int(size.rounded())
        let key = "\(theme.rawValue)-\(pixelBucket)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let image = renderFolderIcon(theme: theme, size: CGFloat(pixelBucket))
        cache.setObject(image, forKey: key)
        return image
    }

    private func renderFolderIcon(theme: AppThemeStyle, size: CGFloat) -> NSImage {
        let targetSize = NSSize(width: size, height: size)
        let image = NSImage(size: targetSize, flipped: false) { rect in
            let w = rect.width
            let h = rect.height
            let inset = w * 0.06
            let x = inset
            let width = w - inset * 2
            let bodyBottom = h * 0.12
            let bodyHeight = h * 0.62
            let tabHeight = h * 0.14
            let tabWidth = width * 0.42
            let corner = max(1.5, w * 0.085)

            let backTopColor: NSColor
            let backBottomColor: NSColor
            let frontTopColor: NSColor
            let frontBottomColor: NSColor
            let borderColor: NSColor
            let highlightColor: NSColor

            switch theme {
            case .windows:
                backTopColor = NSColor(srgbRed: 0.90, green: 0.67, blue: 0.11, alpha: 1.0)
                backBottomColor = NSColor(srgbRed: 0.78, green: 0.55, blue: 0.07, alpha: 1.0)
                frontTopColor = NSColor(srgbRed: 1.0, green: 0.855, blue: 0.365, alpha: 1.0)
                frontBottomColor = NSColor(srgbRed: 0.945, green: 0.715, blue: 0.155, alpha: 1.0)
                borderColor = NSColor(srgbRed: 0.72, green: 0.50, blue: 0.05, alpha: 0.55)
                highlightColor = NSColor.white.withAlphaComponent(0.45)

            case .ubuntu:
                backTopColor = NSColor(srgbRed: 0.76, green: 0.24, blue: 0.08, alpha: 1.0)
                backBottomColor = NSColor(srgbRed: 0.62, green: 0.18, blue: 0.06, alpha: 1.0)
                frontTopColor = NSColor(srgbRed: 0.953, green: 0.408, blue: 0.184, alpha: 1.0)
                frontBottomColor = NSColor(srgbRed: 0.835, green: 0.255, blue: 0.082, alpha: 1.0)
                borderColor = NSColor(srgbRed: 0.50, green: 0.14, blue: 0.04, alpha: 0.55)
                highlightColor = NSColor.white.withAlphaComponent(0.28)

            case .macOS:
                backTopColor = NSColor(srgbRed: 0.28, green: 0.65, blue: 0.95, alpha: 1.0)
                backBottomColor = NSColor(srgbRed: 0.18, green: 0.52, blue: 0.86, alpha: 1.0)
                frontTopColor = NSColor(srgbRed: 0.45, green: 0.79, blue: 1.0, alpha: 1.0)
                frontBottomColor = NSColor(srgbRed: 0.22, green: 0.61, blue: 0.94, alpha: 1.0)
                borderColor = NSColor(srgbRed: 0.14, green: 0.44, blue: 0.78, alpha: 0.5)
                highlightColor = NSColor.white.withAlphaComponent(0.35)
            }

            // 1. Back plate + folder tab
            let backPath = NSBezierPath()
            let backTop = bodyBottom + bodyHeight
            let tabTop = backTop + tabHeight
            backPath.move(to: NSPoint(x: x + corner, y: bodyBottom))
            backPath.line(to: NSPoint(x: x + width - corner, y: bodyBottom))
            backPath.curve(
                to: NSPoint(x: x + width, y: bodyBottom + corner),
                controlPoint1: NSPoint(x: x + width, y: bodyBottom),
                controlPoint2: NSPoint(x: x + width, y: bodyBottom)
            )
            backPath.line(to: NSPoint(x: x + width, y: backTop - corner))
            backPath.curve(
                to: NSPoint(x: x + width - corner, y: backTop),
                controlPoint1: NSPoint(x: x + width, y: backTop),
                controlPoint2: NSPoint(x: x + width, y: backTop)
            )
            backPath.line(to: NSPoint(x: x + tabWidth + w * 0.07, y: backTop))
            backPath.line(to: NSPoint(x: x + tabWidth, y: tabTop - corner * 0.35))
            backPath.curve(
                to: NSPoint(x: x + tabWidth - corner, y: tabTop),
                controlPoint1: NSPoint(x: x + tabWidth - corner * 0.2, y: tabTop),
                controlPoint2: NSPoint(x: x + tabWidth - corner * 0.5, y: tabTop)
            )
            backPath.line(to: NSPoint(x: x + corner, y: tabTop))
            backPath.curve(
                to: NSPoint(x: x, y: tabTop - corner),
                controlPoint1: NSPoint(x: x, y: tabTop),
                controlPoint2: NSPoint(x: x, y: tabTop)
            )
            backPath.line(to: NSPoint(x: x, y: bodyBottom + corner))
            backPath.curve(
                to: NSPoint(x: x + corner, y: bodyBottom),
                controlPoint1: NSPoint(x: x, y: bodyBottom),
                controlPoint2: NSPoint(x: x, y: bodyBottom)
            )
            backPath.close()

            if let backGrad = NSGradient(starting: backBottomColor, ending: backTopColor) {
                backGrad.draw(in: backPath, angle: 90)
            }

            // 2. Subtle paper sheet peeking out (Windows 11 signature touch)
            if theme == .windows && w >= 24 {
                let sheetRect = NSRect(
                    x: x + width * 0.08,
                    y: bodyBottom + bodyHeight * 0.65,
                    width: width * 0.84,
                    height: bodyHeight * 0.26
                )
                let sheetPath = NSBezierPath(roundedRect: sheetRect, xRadius: corner * 0.45, yRadius: corner * 0.45)
                NSColor.white.withAlphaComponent(0.92).setFill()
                sheetPath.fill()
            }

            // 3. Front flap
            let frontRect = NSRect(
                x: x,
                y: bodyBottom,
                width: width,
                height: bodyHeight * 0.88
            )
            let frontPath = NSBezierPath(roundedRect: frontRect, xRadius: corner, yRadius: corner)
            if let frontGrad = NSGradient(starting: frontBottomColor, ending: frontTopColor) {
                frontGrad.draw(in: frontPath, angle: 90)
            }

            // Top specular highlight inside front flap
            let highlightRect = NSRect(
                x: frontRect.minX + corner * 0.6,
                y: frontRect.maxY - max(1.0, h * 0.03),
                width: frontRect.width - corner * 1.2,
                height: max(0.75, h * 0.025)
            )
            highlightColor.setFill()
            NSBezierPath(roundedRect: highlightRect, xRadius: 1, yRadius: 1).fill()

            // Crisp border
            borderColor.setStroke()
            frontPath.lineWidth = max(0.5, w * 0.022)
            frontPath.stroke()

            return true
        }
        image.isTemplate = false
        return image
    }
}
