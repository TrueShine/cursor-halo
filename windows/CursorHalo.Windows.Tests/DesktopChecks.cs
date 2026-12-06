using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Threading;
using CursorHalo.Windows;
using static CursorHalo.Windows.NativeMethods;
using static SceneChecks;

internal static class DesktopChecks
{
    internal static void Run()
    {
        var displays = DesktopOverlay.GetDisplays();
        Check(displays.Count > 0, "A desktop test requires a Windows display.");
        var display = displays[0];
        var point = new PixelPoint { X = display.Bounds.Left + 48, Y = display.Bounds.Top + 48 };
        using var target = new HwndSource(new HwndSourceParameters("Cursor Halo test target")
        {
            WindowStyle = Popup,
            ExtendedWindowStyle = 0x80 | 0x08000000, // TOOLWINDOW and NOACTIVATE
            PositionX = point.X - 40, PositionY = point.Y - 40, Width = 80, Height = 80
        });
        Check(SetWindowPos(target.Handle, Topmost, point.X - 40, point.Y - 40, 80, 80, NoActivate | ShowWindow),
            "The click-through test target should be visible.");
        nint foreground = GetForegroundWindow();

        for (int attempt = 0; attempt < 2; attempt++)
        {
            nint handle;
            using (var input = new DesktopInput())
            using (var registrar = new ShortcutRegistrar(input.Handle))
            using (var overlay = new DesktopOverlay(display, static () => { }))
            {
                handle = overlay.Handle;
                var settings = new AppSettings
                {
                    Shortcuts = new()
                    {
                        [ShortcutAction.ToggleEffects] = new(ShortcutModifiers.Control | ShortcutModifiers.Shift, 0x82),
                        [ShortcutAction.ToggleTrail] = new(ShortcutModifiers.Control | ShortcutModifiers.Shift, 0x83)
                    }
                };
                using (var blocker = new ShortcutRegistrar(target.Handle))
                {
                    var blocked = new AppSettings
                    {
                        Shortcuts = new() { [ShortcutAction.ToggleEffects] = settings.Shortcuts[ShortcutAction.ToggleEffects] }
                    };
                    Check(blocker.RetryUnavailable(blocked) is null && registrar.RetryUnavailable(settings) is not null &&
                        !registrar.IsRegistered(ShortcutAction.ToggleEffects) && registrar.IsRegistered(ShortcutAction.ToggleTrail),
                        "A shortcut conflict should leave the other shortcut registered.");
                }
                Check(registrar.RetryUnavailable(settings) is null && registrar.IsRegistered(ShortcutAction.ToggleEffects) &&
                    registrar.IsRegistered(ShortcutAction.ToggleTrail),
                    "An unchanged shortcut should recover once released, including after an app restart.");
                Check(GetWindowRect(handle, out PixelRect bounds) && bounds.Equals(display.Bounds),
                    "The native overlay should match physical monitor bounds.");
                const int layered = 0x00080000;
                int style = GetWindowExStyle(handle, -20);
                Check((style & (layered | OverlayStyle)) == (layered | OverlayStyle),
                    "The native overlay should be per-pixel layered, click-through and nonactivating.");
                Check(Math.Abs(overlay.PixelScale * 96 - GetDpiForWindow(handle)) < 1e-6,
                    "The native window and WPF source should use the same monitor DPI.");
                var scene = new EffectScene();
                scene.Configure(Preset.Recording.Effects, true, 0);
                scene.Sample(new Point(point.X, point.Y), 0, overlay.PixelScale, ClickButtons.Left);
                overlay.Present(scene, 0);
                Dispatcher.CurrentDispatcher.Invoke(static () => { }, DispatcherPriority.ApplicationIdle);
                Check(WindowFromPoint(point) == target.Handle, "The painted overlay should pass hit testing to the underlying window.");
                Check(GetForegroundWindow() == foreground, "The overlay should leave keyboard focus where it was.");
            }
            Check(!IsWindow(handle), "The overlay HWND should be destroyed on shutdown.");
        }
    }

    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")]
    private static extern int GetWindowExStyle(nint window, int index);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool GetWindowRect(nint window, out PixelRect bounds);

    [DllImport("user32.dll")]
    private static extern uint GetDpiForWindow(nint window);

    [DllImport("user32.dll")]
    private static extern nint WindowFromPoint(PixelPoint point);

    [DllImport("user32.dll")]
    private static extern nint GetForegroundWindow();

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool IsWindow(nint window);
}
