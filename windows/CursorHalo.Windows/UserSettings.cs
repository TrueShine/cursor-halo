using System;
using System.ComponentModel;
using System.IO;
using System.Security;
using System.Text.Json;
using Microsoft.Win32;

namespace CursorHalo.Windows;

internal sealed class UserSettings
{
    private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string StartupValue = "CursorHalo";
    private readonly SettingsStore store = SettingsStore.ForCurrentUser();
    private readonly ShortcutRegistrar shortcuts;
    private string? loadError;

    internal AppSettings Current { get; private set; }
    internal string? StartupWarning { get; private set; }
    internal bool RequiresRecovery => loadError is not null;

    internal event Action<AppSettings>? Applied;

    internal UserSettings(ShortcutRegistrar shortcuts)
    {
        this.shortcuts = shortcuts;
        try { Current = store.Load(); }
        catch (Exception error) when (IsSettingsError(error))
        {
            Current = new AppSettings();
            loadError = $"Saved settings could not be loaded. Apply and save in Settings to replace them. {error.Message}";
        }
        StartupWarning = CombineWarnings(loadError, shortcuts.RetryUnavailable(Current));
    }

    internal string? Apply(AppSettings next) => Apply(next, replaceUnreadable: true);

    internal string? ApplyFromTray(AppSettings next) => Apply(next, replaceUnreadable: false);

    private string? Apply(AppSettings next, bool replaceUnreadable)
    {
        if (loadError is not null && !replaceUnreadable)
            return loadError;
        Action? undoShortcuts = null;
        Action? undoStartup = null;
        try
        {
            next.Validate();
            undoShortcuts = shortcuts.Change(Current, next);
            if (next.StartAtSignIn != Current.StartAtSignIn || loadError is not null)
                undoStartup = ChangeStartup(next.StartAtSignIn);
            store.Save(next);
        }
        catch (Exception error) when (IsSettingsError(error))
        {
            string result = error.Message;
            try { undoStartup?.Invoke(); }
            catch (Exception restoreError) when (IsSettingsError(restoreError))
            { result += $" Restoring startup preference failed: {restoreError.Message}"; }
            try { undoShortcuts?.Invoke(); }
            catch (Exception restoreError) when (IsSettingsError(restoreError))
            { result += $" Restoring shortcuts failed: {restoreError.Message}"; }
            return result;
        }
        Current = next;
        loadError = null;
        StartupWarning = shortcuts.RetryUnavailable(next);
        Applied?.Invoke(next);
        return null;
    }

    private static Action ChangeStartup(bool enabled)
    {
        using var key = Registry.CurrentUser.CreateSubKey(RunKey);
        object? previous = key.GetValue(StartupValue, null, RegistryValueOptions.DoNotExpandEnvironmentNames);
        RegistryValueKind kind = previous is null ? RegistryValueKind.None : key.GetValueKind(StartupValue);
        if (enabled)
        {
            string executable = Environment.ProcessPath ?? throw new InvalidOperationException("The app executable could not be located.");
            key.SetValue(StartupValue, $"\"{executable}\"", RegistryValueKind.String);
        }
        else
            key.DeleteValue(StartupValue, throwOnMissingValue: false);

        return () =>
        {
            using var undoKey = Registry.CurrentUser.CreateSubKey(RunKey);
            if (previous is null) undoKey.DeleteValue(StartupValue, throwOnMissingValue: false);
            else undoKey.SetValue(StartupValue, previous, kind);
        };
    }

    private static bool IsSettingsError(Exception error) =>
        error is IOException or InvalidDataException or UnauthorizedAccessException or JsonException or
            Win32Exception or SecurityException or InvalidOperationException;

    private static string? CombineWarnings(string? first, string? second) =>
        first is null ? second : second is null ? first : first + Environment.NewLine + second;
}
