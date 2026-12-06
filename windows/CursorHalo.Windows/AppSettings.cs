using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;

namespace CursorHalo.Windows;

internal enum HighlightShape { FilledCircle, Ring }
internal enum TrailStyle { Line, SparkleParticles }
internal enum TrailColorMode { Solid, Rainbow, Sunset, Ocean, Aurora, CottonCandy }

internal sealed record HighlightSettings(
    bool Enabled = true, HighlightShape Shape = HighlightShape.FilledCircle, double Diameter = 56,
    double LineWidth = 4, string Color = "#FFD400", double Opacity = .35,
    bool IdleFade = false, double IdleDelay = 3, double FadeDuration = .3);

internal sealed record RippleSettings(
    bool Enabled = true, string LeftColor = "#0A84FF", string RightColor = "#FF9F0A",
    bool Rainbow = false, bool ReverseDirections = false, double Diameter = 120,
    double Duration = .5, double LineWidth = 4, double Opacity = .8);

internal sealed record SpotlightSettings(
    bool Enabled = false, double Radius = 160, double DimOpacity = .6, double EdgeSoftness = 40,
    string Color = "#000000", double FadeDuration = .2);

internal sealed record TrailSettings(
    bool Enabled = false, TrailStyle Style = TrailStyle.Line, TrailColorMode ColorMode = TrailColorMode.Solid,
    string Color = "#FF2D92", double LineWidth = 8, double ParticleSize = 6, double Lifetime = .6,
    double BirthRate = 60, double Opacity = .8);

internal sealed record EffectSettings
{
    public HighlightSettings Highlight { get; init; } = new();
    public RippleSettings Ripple { get; init; } = new();
    public SpotlightSettings Spotlight { get; init; } = new();
    public TrailSettings Trail { get; init; } = new();

    internal void Validate()
    {
        Range(Highlight.Diameter, 20, 200, "Highlight diameter");
        Range(Highlight.LineWidth, 1, 20, "Highlight line width");
        Range(Highlight.Opacity, 0, 1, "Highlight opacity");
        Range(Highlight.IdleDelay, .5, 60, "Highlight idle delay");
        Range(Highlight.FadeDuration, .05, 5, "Highlight fade duration");
        Rgba.Parse(Highlight.Color);
        Range(Ripple.Diameter, 20, 400, "Ripple diameter");
        Range(Ripple.Duration, .1, 3, "Ripple duration");
        Range(Ripple.LineWidth, 1, 20, "Ripple line width");
        Range(Ripple.Opacity, 0, 1, "Ripple opacity");
        Rgba.Parse(Ripple.LeftColor);
        Rgba.Parse(Ripple.RightColor);
        Range(Spotlight.Radius, 60, 600, "Spotlight radius");
        Range(Spotlight.DimOpacity, 0, .95, "Spotlight opacity");
        Range(Spotlight.EdgeSoftness, 0, 200, "Spotlight edge softness");
        Range(Spotlight.FadeDuration, 0, 2, "Spotlight fade duration");
        Rgba.Parse(Spotlight.Color);
        Range(Trail.LineWidth, 1, 40, "Trail line width");
        Range(Trail.ParticleSize, 1, 32, "Trail particle size");
        Range(Trail.Lifetime, .2, 2, "Trail lifetime");
        Range(Trail.BirthRate, 5, 200, "Trail sample rate");
        Range(Trail.Opacity, 0, 1, "Trail opacity");
        Rgba.Parse(Trail.Color);
    }

    private static void Range(double value, double min, double max, string name)
    {
        if (!double.IsFinite(value) || value < min || value > max)
            throw new InvalidDataException($"{name} must be between {min} and {max}.");
    }
}

internal readonly record struct Rgba(byte Red, byte Green, byte Blue, byte Alpha = 255)
{
    internal static Rgba Parse(string hex)
    {
        if (hex.Length is not (7 or 9) || hex[0] != '#' ||
            !uint.TryParse(hex.AsSpan(1), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out uint n))
            throw new InvalidDataException("Enter a color as #RRGGBB or #RRGGBBAA.");
        if (hex.Length == 7) n = (n << 8) | 255;
        return new Rgba((byte)(n >> 24), (byte)(n >> 16), (byte)(n >> 8), (byte)n);
    }
}

internal sealed record Preset(string Id, string Name, EffectSettings Effects)
{
    internal static readonly Preset Recording = new("builtin.recording", "Recording", new());
    internal static readonly Preset Presentation = new("builtin.presentation", "Presentation", new EffectSettings
    {
        Highlight = new(Diameter: 80, Opacity: .3, IdleFade: true),
        Ripple = new(Diameter: 160, Duration: .6),
        Spotlight = new(Radius: 200, DimOpacity: .55)
    });
    internal static readonly Preset Decorative = new("builtin.decorative", "Decorative", new EffectSettings
    {
        Highlight = new(Enabled: false),
        Ripple = new(Rainbow: true),
        Trail = new(Enabled: true, Style: TrailStyle.SparkleParticles, ColorMode: TrailColorMode.Rainbow)
    });
    internal static IReadOnlyList<Preset> BuiltIn { get; } = [Recording, Presentation, Decorative];
}

