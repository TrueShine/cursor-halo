import AppKit
import HaloCore
import HaloSettings
import os
import QuartzCore

@MainActor
final class BenchmarkHotkeys: HotkeyBackend {
    func installEventHandler(_ onHotKeyPressed: @escaping @MainActor @Sendable (UInt32) -> Void) throws {}
    func removeEventHandler() {}
    func register(identifier: UInt32, keyCode: UInt32, carbonModifiers: UInt32) throws -> HotkeyRegistrationHandle {
        HotkeyRegistrationHandle(rawID: UInt64(identifier))
    }
    func unregister(_ handle: HotkeyRegistrationHandle) {}
}

@main
struct SliderBenchmark {
    @MainActor
    static func main() throws {
        precondition(Thread.isMainThread)
        let app = AppDelegate()
        defer { benchmarkDefaults.removePersistentDomain(forName: benchmarkSuite) }
        app.hotkeys = HotkeyManager(backend: BenchmarkHotkeys())
        app.monitors = [NSObject()]
        app.shownTarget = .all
        let model = SettingsModel(store: app.store, hotkeys: app.hotkeys)
        let applies = OSAllocatedUnfairLock(initialState: 0)
        let frames = [CGRect(x: 0, y: 0, width: 1512, height: 982),
                      CGRect(x: 1512, y: 0, width: 1920, height: 1080)]
        let layers = frames.map { frame in
            let layer = CALayer()
            layer.frame = CGRect(origin: .zero, size: frame.size)
            layer.contentsScale = 2
            return layer
        }
        let cursor = CGPoint(x: 1511, y: 550)
        let scenarios: [(String, WritableKeyPath<EffectSettings, Double>, [Double], Bool)] = [
            ("highlight diameter", \.highlight.diameter, (0..<200).map { 20 + Double($0 % 180) }, false),
            ("spotlight radius (off)", \.spotlight.radius, (401...600).reversed().map(Double.init), false),
            ("spotlight opacity", \.spotlight.dimOpacity, (0..<200).map { Double($0 % 96) / 100 }, true),
            ("spotlight radius (on)", \.spotlight.radius, (401...600).reversed().map(Double.init), true),
            ("spotlight edge (on)", \.spotlight.edgeSoftness, (1...200).reversed().map(Double.init), true),
        ]
        for (label, path, values, enabled) in scenarios {
            try app.store.update {
                $0.effects.spotlight.isEnabled = enabled
                $0.effects.spotlight.radius = 600
                $0.effects.spotlight.edgeSoftness = 200
            }
            app.effects?.detach()
            app.effects = OverlayEffects(frames: frames, layers: layers, settings: app.store.settings.effects)
            app.effects!.move(to: cursor, time: 0)
            let binding = benchmarkBinding(model, path)
            let appliedBeforeDrag = app.store.settings
            let observation = app.store.addObserver { _ in
                MainActor.assumeIsolated {
                    applies.withLock { $0 += 1 }
                    app.apply()
                }
            }
            for value in values.suffix(10) {
                binding.wrappedValue = value
            }
            applies.withLock { $0 = 0 }
            var previous = benchmarkDefaults.data(forKey: SettingsStore.defaultStorageKey)
            var writes = 0
            let samples = values.map { value in
                let start = CACurrentMediaTime()
                autoreleasepool {
                    binding.wrappedValue = value
                    precondition(binding.wrappedValue == value)
                }
                let elapsed = (CACurrentMediaTime() - start) * 1000
                let persisted = benchmarkDefaults.data(forKey: SettingsStore.defaultStorageKey)
                if persisted != previous {
                    writes += 1
                    previous = persisted
                }
                return elapsed
            }.sorted()
            let appliesDuringDrag = applies.withLock { $0 }
            if benchmarkStagesEdits {
                precondition(app.store.settings == appliedBeforeDrag && appliesDuringDrag == 0 && writes == 0)
            }
            try applyBenchmarkEdits(model)
            let appliesOnCommit = applies.withLock { $0 } - appliesDuringDrag
            if benchmarkStagesEdits { precondition(appliesOnCommit == 1) }
            precondition(app.store.settings.effects[keyPath: path] == values.last!)
            precondition(SettingsStore(userDefaults: benchmarkDefaults).settings == app.store.settings)
            let mean = samples.reduce(0, +) / Double(samples.count)
            let p95 = samples[Int(ceil(Double(samples.count) * 0.95)) - 1]
            let max = samples.last!
            print(String(format: "%@: %.3f / %.3f / %.3f ms (%d > 16 ms; %d overlay applies and %d changed persisted snapshots during drag; %d applies on commit)",
                         label, mean, p95, max, samples.filter { $0 > 16 }.count, appliesDuringDrag, writes, appliesOnCommit))
            observation.cancel()
        }
    }
}
