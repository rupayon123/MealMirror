@preconcurrency import Vision
import CoreImage
import Foundation
import ImageIO
import UIKit
import VisionKit
import MealCore
#if DEBUG
import OSLog
#endif

struct MealAnalysisEngine {
    func analyze(
        source: MealInputSource,
        demoMeal: DemoMeal,
        description: String,
        referenceItemPresent: Bool,
        foodImages: [UIImage],
        labelImage: UIImage?,
        language: AppLanguage
    ) async -> MealAnalysis {
        switch source {
        case .demo:
            return demoMeal.analysis(description: description, referenceItemPresent: referenceItemPresent)
        case .labelOnly:
            guard let labelImage else {
                var analysis = MealAnalysis.empty()
                analysis.source = .labelOnly
                analysis.labelTextStatus = .unavailable
                return analysis
            }
            // Even if foodImages are supplied, this explicit route reads only the label.
            return await analyzeLabel(labelImage, language: language)
        case .manual, .personalPhoto:
            let hasFoodPhoto = source == .personalPhoto && !foodImages.isEmpty
            let bundled: BundledDishRecognizer.Result = if hasFoodPhoto {
                await BundledDishRecognizer.shared.inspect(foodImages.compactMap { image in
                    image.cgImage.map { .init(raster: $0, orientation: image.imageOrientation.cgImagePropertyOrientation) }
                }, photoCount: foodImages.count)
            } else {
                .notConfigured
            }
            guard !Task.isCancelled else { return .empty() }
            let photoAI: PhotoAIStatus
            let visionStatus: VisionStatus
            switch bundled {
            case let .photo(status):
                // When a trained bundle is configured, respect its rejection or failure.
                // A broad Apple photo guess must not overwrite an unknown decision.
                photoAI = status
                visionStatus = .notRun
            case .notConfigured:
                // The current Apple path remains the comparator until a real bundle is accepted.
                photoAI = hasFoodPhoto ? await LocalPhotoAI.inspect(foodImages, locale: language.locale) : .notRun
                guard !Task.isCancelled else { return .empty() }
                visionStatus = hasFoodPhoto && !photoAI.usedLocalModel ? await VisionPhotoInspector.inspect(foodImages) : .notRun
            }
            guard !Task.isCancelled else { return .empty() }
            let labelInspection: LabelInspectionResult = if source == .personalPhoto, let labelImage {
                await VisionLabelInspector.inspectEvidence(labelImage)
            } else {
                LabelInspectionResult(status: .notRun, evidence: nil)
            }
            let labelTextStatus = labelInspection.status
            guard !Task.isCancelled else { return .empty() }
            let catalog = LocalizationCatalog.shared
            let describedComponents = MealIngredientCatalog.components(
                matching: description,
                locale: language.locale,
                localizedKeyword: { catalog.text($0, language: language) }
            )
            .map { matched in
                var candidate = matched
                // A food word can be part of a negation or a different recipe
                // (for example, "no rice" or "apple pie"). A text match alone
                // must never create a carbohydrate total for a real meal.
                candidate.isIncluded = false
                return candidate
            }
            let describedIDs = Set(describedComponents.map(\.id))
            let visualLabels: [String] = if case let .inspected(labels) = visionStatus {
                labels
            } else {
                []
            }
            let photoClues = PhotoCluePolicy.components(
                matching: visualLabels,
                locale: language.locale,
                localizedKeyword: { catalog.text($0, language: language) }
            )
            let visualMatches = photoClues
            .filter { !describedIDs.contains($0.id) }
            .map { component in
                MealComponent(
                    id: component.id,
                    name: component.name,
                    detail: component.detail,
                    carbohydrates: component.baselineCarbohydrates,
                    symbol: component.symbol,
                    signal: "Possible photo match",
                    nameTreatment: component.nameTreatment,
                    detailTreatment: component.detailTreatment,
                    signalTreatment: .localizedCatalog,
                    portion: component.portion,
                    isIncluded: false
                )
            }
            // Vision's general-purpose classifier can return unrelated scene
            // labels for a meal photo. Keep those raw labels out of the review
            // trail; show only food names that mapped to a local food reference.
            let reviewVisionStatus: VisionStatus = switch visionStatus {
            case .notRun:
                .notRun
            case .unavailable:
                .unavailable
            case .inspected:
                .inspected(labels: photoClues.map(\.name))
            }
            let components = describedComponents + visualMatches
            let hasVisualMatches = !photoClues.isEmpty
            let methodNote: String
            if !photoAI.names.isEmpty {
                methodNote = "Food names only. Check each name against your photo; no carbohydrate amount comes from these clues."
            } else if photoAI.usedLocalModel {
                methodNote = "No clear food clues found in this photo."
            } else if hasVisualMatches {
                methodNote = "On-device Vision suggested possible food names. Photo suggestions start excluded. Add only foods you recognize; the photo does not determine portions or carbohydrate values."
            } else if components.isEmpty {
                if case .unavailable = visionStatus {
                    methodNote = "Photo selected; inspection unavailable"
                } else {
                    methodNote = "Nothing matched a food in the local list yet. Add only foods you recognize or a trusted carbohydrate value."
                }
            } else {
                methodNote = "Add the foods you recognize to build an inspectable carbohydrate range."
            }
            var analysis = MealAnalysis(
                title: hasVisualMatches || !photoAI.names.isEmpty ? "Possible foods to check" : (components.isEmpty ? "Add a little more detail" : "Your meal review"),
                description: description,
                source: source,
                components: components,
                referenceItemPresent: referenceItemPresent,
                visionStatus: reviewVisionStatus,
                labelTextStatus: labelTextStatus,
                methodNote: methodNote,
                uncertaintyNote: hasVisualMatches
                    ? "A photo can miss hidden ingredients and cannot reliably establish a mixed dish, recipe, or serving size. Confirm each item and portion; check a trusted label or reference when available."
                    : components.isEmpty
                    ? "Add a carbohydrate amount from a package label or trusted source, go back and describe the meal in more detail, or choose an optional Practice meal."
                    : "Confirm whether each item belongs in the total, then choose the closest portion. These local reference ranges are a starting point—not a substitute for a product label or your own trusted carb-counting method.",
                photoAI: photoAI
            )
            analysis.labelEvidence = labelInspection.evidence
            return analysis
        }
    }

