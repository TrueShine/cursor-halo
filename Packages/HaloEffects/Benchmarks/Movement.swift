import AppKit
import QuartzCore

// Build with the HaloEffects sources in the same module:
// swiftc -O -parse-as-library Sources/HaloEffects/*.swift Benchmarks/Movement.swift -o /tmp/halo-movement
// /tmp/halo-movement highlight spotlight trail ripple all
@main struct Movement {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let size = CGSize(width: 1280, height: 800)
        let frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.hasShadow = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        let view = NSView(frame: frame)
        view.wantsLayer = true
        window.contentView = view
        window.orderBack(nil)
        guard let host = view.layer, !NSScreen.screens.isEmpty else {
            fatalError("The benchmark needs a WindowServer display")
        }
        host.contentsScale = 2

        let points = (0..<1_200).map { index in
            let t = Double(index) / 120
            // A slow approach and fast turns, crossing near display edges.
            let angle = t * 1.8 + 0.9 * sin(t * 0.85)
            return CGPoint(x: 640 + 618 * sin(angle), y: 400 + 376 * sin(angle * 1.6))
        }
        for mode in CommandLine.arguments.dropFirst() {
            let effects = effects(for: mode)
            effects.forEach { $0.attach(to: host) }
            runLoop(seconds: 0.5)

            let cpuStart = cpuTime()
            let start = CACurrentMediaTime()
            for (index, point) in points.enumerated() {
                let elapsed = Double(index + 1) / 120
                runLoop(seconds: start + elapsed - CACurrentMediaTime())
                effects.forEach { $0.update(point: point, time: elapsed) }
            }
            let elapsed = CACurrentMediaTime() - start
            let moving = (cpuTime() - cpuStart) / elapsed * 100

            runLoop(seconds: 1)
            let idleCPUStart = cpuTime()
            let idleStart = CACurrentMediaTime()
            runLoop(seconds: 10)
            let idle = (cpuTime() - idleCPUStart) / (CACurrentMediaTime() - idleStart) * 100
            print(String(format: "%@ %d %.4f %.4f %.4f", mode, points.count, elapsed, moving, idle))
            fflush(stdout)
            effects.forEach { $0.detach() }
        }
        window.orderOut(nil)
    }

    @MainActor private static func effects(for mode: String) -> [any CursorEffect] {
        switch mode {
        case "highlight": [HighlightEffect()]
        case "spotlight": [SpotlightEffect(enabled: true)]
        case "trail": [TrailEffect(enabled: true)]
        case "sparkles": [TrailEffect(settings: .init(style: .sparkles), enabled: true)]
        case "ripple": [ClickRippleEffect()]
        case "all": [SpotlightEffect(enabled: true), TrailEffect(enabled: true), HighlightEffect(), ClickRippleEffect()]
        default: fatalError("Unknown effect: \(mode)")
        }
    }

    private static func cpuTime() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1_000_000_000
    }

    private static func runLoop(seconds: Double) {
        if seconds > 0 {
            CFRunLoopRunInMode(.defaultMode, seconds, false)
        }
    }
}
