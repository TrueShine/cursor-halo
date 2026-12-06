import Foundation

/// Keeps the latest event and emitted sample. Core Animation retains the visible marks.
struct TrailPointBuffer {
    struct Sample: Equatable {
        let point: CGPoint
        let time: TimeInterval
    }

    struct Mark: Equatable {
        let start: CGPoint?
        let end: CGPoint
    }

    private var latestInput: Sample?
    private var lastEmission: Sample?

    mutating func record(point: CGPoint, time: TimeInterval, interval: TimeInterval, lifetime: TimeInterval) -> Mark? {
        guard point.isFinite, time.isFinite else { return nil }
        if let latestInput, time < latestInput.time { return nil }
        let moved = latestInput?.point != point
        latestInput = Sample(point: point, time: time)
        guard moved else { return nil }

        var start: CGPoint?
        if let lastEmission {
            let elapsed = time - lastEmission.time
            // A sample exactly on the rate boundary can round down after subtraction.
            guard elapsed > 0, elapsed + max(time.ulp, lastEmission.time.ulp) >= interval else { return nil }
            if elapsed < lifetime {
                guard point != lastEmission.point else { return nil }
                start = lastEmission.point
            }
        }

        lastEmission = Sample(point: point, time: time)
        return Mark(start: start, end: point)
    }
}