    /// Explicit label-only entry: never classifies a label as a food photograph.
    func analyzeLabel(_ image: UIImage, language: AppLanguage) async -> MealAnalysis {
        let inspection = await VisionLabelInspector.inspectEvidence(image)
        guard !Task.isCancelled else { return .empty() }
        var analysis = MealAnalysis(
            title: "Your meal review", description: "", source: .labelOnly,
            components: [], referenceItemPresent: false, visionStatus: .notRun,
            labelTextStatus: inspection.status,
            methodNote: "Check the label and serving before adding an amount.",
            uncertaintyNote: "Use a package label or another trusted source. This field records carbohydrates only; it never calculates insulin.",
            photoAI: .notRun
        )
        analysis.labelEvidence = inspection.evidence
        return analysis
    }
}

enum MealPhotoPreparation {
    static func downsampledImageAsync(from data: Data, maxPixelSize: Int = 1_800) async -> UIImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: downsampledImage(from: data, maxPixelSize: maxPixelSize))
            }
        }
    }

    static func downsampledImage(from data: Data, maxPixelSize: Int = 1_800) -> UIImage? {
        // Reject invalid limits and keep decoded previews within the app's
        // largest intentional label-photo size.
        guard !data.isEmpty, (1...2_400).contains(maxPixelSize) else { return nil }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              cgImage.width > 0, cgImage.height > 0,
              max(cgImage.width, cgImage.height) <= maxPixelSize else { return nil }
        return UIImage(cgImage: cgImage)
    }

    static func downsampledImage(from image: UIImage, maxPixelSize: CGFloat = 1_800) -> UIImage? {
        guard maxPixelSize.isFinite, maxPixelSize > 0,
              image.scale.isFinite, image.scale > 0 else { return nil }

        // UIKit's thumbnail preparer returns nil for a CIImage-backed UIImage.
        // Never pass the unprepared original to the preview or Vision.
        if let ciImage = image.ciImage {
            let extent = ciImage.extent
            guard !extent.isNull, !extent.isInfinite,
                  extent.width.isFinite, extent.height.isFinite,
                  extent.width > 0, extent.height > 0,
                  extent.width * extent.height <= 50_000_000 else { return nil }
            let scale = min(1, maxPixelSize / max(extent.width, extent.height))
            // Align the crop before scaling so integral render bounds do not
            // add a pixel for a negative fractional origin and exceed the limit.
            let normalizedImage = ciImage.transformed(by: CGAffineTransform(
                translationX: -extent.minX, y: -extent.minY
            ))
            let scaledImage = normalizedImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let cgImage = CIContext(options: [.cacheIntermediates: false])
                .createCGImage(scaledImage, from: scaledImage.extent),
                  max(CGFloat(cgImage.width), CGFloat(cgImage.height)) <= maxPixelSize else {
                return nil
            }
            return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
        }

        // Preserve the original raster when it already meets the limit.
        // Photos import does not upscale these images either.
        if let pixels = image.cgImage,
           pixels.width > 0, pixels.height > 0,
           max(CGFloat(pixels.width), CGFloat(pixels.height)) <= maxPixelSize {
            return image
        }

        // preparingThumbnail's size is in points; Vision receives CGImage pixels.
        let pointLimit = maxPixelSize / max(image.scale, 1)
        guard let thumbnail = image.preparingThumbnail(
            of: CGSize(width: pointLimit, height: pointLimit)
        ), let cgImage = thumbnail.cgImage,
              max(CGFloat(cgImage.width), CGFloat(cgImage.height)) <= maxPixelSize else {
            return nil
        }
        return thumbnail
    }

    static func downsampledImageAsync(from image: UIImage, maxPixelSize: CGFloat = 1_800) async -> UIImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: downsampledImage(from: image, maxPixelSize: maxPixelSize))
            }
        }
    }
}

