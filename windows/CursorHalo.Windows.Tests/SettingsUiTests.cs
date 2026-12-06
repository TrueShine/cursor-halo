using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using CursorHalo.Windows;

internal static class SettingsUiTests
{
    internal static void Run()
    {
        DraftRequiresApply();
        ApplyPreservesUneditedChanges();
        ExplicitPresetLoadAppliesAsUnit();
        ImportReplacesPresetLoad();
        StartupRecoveryCanSaveDefaults();
        MonitorListFollowsTopology();
        MinimumSizeLayout();
        RenderEffectPreviews();
        Console.WriteLine("Settings UI tested offscreen at 100% and 150% scale.");
    }

    private static void ApplyPreservesUneditedChanges()
    {
        var opened = new AppSettings();
        var latest = opened;
        var window = new SettingsWindow(opened, [], (draft, presetLoaded) =>
        {
            latest = SettingsEdits.Merge(opened, draft, latest, presetLoaded);
            opened = latest;
            return null;
        }, null) { ReadAppliedSettings = () => latest };
        try
        {
            var diameter = Find<Slider>(window, "HighlightDiameter");
            diameter.Value = 91;
            latest = latest with
            {
                Enabled = false,
                Effects = latest.Effects with
                {
                    Highlight = latest.Effects.Highlight with { Enabled = false, Diameter = 62 },
                    Trail = latest.Effects.Trail with { Enabled = true }
                },
                Shortcuts = new(latest.Shortcuts) { [ShortcutAction.ToggleTrail] = null }
            };
            window.ApplyDraft();
            Check(!latest.Enabled && !latest.Effects.Highlight.Enabled && latest.Effects.Highlight.Diameter == 91 &&
                latest.Effects.Trail.Enabled && latest.Shortcuts[ShortcutAction.ToggleTrail] is null &&
                Find<CheckBox>(window, "EffectsEnabled").IsChecked == false &&
                !Find<Button>(window, "ApplySettings").IsEnabled,
                "Applying an edited field should preserve external settings and refresh the clean draft.");
            diameter.Value = 110;
            latest = latest with { Enabled = true };
            window.ApplyDraft();
            Check(latest.Enabled && latest.Effects.Highlight.Diameter == 110,
                "A second Apply should compare its edits with the newly applied settings.");
        }
        finally { window.Close(); }
    }

