import AppKit
import Foundation
import Vision

enum ClipboardOCRError: Error {
    case noImage
    case noTextFound
}

/// 100% local, zero-network clipboard image OCR powered by Apple Vision (`VNRecognizeTextRequest`).
/// Never writes temporary files to disk and never sends image data off-device.
///
/// Cold-start `.accurate` Vision graphs can take ~25–30 s on first use in a fresh process, whereas
/// `.fast` runs in ~100 ms cold and warm `.accurate` runs in ~72 ms. To keep `Extract Text` instant:
/// - The first time a clipboard image is detected, we warm `.accurate` silently in the background.
/// - If the user clicks `Extract Text` before warmup finishes, we serve `.fast` (~100 ms) immediately;
///   once warmed, every subsequent extraction runs full `.accurate` in ~72 ms.
enum ClipboardOCRService {
    private static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "heic", "heif", "tiff", "tif", "bmp", "gif",
    ]

    private static let visionLanguageMap: [String: String] = [
        "en": "en-US",
        "de": "de-DE",
        "fr": "fr-FR",
        "es": "es-ES",
        "it": "it-IT",
        "nl": "nl-NL",
        "pt": "pt-BR",
        "pl": "pl-PL",
        "sv": "sv-SE",
        "tr": "tr-TR",
    ]

    private static let maxImageFileBytes: Int64 = 25 * 1024 * 1024
    private static let warmupLock = NSLock()
    private static var warmupStarted = false
    private static var accurateWarmedUp = false
    private static var cachedSupportedAccurateLangs: Set<String>?
    private static var lastCheckedChangeCount: Int = -1
    private static var lastCheckedHasImage: Bool = false

    private static var isAccurateReady: Bool {
        warmupLock.withLock { accurateWarmedUp }
    }

    /// Fast, non-blocking check for whether the system clipboard currently holds an image
    /// or a local `file://` URL pointing to an image/screenshot file.
    static func hasClipboardImage(_ pasteboard: NSPasteboard = .general) -> Bool {
        let changeCount = pasteboard.changeCount
        let cached: Bool? = warmupLock.withLock {
            lastCheckedChangeCount == changeCount ? lastCheckedHasImage : nil
        }
        if let cached {
            return cached
        }
        let hasImg = NSImage.canInit(with: pasteboard) || clipboardImageFileURL(pasteboard) != nil
        warmupLock.withLock {
            lastCheckedChangeCount = changeCount
            lastCheckedHasImage = hasImg
        }
        if hasImg {
            warmUpAccurateInBackgroundIfNeeded()
        }
        return hasImg
    }

    /// Lazily pre-warms Apple Vision's `.accurate` neural graph on a background thread once per launch
    /// only after the user actually has an image on the clipboard (zero overhead for non-OCR users).
    private static func warmUpAccurateInBackgroundIfNeeded() {
        let shouldStart = warmupLock.withLock { () -> Bool in
            if warmupStarted { return false }
            warmupStarted = true
            return true
        }
        guard shouldStart else { return }

        Task.detached(priority: .background) {
            guard let tiny = makeWarmupImage() else { return }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            let supported = Set((try? req.supportedRecognitionLanguages()) ?? [])
            try? VNImageRequestHandler(cgImage: tiny, options: [:]).perform([req])
            warmupLock.withLock {
                cachedSupportedAccurateLangs = supported.isEmpty ? nil : supported
                accurateWarmedUp = true
            }
        }
    }

    private static func makeWarmupImage() -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 32,
            height: 16,
            bitsPerComponent: 8,
            bytesPerRow: 32 * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 16))
        return ctx.makeImage()
    }

    private static func clipboardImageFileURL(_ pasteboard: NSPasteboard) -> URL? {
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] {
            for url in urls where isReadableImageFile(url) {
                return url
            }
        }
        if let raw = pasteboard.string(forType: .string), raw.count <= 4096 {
            for line in raw.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.lowercased().hasPrefix("file://"),
                      let url = URL(string: trimmed),
                      isReadableImageFile(url) else {
                    continue
                }
                return url
            }
        }
        return nil
    }

    private static func isReadableImageFile(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        if let host = url.host, !host.isEmpty, host.lowercased() != "localhost" {
            return false
        }
        let ext = url.pathExtension.lowercased()
        guard supportedImageExtensions.contains(ext) else { return false }
        guard FileManager.default.isReadableFile(atPath: url.path) else { return false }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = (attrs[.size] as? NSNumber)?.int64Value,
           size > maxImageFileBytes {
            return false
        }
        return true
    }

    private enum ClipboardImagePayload: Sendable {
        case cgImage(CGImage)
        case fileURL(URL)
    }

    private static func readClipboardPayload(_ pasteboard: NSPasteboard) -> ClipboardImagePayload? {
        if let img = NSImage(pasteboard: pasteboard),
           let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return .cgImage(cg)
        }
        if let url = clipboardImageFileURL(pasteboard) {
            return .fileURL(url)
        }
        return nil
    }

    /// Downscales ultra-high-DPI multi-monitor Retina screenshots (>2048 px) so OCR stays fast.
    private static func downscaleIfHuge(_ image: CGImage, maxDimension: Int) -> CGImage {
        let maxSide = max(image.width, image.height)
        guard maxSide > maxDimension else { return image }
        let scale = Double(maxDimension) / Double(maxSide)
        let newW = max(1, Int(Double(image.width) * scale))
        let newH = max(1, Int(Double(image.height) * scale))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: newW,
            height: newH,
            bitsPerComponent: 8,
            bytesPerRow: newW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage() ?? image
    }

    /// Extracts text from the current clipboard image off the main actor using Apple Vision.
    static func extractTextFromClipboard(preferredLanguages: [String]) async throws -> String {
        guard let payload = readClipboardPayload(.general) else {
            throw ClipboardOCRError.noImage
        }

        warmUpAccurateInBackgroundIfNeeded()
        let useAccurate = isAccurateReady
        let mappedLangs = preferredLanguages.compactMap { visionLanguageMap[$0.lowercased()] }

        return try await Task.detached(priority: .userInitiated) {
            let rawCG: CGImage
            switch payload {
            case .cgImage(let cg):
                rawCG = cg
            case .fileURL(let url):
                guard let img = NSImage(contentsOf: url),
                      let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    throw ClipboardOCRError.noImage
                }
                rawCG = cg
            }
            let cgImage = downscaleIfHuge(rawCG, maxDimension: 2048)

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = useAccurate ? .accurate : .fast
            request.usesLanguageCorrection = true

            if !mappedLangs.isEmpty {
                let supportedSet: Set<String>?
                if useAccurate {
                    supportedSet = warmupLock.withLock { cachedSupportedAccurateLangs }
                } else {
                    let fastSupported = Set((try? request.supportedRecognitionLanguages()) ?? [])
                    supportedSet = fastSupported.isEmpty ? nil : fastSupported
                }
                if let supportedSet {
                    let valid = mappedLangs.filter { supportedSet.contains($0) }
                    if !valid.isEmpty {
                        request.recognitionLanguages = valid
                    }
                } else {
                    request.recognitionLanguages = mappedLangs
                }
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])

            let observations = request.results ?? []
            let lines = observations.compactMap { obs -> String? in
                let candidate = obs.topCandidates(1).first?.string
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (candidate?.isEmpty == false) ? candidate : nil
            }
            let joined = lines.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !joined.isEmpty else {
                throw ClipboardOCRError.noTextFound
            }
            return joined
        }.value
    }
}
