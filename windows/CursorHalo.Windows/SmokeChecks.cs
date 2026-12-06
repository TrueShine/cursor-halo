using System;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace CursorHalo.Windows;

internal static class SmokeChecks
{
    internal static void Run()
    {
        new AppSettings().Validate();
        var scene = new EffectScene();
        var bounds = new Rect(0, 0, 320, 240);
        var cursor = new Point(124, 116);
        scene.Configure(Preset.Recording.Effects, true, 0);
        scene.Sample(cursor, 0);
        Check(!scene.Sample(cursor, .01) && double.IsPositiveInfinity(scene.NextFrameAt(.01)),
            "A stationary cursor with no animations should not request another frame.");
        var image = Render(scene, bounds, 0);
        Check(Alpha(image, 124, 116) == 89 && Alpha(image, 12, 12) == 0, "Highlight fill and transparency");

        scene.Sample(cursor, .02, buttons: ClickButtons.Left | ClickButtons.Right);
        Check(scene.Ripples.Count == 2 && EffectRenderer.RippleScale(ClickButtons.Left, false, 0) <
            EffectRenderer.RippleScale(ClickButtons.Right, false, 0), "Both clicks should add independent ripples.");
        image = Render(scene, bounds, .02);
        Check(Alpha(image, 124, 58) > 0, "The right-click ripple should start at its outside radius.");
        Check(EffectRenderer.RippleScale(ClickButtons.Left, true, 0) == 1 &&
            EffectRenderer.RippleScale(ClickButtons.Right, true, 1) == 1, "Reversed ripple directions");
        scene.Advance(1);
        Check(scene.Ripples.Count == 0, "Ripples should expire.");

        scene.Configure(new EffectSettings
        {
            Spotlight = new(Enabled: true, Radius: 60, EdgeSoftness: 30, FadeDuration: 0),
            Highlight = new(Enabled: false)
        }, true, 1);
        image = Render(scene, bounds, 1);
        Check(Alpha(image, 124, 116) == 0 && Alpha(image, 12, 12) == 153 &&
            Alpha(image, 198, 116) is > 0 and < 153, "Spotlight hole, soft edge and dim area");
        scene.Configure(Preset.Recording.Effects, false, 2);
        Check(Alpha(Render(scene, bounds, 2), 124, 116) == 0 &&
            double.IsPositiveInfinity(scene.NextFrameAt(2)), "Disabling effects should clear the frame.");
    }

    internal static RenderTargetBitmap Render(EffectScene scene, Rect bounds, double now)
    {
        var visual = new DrawingVisual();
        using (var context = visual.RenderOpen())
        {
            context.PushTransform(new TranslateTransform(-bounds.Left, -bounds.Top));
            EffectRenderer.Draw(context, scene, bounds, now);
            context.Pop();
        }
        var bitmap = new RenderTargetBitmap((int)bounds.Width, (int)bounds.Height, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        return bitmap;
    }

    internal static byte Alpha(RenderTargetBitmap image, int x, int y)
    {
        var pixel = new byte[4];
        image.CopyPixels(new Int32Rect(x, y, 1, 1), pixel, 4, 0);
        return pixel[3];
    }

    private static void Check(bool result, string message)
    {
        if (!result) throw new InvalidOperationException(message);
    }
}
