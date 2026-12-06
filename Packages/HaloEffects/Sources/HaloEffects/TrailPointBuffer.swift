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

    mutating func record(
        point: CGPoint, time: TimeInterval, interval: TimeInterval, lifetime: TimeInterval,
        sampleFastMotion: Bool = false
    ) -> Mark? {
        guard point.isFinite, time.isFinite else { return nil }
        if let latestInput, time < latestInput.time { return nil }
        let moved = latestInput?.point != point
        latestInput = Sample(point: point, time: time)
        guard moved else { return nil }

        var start: CGPoint?
        if let lastEmission {
            let elapsed = time - lastEmission.time
            guard elapsed > 0 else { return nil }
            // A sample exactly on the rate boundary can round down after subtraction.
            let roundedElapsed = elapsed + max(time.ulp, lastEmission.time.ulp)
            if roundedElapsed < interval {
                // Admit fast motion up to 125 Hz (8 ms), including common 125/250/500 Hz input rates.
                guard sampleFastMotion, roundedElapsed >= 0.008,
                      hypot(point.x - lastEmission.point.x, point.y - lastEmission.point.y) >= 8 else { return nil }
            }
            if elapsed < lifetime {
                guard point != lastEmission.point else { return nil }
                start = lastEmission.point
            }
        }

        lastEmission = Sample(point: point, time: time)
        return Mark(start: start, end: point)
    }
}
