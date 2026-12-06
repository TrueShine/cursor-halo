using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Automation.Peers;
using System.Windows.Controls;
using System.Windows.Input;
using Microsoft.Win32;

namespace CursorHalo.Windows;

internal sealed partial class SettingsWindow : Window
{
    private readonly Func<AppSettings, bool, string?> apply;
    private readonly List<Action> refreshInputs = [];
    private readonly List<EffectPreview> previews = [];
    private readonly HashSet<TextBox> invalidColors = [];
    private readonly TextBlock warning;
    private readonly TextBlock status;
    private readonly Button applyButton;
    private AppSettings applied;
    private AppSettings draft;
    private bool refreshing;
    private bool recoverySave;
    // Set by an explicit preset load so Apply commits its effects as one unit, even for the opened preset ID.
    private bool presetLoaded;

    internal Func<AppSettings>? ReadAppliedSettings { get; init; }
    // Re-enumerated when the monitor list opens so monitors added or removed while the window is open appear.
    internal Func<IReadOnlyList<DisplayInfo>>? ReadDisplays { get; init; }
    internal Func<string?>? ReadStartupWarning { get; init; }

    internal bool OfferRecoverySave
    {
        init
        {
            recoverySave = value;
            UpdateDraft();
        }
    }

    internal SettingsWindow(AppSettings applied, IReadOnlyList<DisplayInfo> displays,
        Func<AppSettings, bool, string?> apply, string? startupWarning)
    {
        this.applied = draft = applied;
        this.apply = apply;
        Title = "Cursor Halo settings";
        Width = 740;
        Height = 665;
        MinWidth = 660;
        MinHeight = 560;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        FontSize = 14;
        UseLayoutRounding = true;
        var root = new DockPanel { Margin = new Thickness(16) };
        SetResourceReference(BackgroundProperty, SystemColors.ControlBrushKey);
        root.SetResourceReference(Panel.BackgroundProperty, SystemColors.ControlBrushKey);
        KeyboardNavigation.SetTabNavigation(root, KeyboardNavigationMode.Cycle);
        Content = root;

        warning = Text(startupWarning ?? "", wrap: true);
        warning.FontWeight = FontWeights.SemiBold;
        warning.Margin = new Thickness(0, 0, 0, 12);
        warning.Visibility = string.IsNullOrWhiteSpace(startupWarning) ? Visibility.Collapsed : Visibility.Visible;
        DockPanel.SetDock(warning, Dock.Top);
        root.Children.Add(warning);

        var footer = new Grid { Margin = new Thickness(0, 12, 0, 0) };
        footer.ColumnDefinitions.Add(new ColumnDefinition());
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        status = Text("", wrap: true);
        status.Margin = new Thickness(0, 0, 12, 0);
        NameControl(status, "ApplyStatus");
        AutomationProperties.SetLiveSetting(status, AutomationLiveSetting.Polite);
        footer.Children.Add(status);
        applyButton = ActionButton("_Apply and save", ApplyDraft, "ApplySettings");
        Grid.SetColumn(applyButton, 1);
        footer.Children.Add(applyButton);
        var close = ActionButton("_Close", Close);
        close.Margin = new Thickness(8, 0, 0, 0);
        Grid.SetColumn(close, 2);
        footer.Children.Add(close);
        DockPanel.SetDock(footer, Dock.Bottom);
        root.Children.Add(footer);

        var tabs = new TabControl();
        NameControl(tabs, "SettingsTabs");
        AddTab(tabs, "_General", Scroll(GeneralPane(displays)));
        AddTab(tabs, "_Highlight", EffectPane(PreviewKind.Highlight, HighlightPane()));
        AddTab(tabs, "Click _ripple", EffectPane(PreviewKind.Ripple, RipplePane()));
        AddTab(tabs, "S_potlight", EffectPane(PreviewKind.Spotlight, SpotlightPane()));
        AddTab(tabs, "_Trail", EffectPane(PreviewKind.Trail, TrailPane()));
        AddTab(tabs, "_Shortcuts", Scroll(ShortcutsPane()));
        AddTab(tabs, "Pr_esets", Scroll(PresetsPane()));
        root.Children.Add(tabs);

        RefreshInputs();
        UpdateDraft();
    }

    private static void AddTab(TabControl tabs, string label, UIElement content) =>
        tabs.Items.Add(new TabItem { Header = label, Padding = new Thickness(11, 6, 11, 6), Content = content });

