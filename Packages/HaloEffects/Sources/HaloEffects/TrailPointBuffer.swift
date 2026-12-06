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
    private var latestInputTime = -Double.infinity
    private var lastEmission: Sample?
    private var lastEmissionTime = -Double.infinity

    mutating func record(
        point: CGPoint, time: TimeInterval, interval: TimeInterval, lifetime: TimeInterval,
        sampleFastMotion: Bool = false
    ) -> Mark? {
        guard point.isFinite, time.isFinite else { return nil }
        guard time >= latestInputTime else { return nil }
        latestInputTime = time
        guard latestInput?.point != point else { return nil }
        let sample = Sample(point: point, time: time)
        latestInput = sample

        if let lastEmission {
            let elapsed = time - lastEmissionTime
            guard elapsed > 0 else { return nil }
            // A sample exactly on the rate boundary can round down after subtraction.
            let roundedElapsed = elapsed + max(time.ulp, lastEmissionTime.ulp)
            if roundedElapsed < interval {
                guard sampleFastMotion, roundedElapsed >= 0.008,
                      roundedElapsed >= lineInterval(from: lastEmission.point, to: point, normal: interval) else { return nil }
            }
            if time - lastEmission.time < lifetime {
                guard point != lastEmission.point else { return nil }
            }
        }

        return emit(sample, at: time, lifetime: lifetime)
    }

    func lineEndpointDeadline(interval: TimeInterval, lifetime: TimeInterval) -> TimeInterval? {
        guard let input = latestInput, let lastEmission, input.point != lastEmission.point,
              input.time - lastEmission.time < lifetime else { return nil }
        // Let another real movement arrive before treating this point as the end of the stroke.
        return max(input.time, lastEmissionTime) + lineInterval(from: lastEmission.point, to: input.point, normal: interval)
    }

    mutating func finishLine(at time: TimeInterval, lifetime: TimeInterval) -> (mark: Mark, time: TimeInterval)? {
        guard let input = latestInput else { return nil }
        guard time < input.time + lifetime else {
            lastEmission = nil
            return nil
        }
        return (emit(input, at: time, lifetime: lifetime), input.time)
    }

    private func lineInterval(from start: CGPoint, to end: CGPoint, normal: TimeInterval) -> TimeInterval {
        // Admit fast motion up to 125 Hz (8 ms), including common 125/250/500 Hz input rates.
        hypot(end.x - start.x, end.y - start.y) >= 8 ? min(normal, 0.008) : normal
    }

    private mutating func emit(_ sample: Sample, at time: TimeInterval, lifetime: TimeInterval) -> Mark {
        let start = lastEmission.flatMap { sample.time - $0.time < lifetime ? $0.point : nil }
        lastEmission = sample
        lastEmissionTime = time
        return Mark(start: start, end: sample.point)
    }
}
