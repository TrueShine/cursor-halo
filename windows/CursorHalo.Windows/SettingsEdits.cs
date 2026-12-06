using System;
using System.Collections.Generic;
using System.Linq;

namespace CursorHalo.Windows;

internal static class SettingsEdits
{
    // replaceEffects marks an explicit preset load: its effects and ID apply as one unit, even when the ID is unchanged.
    internal static AppSettings Merge(AppSettings opened, AppSettings draft, AppSettings latest, bool replaceEffects = false)
    {
        if (ReferenceEquals(opened, latest)) return draft;

        var shortcuts = new Dictionary<ShortcutAction, Shortcut?>(latest.Shortcuts);
        foreach (var action in Enum.GetValues<ShortcutAction>())
        {
            var edited = draft.Shortcuts.GetValueOrDefault(action);
            if (edited != opened.Shortcuts.GetValueOrDefault(action))
                shortcuts[action] = edited;
        }
        var customPresets = latest.CustomPresets.ToDictionary(preset => preset.Id, StringComparer.Ordinal);
        var originalPresets = opened.CustomPresets.ToDictionary(preset => preset.Id, StringComparer.Ordinal);
        var editedPresets = draft.CustomPresets.ToDictionary(preset => preset.Id, StringComparer.Ordinal);
        foreach (string id in originalPresets.Keys)
            if (!editedPresets.ContainsKey(id))
                customPresets.Remove(id);
        foreach (var (id, preset) in editedPresets)
            if (preset != originalPresets.GetValueOrDefault(id))
                customPresets[id] = preset;

        bool selectedPreset = replaceEffects ||
            draft.ActivePresetId is not null && draft.ActivePresetId != opened.ActivePresetId;
        string? active = selectedPreset ? draft.ActivePresetId :
            Edited(opened.ActivePresetId, draft.ActivePresetId, latest.ActivePresetId);
        if (active is not null && !customPresets.ContainsKey(active) && !Preset.BuiltIn.Any(preset => preset.Id == active))
            active = null;

        return latest with
        {
            Enabled = Edited(opened.Enabled, draft.Enabled, latest.Enabled),
            StartAtSignIn = Edited(opened.StartAtSignIn, draft.StartAtSignIn, latest.StartAtSignIn),
            DisplayDevice = Edited(opened.DisplayDevice, draft.DisplayDevice, latest.DisplayDevice),
            ActivePresetId = active,
            Effects = selectedPreset ? draft.Effects : MergeEffects(opened.Effects, draft.Effects, latest.Effects),
            CustomPresets = customPresets.Values.ToArray(),
            Shortcuts = shortcuts
        };
    }

    private static EffectSettings MergeEffects(EffectSettings opened, EffectSettings draft, EffectSettings latest) => new()
    {
        Highlight = Merge(opened.Highlight, draft.Highlight, latest.Highlight),
        Ripple = Merge(opened.Ripple, draft.Ripple, latest.Ripple),
        Spotlight = Merge(opened.Spotlight, draft.Spotlight, latest.Spotlight),
        Trail = Merge(opened.Trail, draft.Trail, latest.Trail)
    };

    private static HighlightSettings Merge(HighlightSettings opened, HighlightSettings draft, HighlightSettings latest) => latest with
    {
        Enabled = Edited(opened.Enabled, draft.Enabled, latest.Enabled),
        Shape = Edited(opened.Shape, draft.Shape, latest.Shape),
        Diameter = Edited(opened.Diameter, draft.Diameter, latest.Diameter),
        LineWidth = Edited(opened.LineWidth, draft.LineWidth, latest.LineWidth),
        Color = Edited(opened.Color, draft.Color, latest.Color),
        Opacity = Edited(opened.Opacity, draft.Opacity, latest.Opacity),
        IdleFade = Edited(opened.IdleFade, draft.IdleFade, latest.IdleFade),
        IdleDelay = Edited(opened.IdleDelay, draft.IdleDelay, latest.IdleDelay),
        FadeDuration = Edited(opened.FadeDuration, draft.FadeDuration, latest.FadeDuration)
    };

    private static RippleSettings Merge(RippleSettings opened, RippleSettings draft, RippleSettings latest) => latest with
    {
        Enabled = Edited(opened.Enabled, draft.Enabled, latest.Enabled),
        LeftColor = Edited(opened.LeftColor, draft.LeftColor, latest.LeftColor),
        RightColor = Edited(opened.RightColor, draft.RightColor, latest.RightColor),
        Rainbow = Edited(opened.Rainbow, draft.Rainbow, latest.Rainbow),
        ReverseDirections = Edited(opened.ReverseDirections, draft.ReverseDirections, latest.ReverseDirections),
        Diameter = Edited(opened.Diameter, draft.Diameter, latest.Diameter),
        Duration = Edited(opened.Duration, draft.Duration, latest.Duration),
        LineWidth = Edited(opened.LineWidth, draft.LineWidth, latest.LineWidth),
        Opacity = Edited(opened.Opacity, draft.Opacity, latest.Opacity)
    };

    private static SpotlightSettings Merge(SpotlightSettings opened, SpotlightSettings draft, SpotlightSettings latest) => latest with
    {
        Enabled = Edited(opened.Enabled, draft.Enabled, latest.Enabled),
        Radius = Edited(opened.Radius, draft.Radius, latest.Radius),
        DimOpacity = Edited(opened.DimOpacity, draft.DimOpacity, latest.DimOpacity),
        EdgeSoftness = Edited(opened.EdgeSoftness, draft.EdgeSoftness, latest.EdgeSoftness),
        Color = Edited(opened.Color, draft.Color, latest.Color),
        FadeDuration = Edited(opened.FadeDuration, draft.FadeDuration, latest.FadeDuration)
    };

    private static TrailSettings Merge(TrailSettings opened, TrailSettings draft, TrailSettings latest) => latest with
    {
        Enabled = Edited(opened.Enabled, draft.Enabled, latest.Enabled),
        Style = Edited(opened.Style, draft.Style, latest.Style),
        ColorMode = Edited(opened.ColorMode, draft.ColorMode, latest.ColorMode),
        Color = Edited(opened.Color, draft.Color, latest.Color),
        LineWidth = Edited(opened.LineWidth, draft.LineWidth, latest.LineWidth),
        ParticleSize = Edited(opened.ParticleSize, draft.ParticleSize, latest.ParticleSize),
        Lifetime = Edited(opened.Lifetime, draft.Lifetime, latest.Lifetime),
        BirthRate = Edited(opened.BirthRate, draft.BirthRate, latest.BirthRate),
        Opacity = Edited(opened.Opacity, draft.Opacity, latest.Opacity)
    };

    private static T Edited<T>(T opened, T draft, T latest) =>
        EqualityComparer<T>.Default.Equals(opened, draft) ? latest : draft;
}