enum VisionPhotoInspector {
    static func inspect(_ images: [UIImage]) async -> VisionStatus {
        guard !images.isEmpty else { return .notRun }
        let boxedImages = images.map(SendablePhoto.init)
        return await withTaskGroup(of: VisionStatus.self) { group in
            for boxedImage in boxedImages {
                group.addTask { await inspect(boxedImage.image) }
            }

            var labels: [String] = []
            var seen = Set<String>()
            var hadUnavailableView = false
            for await result in group {
                switch result {
                case let .inspected(viewLabels):
                    for label in viewLabels where seen.insert(label.lowercased()).inserted {
                        labels.append(label)
                    }
                case .unavailable, .notRun:
                    hadUnavailableView = true
                }
            }
            // A partial inspection must not be presented as a complete meal scan.
            return hadUnavailableView ? .unavailable : .inspected(labels: labels)
        }
    }

    static func inspect(_ image: UIImage?) async -> VisionStatus {
        guard let image, let cgImage = image.cgImage else {
            VisionPhotoTerminalLog.record(.missingCGImage)
            return .unavailable
        }

        let cancellation = VisionCancellationLatch<VisionStatus>(didCancel: {
            VisionPhotoTerminalLog.record(.cancelled)
        })
        return await withTaskCancellationHandler {
            await performInspection(image: image, cgImage: cgImage, cancellation: cancellation)
        } onCancel: {
            cancellation.cancel()
        }
    }

