using System.Windows;
using System.Windows.Media;

namespace CursorHalo.Windows;

internal sealed record DisplayInfo(string DeviceName, string Label, NativeMethods.PixelRect Bounds)
{
    internal Rect PixelBounds => new(Bounds.Left, Bounds.Top, Bounds.Width, Bounds.Height);

    internal bool Contains(Point pixel) =>
        pixel.X >= Bounds.Left && pixel.X < Bounds.Right && pixel.Y >= Bounds.Top && pixel.Y < Bounds.Bottom;

    internal Matrix ToLocalDips(Matrix fromDevice)
    {
        var origin = fromDevice.Transform(new Vector(Bounds.Left, Bounds.Top));
        fromDevice.Translate(-origin.X, -origin.Y);
        return fromDevice;
    }
}
