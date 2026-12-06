import Foundation

/// Keeps recent samples for the next mark. Core Animation retains the visible marks.
struct TrailPointBuffer {
    struct Sample: Equatable {
        let point: CGPoint
        let time: TimeInterval
    }

    struct Mark: Equatable {
        let start: CGPoint?
        let end: CGPoint
        var previous: CGPoint? = nil
        var intermediate: [CGPoint] = []
    }

    private var latestInput: Sample?
    private var intermediateInputs: [CGPoint] = []
    private var latestInputTime = -Double.infinity
    private var lastEmission: Sample?
    private var previousEmission: Sample?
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
        if let lastEmission, let input = latestInput, input != lastEmission {
            // A 1,000 Hz device can deliver up to 16 points between normal emissions.
            // For larger bursts keep the earlier observations and the most recent one.
            if intermediateInputs.count == 16 {
                intermediateInputs[15] = input.point
            } else {
                intermediateInputs.append(input.point)
            }
        }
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

        return emit(sample, at: time, interval: interval, lifetime: lifetime)
    }

    func lineEndpointDeadline(interval: TimeInterval, lifetime: TimeInterval) -> TimeInterval? {
        guard let input = latestInput, let lastEmission, input.point != lastEmission.point,
              input.time - lastEmission.time < lifetime else { return nil }
        // Let another real movement arrive before treating this point as the end of the stroke.
        return max(input.time, lastEmissionTime) + lineInterval(from: lastEmission.point, to: input.point, normal: interval)
    }

    mutating func finishLine(at time: TimeInterval, interval: TimeInterval,
                             lifetime: TimeInterval) -> (mark: Mark, time: TimeInterval)? {
        guard let input = latestInput else { return nil }
        guard time < input.time + lifetime else {
            lastEmission = nil
            previousEmission = nil
            intermediateInputs.removeAll()
            return nil
        }
        let mark = emit(input, at: time, interval: interval, lifetime: lifetime)
        previousEmission = nil
        return (mark, input.time)
    }

    private func lineInterval(from start: CGPoint, to end: CGPoint, normal: TimeInterval) -> TimeInterval {
        // Admit fast motion up to 125 Hz (8 ms), including common 125/250/500 Hz input rates.
        hypot(end.x - start.x, end.y - start.y) >= 8 ? min(normal, 0.008) : normal
    }

    private mutating func emit(_ sample: Sample, at time: TimeInterval, interval: TimeInterval,
                               lifetime: TimeInterval) -> Mark {
        let start = lastEmission.flatMap { sample.time - $0.time < lifetime ? $0 : nil }
        var previous: CGPoint?
        // A pause breaks the curvature estimate even while the last mark is still visible.
        if let start, let older = previousEmission,
           max(sample.time - start.time, start.time - older.time) <= 2.5 * interval {
            previous = older.point
        }
        previousEmission = start
        lastEmission = sample
        lastEmissionTime = time
        let intermediate = start == nil ? [] : intermediateInputs
        intermediateInputs.removeAll()
        return Mark(start: start?.point, end: sample.point, previous: previous, intermediate: intermediate)
    }
}
