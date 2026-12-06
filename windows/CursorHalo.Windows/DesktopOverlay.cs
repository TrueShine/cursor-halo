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
    internal NativeMethods.PixelRect Bounds { get; }
    internal Matrix FromPixels => source.CompositionTarget.TransformFromDevice;

    internal DesktopOverlay(NativeMethods.PixelRect bounds, Action dpiChanged)
    {
        Bounds = bounds;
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

    internal static List<NativeMethods.PixelRect> GetDisplays()
    {
        var displays = new List<NativeMethods.PixelRect>();
        if (!NativeMethods.EnumDisplayMonitors(0, 0,
            (nint monitor, nint dc, ref NativeMethods.PixelRect bounds, nint data) =>
            {
                if (bounds.Width > 0 && bounds.Height > 0)
                    displays.Add(bounds);
                return true;
            }, 0))
            throw new Win32Exception(Marshal.GetLastWin32Error());
        return displays;
    }

    internal DrawingContext Open() => root.Surface.RenderOpen();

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
