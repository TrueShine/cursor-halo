using System;
using System.IO;
using CursorHalo.Windows;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            if (args is ["--desktop-smoke"])
            {
                DesktopChecks.Run();
                Console.WriteLine("Windows desktop integration passed.");
                return 0;
            }
            if (args.Length != 0) return 2;
            SettingsRoundTrip();
            InvalidSettings();
            SceneChecks.Run();
            SettingsUiTests.Run();
            Console.WriteLine("Windows settings, effects and UI tests passed.");
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }

    private static void SettingsRoundTrip()
    {
        DirectoryInfo temporary = Directory.CreateTempSubdirectory("cursor-halo-tests-");
        try
        {
            string path = Path.Combine(temporary.FullName, "settings.json");
            var store = new SettingsStore(path);
            Check(store.Load().Effects == Preset.Recording.Effects, "The default preset should be Recording.");
            var effects = Preset.Decorative.Effects with
            {
                Ripple = new RippleSettings(ReverseDirections: true, RightColor: "#E0207077"),
                Trail = new TrailSettings(Enabled: true, ColorMode: TrailColorMode.Ocean, Lifetime: .2)
            };
            var preset = new Preset("custom", "Custom", effects);
            var settings = new AppSettings
            {
                Enabled = false, DisplayDevice = @"\\.\DISPLAY2", CustomPresets = [preset],
                Shortcuts = new() { [ShortcutAction.ToggleEffects] = new(ShortcutModifiers.Alt, 'K') }
            };
            store.Save(settings.WithPreset(preset));
            var loaded = store.Load();
            Check(!loaded.Enabled && loaded.DisplayDevice == settings.DisplayDevice &&
                loaded.ActivePresetId == preset.Id && loaded.CustomPresets is [var saved] && saved == preset &&
                loaded.Effects == effects && loaded.Shortcuts[ShortcutAction.ToggleEffects] == new Shortcut(ShortcutModifiers.Alt, 'K'),
                "The settings file should preserve the full selection, effects, preset and shortcuts.");
            store.Save(loaded with { Enabled = true });
            Check(store.Load().Enabled, "A second write should replace the previous document.");
            Check(temporary.GetFiles().Length == 1, "Settings saves should clean up staging files.");
            File.WriteAllText(path, """{"format":"CursorHalo.Windows","version":2,"settings":{}}""");
            Reject(() => store.Load());
        }
        finally
        {
            temporary.Delete(recursive: true);
        }
    }

    private static void InvalidSettings()
    {
        var settings = new AppSettings();
        Reject(() => (settings with { ActivePresetId = "missing" }).Validate());
        Reject(() => Rgba.Parse("#00000Z"));
        Reject(() => (new Shortcut(ShortcutModifiers.None, 'A')).Validate());
        settings.Shortcuts[ShortcutAction.ToggleTrail] = settings.Shortcuts[ShortcutAction.ToggleHighlight];
        Reject(settings.Validate);
    }

    private static void Reject(Action action)
    {
        try { action(); }
        catch (InvalidDataException) { return; }
        throw new InvalidOperationException("Invalid data was accepted.");
    }

    private static void Check(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }
}
