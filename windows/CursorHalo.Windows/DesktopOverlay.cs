using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;

namespace CursorHalo.Windows;

internal sealed class DesktopOverlay : IDisposable
{
    private readonly HwndSource source;
    private readonly VisualHost root = new();
    private bool hasContent;
    internal DisplayInfo Display { get; }
    internal nint Handle => source.Handle;
    internal Matrix FromPixels => source.CompositionTarget.TransformFromDevice;
    internal double PixelScale => source.CompositionTarget.TransformToDevice.M11;

    internal DesktopOverlay(DisplayInfo display, Action dpiChanged)
    {
        Display = display;
        var bounds = display.Bounds;
        source = new HwndSource(new HwndSourceParameters("Cursor Halo overlay")
        {
            WindowStyle = NativeMethods.Popup,
            ExtendedWindowStyle = NativeMethods.OverlayStyle,
            UsesPerPixelOpacity = true,
            PositionX = bounds.Left,
            PositionY = bounds.Top,
            Width = bounds.Width,
            Height = bounds.Height
        });
        source.AddHook((nint hwnd, int message, nint wParam, nint lParam, ref bool handled) =>
        {
            switch (message)
            {
                case NativeMethods.WmNcHitTest:
                    handled = true;
                    return -1; // HTTRANSPARENT
                case NativeMethods.WmMouseActivate:
                    handled = true;
                    return 3; // MA_NOACTIVATE
                case NativeMethods.WmDpiChanged:
                    dpiChanged();
                    break;
            }
            return 0;
        });
        source.RootVisual = root;
        if (!NativeMethods.SetWindowPos(source.Handle, NativeMethods.Topmost,
            bounds.Left, bounds.Top, bounds.Width, bounds.Height, NativeMethods.NoActivate | NativeMethods.ShowWindow))
        {
            var error = new Win32Exception(Marshal.GetLastWin32Error());
            source.Dispose();
            throw error;
        }
    }

    internal static List<DisplayInfo> GetDisplays()
    {
        var displays = new List<DisplayInfo>();
        var size = (uint)Marshal.SizeOf<NativeMethods.MonitorInfo>();
        if (!NativeMethods.EnumDisplayMonitors(0, 0,
            (nint monitor, nint dc, ref NativeMethods.PixelRect bounds, nint data) =>
            {
                if (bounds.Width <= 0 || bounds.Height <= 0) return true;
                var info = new NativeMethods.MonitorInfo { Size = size };
                if (!NativeMethods.GetMonitorInfo(monitor, ref info)) return false;
                string label = info.DeviceName;
                const string prefix = @"\\.\DISPLAY";
                if (label.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
                    label = $"Display {label[prefix.Length..]}";
                if ((info.Flags & 1) != 0) label += " (primary)";
                displays.Add(new DisplayInfo(info.DeviceName, $"{label} · {bounds.Width} × {bounds.Height}", bounds));
                return true;
            }, 0))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        return displays;
    }

    internal void Present(EffectScene scene, double now)
    {
        Rect bounds = Display.PixelBounds;
        if (!scene.Affects(bounds, now))
        {
            if (hasContent)
                root.Surface.RenderOpen().Close();
            hasContent = false;
            return;
        }
        using var context = root.Surface.RenderOpen();
        context.PushTransform(new MatrixTransform(Display.ToLocalDips(FromPixels)));
        hasContent = EffectRenderer.Draw(context, scene, bounds, now);
        context.Pop();
    }

    public void Dispose() => source.Dispose();

    private sealed class VisualHost : FrameworkElement
    {
        internal readonly DrawingVisual Surface = new();

        internal VisualHost()
        {
            IsHitTestVisible = false;
            AddVisualChild(Surface);
        }

        protected override int VisualChildrenCount => 1;

        protected override Visual GetVisualChild(int index) =>
            index == 0 ? Surface : throw new ArgumentOutOfRangeException(nameof(index));
    }
}
