import Foundation

// Wall-clock deadline; file-event and reconnect timers are deliberately unrelated.
enum IntervalClock {
    static func deadline(after date: Date, interval: TimeInterval) -> Date {
        date.addingTimeInterval(interval)
    }
    static func countdown(deadline: Date, now: Date) -> String {
        let seconds = max(0, Int(ceil(deadline.timeIntervalSince(now))))
        return String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
    }
}
