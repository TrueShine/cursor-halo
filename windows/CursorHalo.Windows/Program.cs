using System;
using System.Drawing;
using System.IO;
using System.Threading;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Forms = System.Windows.Forms;
using Point = System.Windows.Point;

namespace CursorHalo.Windows;

internal static class Program
{
    private static readonly SolidColorBrush Highlight = new(System.Windows.Media.Color.FromArgb(89, 255, 212, 0));

    [STAThread]
    private static int Main(string[] args)
    {
        if (args is ["--smoke-test"] or ["--diagnostics"])
        {
            try
            {
                var visual = new DrawingVisual();
                using (var context = visual.RenderOpen())
                    DrawHighlight(context, new Point(32, 32));
                var image = new RenderTargetBitmap(64, 64, 96, 96, PixelFormats.Pbgra32);
                image.Render(visual);
                var pixel = new byte[4];
                image.CopyPixels(new Int32Rect(32, 32, 1, 1), pixel, 4, 0);
                if (pixel[3] != 89)
                    throw new InvalidOperationException("Unexpected highlight alpha.");
                Console.WriteLine("Cursor Halo smoke test passed.");
                return 0;
            }
            catch (Exception error)
            {
                Console.Error.WriteLine(error);
                return 1;
            }
        }
        if (args.Length != 0)
            return 2;

        using var instance = new Mutex(true, @"Local\CursorHalo.Windows", out bool firstInstance);
        if (!firstInstance)
            return 0;

        try
        {
            RunTray();
            return 0;
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Cursor Halo", MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
    }

    private static void RunTray()
    {
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        using var input = new DesktopInput();
        using Stream iconStream = typeof(Program).Assembly.GetManifestResourceStream("CursorHalo.App.ico")!;
        using var icon = new Icon(iconStream);
        using var menu = new Forms.ContextMenuStrip();
        using var tray = new Forms.NotifyIcon { Text = "Cursor Halo", Icon = icon, ContextMenuStrip = menu, Visible = true };
        var enabled = true;
        var toggle = new Forms.ToolStripMenuItem("Enable effects") { Checked = enabled };
        menu.Items.Add(toggle);
        menu.Items.Add("Exit", null, (_, _) => app.Shutdown());
        var overlays = new System.Collections.Generic.List<DesktopOverlay>();
        DispatcherOperation? rebuild = null;
        Point? cursor = DesktopInput.CursorPosition();

        void Render()
        {
            foreach (var overlay in overlays)
            {
                using var context = overlay.Open();
                if (enabled && cursor is Point point)
                    DrawHighlight(context, overlay.FromPixels.Transform(new Point(
                        point.X - overlay.Bounds.Left, point.Y - overlay.Bounds.Top)));
            }
        }

        void QueueRebuild() => rebuild ??= app.Dispatcher.InvokeAsync(() =>
        {
            rebuild = null;
            overlays.ForEach(overlay => overlay.Dispose());
            overlays.Clear();
            foreach (var bounds in DesktopOverlay.GetDisplays())
                overlays.Add(new DesktopOverlay(bounds, QueueRebuild));
            Render();
        });

        input.DisplaysChanged += QueueRebuild;
        input.Sample += (point, _) =>
        {
            if (cursor == point) return;
            cursor = point;
            if (enabled) Render();
        };
        toggle.Click += (_, _) =>
        {
            enabled = !enabled;
            toggle.Checked = enabled;
            Render();
        };
        try
        {
            QueueRebuild();
            app.Run();
        }
        finally
        {
            tray.Visible = false;
            rebuild?.Abort();
            overlays.ForEach(overlay => overlay.Dispose());
        }
    }

    private static void DrawHighlight(DrawingContext context, Point center) =>
        context.DrawEllipse(Highlight, null, center, 28, 28);
}
