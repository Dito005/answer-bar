import AppKit
import CoreGraphics
import ScreenCaptureKit

enum ScreenGrabber {
    static func jpeg() async throws -> Data {
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
            throw AnswerError.failed("Allow Answer Bar in System Settings → Privacy & Security → Screen Recording, then press ⌘⌥ again.")
        }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else {
            throw AnswerError.failed("Couldn’t find a screen to capture.")
        }
        let image: CGImage = try await withCheckedThrowingContinuation { continuation in
            SCScreenshotManager.captureImage(in: screen.frame) { image, error in
                if let image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: error ?? AnswerError.failed("The screen capture failed."))
                }
            }
        }
        let nsImage = NSImage(cgImage: image, size: screen.frame.size)
        guard let data = ClipboardImages.jpegData(from: nsImage) else {
            throw AnswerError.failed("Couldn’t read the screen capture.")
        }
        return data
    }
}
