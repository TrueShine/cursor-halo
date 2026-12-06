using System;
using System.Runtime.InteropServices;

namespace CursorHalo.Windows;

internal static class NativeMethods
{
    internal const int Popup = unchecked((int)0x80000000);
    internal const int OverlayStyle = 0x80 | 0x20 | 0x08000000; // TOOLWINDOW, TRANSPARENT, NOACTIVATE
    internal const int NoActivate = 0x10;
    internal const int ShowWindow = 0x40;
    internal const int WmInput = 0x00FF;
    internal const int WmDisplayChange = 0x007E;
    internal const int WmDpiChanged = 0x02E0;
    internal const int WmNcHitTest = 0x0084;
    internal const int WmMouseActivate = 0x0021;
    internal const int WmHotkey = 0x0312;
    internal const int WhGetMessage = 3;
    internal const int HcAction = 0;
    internal const int PmRemove = 1;
    internal static readonly nint Topmost = new(-1);

    [StructLayout(LayoutKind.Sequential)]
    internal struct PixelPoint
    {
        public int X, Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct QueuedMessage
    {
        public nint Window;
        public uint Id;
        public nint WParam, LParam;
        public uint Time;
        public PixelPoint Cursor;
        public uint Private;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct PixelRect
    {
        public int Left, Top, Right, Bottom;
        public readonly int Width => Right - Left;
        public readonly int Height => Bottom - Top;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    internal struct MonitorInfo
    {
        public uint Size;
        public PixelRect Bounds, WorkArea;
        public uint Flags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct RawInputDevice
    {
        public ushort UsagePage, Usage;
        public uint Flags;
        public nint Target;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct RawInputHeader
    {
        public uint Type, Size;
        public nint Device, Parameter;
    }

    [StructLayout(LayoutKind.Explicit, Size = 24)]
    internal struct RawMouse
    {
        [FieldOffset(4)] public ushort ButtonFlags;
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct RawInput
    {
        public RawInputHeader Header;
        public RawMouse Mouse;
    }

    internal delegate bool MonitorCallback(nint monitor, nint dc, ref PixelRect bounds, nint data);
    internal delegate nint MessageHook(int code, nint wParam, nint lParam);

    [DllImport("kernel32.dll")]
    internal static extern uint GetCurrentThreadId();

    [DllImport("kernel32.dll")]
    internal static extern ulong GetTickCount64();

    [DllImport("user32.dll", EntryPoint = "SetWindowsHookExW", ExactSpelling = true, SetLastError = true)]
    internal static extern nint SetWindowsHookEx(int kind, MessageHook callback, nint module, uint threadId);

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool UnhookWindowsHookEx(nint hook);

    [DllImport("user32.dll")]
    internal static extern nint CallNextHookEx(nint hook, int code, nint wParam, nint lParam);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool EnumDisplayMonitors(nint dc, nint clip, MonitorCallback callback, nint data);

    [DllImport("user32.dll", EntryPoint = "GetMonitorInfoW", ExactSpelling = true, CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool GetMonitorInfo(nint monitor, ref MonitorInfo info);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool SetWindowPos(nint window, nint insertAfter, int x, int y,
        int width, int height, int flags);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool GetCursorPos(out PixelPoint point);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool RegisterRawInputDevices(in RawInputDevice devices, uint count, uint size);

    [DllImport("user32.dll", SetLastError = true)]
    internal static extern uint GetRawInputData(nint input, uint command, out RawInput data,
        ref uint size, uint headerSize);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool RegisterHotKey(nint window, int id, uint modifiers, uint key);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    internal static extern bool UnregisterHotKey(nint window, int id);
}