    private static func performInspection(
        image: UIImage,
        cgImage: CGImage,
        cancellation: VisionCancellationLatch<VisionStatus>
    ) async -> VisionStatus {
        return await withCheckedContinuation { continuation in
            let gate = VisionContinuationGate(continuation: continuation, fallback: .unavailable)
            guard cancellation.register(gate) else { return }
            // Keep the meal flow usable if Vision never calls back. The gate
            // ignores a late result and cancels any still-running request.
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
                if gate.cancelAndResume() {
                    VisionPhotoTerminalLog.record(.deadline)
                }
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNClassifyImageRequest { request, error in
                    guard error == nil else {
                        if gate.resume(with: .unavailable) {
                            VisionPhotoTerminalLog.record(.callbackError, errorCode: error.map { ($0 as NSError).code } ?? 0)
                        }
                        return
                    }

                    let observations = (request.results ?? [])
                        .compactMap { $0 as? VNClassificationObservation }
#if targetEnvironment(simulator)
                    // iOS 26.5 Simulator returned this same scene sequence for
                    // three different bundled meal photos. Its GPU request also
                    // failed to create an Espresso context. Do not present this
                    // known broken result as a successful photo inspection.
                    let brokenSimulatorLabels = ["outdoor", "night_sky", "sky", "celestial_body", "moon"]
                    if Array(observations.prefix(5).map(\.identifier)) == brokenSimulatorLabels {
                        if gate.resume(with: .unavailable) {
                            VisionPhotoTerminalLog.record(.knownSimulatorResultRejected)
                        }
                        return
                    }
#endif
                    // A scene label such as "apple" can describe an object or
                    // brand instead of a meal. Require Vision's broad food
                    // label before offering any ingredient clues. A clue
                    // still starts excluded from every carbohydrate total.
                    guard observations.contains(where: {
                        $0.identifier == "food" && $0.confidence >= 0.10
                    }) else {
                        if gate.resume(with: .inspected(labels: [])) {
                            VisionPhotoTerminalLog.record(.inspectedEmpty)
                        }
                        return
                    }
                    var seen = Set<String>()
                    let labels = observations
                        .filter { $0.confidence >= 0.08 }
                        .prefix(12)
                        .compactMap { observation -> String? in
                            let label = observation.identifier
                                .split(separator: ",")
                                .last
                                .map(String.init)?
                                .replacingOccurrences(of: "_", with: " ")
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let label, !label.isEmpty,
                                  seen.insert(label.lowercased()).inserted else { return nil }
                            return label
                        }
                    if gate.resume(with: .inspected(labels: labels)) {
                        VisionPhotoTerminalLog.record(labels.isEmpty ? .inspectedEmpty : .inspectedLabels)
                    }
                }
                guard gate.register(request) else { return }
#if targetEnvironment(simulator)
                // Ask Vision which devices support this request, then prefer
                // its CPU path in Simulator when one is available.
                if let supportedDevices = try? request.supportedComputeStageDevices,
                   let cpuDevice = supportedDevices[.main]?.first(where: {
                    if case .cpu = $0 { true } else { false }
                }) {
                    request.setComputeDevice(cpuDevice, for: .main)
                }
#endif

                let handler = VNImageRequestHandler(
                    cgImage: cgImage,
                    orientation: image.imageOrientation.cgImagePropertyOrientation,
                    options: [:]
                )

                do {
                    try handler.perform([request])
                } catch {
                    if gate.resume(with: .unavailable) {
                        VisionPhotoTerminalLog.record(.performError, errorCode: (error as NSError).code)
                    }
                }
            }
        }
    }
}

// Fixed photo-only diagnostic fields. Never pass image content, labels, OCR,
// filenames, identifiers, descriptions, error domains or raw error messages.
private enum VisionPhotoTerminalReason: String, Sendable {
    case missingCGImage = "missing_cgimage"
    case callbackError = "callback_error"
    case knownSimulatorResultRejected = "known_simulator_result_rejected"
    case performError = "perform_error"
    case deadline
    case cancelled
    case inspectedEmpty = "inspected_empty"
    case inspectedLabels = "inspected_labels"
}

private enum VisionPhotoTerminalLog {
    #if DEBUG
    private static let logger = Logger(subsystem: "com.mealmirror.swiftchallenge", category: "VisionPhoto")
    #endif

    static func record(_ reason: VisionPhotoTerminalReason, errorCode: Int = 0) {
        #if DEBUG
        logger.notice("photo_terminal reason=\(reason.rawValue, privacy: .public) error_code=\(errorCode, privacy: .public)")
        #endif
    }
}

private struct SendablePhoto: @unchecked Sendable {
    let image: UIImage
}

fileprivate struct LabelInspectionResult: Sendable {
    let status: LabelTextStatus
    let evidence: LabelEvidence?
    static var unavailable: Self { Self(status: .unavailable, evidence: nil) }
}