internal enum ShortcutAction
{
    ToggleEffects = 1, ToggleHighlight, ToggleSpotlight, ToggleTrail, Recording, Presentation, Decorative
}

[Flags]
internal enum ShortcutModifiers : uint { None = 0, Alt = 1, Control = 2, Shift = 4 }

internal sealed record Shortcut(ShortcutModifiers Modifiers, int Key)
{
    internal static readonly int[] Keys =
        [.. Enumerable.Range('A', 26), .. Enumerable.Range('0', 10), .. Enumerable.Range(0x70, 20)];

    internal static string KeyName(int key) => key >= 0x70 ? $"F{key - 0x6F}" : ((char)key).ToString();

    public override string ToString()
    {
        string prefix = Modifiers.HasFlag(ShortcutModifiers.Control) ? "Ctrl+" : "";
        if (Modifiers.HasFlag(ShortcutModifiers.Alt)) prefix += "Alt+";
        if (Modifiers.HasFlag(ShortcutModifiers.Shift)) prefix += "Shift+";
        return prefix + KeyName(Key);
    }

    internal void Validate()
    {
        const ShortcutModifiers primary = ShortcutModifiers.Control | ShortcutModifiers.Alt;
        if (!Keys.Contains(Key) || (Modifiers & ~(primary | ShortcutModifiers.Shift)) != 0 ||
            (Key < 0x70 && (Modifiers & primary) == 0) || Key == 0x7B)
            throw new InvalidDataException("Use Ctrl or Alt with letters and numbers, or choose a function key other than F12.");
    }
}

internal sealed record AppSettings
{
    public bool Enabled { get; init; } = true;
    public bool StartAtSignIn { get; init; }
    public string? DisplayDevice { get; init; }
    public string? ActivePresetId { get; init; } = Preset.Recording.Id;
    public EffectSettings Effects { get; init; } = Preset.Recording.Effects;
    public Preset[] CustomPresets { get; init; } = [];
    public Dictionary<ShortcutAction, Shortcut?> Shortcuts { get; init; } = new()
    {
        [ShortcutAction.ToggleEffects] = DefaultShortcut('A'),
        [ShortcutAction.ToggleHighlight] = DefaultShortcut('H'),
        [ShortcutAction.ToggleSpotlight] = DefaultShortcut('S'),
        [ShortcutAction.ToggleTrail] = DefaultShortcut('T'),
        [ShortcutAction.Recording] = DefaultShortcut('1'),
        [ShortcutAction.Presentation] = DefaultShortcut('2'),
        [ShortcutAction.Decorative] = DefaultShortcut('3')
    };

    internal IEnumerable<Preset> Presets => Preset.BuiltIn.Concat(CustomPresets);

    internal AppSettings WithPreset(Preset preset) => this with { ActivePresetId = preset.Id, Effects = preset.Effects };

    internal void Validate()
    {
        Effects.Validate();
        if (DisplayDevice is { Length: > 64 })
            throw new InvalidDataException("The display identifier is too long.");
        var ids = new HashSet<string>(StringComparer.Ordinal);
        if (CustomPresets.Length > 100)
            throw new InvalidDataException("Up to 100 custom presets can be saved.");
        foreach (var preset in Presets)
        {
            if (preset is null || string.IsNullOrWhiteSpace(preset.Id) || preset.Id.Length > 80 ||
                string.IsNullOrWhiteSpace(preset.Name) || preset.Name.Length > 80 || !ids.Add(preset.Id) ||
                preset.Effects is null)
                throw new InvalidDataException("Preset identifiers must be unique, and preset names must be 1–80 characters.");
            preset.Effects.Validate();
        }
        if (ActivePresetId is not null && !ids.Contains(ActivePresetId))
            throw new InvalidDataException("The active preset does not exist.");
        var seen = new HashSet<Shortcut>();
        foreach (var (action, shortcut) in Shortcuts)
        {
            if (!Enum.IsDefined(action))
                throw new InvalidDataException("An unknown shortcut action was found.");
            if (shortcut is null) continue;
            shortcut.Validate();
            if (!seen.Add(shortcut))
                throw new InvalidDataException($"More than one action uses {shortcut}.");
        }
    }

    private static Shortcut DefaultShortcut(int key) => new(ShortcutModifiers.Control | ShortcutModifiers.Alt, key);
}
