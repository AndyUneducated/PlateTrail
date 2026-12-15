// Trains the plate character reader with Create ML: one box and one label for each letter or digit on a flattened plate.
// macOS only; run from the repository root, after make-character-data.swift:
//
//   xcrun swift Training/train-characters.swift [iterations] [grid] [training folder] [validation folder]
//
// Writes Models/PlateCharacters.mlmodel plus a line of metrics.
import CoreGraphics
import CreateML
import Foundation

let arguments = CommandLine.arguments
let iterations = arguments.count > 1 ? Int(arguments[1]) ?? 3000 : 3000
let grid = arguments.count > 2 ? Int(arguments[2]) ?? 13 : 13
let root = URL(fileURLWithPath: "TestData/private/chars")
// Which folders to train and validate on; by default the made-up plates alone.
let trainingName = arguments.count > 3 ? arguments[3] : "dataset-train"
let validationName = arguments.count > 4 ? arguments[4] : "dataset-validation"

func source(_ name: String) -> MLObjectDetector.DataSource {
    let directory = root.appendingPathComponent(name)
    return .directoryWithImages(at: directory, annotationFile: directory.appendingPathComponent("annotations.json"))
}

let parameters = MLObjectDetector.ModelParameters(
    validation: .dataSource(source(validationName)),
    batchSize: 32,
    maxIterations: iterations,
    gridSize: CGSize(width: grid, height: grid),
    algorithm: .darknetYolo
)
let annotation = MLObjectDetector.AnnotationType.boundingBox(units: .normalized, origin: .topLeft, anchor: .center)

print("training: \(iterations) iterations, grid \(grid)x\(grid)")
let started = Date()
let detector = try MLObjectDetector(trainingData: source(trainingName), parameters: parameters, annotationType: annotation)
print("trained in \(Int(Date().timeIntervalSince(started))) s")
print("training   mAP50 \(detector.trainingMetrics.meanAveragePrecision.IoU50)  varied \(detector.trainingMetrics.meanAveragePrecision.variedIoU)")
print("validation mAP50 \(detector.validationMetrics.meanAveragePrecision.IoU50)  varied \(detector.validationMetrics.meanAveragePrecision.variedIoU)")

try FileManager.default.createDirectory(at: URL(fileURLWithPath: "Models"), withIntermediateDirectories: true)
let metadata = MLModelMetadata(
    author: "PlateTrail",
    shortDescription: "Reads the letters and digits on a flattened vehicle plate. Trained with Create ML on made-up plates (make-character-data.swift) and on real plates labelled by `plate-bench label-plates`.",
    license: "MIT",
    version: "2"
)
try detector.write(to: URL(fileURLWithPath: "Models/PlateCharacters.mlmodel"), metadata: metadata)
print("wrote Models/PlateCharacters.mlmodel")
