import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Encoding and writing images.
enum ImageExport {
    static func data(_ image: CGImage, scale: CGFloat, format: ImageFormat, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, format.utType.identifier as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 72 * scale,
            kCGImagePropertyDPIHeight: 72 * scale,
        ]
        if format != .png { props[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    static func timestampedName(prefix: String, ext: String) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(prefix) \(f.string(from: Date())).\(ext)"
    }

    /// Picks a free file URL in `folder` for `name`.
    static func uniqueURL(in folder: URL, name: String) -> URL {
        let fm = FileManager.default
        var url = folder.appendingPathComponent(name)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var i = 2
        while fm.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) (\(i)).\(ext)")
            i += 1
        }
        return url
    }

    @MainActor
    static func saveToCaptureFolder(_ image: CGImage, scale: CGFloat) throws -> URL {
        let prefs = Preferences.shared
        let folder = prefs.saveFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = uniqueURL(in: folder, name: timestampedName(prefix: "ShareMac", ext: prefs.imageFormat.fileExtension))
        try write(image, scale: scale, to: url, format: prefs.imageFormat)
        return url
    }

    @MainActor
    static func write(_ image: CGImage, scale: CGFloat, to url: URL, format: ImageFormat) throws {
        guard let data = data(image, scale: scale, format: format, quality: Preferences.shared.jpegQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
    }

    /// Shows a save panel and writes the image where the user chose.
    @MainActor
    static func saveAs(_ image: CGImage, scale: CGFloat) {
        NSApp.activate()
        let panel = NSSavePanel()
        let format = Preferences.shared.imageFormat
        panel.allowedContentTypes = ImageFormat.allCases.map(\.utType)
        panel.nameFieldStringValue = timestampedName(prefix: "ShareMac", ext: format.fileExtension)
        panel.directoryURL = Preferences.shared.saveFolder
        panel.level = .modalPanel
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let chosen = ImageFormat.allCases.first { $0.fileExtension == url.pathExtension.lowercased() } ?? format
        do {
            try write(image, scale: scale, to: url, format: chosen)
            History.shared.add(url: url, kind: .image, pixelSize: CGSize(width: image.width, height: image.height))
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    static func load(_ url: URL) -> (CGImage, CGFloat)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let dpi = (props?[kCGImagePropertyDPIWidth] as? Double) ?? 72
        return (image, max(1, CGFloat(dpi / 72).rounded()))
    }
}

enum Clipboard {
    static func copy(_ image: CGImage, scale: CGFloat) {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let pb = NSPasteboard.general
        pb.clearContents()
        if let png = rep.representation(using: .png, properties: [:]) { pb.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { pb.setData(tiff, forType: .tiff) }
    }

    static func copy(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    static func copy(fileURL: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([fileURL as NSURL])
    }
}

@MainActor
enum Sound {
    private static let shutter = NSSound(contentsOfFile: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif", byReference: true)
    private static let beginRecord = NSSound(contentsOfFile: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/begin_record.caf", byReference: true)
    private static let endRecord = NSSound(contentsOfFile: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/end_record.caf", byReference: true)

    static func playShutter() { play(shutter) }
    static func playBeginRecord() { play(beginRecord) }
    static func playEndRecord() { play(endRecord) }

    private static func play(_ sound: NSSound?) {
        guard Preferences.shared.playSound, let sound else { return }
        sound.stop()
        sound.play()
    }
}

/// Runs the user's after-capture tasks (ShareX "After capture tasks").
@MainActor
enum AfterCapture {
    static func process(_ image: CGImage, scale: CGFloat) {
        let prefs = Preferences.shared
        Sound.playShutter()
        var url: URL?
        if prefs.saveToFile {
            do {
                url = try ImageExport.saveToCaptureFolder(image, scale: scale)
                History.shared.add(url: url!, kind: .image, pixelSize: CGSize(width: image.width, height: image.height))
            } catch {
                HUD.show("Couldn't save: \(error.localizedDescription)", symbol: "exclamationmark.triangle")
            }
        }
        if prefs.copyToClipboard { Clipboard.copy(image, scale: scale) }
        if prefs.showQuickAccess {
            QuickAccess.show(.image(image, scale: scale, url: url))
        } else if prefs.copyToClipboard {
            HUD.show("Copied to clipboard", symbol: "doc.on.clipboard")
        }
    }
}
