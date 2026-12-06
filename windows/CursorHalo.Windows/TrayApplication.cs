using System;
using System.Drawing;
using System.IO;
using System.Windows;
using Forms = System.Windows.Forms;

namespace CursorHalo.Windows;

internal static class TrayApplication
{
    internal static void Run()
    {
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        using var input = new DesktopInput();
        using var shortcuts = new ShortcutRegistrar(input.Handle);
        var settings = new UserSettings(shortcuts);
        using var effects = new DesktopEffects(input, app.Dispatcher, settings.Current);
        using Stream iconStream = typeof(Program).Assembly.GetManifestResourceStream("CursorHalo.App.ico")!;
        using var icon = new Icon(iconStream);
        using var menu = new Forms.ContextMenuStrip();
        using var tray = new Forms.NotifyIcon { Text = "Cursor Halo", Icon = icon, ContextMenuStrip = menu, Visible = true };
        var toggle = new Forms.ToolStripMenuItem("Enable effects") { Checked = settings.Current.Enabled };
        var highlight = new Forms.ToolStripMenuItem("Highlight");
        var spotlight = new Forms.ToolStripMenuItem("Spotlight");
        var trail = new Forms.ToolStripMenuItem("Trail");
        var presets = new Forms.ToolStripMenuItem("Presets");
        SettingsWindow? settingsWindow = null;

        void OpenSettings()
        {
            if (settingsWindow is { } open)
            {
                if (open.WindowState == WindowState.Minimized) open.WindowState = WindowState.Normal;
                open.Activate();
                return;
            }

            var opened = settings.Current;
            string? SaveDraft(AppSettings draft, bool presetLoaded)
            {
                string? error = settings.Apply(SettingsEdits.Merge(opened, draft, settings.Current, presetLoaded));
                if (error is null) opened = settings.Current;
                return error;
            }
            settingsWindow = new SettingsWindow(opened, DesktopOverlay.GetDisplays(), SaveDraft, settings.StartupWarning)
            {
                ReadAppliedSettings = () => settings.Current,
                ReadStartupWarning = () => settings.StartupWarning,
                ReadDisplays = DesktopOverlay.GetDisplays,
                OfferRecoverySave = settings.RequiresRecovery
            };
            settingsWindow.Closed += (_, _) => settingsWindow = null;
            settingsWindow.Show();
            settingsWindow.Activate();
        }

        void Apply(AppSettings updated)
        {
            if (settings.ApplyFromTray(updated) is { } error)
                MessageBox.Show(error, "Cursor Halo", MessageBoxButton.OK, MessageBoxImage.Warning);
        }

        void OnShortcut(ShortcutAction action)
        {
            var current = settings.Current;
            var active = current.Effects;
            switch (action)
            {
                case ShortcutAction.ToggleEffects:
                    Apply(current with { Enabled = !current.Enabled });
                    break;
                case ShortcutAction.ToggleHighlight:
                    Apply(current with { Effects = active with { Highlight = active.Highlight with { Enabled = !active.Highlight.Enabled } } });
                    break;
                case ShortcutAction.ToggleSpotlight:
                    Apply(current with { Effects = active with { Spotlight = active.Spotlight with { Enabled = !active.Spotlight.Enabled } } });
                    break;
                case ShortcutAction.ToggleTrail:
                    Apply(current with { Effects = active with { Trail = active.Trail with { Enabled = !active.Trail.Enabled } } });
                    break;
                case ShortcutAction.Recording: Apply(current.WithPreset(Preset.Recording)); break;
                case ShortcutAction.Presentation: Apply(current.WithPreset(Preset.Presentation)); break;
                case ShortcutAction.Decorative: Apply(current.WithPreset(Preset.Decorative)); break;
            }
        }

        void SyncMenu(AppSettings current)
        {
            toggle.Checked = current.Enabled;
            highlight.Checked = current.Effects.Highlight.Enabled;
            spotlight.Checked = current.Effects.Spotlight.Enabled;
            trail.Checked = current.Effects.Trail.Enabled;
            string ActiveShortcut(ShortcutAction action) =>
                shortcuts.IsRegistered(action) && current.Shortcuts.TryGetValue(action, out var shortcut)
                    ? shortcut?.ToString() ?? "" : "";
            toggle.ShortcutKeyDisplayString = ActiveShortcut(ShortcutAction.ToggleEffects);
            highlight.ShortcutKeyDisplayString = ActiveShortcut(ShortcutAction.ToggleHighlight);
            spotlight.ShortcutKeyDisplayString = ActiveShortcut(ShortcutAction.ToggleSpotlight);
            trail.ShortcutKeyDisplayString = ActiveShortcut(ShortcutAction.ToggleTrail);
            while (presets.DropDownItems.Count > 0)
            {
                var oldItem = presets.DropDownItems[0];
                presets.DropDownItems.RemoveAt(0);
                oldItem.Dispose();
            }
            foreach (var preset in current.Presets)
            {
                var item = new Forms.ToolStripMenuItem(preset.Name.Replace("&", "&&", StringComparison.Ordinal))
                {
                    Checked = current.ActivePresetId == preset.Id && current.Effects == preset.Effects
                };
                item.Click += (_, _) => Apply(settings.Current.WithPreset(preset));
                presets.DropDownItems.Add(item);
            }
        }

        input.HotkeyPressed += action => { if (shortcuts.IsRegistered(action)) OnShortcut(action); };
        toggle.Click += (_, _) => OnShortcut(ShortcutAction.ToggleEffects);
        highlight.Click += (_, _) => OnShortcut(ShortcutAction.ToggleHighlight);
        spotlight.Click += (_, _) => OnShortcut(ShortcutAction.ToggleSpotlight);
        trail.Click += (_, _) => OnShortcut(ShortcutAction.ToggleTrail);
        menu.Items.Add("Settings…", null, (_, _) => OpenSettings());
        menu.Items.AddRange([toggle, highlight, spotlight, trail, presets, new Forms.ToolStripSeparator()]);
        menu.Items.Add("Exit", null, (_, _) => app.Shutdown());
        tray.DoubleClick += (_, _) => OpenSettings();
        settings.Applied += updated =>
        {
            effects.Apply(updated);
            SyncMenu(updated);
        };
        SyncMenu(settings.Current);
        if (settings.StartupWarning is { } warning)
            tray.ShowBalloonTip(5000, "Cursor Halo", warning, Forms.ToolTipIcon.Warning);
        try { app.Run(); }
        finally { tray.Visible = false; }
    }

}
