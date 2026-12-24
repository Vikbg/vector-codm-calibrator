import Combine
import CoreMotion
import Foundation

struct GyroSample: Equatable, Sendable, Codable {
    var timestamp: TimeInterval
    var rotationRateX: Double
    var rotationRateY: Double
    var rotationRateZ: Double
    var gravityX: Double
    var gravityY: Double
    var gravityZ: Double
}

enum GyroscopeAvailability: Equatable, Sendable {
    case available
    case unavailable(String)
}

@MainActor
final class GyroscopeEngine: ObservableObject {
    @Published private(set) var availability: GyroscopeAvailability
    @Published private(set) var latestSample: GyroSample?
    @Published private(set) var isRunning = false

    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "app.vector.gyro"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    init() {
        #if targetEnvironment(simulator)
        availability = .unavailable("Le gyroscope n’est pas simulé de façon fiable. Les mesures gyroscopiques nécessitent un iPhone.")
        #else
        if CMMotionManager().isDeviceMotionAvailable {
            availability = .available
        } else {
            availability = .unavailable("CoreMotion ne signale aucun gyroscope disponible sur cet appareil.")
        }
        #endif
    }

    func start(updateInterval: TimeInterval = 1.0 / 60.0) {
        guard case .available = availability else { return }
        guard manager.isDeviceMotionAvailable else {
            availability = .unavailable("Device motion est indisponible.")
            return
        }
        manager.deviceMotionUpdateInterval = updateInterval
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let motion else { return }
            let sample = GyroSample(
                timestamp: motion.timestamp,
                rotationRateX: motion.rotationRate.x,
                rotationRateY: motion.rotationRate.y,
                rotationRateZ: motion.rotationRate.z,
                gravityX: motion.gravity.x,
                gravityY: motion.gravity.y,
                gravityZ: motion.gravity.z
            )
            Task { @MainActor [weak self] in
                self?.latestSample = sample
            }
        }
        isRunning = true
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        isRunning = false
    }
}
