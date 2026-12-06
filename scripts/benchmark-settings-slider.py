"""Run with python3, optionally passing the checkout to benchmark."""

import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
build = ["swift", "build", "-c", "release"]
subprocess.run(build, cwd=root, check=True)
products = Path(subprocess.check_output([*build, "--show-bin-path"], cwd=root, text=True).strip())
target = json.loads(subprocess.check_output(["swift", "-print-target-info"]))["target"]["unversionedTriple"]

with TemporaryDirectory(prefix="cursor-halo-bench-") as directory:
    temp = Path(directory)
    app = (root / "Sources/CursorHalo/main.swift").read_text()
    delegate, bootstrap = app.rsplit("\nMainActor.assumeIsolated {", 1)
    assert "app.run()" in bootstrap
    # Keep the production apply method. Replace hardware access and use a disposable defaults suite.
    delegate = delegate.replace("let store = SettingsStore()", "let store = SettingsStore(userDefaults: benchmarkDefaults)")
    delegate = delegate.replace("let statusItem = ", "lazy var statusItem = ")
    delegate = delegate.replace("!targetScreens().isEmpty", "true")
    (temp / "AppDelegate.swift").write_text(delegate)

    model = root / "Packages/HaloSettingsUI/Sources/HaloSettingsUI/SettingsModel.swift"
    model_source = model.read_text()
    binding = (
        "sliderBinding(path)" if "func sliderBinding" in model_source
        else r"binding((\CursorHaloSettings.effects).appending(path: path))"
    )
    apply_method = next((name for name in ("applyEffectEdits", "applySliderEdits") if f"func {name}" in model_source), None)
    staged = apply_method is not None
    commit = f"model.{apply_method}()" if staged else "try flushBenchmarkStore(model.store)"
    store = root / "Packages/HaloSettings/Sources/HaloSettings/Storage/SettingsStore.swift"
    flush = "flushPendingChanges()" if "func flushPendingChanges" in store.read_text() else "save()"
    (temp / "BenchmarkSetup.swift").write_text(
        rf"""import Foundation
import HaloSettings
import SwiftUI

let benchmarkSuite = "CursorHalo.SliderBenchmark.\(UUID())"
let benchmarkDefaults = UserDefaults(suiteName: benchmarkSuite)!
let benchmarkStagesEdits = {str(staged).lower()}

@MainActor func benchmarkBinding(_ model: SettingsModel, _ path: WritableKeyPath<EffectSettings, Double>) -> Binding<Double> {{
    model.{binding}
}}

@MainActor func applyBenchmarkEdits(_ model: SettingsModel) throws {{
    {commit}
}}

func flushBenchmarkStore(_ store: SettingsStore) throws {{
    try store.{flush}
}}
"""
    )
    objects = []
    for module in ["HaloCore", "HaloEffects", "HaloSettings", "HaloSettingsUI"]:
        whole_module = products / f"{module}.o"
        module_build = sorted((products / f"{module}.build").glob("*.o"))
        if whole_module.exists():
            objects.append(whole_module)
        elif module_build:
            objects.extend(module_build)
        else:
            # Swift Build uses a separate intermediates tree.
            intermediates = root / ".build/out/Intermediates.noindex"
            objects.extend(sorted(intermediates.glob(f"{module}.build/Release/{module}-t.build/Objects-normal/*/*.o")))

    binary = temp / "SliderBenchmark"
    subprocess.run(
        ["swiftc", "-O", "-target", f"{target}14.0", "-I", products, "-I", products / "Modules",
         temp / "AppDelegate.swift", model, temp / "BenchmarkSetup.swift",
         Path(__file__).with_name("SliderBenchmark.swift"), *objects, "-o", binary],
        check=True,
    )
    subprocess.run([binary], check=True)
