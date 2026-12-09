import UIKit
import Vision

/// Fotoğraftaki barkodu ve yazıları telefonun üzerinde okur.
enum Recognizer {
    struct Reading {
        var barcode: String?
        var text: String
    }

    static func read(_ image: UIImage) async -> Reading {
        guard let cg = image.cgImage else { return Reading(barcode: nil, text: "") }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let barcodes = VNDetectBarcodesRequest()
                barcodes.symbologies = [.ean13, .ean8, .upce]
                let words = VNRecognizeTextRequest()
                words.recognitionLevel = .accurate
                words.automaticallyDetectsLanguage = true

                let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
                try? handler.perform([barcodes])
                try? handler.perform([words])

                // En büyük yazılar çoğunlukla sanatçı ve albüm adıdır.
                let lines = (words.results ?? [])
                    .sorted { $0.boundingBox.height > $1.boundingBox.height }
                    .prefix(3)
                    .compactMap { $0.topCandidates(1).first?.string }

                continuation.resume(returning: Reading(barcode: barcodes.results?.first?.payloadStringValue,
                                                       text: lines.joined(separator: " ")))
            }
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