enum VisionLabelInspector {
    static func inspect(_ image: UIImage) async -> LabelTextStatus {
        await inspectEvidence(image).status
    }

    fileprivate static func inspectEvidence(_ image: UIImage) async -> LabelInspectionResult {
        guard !Task.isCancelled else { return .unavailable }
        if #available(iOS 26, *) {
            let structured = await inspectDocument(image)
            guard !Task.isCancelled else { return .unavailable }
            if let evidence = structured.evidence, !evidence.regions.isEmpty || !evidence.tables.isEmpty {
                return structured
            }
        }
        guard let cgImage = image.cgImage, ImageAnalyzer.isSupported else {
            return await inspectSpatialText(image)
        }
        // Keep structured cells when available. Live Text supplies display text
        // only: it cannot establish a serving, a checked value or cell geometry.
        let liveText = await inspectLiveText(cgImage, orientation: image.imageOrientation.cgImagePropertyOrientation)
        guard !Task.isCancelled else { return .unavailable }
        if case let .read(lines) = liveText.status, !lines.isEmpty { return liveText }

        let spatial = await inspectSpatialText(image)
        guard !Task.isCancelled else { return .unavailable }
        // Distinguish a completed, empty read from an unavailable recognizer.
        if case .unavailable = spatial.status, case .read = liveText.status { return liveText }
        return spatial
    }

    private static func inspectLiveText(
        _ image: CGImage, orientation: CGImagePropertyOrientation
    ) async -> LabelInspectionResult {
        let gate = LabelDocumentGate()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard gate.register(continuation) else { return }
                let worker = Task {
                    do {
                        try Task.checkCancellation()
                        let result = try await ImageAnalyzer().analyze(
                            image, orientation: orientation, configuration: .init(.text)
                        )
                        try Task.checkCancellation()
                        var lines: [String] = []
                        var truncated = false
                        result.transcript.enumerateLines { line, stop in
                            let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !text.isEmpty else { return }
                            guard lines.count < 24 else { truncated = true; stop = true; return }
                            // Never present a partial numeric line as its full transcription.
                            guard text.unicodeScalars.prefix(513).count <= 512 else { truncated = true; return }
                            lines.append(text)
                        }
                        let evidence = LabelEvidence(route: .liveText, regions: [], isTruncated: truncated)
                        gate.finish(LabelInspectionResult(status: .read(lines: lines), evidence: evidence))
                    } catch { gate.finish(.unavailable) }
                }
                gate.register(worker: worker)
                let timer = Task {
                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                    gate.finish(.unavailable)
                }
                gate.register(timer: timer)
            }
        } onCancel: { gate.finish(.unavailable) }
    }

    private static func inspectSpatialText(_ image: UIImage) async -> LabelInspectionResult {
        guard !Task.isCancelled, let cgImage = image.cgImage else { return .unavailable }
        let cancellation = VisionCancellationLatch<LabelInspectionResult>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let gate = VisionContinuationGate(continuation: continuation, fallback: LabelInspectionResult.unavailable)
                guard cancellation.register(gate) else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 12) { gate.cancelAndResume() }
                DispatchQueue.global(qos: .userInitiated).async {
                    let request = VNRecognizeTextRequest { request, error in
                        guard error == nil else { gate.resume(with: .unavailable); return }
                        let observations = (request.results ?? []).compactMap { $0 as? VNRecognizedTextObservation }
                        var regions: [LabelTextRegion] = []
                        var truncated = observations.count > 128
                        for (index, observation) in observations.prefix(128).enumerated() {
                            guard let raw = observation.topCandidates(1).first?.string else { continue }
                            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !text.isEmpty else { continue }
                            if text.count > 512 { truncated = true }
                            let box = observation.boundingBox
                            regions.append(LabelTextRegion(id: "ocr-\(index)", text: String(text.prefix(512)),
                                                           x: Double(box.minX), y: Double(box.minY), width: Double(box.width), height: Double(box.height)))
                        }
                        let evidence = LabelEvidence(route: .spatialOCR, regions: regions, isTruncated: truncated)
                        gate.resume(with: LabelInspectionResult(status: .read(lines: Array(regions.prefix(24).map(\.text))), evidence: evidence))
                    }
                    request.recognitionLevel = .accurate
                    request.automaticallyDetectsLanguage = true
                    request.usesLanguageCorrection = false
                    guard gate.register(request) else { return }
                    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: image.imageOrientation.cgImagePropertyOrientation, options: [:])
                    do { try handler.perform([request]) }
                    catch { gate.resume(with: .unavailable) }
                }
            }
        } onCancel: { cancellation.cancel() }
    }

    @available(iOS 26, *)
    private static func inspectDocument(_ image: UIImage) async -> LabelInspectionResult {
        guard let cgImage = image.cgImage else { return .unavailable }
        let gate = LabelDocumentGate()
        let orientation = image.imageOrientation.cgImagePropertyOrientation
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard gate.register(continuation) else { return }
                let worker = Task {
                    do {
                        try Task.checkCancellation()
                        var request = RecognizeDocumentsRequest()
                        request.textRecognitionOptions.automaticallyDetectLanguage = true
                        request.textRecognitionOptions.useLanguageCorrection = false
                        request.textRecognitionOptions.maximumCandidateCount = 1
                        request.barcodeDetectionOptions.enabled = false
                        let observations = try await request.perform(on: cgImage, orientation: orientation)
                        try Task.checkCancellation()
                        var regions: [LabelTextRegion] = []
                        var cells: [LabelTableCell] = []
                        var truncated = observations.count > 4
                        for (documentIndex, observation) in observations.prefix(4).enumerated() {
                            let document = observation.document
                            for (index, paragraph) in document.paragraphs.enumerated() {
                                if regions.count == 128 { truncated = true; break }
                                let raw = paragraph.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !raw.isEmpty else { continue }
                                if raw.count > 512 { truncated = true }
                                if let region = documentRegion(id: "doc-\(documentIndex)-\(index)", text: String(raw.prefix(512)), points: paragraph.boundingRegion.normalizedPoints.map { CGPoint(x: Double($0.x), y: Double($0.y)) }) {
                                    regions.append(region)
                                }
                            }
                            if document.tables.count > 8 { truncated = true }
                            for (tableIndex, table) in document.tables.prefix(8).enumerated() {
                                let tableID = "table-\(documentIndex)-\(tableIndex)"
                                var seen = Set<String>()
                                // A merged cell can appear in more than one row. Retain its ranges once.
                                for row in table.rows {
                                    for cell in row {
                                        let key = "\(cell.rowRange)-\(cell.columnRange)"
                                        guard seen.insert(key).inserted else { continue }
                                        if cells.count == 128 { truncated = true; break }
                                        let raw = cell.content.text.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if raw.count > 512 { truncated = true }
                                        guard !raw.isEmpty,
                                              let region = documentRegion(id: tableID + "-" + key, text: String(raw.prefix(512)), points: cell.content.boundingRegion.normalizedPoints.map { CGPoint(x: Double($0.x), y: Double($0.y)) }) else { continue }
                                        cells.append(LabelTableCell(tableID: tableID, rows: cell.rowRange, columns: cell.columnRange, region: region))
                                    }
                                    if cells.count == 128 { truncated = true; break }
                                }
                            }
                        }
                        let evidence = LabelEvidence(route: .structuredDocuments, regions: regions, tables: cells, isTruncated: truncated)
                        let displayText = regions.isEmpty ? cells.map { $0.region.text } : regions.map(\.text)
                        gate.finish(LabelInspectionResult(status: .read(lines: Array(displayText.prefix(24))), evidence: evidence))
                    } catch { gate.finish(.unavailable) }
                }
                gate.register(worker: worker)
                let timer = Task {
                    do { try await Task.sleep(for: .seconds(12)) } catch { return }
                    gate.finish(.unavailable)
                }
                gate.register(timer: timer)
            }
        } onCancel: { gate.finish(.unavailable) }
    }

    private static func documentRegion(id: String, text: String, points: [CGPoint]) -> LabelTextRegion? {
        guard !points.isEmpty, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let x = points.map(\.x).min()!, y = points.map(\.y).min()!
        let right = points.map(\.x).max()!, top = points.map(\.y).max()!
        guard x >= 0, y >= 0, right <= 1, top <= 1, right > x, top > y else { return nil }
        return LabelTextRegion(id: id, text: text, x: Double(x), y: Double(y), width: Double(right-x), height: Double(top-y))
    }
}

