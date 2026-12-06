using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Runtime.InteropServices;

namespace CursorHalo.Windows;

internal sealed class ShortcutRegistrar(nint window) : IDisposable
{
    private readonly Dictionary<ShortcutAction, Shortcut> registered = new();

    internal string? RetryUnavailable(AppSettings settings)
    {
        foreach (var (action, shortcut) in settings.Shortcuts)
        {
            if (shortcut is null || IsRegistered(action)) continue;
            try { Register(action, shortcut); }
            catch (Win32Exception) { /* Report unavailable bindings after trying the other actions. */ }
        }
        return Warning(settings);
    }

    internal bool IsRegistered(ShortcutAction action) => registered.ContainsKey(action);

    private string? Warning(AppSettings settings)
    {
        string[] unavailable = settings.Shortcuts.Where(pair => pair.Value is not null && !IsRegistered(pair.Key))
            .Select(pair => pair.Value!.ToString()).ToArray();
        return unavailable.Length == 0 ? null : $"Unavailable global shortcuts: {string.Join(", ", unavailable)}.";
    }

    internal Action Change(AppSettings previous, AppSettings next)
    {
        var changed = Enum.GetValues<ShortcutAction>().Where(action =>
            previous.Shortcuts.GetValueOrDefault(action) != next.Shortcuts.GetValueOrDefault(action)).ToArray();
        if (changed.Length == 0) return static () => { };
        var old = registered.Where(pair => changed.Contains(pair.Key)).ToArray();

        void Restore()
        {
            foreach (var action in changed) Unregister(action);
            foreach (var (action, shortcut) in old) Register(action, shortcut);
        }

        try
        {
            foreach (var action in changed) Unregister(action);
            foreach (var action in changed)
                if (next.Shortcuts.GetValueOrDefault(action) is { } shortcut)
                    Register(action, shortcut);
        }
        catch (Win32Exception error)
        {
            try { Restore(); }
            catch (Win32Exception restoreError)
            {
                throw new InvalidOperationException($"{error.Message} Restoring a previous shortcut failed: {restoreError.Message}");
            }
            throw;
        }
        return Restore;
    }

    private void Register(ShortcutAction action, Shortcut shortcut)
    {
        const uint noRepeat = 0x4000;
        if (!NativeMethods.RegisterHotKey(window, (int)action, (uint)shortcut.Modifiers | noRepeat, (uint)shortcut.Key))
            throw new Win32Exception(Marshal.GetLastWin32Error(), $"Windows could not register {shortcut}. Choose a different shortcut.");
        registered.Add(action, shortcut);
    }

    private void Unregister(ShortcutAction action)
    {
        if (registered.Remove(action))
            NativeMethods.UnregisterHotKey(window, (int)action);
    }

    public void Dispose()
    {
        foreach (var action in registered.Keys.ToArray())
            Unregister(action);
    }
}