    private StackPanel GeneralPane(IReadOnlyList<DisplayInfo> displays)
    {
        var pane = Pane("General");
        Toggle(pane, "Enable all effects", "EffectsEnabled", () => draft.Enabled,
            value => draft = draft with { Enabled = value });
        Toggle(pane, "Start at sign-in", "StartAtSignIn", () => draft.StartAtSignIn,
            value => draft = draft with { StartAtSignIn = value });

        Section(pane, "Target monitor");
        var displayPicker = ChoiceBox(new[] { new Choice<string?>(null, "All monitors") });
        NameControl(displayPicker, "DisplayDevice", "Show effects on");
        AddField(pane, "Show effects on", displayPicker);
        void RefreshDisplays()
        {
            // Retain a disconnected selection from the saved or imported settings.
            var items = new List<Choice<string?>> { new(null, "All monitors") };
            items.AddRange(displays.Select(display => new Choice<string?>(display.DeviceName, display.Label)));
            if (draft.DisplayDevice is { } id && items.All(item => item.Value != id))
                items.Add(new Choice<string?>(id, $"Disconnected monitor ({id})"));
            displayPicker.ItemsSource = items;
            displayPicker.SelectedItem = items.First(item => item.Value == draft.DisplayDevice);
        }
        refreshInputs.Add(RefreshDisplays);
        displayPicker.DropDownOpened += (_, _) =>
        {
            try { displays = ReadDisplays?.Invoke() ?? displays; }
            catch (System.ComponentModel.Win32Exception) { return; }
            refreshing = true;
            try { RefreshDisplays(); }
            finally { refreshing = false; }
        };
        displayPicker.SelectionChanged += (_, _) =>
        {
            if (refreshing || displayPicker.SelectedItem is not Choice<string?> choice)
                return;
            draft = draft with { DisplayDevice = choice.Value };
            UpdateDraft();
        };

        Section(pane, "Settings file");
        var actions = new WrapPanel();
        actions.Children.Add(ActionButton("Import JSON…", ImportSettings));
        var export = ActionButton("Export saved JSON…", ExportSettings);
        export.Margin = new Thickness(8, 0, 0, 0);
        actions.Children.Add(export);
        pane.Children.Add(actions);
        pane.Children.Add(Description("Use full-screen sharing to include cursor effects."));
        return pane;
    }

    private StackPanel ShortcutsPane()
    {
        var pane = Pane("Global shortcuts");
        pane.Children.Add(Description(
            "Choose a key and any modifiers. Letters and numbers require Ctrl or Alt. Use None to clear a shortcut."));
        var keys = new[] { new Choice<int?>(null, "None") }
            .Concat(Shortcut.Keys.Where(key => key != 0x7B)
                .Select(key => new Choice<int?>(key, Shortcut.KeyName(key))))
            .ToArray();
        foreach (var (action, label) in new (ShortcutAction, string)[]
        {
            (ShortcutAction.ToggleEffects, "Toggle all effects"),
            (ShortcutAction.ToggleHighlight, "Toggle highlight"),
            (ShortcutAction.ToggleSpotlight, "Toggle spotlight"),
            (ShortcutAction.ToggleTrail, "Toggle trail"),
            (ShortcutAction.Recording, "Recording preset"),
            (ShortcutAction.Presentation, "Presentation preset"),
            (ShortcutAction.Decorative, "Decorative preset")
        })
        {
            var row = new WrapPanel();
            var ctrl = Modifier("Ctrl", label);
            var alt = Modifier("Alt", label);
            var shift = Modifier("Shift", label);
            var key = ChoiceBox(keys);
            key.Width = 84;
            NameControl(key, $"Shortcut{action}", $"{label} key");
            row.Children.Add(key);
            row.Children.Add(ctrl);
            row.Children.Add(alt);
            row.Children.Add(shift);
            AddField(pane, label, row, key);

            void ReadShortcut()
            {
                if (refreshing || key.SelectedItem is not Choice<int?> choice)
                    return;
                var modifiers = ShortcutModifiers.None;
                if (ctrl.IsChecked == true) modifiers |= ShortcutModifiers.Control;
                if (alt.IsChecked == true) modifiers |= ShortcutModifiers.Alt;
                if (shift.IsChecked == true) modifiers |= ShortcutModifiers.Shift;
                Shortcut? shortcut = choice.Value is int selected ? new Shortcut(modifiers, selected) : null;
                draft.Shortcuts.TryGetValue(action, out var previous);
                ctrl.IsEnabled = alt.IsEnabled = shift.IsEnabled = shortcut is not null;
                if (shortcut == previous)
                    return;
                var updated = new Dictionary<ShortcutAction, Shortcut?>(draft.Shortcuts) { [action] = shortcut };
                draft = draft with { Shortcuts = updated };
                UpdateDraft();
            }

            key.SelectionChanged += (_, _) => ReadShortcut();
            foreach (var check in new[] { ctrl, alt, shift })
            {
                check.Checked += (_, _) => ReadShortcut();
                check.Unchecked += (_, _) => ReadShortcut();
            }
            refreshInputs.Add(() =>
            {
                draft.Shortcuts.TryGetValue(action, out var shortcut);
                key.SelectedItem = keys.First(item => item.Value == shortcut?.Key);
                var modifiers = shortcut?.Modifiers ?? ShortcutModifiers.None;
                ctrl.IsChecked = modifiers.HasFlag(ShortcutModifiers.Control);
                alt.IsChecked = modifiers.HasFlag(ShortcutModifiers.Alt);
                shift.IsChecked = modifiers.HasFlag(ShortcutModifiers.Shift);
                ctrl.IsEnabled = alt.IsEnabled = shift.IsEnabled = shortcut is not null;
            });
        }

        return pane;
    }

