using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace CursorHalo.Windows;

internal readonly record struct DesktopMouseSample(Point Position, ClickButtons Buttons, uint MessageTime)
{
    internal static DesktopMouseSample FromRawInput(NativeMethods.QueuedMessage message, ushort flags) =>
        new(new Point(message.Cursor.X, message.Cursor.Y), DesktopInput.ButtonDown(flags), message.Time);

    internal double TimeSince(ulong clockStart, ulong uptime)
    {
        // MSG.time uses the low 32 bits of the system tick count and can wrap between event and dispatch.
        int age = unchecked((int)((uint)uptime - MessageTime));
        return ((long)uptime - (long)clockStart - age) / 1000d;
    }
}

internal sealed class DesktopInput : IDisposable
{
    private readonly HwndSource source;
    private readonly NativeMethods.MessageHook messageHook;
    private readonly nint hook;
    private NativeMethods.QueuedMessage queuedInput;
    private static readonly uint DeviceSize = (uint)Marshal.SizeOf<NativeMethods.RawInputDevice>();
    private static readonly uint HeaderSize = (uint)Marshal.SizeOf<NativeMethods.RawInputHeader>();
    private static readonly uint MouseInputSize = (uint)Marshal.SizeOf<NativeMethods.RawInput>();

    internal nint Handle => source.Handle;
    internal event Action<DesktopMouseSample>? Sample;
    internal event Action? DisplaysChanged;
    internal event Action<ShortcutAction>? HotkeyPressed;

    internal DesktopInput()
    {
        source = new HwndSource(new HwndSourceParameters("Cursor Halo input") { WindowStyle = NativeMethods.Popup });
        source.AddHook(WindowMessage);
        messageHook = CaptureQueuedInput;
        hook = NativeMethods.SetWindowsHookEx(NativeMethods.WhGetMessage, messageHook, 0, NativeMethods.GetCurrentThreadId());
        if (hook == 0)
        {
            var error = new Win32Exception(Marshal.GetLastWin32Error());
            source.Dispose();
            throw error;
        }
        var device = new NativeMethods.RawInputDevice
        {
            UsagePage = 1, Usage = 2, Flags = 0x100, Target = source.Handle // RIDEV_INPUTSINK
        };
        if (!NativeMethods.RegisterRawInputDevices(in device, 1, DeviceSize))
        {
            var error = new Win32Exception(Marshal.GetLastWin32Error());
            NativeMethods.UnhookWindowsHookEx(hook);
            source.Dispose();
            throw error;
        }
    }

    internal static Point? CursorPosition() =>
        NativeMethods.GetCursorPos(out var point) ? new Point(point.X, point.Y) : null;

    private nint CaptureQueuedInput(int code, nint removal, nint lParam)
    {
        if (code == NativeMethods.HcAction && removal == NativeMethods.PmRemove)
        {
            var message = Marshal.PtrToStructure<NativeMethods.QueuedMessage>(lParam);
            if (message.Window == source.Handle && message.Id == NativeMethods.WmInput)
                queuedInput = message;
        }
        return NativeMethods.CallNextHookEx(0, code, removal, lParam);
    }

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
                if (!TakeQueuedInput(ref queuedInput, lParam, out var queued))
                    break;
                uint size = MouseInputSize;
                uint read = NativeMethods.GetRawInputData(lParam, 0x10000003, out var input, ref size, HeaderSize);
                if (read == MouseInputSize && input.Header.Type == 0)
                    Sample?.Invoke(DesktopMouseSample.FromRawInput(queued, input.Mouse.ButtonFlags));
                // WPF's default message processing handles the foreground WM_INPUT cleanup.
                break;
        }

        return 0;
    }

    internal static bool TakeQueuedInput(ref NativeMethods.QueuedMessage queued, nint inputHandle,
        out NativeMethods.QueuedMessage message)
    {
        message = queued;
        if (message.Id != NativeMethods.WmInput || message.LParam != inputHandle) return false;
        queued = default;
        return true;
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
        NativeMethods.UnhookWindowsHookEx(hook);
        source.Dispose();
    }
}