    // Mirrors TrayApplication: Apply merges the draft into the latest saved settings, which the tray may have changed.
    private static void ExplicitPresetLoadAppliesAsUnit()
    {
        var recording = new AppSettings();
        var modified = recording with
        {
            Effects = recording.Effects with { Highlight = recording.Effects.Highlight with { Diameter = 80 } }
        };
        // Window opened on a modified or clean Recording; the tray then selects Decorative; the window reloads Recording.
        foreach (var start in new[] { modified, recording })
        {
            var opened = start;
            var latest = start;
            int saves = 0;
            var window = new SettingsWindow(opened, [], (draft, presetLoaded) =>
            {
                saves++;
                latest = SettingsEdits.Merge(opened, draft, latest, presetLoaded);
                opened = latest;
                return null;
            }, null) { ReadAppliedSettings = () => latest };
            try
            {
                var apply = Find<Button>(window, "ApplySettings");
                var diameter = Find<Slider>(window, "HighlightDiameter");
                Check(!apply.IsEnabled && diameter.Value == start.Effects.Highlight.Diameter,
                    "The window must open clean and show the saved effects.");
                latest = latest.WithPreset(Preset.Decorative);
                LoadPreset(window, Preset.Recording);
                Check(apply.IsEnabled && diameter.Value == 56 &&
                    Find<TextBlock>(window, "DraftPreset").Text == "Active preset · Recording" &&
                    Find<TextBlock>(window, "ApplyStatus").Text == "Unsaved changes. Closing discards them.",
                    "An explicit preset load must refresh the inputs and stay pending even when it matches the opened settings.");
                window.ApplyDraft();
                Check(saves == 1 && latest.ActivePresetId == Preset.Recording.Id && latest.Effects == Preset.Recording.Effects &&
                    !apply.IsEnabled, "Reloading the opened preset must replace the effects and active ID as one unit.");

                // After a load, field edits stay within the preset unit while other settings still merge.
                LoadPreset(window, Preset.Presentation);
                diameter.Value = 120;
                latest = latest.WithPreset(Preset.Decorative) with { Enabled = false };
                window.ApplyDraft();
                Check(saves == 2 && latest.ActivePresetId == Preset.Presentation.Id && !latest.Enabled &&
                    latest.Effects == Preset.Presentation.Effects with
                    {
                        Highlight = Preset.Presentation.Effects.Highlight with { Diameter = 120 }
                    }, "A loaded preset with edits must apply whole while unrelated tray changes survive.");

                // Without a load, edits merge field by field again.
                diameter.Value = 130;
                latest = latest with { Effects = latest.Effects with { Trail = latest.Effects.Trail with { Enabled = true } } };
                window.ApplyDraft();
                Check(saves == 3 && latest.Effects.Highlight.Diameter == 130 && latest.Effects.Trail.Enabled &&
                    latest.ActivePresetId == Preset.Presentation.Id, "Ordinary edits after Apply must merge per field.");

                // Closing discards a pending load.
                LoadPreset(window, Preset.Decorative);
            }
            finally { window.Close(); }
            var reopened = new SettingsWindow(latest, [], (_, _) => throw new InvalidOperationException("Unexpected Apply."), null);
            try
            {
                Check(!Find<Button>(reopened, "ApplySettings").IsEnabled && latest.ActivePresetId == Preset.Presentation.Id,
                    "Closing must discard a loaded preset that was not applied.");
            }
            finally { reopened.Close(); }
        }

        // A recovery save keeps the single explicit save and commits a loaded preset.
        AppSettings? saved = null;
        var recovery = new SettingsWindow(new AppSettings(), [], (draft, presetLoaded) =>
        {
            Check(saved is null && presetLoaded, "Recovery must save the loaded preset exactly once.");
            saved = draft;
            return null;
        }, "Saved settings could not be loaded.") { OfferRecoverySave = true };
        try
        {
            LoadPreset(recovery, Preset.Decorative);
            recovery.ApplyDraft();
            recovery.ApplyDraft();
            Check(saved is { ActivePresetId: "builtin.decorative" } && saved.Effects == Preset.Decorative.Effects &&
                !Find<Button>(recovery, "ApplySettings").IsEnabled, "Recovery Apply must clear the pending preset load.");
        }
        finally { recovery.Close(); }
    }

    private static void MonitorListFollowsTopology()
    {
        var second = new DisplayInfo(@"\\.\DISPLAY2", "Display 2", default);
        var third = new DisplayInfo(@"\\.\DISPLAY3", "Display 3", default);
        IReadOnlyList<DisplayInfo> connected = [third];
        var window = new SettingsWindow(new AppSettings { DisplayDevice = second.DeviceName }, [second],
            (_, _) => throw new InvalidOperationException("Unexpected Apply."), null) { ReadDisplays = () => connected };
        try
        {
            var picker = Find<ComboBox>(window, "DisplayDevice");
            static object? Field(object item, string name) => item.GetType().GetProperty(name)!.GetValue(item);
            string Labels() => string.Join("|", picker.Items.Cast<object>().Select(item => Field(item, "Label")));
            Check(Labels() == "All monitors|Display 2", "The initial monitor list must come from the opened enumeration.");
            typeof(ComboBox).GetMethod("OnDropDownOpened", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic)!
                .Invoke(picker, [EventArgs.Empty]);
            Check(Labels() == $"All monitors|Display 3|Disconnected monitor ({second.DeviceName})" &&
                (string?)Field(picker.SelectedItem, "Value") == second.DeviceName &&
                !Find<Button>(window, "ApplySettings").IsEnabled,
                "Opening the list must show current monitors and keep a detached selection without editing the draft.");
        }
        finally { window.Close(); }
    }