/// Caller deadline and cancellation return promptly even if the OS worker is slow.
/// Cancellation is requested asynchronously; this does not prove OS compute stopped.
private final class LabelDocumentGate: @unchecked Sendable {
    private let lock = NSLock()
    private var result: LabelInspectionResult?
    private var continuation: CheckedContinuation<LabelInspectionResult, Never>?
    private var worker: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    func register(_ value: CheckedContinuation<LabelInspectionResult, Never>) -> Bool {
        lock.lock()
        let completed = result
        if completed == nil { continuation = value }
        lock.unlock()
        if let completed { value.resume(returning: completed) }
        return completed == nil
    }
    func register(worker value: Task<Void, Never>) { register(value, isTimer: false) }
    func register(timer value: Task<Void, Never>) { register(value, isTimer: true) }
    private func register(_ value: Task<Void, Never>, isTimer: Bool) {
        lock.lock()
        let pending = result == nil
        if pending { if isTimer { timer = value } else { worker = value } }
        lock.unlock()
        if !pending { Self.cancel(value) }
    }
    func finish(_ value: LabelInspectionResult) {
        lock.lock()
        guard result == nil else { lock.unlock(); return }
        result = value
        let current = continuation, currentWorker = worker, currentTimer = timer
        continuation = nil; worker = nil; timer = nil
        lock.unlock()
        current?.resume(returning: value)
        Self.cancel(currentWorker); Self.cancel(currentTimer)
    }
    private static func cancel(_ task: Task<Void, Never>?) {
        if let task { DispatchQueue.global(qos: .utility).async { task.cancel() } }
    }
}

