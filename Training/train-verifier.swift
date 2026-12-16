// Trains the plate verifier with Create ML: a cut-out the detector marked in, "plate" or "other" out.
// The detector marks bumper stickers, sponsor lettering and dealer placards as plates; this is a second look at each mark.
// macOS only; run from the repository root:
//
//   xcrun swift Training/train-verifier.swift [iterations] [data folder]
//
// Reads <data folder>/dataset (folders `plate` and `other`), by default under TestData/private/verify2, and writes
// Models/PlateVerifier.mlmodel. The examples are cut by `plate-bench false-finds --dump`: plates and false marks from
// Open Images photographs with labelled plates, and, for many more "other" examples, every mark and every piece of
// plate-like lettering in photographs with no vehicle in them (Training/fetch-other-photos.py). It is then scored on
// <data folder>/dataset-test, cut the same way from photographs neither model has seen.
import CreateML
import Foundation

let iterations = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 40 : 40
let root = URL(fileURLWithPath: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "TestData/private/verify2")
let parameters = MLImageClassifier.ModelParameters(validation: .split(strategy: .automatic), maxIterations: iterations, augmentation: [])
let started = Date()
let classifier = try MLImageClassifier(trainingData: .labeledDirectories(at: root.appendingPathComponent("dataset")), parameters: parameters)
print("trained in \(Int(Date().timeIntervalSince(started))) s")
print("training accuracy \(1 - classifier.trainingMetrics.classificationError)  validation accuracy \(1 - classifier.validationMetrics.classificationError)")
let test = classifier.evaluation(on: .labeledDirectories(at: root.appendingPathComponent("dataset-test")))
print("test accuracy \(1 - test.classificationError)")
print(test.precisionRecall)
print(test.confusion)
// The marks that matter most: the ones the reader goes on to accept as a plate number.
let read = root.appendingPathComponent("dataset-test-read")
if FileManager.default.fileExists(atPath: read.path) {
    print("of the non-plates that read as a plate number:")
    print(classifier.evaluation(on: .labeledDirectories(at: read)).confusion)
}
try FileManager.default.createDirectory(at: URL(fileURLWithPath: "Models"), withIntermediateDirectories: true)
let metadata = MLModelMetadata(
    author: "PlateTrail",
    shortDescription: "Tells a licence plate from other plate-shaped things the detector marks. Trained with Create ML.",
    license: "MIT (model)",
    version: "2"
)
try classifier.write(to: URL(fileURLWithPath: "Models/PlateVerifier.mlmodel"), metadata: metadata)
print("wrote Models/PlateVerifier.mlmodel")