    // Opened on Recording, the tray switches to Decorative, then a Recording JSON with diameter 86 is imported.
    // The result must not depend on whether a preset was loaded before the import.
    private static void ImportReplacesPresetLoad()
    {
        DirectoryInfo temporary = Directory.CreateTempSubdirectory("cursor-halo-import-");
        try
        {
            string file = Path.Combine(temporary.FullName, "import.json");
            string broken = Path.Combine(temporary.FullName, "broken.json");
            var recording = new AppSettings();
            SettingsStore.Write(file, recording with
            {
                Effects = recording.Effects with { Highlight = recording.Effects.Highlight with { Diameter = 86 } }
            });
            File.WriteAllText(broken, "{");

            (AppSettings Result, int Saves) Run(Action<SettingsWindow> edit)
            {
                var opened = recording;
                var latest = recording;
                int saves = 0;
                var window = new SettingsWindow(opened, [], (draft, presetLoaded) =>
                {
                    saves++;
                    latest = SettingsEdits.Merge(opened, draft, latest, presetLoaded);
                    opened = latest;
                    return null;
                }, null) { ReadAppliedSettings = () => latest };
                try
                {
                    latest = latest.WithPreset(Preset.Decorative);
                    edit(window);
                    window.ApplyDraft();
                    window.ApplyDraft();
                    Check(!Find<Button>(window, "ApplySettings").IsEnabled, "Apply must leave the window clean.");
                }
                finally { window.Close(); }
                return (latest, saves);
            }

            var direct = Run(window => window.ImportFile(file));
            var afterLoad = Run(window =>
            {
                LoadPreset(window, Preset.Recording);
                window.ImportFile(file);
            });
            Check(afterLoad.Saves == 1 && direct.Saves == 1 && afterLoad.Result.Effects == direct.Result.Effects &&
                afterLoad.Result.ActivePresetId == direct.Result.ActivePresetId &&
                direct.Result.ActivePresetId == Preset.Decorative.Id &&
                direct.Result.Effects == Preset.Decorative.Effects with
                {
                    Highlight = Preset.Decorative.Effects.Highlight with { Diameter = 86 }
                }, "A successful import must merge its edits the same way whether or not a preset was loaded first.");

            var failed = Run(window =>
            {
                LoadPreset(window, Preset.Recording);
                window.ImportFile(broken);
                Check(Find<TextBlock>(window, "ApplyStatus").Text.Length > 0 &&
                    Find<Button>(window, "ApplySettings").IsEnabled, "A failed import must report and keep the loaded preset.");
            });
            Check(failed.Saves == 1 && failed.Result.ActivePresetId == Preset.Recording.Id &&
                failed.Result.Effects == Preset.Recording.Effects,
                "A failed import must keep the earlier preset load, which still saves the whole preset once.");
        }
        finally { temporary.Delete(recursive: true); }
    }

    private static void LoadPreset(SettingsWindow window, Preset preset)
    {
        var presets = Find<ComboBox>(window, "SettingsPreset");
        presets.SelectedItem = presets.Items.Cast<Preset>().First(item => item.Id == preset.Id);
        Find<Button>(window, "LoadPreset").RaiseEvent(new RoutedEventArgs(ButtonBase.ClickEvent));
    }