private final class VisionCancellationLatch<Result: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var gate: VisionContinuationGate<Result>?
    private var isCancelled = false
    private let didCancel: (@Sendable () -> Void)?

    init(didCancel: (@Sendable () -> Void)? = nil) {
        self.didCancel = didCancel
    }

    func register(_ newGate: VisionContinuationGate<Result>) -> Bool {
        lock.lock()
        let shouldStart = !isCancelled
        if shouldStart { gate = newGate }
        lock.unlock()
        if !shouldStart, newGate.cancelAndResume() { didCancel?() }
        return shouldStart
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let currentGate = gate
        gate = nil
        lock.unlock()
        if currentGate?.cancelAndResume() == true { didCancel?() }
    }
}

private final class VisionContinuationGate<Result: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Result, Never>?
    private var request: VNRequest?
    private let fallback: Result

    init(continuation: CheckedContinuation<Result, Never>, fallback: Result) {
        self.continuation = continuation
        self.fallback = fallback
    }

    @discardableResult
    func resume(with result: Result) -> Bool {
        lock.lock()
        let currentContinuation = continuation
        continuation = nil
        request = nil
        lock.unlock()
        currentContinuation?.resume(returning: result)
        return currentContinuation != nil
    }

    func register(_ newRequest: VNRequest) -> Bool {
        lock.lock()
        let isPending = continuation != nil
        if isPending { request = newRequest }
        lock.unlock()
        if !isPending { newRequest.cancel() }
        return isPending
    }

    @discardableResult
    func cancelAndResume() -> Bool {
        lock.lock()
        let currentContinuation = continuation
        let currentRequest = request
        continuation = nil
        request = nil
        lock.unlock()
        currentContinuation?.resume(returning: fallback)
        if let currentRequest {
            // Returning the fallback must not wait for request cancellation.
            // Cancellation is a request; the underlying work may finish later.
            DispatchQueue.global(qos: .utility).async { currentRequest.cancel() }
        }
        return currentContinuation != nil
    }
}

extension UIImage.Orientation {
    var cgImagePropertyOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: .up
        case .upMirrored: .upMirrored
        case .down: .down
        case .downMirrored: .downMirrored
        case .left: .left
        case .leftMirrored: .leftMirrored
        case .right: .right
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
