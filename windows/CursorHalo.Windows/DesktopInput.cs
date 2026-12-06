using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace CursorHalo.Windows;

internal sealed class DesktopInput : IDisposable
{
    private readonly HwndSource source;
    private static readonly uint DeviceSize = (uint)Marshal.SizeOf<NativeMethods.RawInputDevice>();
    private static readonly uint HeaderSize = (uint)Marshal.SizeOf<NativeMethods.RawInputHeader>();
    private static readonly uint MouseInputSize = (uint)Marshal.SizeOf<NativeMethods.RawInput>();

    internal nint Handle => source.Handle;
    internal event Action<Point, ClickButtons>? Sample;
    internal event Action? DisplaysChanged;
    internal event Action<ShortcutAction>? HotkeyPressed;

    internal DesktopInput()
    {
        source = new HwndSource(new HwndSourceParameters("Cursor Halo input") { WindowStyle = NativeMethods.Popup });
        source.AddHook(WindowMessage);
        var device = new NativeMethods.RawInputDevice
        {
            UsagePage = 1, Usage = 2, Flags = 0x100, Target = source.Handle // RIDEV_INPUTSINK
        };
        if (!NativeMethods.RegisterRawInputDevices(in device, 1, DeviceSize))
        {
            var error = new Win32Exception(Marshal.GetLastWin32Error());
            source.Dispose();
            throw error;
        }
    }

    internal static Point? CursorPosition() =>
        NativeMethods.GetCursorPos(out var point) ? new Point(point.X, point.Y) : null;

    private nint WindowMessage(nint window, int message, nint wParam, nint lParam, ref bool handled)
    {
        switch (message)
        {
            case NativeMethods.WmDisplayChange:
                DisplaysChanged?.Invoke();
                break;
            case NativeMethods.WmHotkey:
                HotkeyPressed?.Invoke((ShortcutAction)(int)wParam);
                handled = true;
                break;
            case NativeMethods.WmInput:
                uint size = MouseInputSize;
                uint read = NativeMethods.GetRawInputData(lParam, 0x10000003, out var input, ref size, HeaderSize);
                if (read == MouseInputSize && input.Header.Type == 0 && CursorPosition() is Point point)
                    Sample?.Invoke(point, ButtonDown(input.Mouse.ButtonFlags));
                // WPF's default message processing handles the foreground WM_INPUT cleanup.
                break;
        }

        return 0;
    }

    internal static ClickButtons ButtonDown(ushort rawFlags)
    {
        const int leftDown = 0x0001;
        const int rightDown = 0x0004;
        var clicks = ClickButtons.None;
        if ((rawFlags & leftDown) != 0) clicks |= ClickButtons.Left;
        if ((rawFlags & rightDown) != 0) clicks |= ClickButtons.Right;
        return clicks;
    }

    public void Dispose()
    {
        var device = new NativeMethods.RawInputDevice { UsagePage = 1, Usage = 2, Flags = 1 }; // RIDEV_REMOVE
        NativeMethods.RegisterRawInputDevices(in device, 1, DeviceSize);
        source.Dispose();
    }
}
