import os

nonisolated enum Log {
    static let app = Logger(subsystem: "local.snipgo.app", category: "capture")
}

extension ContinuousClock.Instant {
    var elapsedMS: Int { Int(duration(to: .now) / .milliseconds(1)) }
}
