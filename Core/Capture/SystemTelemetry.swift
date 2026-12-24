import Darwin
import Foundation

struct SystemTelemetry: Equatable, Sendable {
    var thermalState: ProcessInfo.ThermalState
    var memoryFootprintBytes: UInt64
    var capturedFramesPerSecond: Double
    var analyzedFramesPerSecond: Double
    var capturedSampleCount: Int
    var analyzedSampleCount: Int
    var droppedForSamplingCount: Int
    var isLowPowerModeEnabled: Bool

    static let empty = SystemTelemetry(
        thermalState: .nominal,
        memoryFootprintBytes: 0,
        capturedFramesPerSecond: 0,
        analyzedFramesPerSecond: 0,
        capturedSampleCount: 0,
        analyzedSampleCount: 0,
        droppedForSamplingCount: 0,
        isLowPowerModeEnabled: false
    )

    var thermalStateTitle: String {
        switch thermalState {
        case .nominal: "Nominale"
        case .fair: "Correcte"
        case .serious: "Élevée"
        case .critical: "Critique"
        @unknown default: "Inconnue"
        }
    }

    var memoryFootprintMegabytes: Double {
        Double(memoryFootprintBytes) / 1_048_576
    }

    static func current(
        capturedFramesPerSecond: Double,
        analyzedFramesPerSecond: Double,
        capturedSampleCount: Int,
        analyzedSampleCount: Int,
        droppedForSamplingCount: Int
    ) -> SystemTelemetry {
        SystemTelemetry(
            thermalState: ProcessInfo.processInfo.thermalState,
            memoryFootprintBytes: currentMemoryFootprintBytes(),
            capturedFramesPerSecond: capturedFramesPerSecond,
            analyzedFramesPerSecond: analyzedFramesPerSecond,
            capturedSampleCount: capturedSampleCount,
            analyzedSampleCount: analyzedSampleCount,
            droppedForSamplingCount: droppedForSamplingCount,
            isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }

    static func currentMemoryFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return info.phys_footprint
    }
}
