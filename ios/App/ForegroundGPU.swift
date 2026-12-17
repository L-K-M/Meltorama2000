import Foundation

/// iOS forbids GL commands after backgrounding. Drain active renderers on
/// resigning active, then park their worker threads until the scene resumes.
enum ForegroundGPU {
    private static let condition = NSCondition()
    private static var paused = false
    private static var busy = 0

    static func enter() throws {
        condition.lock()
        defer { condition.unlock() }
        while paused {
            try Task.checkCancellation()
            condition.wait()
        }
        busy += 1
    }

    static func leave() {
        condition.lock()
        busy -= 1
        condition.broadcast()
        condition.unlock()
    }

    static func setPaused(_ value: Bool) {
        condition.lock()
        paused = value
        if value {
            while busy > 0 { condition.wait() }
        } else {
            condition.broadcast()
        }
        condition.unlock()
    }
}
