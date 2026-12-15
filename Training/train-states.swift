// Trains the state recognizer with Create ML: a flattened plate in, the state that issued it out.
// macOS only; run from the repository root:
//
//   xcrun swift Training/train-states.swift [iterations]
//
// Reads TestData/private/states/dataset (one folder of plates per state; see Scripts/fetch-state-plates.py and
// `plate-bench cut-sheets`) and writes Models/PlateStates.mlmodel plus a line of metrics.
import CreateML
import Foundation

let iterations = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 60 : 60
let data = MLImageClassifier.DataSource.labeledDirectories(at: URL(fileURLWithPath: "TestData/private/states/dataset"))
let parameters = MLImageClassifier.ModelParameters(
    validation: .split(strategy: .automatic),
    maxIterations: iterations,
    // A plate on the road is never framed, lit or focused the way a collector's photograph is.
    augmentation: [.crop, .blur, .exposure, .noise, .rotation]
)
let started = Date()
let classifier = try MLImageClassifier(trainingData: data, parameters: parameters)
print("trained in \(Int(Date().timeIntervalSince(started))) s")
print("training accuracy \(1 - classifier.trainingMetrics.classificationError)  validation accuracy \(1 - classifier.validationMetrics.classificationError)")
try FileManager.default.createDirectory(at: URL(fileURLWithPath: "Models"), withIntermediateDirectories: true)
let metadata = MLModelMetadata(
    author: "PlateTrail",
    shortDescription: "Tells which US state issued a plate from its colours and layout. Trained with Create ML.",
    license: "MIT (model)",
    version: "0"
)
try classifier.write(to: URL(fileURLWithPath: "Models/PlateStates.mlmodel"), metadata: metadata)
print("wrote Models/PlateStates.mlmodel")