    private static void DraftRequiresApply()
    {
        var original = new AppSettings();
        int attempts = 0;
        AppSettings? applied = null;
        var displays = new[] { new DisplayInfo(@"\\.\DISPLAY2", "Secondary monitor", default) };
        var window = new SettingsWindow(original, displays, (candidate, _) =>
        {
            attempts++;
            if (attempts == 1) return "The settings could not be saved.";
            applied = candidate;
            return null;
        }, null);
        try
        {
            var apply = Find<Button>(window, "ApplySettings");
            var diameter = Find<Slider>(window, "HighlightDiameter");
            var direction = Find<CheckBox>(window, "RippleReverseDirections");
            var display = Find<ComboBox>(window, "DisplayDevice");
            var colors = Find<ComboBox>(window, "TrailColorMode");
            var shortcut = Find<ComboBox>(window, "ShortcutToggleTrail");
            var input = Find<TextBox>(window, "HighlightColor");
            Check(!apply.IsEnabled, "A fresh settings window must start clean.");

            var range = (IRangeValueProvider)new SliderAutomationPeer(diameter).GetPattern(PatternInterface.RangeValue)!;
            Check(range.Minimum == 20 && range.Maximum == 200 && range.SmallChange == 1 && !range.IsReadOnly,
                "The native slider must expose its adjustable values to accessibility tools.");
            range.SetValue(91);
            Check(Find<TextBlock>(window, "HighlightDiameterValue").Text == "91 DIP", "The slider value must update with the draft.");
            direction.IsChecked = true;
            Check(Find<TextBlock>(window, "RippleDirections").Text.Contains("Left click contracts", StringComparison.Ordinal),
                "The left and right direction labels must follow the reversal.");
            display.SelectedIndex = 1;
            colors.SelectedIndex = (int)TrailColorMode.Ocean;
            shortcut.SelectedIndex = 0;
            input.Text = "#BAD";
            window.ApplyDraft();
            Check(!apply.IsEnabled && attempts == 0 && original.Effects.Highlight.Diameter == 56 &&
                original.Shortcuts[ShortcutAction.ToggleTrail] is not null, "Invalid or uncommitted edits must stay in the window.");

            input.Text = "#12345678";
            Check(apply.IsEnabled && attempts == 0, "Repairing an invalid field must restore the Apply action.");
            window.ApplyDraft();
            Check(apply.IsEnabled && Find<TextBlock>(window, "ApplyStatus").Text == "The settings could not be saved." &&
                attempts == 1 && applied is null, "A failed save must retain the draft and report the failure.");
            window.ApplyDraft();
            Check(applied is not null && attempts == 2 && !apply.IsEnabled &&
                applied.Effects.Highlight.Diameter == 91 && applied.Effects.Highlight.Color == "#12345678" &&
                applied.Effects.Ripple.ReverseDirections && applied.Effects.Trail.ColorMode == TrailColorMode.Ocean &&
                applied.DisplayDevice == displays[0].DeviceName && applied.Shortcuts[ShortcutAction.ToggleTrail] is null,
                "Apply must publish the complete draft once and mark it clean on success.");
            window.ApplyDraft();
            diameter.Value = 110;
            Check(attempts == 2 && applied!.Effects.Highlight.Diameter == 91,
                "Editing after Apply must keep the applied settings intact.");
        }
        finally
        {
            window.Close();
        }

        var reopened = new SettingsWindow(applied!, displays, (_, _) => throw new InvalidOperationException("Unexpected Apply."), null);
        try
        {
            Check(Find<Slider>(reopened, "HighlightDiameter").Value == 91 &&
                !Find<Button>(reopened, "ApplySettings").IsEnabled, "Closing must discard edits made after Apply.");
        }
        finally
        {
            reopened.Close();
        }
    }

