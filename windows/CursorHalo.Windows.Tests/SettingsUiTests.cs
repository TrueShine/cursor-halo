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
        StartupRecoveryCanSaveDefaults();
        MinimumSizeLayout();
        RenderEffectPreviews();
        Console.WriteLine("Settings UI tested offscreen at 100% and 150% scale.");
    }

    private static void ApplyPreservesUneditedChanges()
    {
        var opened = new AppSettings();
        var latest = opened;
        var window = new SettingsWindow(opened, [], draft =>
        {
            latest = SettingsEdits.Merge(opened, draft, latest);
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

    private static void DraftRequiresApply()
    {
        var original = new AppSettings();
        int attempts = 0;
        AppSettings? applied = null;
        var displays = new[] { new DisplayInfo(@"\\.\DISPLAY2", "Secondary monitor", default) };
        var window = new SettingsWindow(original, displays, candidate =>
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

        var reopened = new SettingsWindow(applied!, displays, _ => throw new InvalidOperationException("Unexpected Apply."), null);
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
        var window = new SettingsWindow(defaults, [], candidate =>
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

        var shortcutWarning = new SettingsWindow(defaults, [], _ => throw new InvalidOperationException("Unexpected Apply."),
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
        var window = new SettingsWindow(applied, [], _ => throw new InvalidOperationException("Unexpected Apply."), null);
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
