// Trains the plate detector with Create ML. macOS only; run from the repository root:
//
//   xcrun swift Training/train-detector.swift [iterations] [grid]
//
// Reads TestData/private/oi/dataset-train and dataset-validation (see prepare-openimages.py) and writes
// Models/PlateDetector.mlmodel plus a line of metrics.
import CoreGraphics
import CreateML
import Foundation

let arguments = CommandLine.arguments
let iterations = arguments.count > 1 ? Int(arguments[1]) ?? 6000 : 6000
let grid = arguments.count > 2 ? Int(arguments[2]) ?? 19 : 19
let root = URL(fileURLWithPath: "TestData/private/oi")

func source(_ name: String) -> MLObjectDetector.DataSource {
    let directory = root.appendingPathComponent(name)
    return .directoryWithImages(at: directory, annotationFile: directory.appendingPathComponent("annotations.json"))
}

let parameters = MLObjectDetector.ModelParameters(
    validation: .dataSource(source("dataset-validation")),
    batchSize: 32,
    maxIterations: iterations,
    gridSize: CGSize(width: grid, height: grid),
    algorithm: .darknetYolo
)
let annotation = MLObjectDetector.AnnotationType.boundingBox(units: .normalized, origin: .topLeft, anchor: .center)

print("training: \(iterations) iterations, grid \(grid)x\(grid)")
let started = Date()
let detector = try MLObjectDetector(trainingData: source("dataset-train"), parameters: parameters, annotationType: annotation)
print("trained in \(Int(Date().timeIntervalSince(started))) s")
print("training   mAP50 \(detector.trainingMetrics.meanAveragePrecision.IoU50)  varied \(detector.trainingMetrics.meanAveragePrecision.variedIoU)")
print("validation mAP50 \(detector.validationMetrics.meanAveragePrecision.IoU50)  varied \(detector.validationMetrics.meanAveragePrecision.variedIoU)")

try FileManager.default.createDirectory(at: URL(fileURLWithPath: "Models"), withIntermediateDirectories: true)
let metadata = MLModelMetadata(
    author: "PlateTrail",
    shortDescription: "Finds vehicle registration plates. Trained with Create ML on Open Images (annotations (c) Google LLC, CC BY 4.0; images CC BY 2.0).",
    license: "MIT (model); see README for training data attribution",
    version: "1"
)
try detector.write(to: URL(fileURLWithPath: "Models/PlateDetector.mlmodel"), metadata: metadata)
print("wrote Models/PlateDetector.mlmodel")