    private static CheckBox Modifier(string modifier, string action)
    {
        var check = new CheckBox
        {
            Content = modifier,
            Margin = new Thickness(12, 0, 0, 0),
            VerticalAlignment = VerticalAlignment.Center
        };
        AutomationProperties.SetName(check, $"{action} {modifier}");
        return check;
    }

    private StackPanel PresetsPane()
    {
        var pane = Pane("Settings presets");
        var active = Description("");
        NameControl(active, "DraftPreset");
        pane.Children.Add(active);
        var presets = new ComboBox
        {
            MinHeight = 28,
            DisplayMemberPath = nameof(Preset.Name),
            VerticalContentAlignment = VerticalAlignment.Center
        };
        NameControl(presets, "SettingsPreset", "Settings preset");
        AddField(pane, "Preset", presets);
        var name = new TextBox { MinHeight = 28, MaxLength = 80, VerticalContentAlignment = VerticalAlignment.Center };
        NameControl(name, "PresetName", "Preset name");
        AddField(pane, "Preset name", name);

        var actions = new WrapPanel();
        var load = ActionButton("Load preset", () =>
        {
            if (presets.SelectedItem is Preset preset)
            {
                draft = draft.WithPreset(preset);
                presetLoaded = true;
                RefreshInputs();
                UpdateDraft();
            }
        }, "LoadPreset");
        var save = ActionButton("Save as new", () =>
        {
            var preset = new Preset(Guid.NewGuid().ToString("N"), name.Text.Trim(), draft.Effects);
            draft = (draft with { CustomPresets = [.. draft.CustomPresets, preset] }).WithPreset(preset);
            presetLoaded = true;
            name.Clear();
            RefreshInputs();
            UpdateDraft();
        }, "SavePreset");
        var rename = ActionButton("Rename", () =>
        {
            if (presets.SelectedItem is Preset preset)
            {
                draft = draft with
                {
                    CustomPresets = draft.CustomPresets.Select(item =>
                        item.Id == preset.Id ? item with { Name = name.Text.Trim() } : item).ToArray()
                };
                name.Clear();
                RefreshPresetChoices(preset.Id);
                UpdateDraft();
            }
        });
        var delete = ActionButton("Delete", () =>
        {
            if (presets.SelectedItem is Preset preset)
            {
                draft = draft with
                {
                    CustomPresets = draft.CustomPresets.Where(item => item.Id != preset.Id).ToArray(),
                    ActivePresetId = draft.ActivePresetId == preset.Id ? null : draft.ActivePresetId
                };
                RefreshPresetChoices(draft.ActivePresetId);
                UpdateDraft();
            }
        });
        foreach (var button in new[] { load, save, rename, delete })
        {
            button.Margin = new Thickness(0, 0, 8, 8);
            actions.Children.Add(button);
        }
        pane.Children.Add(actions);
        pane.Children.Add(Description("Loading a preset copies its effects into the draft. Apply and save commits preset changes."));

        void RefreshPresetChoices(string? selected)
        {
            var items = draft.Presets.ToArray();
            presets.ItemsSource = items;
            presets.SelectedItem = items.FirstOrDefault(preset => preset.Id == selected) ?? items[0];
        }

        void UpdatePresetActions()
        {
            var current = draft.Presets.FirstOrDefault(preset => preset.Id == draft.ActivePresetId);
            active.Text = current is null ? "No active preset" :
                current.Effects == draft.Effects ? $"Active preset · {current.Name}" :
                $"Active preset · {current.Name} (modified)";
            var selected = presets.SelectedItem as Preset;
            bool hasName = !string.IsNullOrWhiteSpace(name.Text);
            bool custom = selected is not null && draft.CustomPresets.Any(item => item.Id == selected.Id);
            load.IsEnabled = selected is not null;
            save.IsEnabled = hasName && invalidColors.Count == 0 && draft.CustomPresets.Length < 100;
            rename.IsEnabled = hasName && custom;
            delete.IsEnabled = custom;
        }

        presets.SelectionChanged += (_, _) => UpdatePresetActions();
        name.TextChanged += (_, _) => UpdatePresetActions();
        refreshInputs.Add(() => RefreshPresetChoices(draft.ActivePresetId));
        draftChanged += UpdatePresetActions;
        return pane;
    }