    private static void StartupRecoveryCanSaveDefaults()
    {
        var defaults = new AppSettings();
        int saves = 0;
        var window = new SettingsWindow(defaults, [], (candidate, _) =>
        {
            Check(candidate == defaults, "A recovery save must persist the fallback settings as presented.");
            saves++;
            return null;
        }, "Saved settings could not be loaded. Apply and save to replace them.") { OfferRecoverySave = true };
        try
        {
            var apply = Find<Button>(window, "ApplySettings");
            Check(apply.IsEnabled && saves == 0, "Recovery must offer an explicit save without a dummy edit.");
            window.ApplyDraft();
            Check(!apply.IsEnabled && saves == 1, "A successful recovery save must clear the warning and mark settings clean.");
        }
        finally
        {
            window.Close();
        }

        var shortcutWarning = new SettingsWindow(defaults, [], (_, _) => throw new InvalidOperationException("Unexpected Apply."),
            "Unavailable global shortcuts: Ctrl+Alt+A.");
        try
        {
            Check(!Find<Button>(shortcutWarning, "ApplySettings").IsEnabled,
                "An unavailable shortcut should prompt editing its binding.");
        }
        finally { shortcutWarning.Close(); }
    }

    private static void MinimumSizeLayout()
    {
        var applied = new AppSettings
        {
            Effects = new EffectSettings
            {
                Highlight = new(Shape: HighlightShape.Ring, IdleFade: true),
                Trail = new(Style: TrailStyle.SparkleParticles)
            }
        };
        var window = new SettingsWindow(applied, [], (_, _) => throw new InvalidOperationException("Unexpected Apply."), null);
        var root = (FrameworkElement)window.Content;
        window.Content = null;
        try
        {
            var tabs = Find<TabControl>(root, "SettingsTabs");
            var client = new Size(window.MinWidth - 16, window.MinHeight - 40);
            foreach (var dpi in new[] { 1.0, 1.5 })
            {
                for (int i = 0; i < tabs.Items.Count; i++)
                {
                    tabs.SelectedIndex = i;
                    var image = Render(root, client, dpi);
                    var tab = (TabItem)tabs.Items[i];
                    Check(tab.ActualHeight >= 24 && tab.ActualWidth >= 45 &&
                        tab.TranslatePoint(new Point(tab.ActualWidth, 0), root).X <= root.ActualWidth,
                        $"Tab {tab.Header} must fit in the settings window at {dpi:P0}.");
                    var button = Find<Button>(root, "ApplySettings");
                    Check(button.Focusable && button.ActualHeight >= 28 && button.ActualWidth >= 90 &&
                        button.TranslatePoint(new Point(button.ActualWidth, button.ActualHeight), root).Y <= root.ActualHeight,
                        $"Apply must fit in the footer at {dpi:P0}.");
                    var visible = (DependencyObject)tab.Content;
                    foreach (var slider in Descendants(visible).OfType<Slider>().Where(slider => slider.ActualWidth > 0))
                        Check(slider.ActualWidth >= 124 && slider.ActualHeight >= 20 && slider.Focusable,
                            $"Slider {AutomationProperties.GetAutomationId(slider)} must fit at {dpi:P0}.");
                    SaveEvidence(image, $"settings-{i}-{dpi * 100:0}.png");
                }
            }

            foreach (var (id, minimum, maximum, step) in new (string, double, double, double)[]
            {
                ("HighlightDiameter", 20, 200, 1), ("HighlightLineWidth", 1, 20, 1), ("HighlightOpacity", 0, 1, .01),
                ("HighlightIdleDelay", .5, 60, .1), ("HighlightFadeDuration", .05, 5, .05),
                ("RippleDiameter", 20, 400, 1), ("RippleDuration", .1, 3, .05), ("RippleLineWidth", 1, 20, 1),
                ("RippleOpacity", 0, 1, .01), ("SpotlightRadius", 60, 600, 1), ("SpotlightDimOpacity", 0, .95, .01),
                ("SpotlightEdgeSoftness", 0, 200, 1), ("SpotlightFadeDuration", 0, 2, .05),
                ("TrailLineWidth", 1, 40, 1), ("TrailParticleSize", 1, 32, 1), ("TrailBirthRate", 5, 200, 1),
                ("TrailLifetime", .2, 2, .05), ("TrailOpacity", 0, 1, .01)
            })
            {
                var slider = Find<Slider>(root, id);
                var low = Find<TextBlock>(root, id + "Minimum");
                var high = Find<TextBlock>(root, id + "Maximum");
                var value = Find<TextBlock>(root, id + "Value");
                Check(slider.Minimum == minimum && slider.Maximum == maximum && slider.SmallChange == step &&
                    slider.TickPlacement == TickPlacement.None && low.Text.Length > 0 && high.Text.Length > 0,
                    $"Slider {id} must show the real endpoints without intermediate tick marks.");
                slider.Value = minimum;
                Check(value.Text == low.Text, $"Slider {id} must show its lower endpoint value.");
                slider.Value = maximum;
                Check(value.Text == high.Text, $"Slider {id} must show its upper endpoint value.");
            }
        }
        finally
        {
            window.Close();
        }
    }

