import CoreImage
import CoreML
import Foundation
import ImageIO
import UIKit

/// Consumes only previously prepared local images. No cloud, remote assets or nutrition fields.
actor BundledDishRecognizer {
    static let shared = BundledDishRecognizer()

    enum Result: Sendable {
        case notConfigured
        case photo(PhotoAIStatus)
    }

    struct ImageInput: Sendable {
        let raster: CGImage
        let orientation: CGImagePropertyOrientation
    }

    private enum State {
        case uninitialized, absent, invalid, ready(MLModel, DishModelContract)
    }

    private let resourceBundle: Bundle
    private var state = State.uninitialized
    private let context = CIContext(options: [.cacheIntermediates: false])

    init(bundle: Bundle = .module) { resourceBundle = bundle }

    func inspect(_ inputs: [ImageInput], photoCount: Int) -> Result {
        let state = loadOnce()
        guard !Task.isCancelled else { return .photo(.unavailable(.cancelled, source: .mealMirror)) }
        switch state {
        case .absent: return .notConfigured
        case .uninitialized, .invalid: return .photo(.unavailable(.failed, source: .mealMirror))
        case let .ready(model, contract):
            guard (1...3).contains(photoCount), inputs.count == photoCount else { return .photo(.unavailable(.failed, source: .mealMirror)) }
            var views: [[Double]] = []
            for input in inputs {
                guard !Task.isCancelled else { return .photo(.unavailable(.cancelled, source: .mealMirror)) }
                do {
                    let raster: CGImage
                    if input.orientation == .up {
                        raster = input.raster
                    } else {
                        let image = CIImage(cgImage: input.raster).oriented(input.orientation)
                        guard let oriented = context.createCGImage(image, from: image.extent) else {
                            return .photo(.unavailable(.failed, source: .mealMirror))
                        }
                        raster = oriented
                    }
                    let pixels = try DishModelPixels.prepareUpright(raster)
                    let provider = try MLDictionaryFeatureProvider(dictionary: ["pixels": MLFeatureValue(multiArray: pixels)])
                    let prediction = try model.prediction(from: provider)
                    guard !Task.isCancelled else { return .photo(.unavailable(.cancelled, source: .mealMirror)) }
                    guard let logits = prediction.featureValue(for: "dish_logits")?.multiArrayValue,
                          logits.shape.map(\.intValue) == [1, contract.labels.count] else {
                        return .photo(.unavailable(.failed, source: .mealMirror))
                    }
                    let values = (0..<contract.labels.count).map { logits[[0, NSNumber(value: $0)]].doubleValue }
                    guard values.allSatisfy(\.isFinite) else { return .photo(.unavailable(.failed, source: .mealMirror)) }
                    views.append(values)
                } catch {
                    return .photo(.unavailable(.failed, source: .mealMirror))
                }
            }
            guard !Task.isCancelled else { return .photo(.unavailable(.cancelled, source: .mealMirror)) }
            let names = contract.agreedNames(views: views)
            return .photo(.inspected(names: names, photoCount: photoCount, source: .mealMirror))
        }
    }

    private func loadOnce() -> State {
        guard case .uninitialized = state else { return state }
        let bundle = resourceBundle
        let configurationURL = bundle.url(forResource: "MealMirrorDishRelease", withExtension: "json")
        let modelURL = bundle.url(forResource: "MealMirrorDish", withExtension: "mlmodelc")
        if configurationURL == nil && modelURL == nil {
            state = .absent
            return state
        }
        defer { if case .uninitialized = state { state = .invalid } }
        do {
            guard let configurationURL, let modelURL,
                  let bytes = try configurationURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  (1...65_536).contains(bytes) else {
                state = .invalid
                return state
            }
            let contract = try JSONDecoder().decode(DishModelContract.self, from: Data(contentsOf: configurationURL))
            guard contract.isWellFormed else { state = .invalid; return state }
            let configuration = MLModelConfiguration()
            #if targetEnvironment(simulator)
            configuration.computeUnits = .cpuOnly
            #endif
            let model = try MLModel(contentsOf: modelURL, configuration: configuration)
            let info = model.modelDescription
            let metadata = info.metadata[.creatorDefinedKey] as? [String: String]
            let pixelInput = info.inputDescriptionsByName["pixels"]?.multiArrayConstraint
            let dishOutput = info.outputDescriptionsByName["dish_logits"]?.multiArrayConstraint
            guard metadata?["mealMirrorModelID"] == contract.modelID,
                  pixelInput?.shape.map(\.intValue) == [1, 3, 224, 224],
                  dishOutput?.shape.map(\.intValue) == [1, contract.labels.count] else {
                state = .invalid
                return state
            }
            state = .ready(model, contract)
        } catch {
            state = .invalid
        }
        return state
    }
}
