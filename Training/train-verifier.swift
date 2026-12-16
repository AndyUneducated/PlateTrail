// Trains the plate verifier with Create ML: a cut-out the detector marked in, "plate" or "other" out.
// The detector marks bumper stickers, sponsor lettering and dealer placards as plates; this is a second look at each mark.
// macOS only; run from the repository root:
//
//   xcrun swift Training/train-verifier.swift [iterations] [data folder] [model to write] [feature revision] [hidden layers]
//
// Reads <data folder>/dataset (folders `plate` and `other`), by default under TestData/private/verify3, and writes
// Models/PlateVerifier.mlmodel. The examples are cut by `plate-bench false-finds --dump`: plates and false marks from
// Open Images photographs with labelled plates, and, for many more "other" examples, every mark and every piece of
// plate-like lettering in photographs with no vehicle in them (Training/fetch-other-photos.py). To those are added cut-outs from driving
// footage of everything that reads as a plate number (`plate-bench harvest`), sorted by eye: exit signs, street names and
// lettering on lorries are what the road shows and photographs do not. Whole clips are kept out of training, and
// `plate-bench look` scores the result on their cut-outs and on photographs neither model has seen.
import CreateML
import Foundation

let iterations = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 40 : 40
let root = URL(fileURLWithPath: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "TestData/private/verify3")
// Fourth and fifth arguments, for trying other shapes: the feature print's revision (1 or 2) and the sizes of hidden
// layers, comma separated ("0" for none, which is logistic regression and what the app ships).
let revision = CommandLine.arguments.count > 4 ? Int(CommandLine.arguments[4]) ?? 2 : 2
let layers = CommandLine.arguments.count > 5 ? CommandLine.arguments[5].split(separator: ",").compactMap { Int($0) }.filter { $0 > 0 } : []
let algorithm = MLImageClassifier.ModelParameters.ModelAlgorithmType.transferLearning(
    featureExtractor: .scenePrint(revision: revision), classifier: layers.isEmpty ? .logisticRegressor : .multilayerPerceptron(layerSizes: layers))
let parameters = MLImageClassifier.ModelParameters(validation: .split(strategy: .automatic), maxIterations: iterations, augmentation: [], algorithm: algorithm)
let started = Date()
let classifier = try MLImageClassifier(trainingData: .labeledDirectories(at: root.appendingPathComponent("dataset")), parameters: parameters)
print("trained in \(Int(Date().timeIntervalSince(started))) s")
print("training accuracy \(1 - classifier.trainingMetrics.classificationError)  validation accuracy \(1 - classifier.validationMetrics.classificationError)")
try FileManager.default.createDirectory(at: URL(fileURLWithPath: "Models"), withIntermediateDirectories: true)
let metadata = MLModelMetadata(
    author: "PlateTrail",
    shortDescription: "Tells a licence plate from other plate-shaped things the detector marks. Trained with Create ML.",
    license: "MIT (model)",
    version: "3"
)
let destination = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "Models/PlateVerifier.mlmodel"
try classifier.write(to: URL(fileURLWithPath: destination), metadata: metadata)
print("wrote \(destination)")
