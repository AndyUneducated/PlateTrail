import CoreML
import Foundation

extension MLComputeUnits {
    /// The units a model runs on: `requested`, unless PLATE_COMPUTE_UNITS says otherwise ("cpu", "cpuAndGPU", "all").
    ///
    /// For the test bench only; the app never sets it. On 2026-12-20 the Mac's Neural Engine compiler stayed busy with
    /// another program and every bench run failed to load its models ("e5rt_e5_compiler_compile call failed");
    /// the same models on the CPU and GPU read the same numbers.
    static func resolved(_ requested: MLComputeUnits) -> MLComputeUnits {
        switch ProcessInfo.processInfo.environment["PLATE_COMPUTE_UNITS"] {
        case "cpu": .cpuOnly
        case "cpuAndGPU": .cpuAndGPU
        case "all": .all
        default: requested
        }
    }
}
