import Foundation

/// Determines which part of a running timer to keep when the system goes idle.
public enum IdlePausePolicy {
    /// Returns the last active instant, clamped to the timer's start. No time is
    /// recorded if the system has had no input since the timer started.
    public static func pauseTime(
        for timer: ActiveTimer,
        detectedAt now: Date,
        systemIdleSeconds: TimeInterval,
        thresholdSeconds: TimeInterval
    ) -> Date? {
        guard thresholdSeconds.isFinite, thresholdSeconds > 0,
              systemIdleSeconds.isFinite, systemIdleSeconds >= thresholdSeconds,
              now.timeIntervalSinceReferenceDate.isFinite,
              timer.start.timeIntervalSinceReferenceDate.isFinite else { return nil }

        // Grace period for a new timer even if the last system event was stale.
        let elapsed = now.timeIntervalSince(timer.start)
        guard elapsed.isFinite, elapsed >= thresholdSeconds else { return nil }
        if systemIdleSeconds >= elapsed { return timer.start }

        return max(timer.start, now.addingTimeInterval(-systemIdleSeconds))
    }
}
