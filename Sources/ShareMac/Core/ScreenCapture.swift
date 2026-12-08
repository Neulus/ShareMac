import AppKit
import ScreenCaptureKit

/// A display frozen at the moment the capture was triggered.
struct FrozenDisplay {
    let screen: NSScreen
    let display: SCDisplay
    let image: CGImage
    /// Screen frame in global Cocoa coordinates (origin bottom-left of the primary display).
    var frame: CGRect { screen.frame }
    var pixelScale: CGFloat { CGFloat(image.width) / screen.frame.width }
}

/// An on-screen window that the region selector can snap to.
struct WindowInfo {
    let id: CGWindowID
    /// Window frame in global Cocoa coordinates.
    let frame: CGRect
    let ownerName: String
    let title: String
}

enum CaptureError: LocalizedError {
    case permissionDenied
    case noDisplay
    case windowNotFound

    var errorDescription: String? {
        switch self {
        case .permissionDenied: "ShareMac needs Screen Recording permission. Enable it in System Settings › Privacy & Security › Screen & System Audio Recording, then try again."
        case .noDisplay: "No display is available for capture."
        case .windowNotFound: "That window is no longer available."
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static var withMouse: NSScreen? {
        let p = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(p, $0.frame, false) } ?? main
    }
}

/// Converts between CoreGraphics global coordinates (top-left origin) and Cocoa (bottom-left origin).
enum ScreenGeometry {
    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func cocoaRect(fromCG r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Converts a Cocoa global rect to the top-left-origin local space of `screen`.
    static func local(_ r: CGRect, in screen: NSScreen) -> CGRect {
        CGRect(x: r.minX - screen.frame.minX, y: screen.frame.maxY - r.maxY, width: r.width, height: r.height)
    }

    /// Converts a top-left-origin rect local to `screen` into a Cocoa global rect.
    static func global(_ r: CGRect, in screen: NSScreen) -> CGRect {
        CGRect(x: screen.frame.minX + r.minX, y: screen.frame.maxY - r.maxY, width: r.width, height: r.height)
    }
}

enum ScreenCapture {
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    @MainActor
    static func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        // Shows the system prompt (first time) or does nothing; either way we explain what to do.
        _ = CGRequestScreenCaptureAccess()
        return CGPreflightScreenCaptureAccess()
    }

    /// Captures every display as it looks right now.
    @MainActor
    static func freezeDisplays(only screen: NSScreen? = nil) async throws -> [FrozenDisplay] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let showCursor = Preferences.shared.showCursor
        let screens = screen.map { [$0] } ?? NSScreen.screens
        var result: [FrozenDisplay] = []
        for screen in screens {
            guard let id = screen.displayID, let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.width = Int(filter.contentRect.width * scale)
            config.height = Int(filter.contentRect.height * scale)
            config.showsCursor = showCursor
            config.captureResolution = .best
            config.colorSpaceName = CGColorSpace.sRGB
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            result.append(FrozenDisplay(screen: screen, display: display, image: image))
        }
        if result.isEmpty { throw CaptureError.noDisplay }
        return result
    }

    /// Visible windows, front to back, excluding ShareMac's own.
    static func visibleWindows() -> [WindowInfo] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
        let pid = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let layer = info[kCGWindowLayer as String] as? Int, layer >= 0, layer < 1000,
                  let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner != pid,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width > 40, bounds.height > 20
            else { return nil }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha < 0.05 { return nil }
            return WindowInfo(id: id, frame: ScreenGeometry.cocoaRect(fromCG: bounds),
                              ownerName: info[kCGWindowOwnerName as String] as? String ?? "",
                              title: info[kCGWindowName as String] as? String ?? "")
        }
    }

    /// Captures a single window by itself, including parts hidden behind other windows.
    @MainActor
    static func captureWindow(_ id: CGWindowID) async throws -> (CGImage, CGFloat) {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw CaptureError.windowNotFound }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        config.ignoreShadowsSingleWindow = !Preferences.shared.windowShadow
        config.shouldBeOpaque = false
        config.width = Int(filter.contentRect.width * scale)
        config.height = Int(filter.contentRect.height * scale)
        config.showsCursor = false
        config.captureResolution = .best
        config.colorSpaceName = CGColorSpace.sRGB
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return (image, scale)
    }
}

extension CGImage {
    func cropped(toPoints rect: CGRect, scale: CGFloat) -> CGImage? {
        let px = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
            .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !px.isEmpty else { return nil }
        return cropping(to: px)
    }
}

extension CGContext {
    /// Draws an image upright in a context whose y axis points down.
    func drawFlipped(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}
