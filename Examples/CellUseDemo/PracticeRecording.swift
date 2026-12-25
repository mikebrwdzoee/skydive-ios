import AVFoundation
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// Photos owns the picked file. Retain a separate temporary copy only during review.
// The lifetime of an in-flight reader keeps the copy valid while a seek finishes.
final class PracticeRecording: Transferable, Sendable {
    let url: URL
    private init(url: URL) { self.url = url }
    deinit { try? FileManager.default.removeItem(at:url) }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType:.movie) { file in
            let manager = FileManager.default
            let url = manager.temporaryDirectory
                .appendingPathComponent("Skydive-replay-" + UUID().uuidString)
                .appendingPathExtension(file.file.pathExtension.isEmpty ? "mov" : file.file.pathExtension)
            try manager.copyItem(at:file.file,to:url)
            return PracticeRecording(url:url)
        }
    }

    func duration() async throws -> Double {
        let duration = try await AVURLAsset(url:url).load(.duration)
        let seconds = duration.seconds
        guard seconds.isFinite && seconds >= 0.5 else { throw CocoaError(.fileReadCorruptFile) }
        return seconds
    }

    // One decoder per review pass. No audio, network requests or frame backlog.
    func review(from start: Double, through end: Double, advance: Bool,
                show: @MainActor @Sendable (CGImage, Double) async throws -> Void) async throws {
        defer { withExtendedLifetime(self) {} }
        let generator = AVAssetImageGenerator(asset:AVURLAsset(url:url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width:2160,height:4096)
        generator.requestedTimeToleranceBefore = CMTime(value:1,timescale:20)
        generator.requestedTimeToleranceAfter = CMTime(value:1,timescale:20)
        var second = start
        while !Task.isCancelled {
            let result = try await generator.image(at:CMTime(seconds:second,preferredTimescale:600))
            try Task.checkCancellation()
            guard result.image.height > result.image.width,
                  result.image.height <= 3 * result.image.width, result.image.width >= 320
            else { throw CocoaError(.fileReadUnsupportedScheme) }
            try await show(result.image,second)
            guard advance && second < end else { return }
            second = min(end,second+0.5)
            try await Task.sleep(for:.milliseconds(500))
        }
    }
}