    private event Action? draftChanged;

    private void ImportSettings()
    {
        var dialog = new OpenFileDialog { Filter = "JSON settings (*.json)|*.json" };
        if (dialog.ShowDialog(this) == true)
            ImportFile(dialog.FileName);
    }

    internal void ImportFile(string path)
    {
        try
        {
            draft = SettingsStore.Read(path);
            // An imported file replaces the draft, including any earlier preset load: it merges field by field
            // like other edits, so its result does not depend on what was loaded before. Failures keep the draft.
            presetLoaded = false;
            RefreshInputs();
            UpdateDraft();
        }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException or JsonException)
        {
            ShowStatus(error.Message);
        }
    }

    private void ExportSettings()
    {
        var dialog = new SaveFileDialog
        {
            Filter = "JSON settings (*.json)|*.json",
            DefaultExt = ".json",
            FileName = "CursorHalo-Settings.json"
        };
        if (dialog.ShowDialog(this) != true)
            return;
        try
        {
            SettingsStore.Write(dialog.FileName, ReadAppliedSettings?.Invoke() ?? applied);
            ShowStatus("Saved settings exported.");
        }
        catch (Exception error) when (error is IOException or InvalidDataException or UnauthorizedAccessException)
        {
            ShowStatus(error.Message);
        }
    }

    internal void ApplyDraft()
    {
        if (!applyButton.IsEnabled)
            return;
        string? error;
        try
        {
            draft.Validate();
            error = apply(draft, presetLoaded);
        }
        catch (InvalidDataException invalid)
        {
            error = invalid.Message;
        }
        if (error is not null)
        {
            ShowStatus(error);
            return;
        }

        applied = draft = ReadAppliedSettings?.Invoke() ?? draft;
        recoverySave = presetLoaded = false;
        warning.Text = ReadStartupWarning?.Invoke() ?? "";
        warning.Visibility = warning.Text.Length == 0 ? Visibility.Collapsed : Visibility.Visible;
        RefreshInputs();
        UpdateDraft();
        ShowStatus("Settings applied and saved.");
    }

    private void RefreshInputs()
    {
        refreshing = true;
        try
        {
            foreach (var refresh in refreshInputs)
                refresh();
        }
        finally
        {
            refreshing = false;
        }
    }

    private void UpdateDraft()
    {
        foreach (var preview in previews)
            preview.Update(draft.Effects);
        draftChanged?.Invoke();
        bool changed = (draft with { Shortcuts = applied.Shortcuts, CustomPresets = applied.CustomPresets }) != applied ||
            !draft.CustomPresets.SequenceEqual(applied.CustomPresets) ||
            draft.Shortcuts.Count != applied.Shortcuts.Count ||
            draft.Shortcuts.Any(item => !applied.Shortcuts.TryGetValue(item.Key, out var value) || item.Value != value);
        // A loaded preset stays pending: the saved settings may have moved to another preset since the window opened.
        changed |= presetLoaded;
        applyButton.IsEnabled = (changed || recoverySave) && invalidColors.Count == 0;
        ShowStatus(invalidColors.Count > 0 ? "Correct the color fields with a format message." :
            changed ? "Unsaved changes. Closing discards them." :
            recoverySave ? "Review the warning before saving." : "Settings are up to date.");
    }

    private void ShowStatus(string message)
    {
        if (status.Text == message)
            return;
        status.Text = message;
        if (AutomationPeer.ListenerExists(AutomationEvents.LiveRegionChanged))
            UIElementAutomationPeer.CreatePeerForElement(status)?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
    }
}