    private static void RenderEffectPreviews()
    {
        var defaults = new EffectSettings();
        foreach (var (kind, first, second) in new[]
        {
            (PreviewKind.Highlight, defaults with { Highlight = new(Diameter: 20) },
                defaults with { Highlight = new(Shape: HighlightShape.Ring, Diameter: 200) }),
            (PreviewKind.Ripple, defaults, defaults with { Ripple = new(ReverseDirections: true) }),
            (PreviewKind.Spotlight, defaults with { Spotlight = new(Radius: 60) },
                defaults with { Spotlight = new(Radius: 600) }),
            (PreviewKind.Trail, defaults with { Trail = new(ColorMode: TrailColorMode.Sunset, LineWidth: 16) },
                defaults with { Trail = new(ColorMode: TrailColorMode.Ocean, LineWidth: 40) })
        })
        {
            var preview = new EffectPreview(kind);
            foreach (var dpi in new[] { 1.0, 1.5 })
            {
                var size = new Size(550, 200);
                preview.Update(first);
                var a = Render(preview, size, dpi);
                preview.Update(second);
                var b = Render(preview, size, dpi);
                Check(!CopyPixels(a).SequenceEqual(CopyPixels(b)), $"{kind} settings must change the rendered preview at {dpi:P0}.");
                SaveEvidence(b, $"preview-{kind}-{dpi * 100:0}.png");
            }
        }
    }

    private static RenderTargetBitmap Render(FrameworkElement root, Size size, double scale)
    {
        VisualTreeHelper.SetRootDpi(root, new DpiScale(scale, scale));
        root.Measure(size);
        root.Arrange(new Rect(size));
        root.UpdateLayout();
        var image = new RenderTargetBitmap((int)(size.Width * scale), (int)(size.Height * scale),
            96 * scale, 96 * scale, PixelFormats.Pbgra32);
        image.Render(root);
        return image;
    }

    private static byte[] CopyPixels(RenderTargetBitmap image)
    {
        int stride = image.PixelWidth * 4;
        var bytes = new byte[stride * image.PixelHeight];
        image.CopyPixels(bytes, stride, 0);
        return bytes;
    }

    private static void SaveEvidence(RenderTargetBitmap image, string name)
    {
        if (Environment.GetEnvironmentVariable("CURSOR_HALO_UI_EVIDENCE") is not { Length: > 0 } folder)
            return;
        Directory.CreateDirectory(folder);
        var png = new PngBitmapEncoder();
        png.Frames.Add(BitmapFrame.Create(image));
        using var output = File.Create(Path.Combine(folder, name));
        png.Save(output);
    }

    private static T Find<T>(DependencyObject root, string id) where T : DependencyObject =>
        Descendants(root).OfType<T>().First(element => AutomationProperties.GetAutomationId(element) == id);

    private static IEnumerable<DependencyObject> Descendants(DependencyObject root)
    {
        yield return root;
        foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
        {
            foreach (var descendant in Descendants(child))
                yield return descendant;
        }
    }

    private static void Check(bool condition, string message)
    {
        if (!condition)
            throw new InvalidOperationException(message);
    }
}
