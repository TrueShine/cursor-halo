using System;
using System.Windows;
using System.Windows.Media;

namespace CursorHalo.Windows;

internal static class EffectRenderer
{
    private static readonly uint[] Sunset = [0xA62C81, 0xF45155, 0xFFAD57, 0xFFD089, 0xF45155];
    private static readonly uint[] Ocean = [0x2043AB, 0x008BC7, 0x12C7B0, 0x8EEDE2, 0x008BC7];
    private static readonly uint[] Aurora = [0x7048EC, 0x3879F5, 0x3FDFC6, 0xB0F67B, 0x42B3D8];
    private static readonly uint[] CottonCandy = [0xF78CBB, 0xFFD1E8, 0xC9AEFF, 0x8ACFF5, 0xC9AEFF];

    internal static bool Draw(DrawingContext context, EffectScene scene, Rect bounds, double now)
    {
        bool hasContent = false;
        var effects = scene.Effects;
        if (scene.Cursor is { } cursor && scene.SpotlightOpacity(now) is > 0 and var dimOpacity)
        {
            DrawSpotlight(context, cursor, bounds, effects.Spotlight, dimOpacity);
            hasContent = true;
        }
        foreach (var mark in scene.Trail)
        {
            if (!TrailBounds(mark, effects.Trail).IntersectsWith(bounds)) continue;
            DrawTrail(context, mark, effects.Trail, now);
            hasContent = true;
        }
        if (scene.Cursor is { } highlight && scene.HighlightOpacity(now) is > 0 and var opacity &&
            CircleBounds(highlight, effects.Highlight.Diameter / 2).IntersectsWith(bounds))
        {
            DrawHighlight(context, highlight, effects.Highlight, opacity);
            hasContent = true;
        }
        foreach (var ripple in scene.Ripples)
        {
            if (!CircleBounds(ripple.Point, effects.Ripple.Diameter / 2).IntersectsWith(bounds)) continue;
            DrawRipple(context, ripple, effects.Ripple, now);
            hasContent = true;
        }
        return hasContent;
    }

    private static void DrawHighlight(DrawingContext context, EffectPoint point, HighlightSettings settings, double opacity)
    {
        var brush = Brush(Rgba.Parse(settings.Color), opacity);
        double radius = settings.Diameter * point.Scale / 2;
        if (settings.Shape == HighlightShape.Ring)
        {
            double width = Math.Min(settings.LineWidth * point.Scale, radius);
            context.DrawEllipse(null, new Pen(brush, width), point.Position, radius - width / 2, radius - width / 2);
        }
        else
            context.DrawEllipse(brush, null, point.Position, radius, radius);
    }

    private static void DrawRipple(DrawingContext context, Ripple ripple, RippleSettings settings, double now)
    {
        double progress = EffectScene.Progress(now - ripple.Time, settings.Duration);
        double scale = RippleScale(ripple.Button, settings.ReverseDirections, progress) * ripple.Point.Scale;
        double width = Math.Min(settings.LineWidth, settings.Diameter / 2) * scale;
        double radius = (settings.Diameter * scale - width) / 2;
        bool left = ripple.Button == ClickButtons.Left;
        var color = settings.Rainbow
            ? Rainbow(progress + (left ? .6 : .1))
            : Rgba.Parse(left ? settings.LeftColor : settings.RightColor);
        context.DrawEllipse(null, new Pen(Brush(color, settings.Opacity * (1 - progress)), width),
            ripple.Point.Position, radius, radius);
    }

    internal static double RippleScale(ClickButtons button, bool reversed, double progress)
    {
        double eased = 1 - Math.Pow(1 - progress, 3);
        return (button == ClickButtons.Left) != reversed ? .18 + .82 * eased : 1 - .82 * eased;
    }

    private static void DrawSpotlight(DrawingContext context, EffectPoint point, Rect bounds, SpotlightSettings settings, double opacity)
    {
        var color = Rgba.Parse(settings.Color);
        var dim = Brush(color, opacity);
        double clear = settings.Radius * point.Scale;
        double outer = clear + settings.EdgeSoftness * point.Scale;
        Rect hole = CircleBounds(point, settings.Radius + settings.EdgeSoftness);
        if (!hole.IntersectsWith(bounds))
        {
            context.DrawRectangle(dim, null, bounds);
            return;
        }
        if (clear == outer)
        {
            var cutout = new CombinedGeometry(GeometryCombineMode.Exclude, new RectangleGeometry(bounds),
                new EllipseGeometry(point.Position, clear, clear));
            context.DrawGeometry(dim, null, cutout);
            return;
        }
        // Only shade the pixels near the cutout with a gradient; the rest of the display is flat.
        hole.Inflate(1, 1);
        hole = new Rect(new Point(Math.Floor(hole.Left), Math.Floor(hole.Top)),
            new Point(Math.Ceiling(hole.Right), Math.Ceiling(hole.Bottom)));
        hole.Intersect(bounds);
        Fill(context, dim, bounds.Left, bounds.Top, bounds.Width, hole.Top - bounds.Top);
        Fill(context, dim, bounds.Left, hole.Bottom, bounds.Width, bounds.Bottom - hole.Bottom);
        Fill(context, dim, bounds.Left, hole.Top, hole.Left - bounds.Left, hole.Height);
        Fill(context, dim, hole.Right, hole.Top, bounds.Right - hole.Right, hole.Height);
        var edge = new RadialGradientBrush
        {
            MappingMode = BrushMappingMode.Absolute,
            Center = point.Position,
            GradientOrigin = point.Position,
            RadiusX = outer,
            RadiusY = outer,
            ColorInterpolationMode = ColorInterpolationMode.SRgbLinearInterpolation
        };
        edge.GradientStops.Add(new GradientStop(ToColor(color, 0), clear / outer));
        edge.GradientStops.Add(new GradientStop(ToColor(color, opacity), 1));
        context.DrawRectangle(edge, null, hole);
    }

    private static void Fill(DrawingContext context, Brush fill, double x, double y, double width, double height)
    {
        if (width > 0 && height > 0) context.DrawRectangle(fill, null, new Rect(x, y, width, height));
    }

    private static void DrawTrail(DrawingContext context, TrailMark mark, TrailSettings settings, double now)
    {
        double progress = EffectScene.Progress(now - mark.Time, settings.Lifetime);
        var color = TrailColor(settings, mark.Time);
        var brush = Brush(color, settings.Opacity * (1 - progress));
        double scale = mark.End.Scale;
        if (settings.Style == TrailStyle.Line && mark.Start is { } start)
        {
            var pen = new Pen(brush, settings.LineWidth * scale)
            {
                StartLineCap = PenLineCap.Round,
                EndLineCap = PenLineCap.Round
            };
            context.DrawLine(pen, start.Position, mark.End.Position);
            return;
        }
        double size = settings.ParticleSize * scale;
        double angle = mark.Time % 1 * 23 * Math.PI;
        double drift = size * 2 * (1 - Math.Pow(1 - progress, 2));
        Point center = mark.End.Position + new Vector(Math.Cos(angle) * drift, Math.Sin(angle) * drift);
        double outer = size / 2;
        double inner = size * .17;
        var geometry = new StreamGeometry();
        using (var shape = geometry.Open())
        {
            shape.BeginFigure(center + new Vector(0, -outer), true, true);
            shape.PolyLineTo(
                [ center + new Vector(inner, -inner), center + new Vector(outer, 0),
                  center + new Vector(inner, inner), center + new Vector(0, outer),
                  center - new Vector(inner, -inner), center - new Vector(outer, 0),
                  center - new Vector(inner, inner) ], true, false);
        }
        context.DrawGeometry(brush, null, geometry);
    }

    internal static Rgba TrailColor(TrailSettings settings, double time)
    {
        if (settings.ColorMode == TrailColorMode.Solid) return Rgba.Parse(settings.Color);
        if (settings.ColorMode == TrailColorMode.Rainbow) return Rainbow(time / 1.5);
        uint[] palette = settings.ColorMode switch
        {
            TrailColorMode.Sunset => Sunset,
            TrailColorMode.Ocean => Ocean,
            TrailColorMode.Aurora => Aurora,
            _ => CottonCandy
        };
        double phase = time / settings.Lifetime;
        double offset = (phase - Math.Floor(phase)) * palette.Length;
        int i = (int)offset;
        return Blend(FromRgb(palette[i]), FromRgb(palette[(i + 1) % palette.Length]), offset - i);
    }

    private static Rgba Rainbow(double phase)
    {
        double hue = (phase - Math.Floor(phase)) * 6;
        byte rising = (byte)(51 + 204 * (hue % 1));
        byte falling = (byte)(255 - 204 * (hue % 1));
        return (int)hue switch
        {
            0 => new(255, rising, 51), 1 => new(falling, 255, 51), 2 => new(51, 255, rising),
            3 => new(51, falling, 255), 4 => new(rising, 51, 255), _ => new(255, 51, falling)
        };
    }

    private static Rgba Blend(Rgba from, Rgba to, double amount) =>
        new((byte)Math.Round(from.Red + (to.Red - from.Red) * amount),
            (byte)Math.Round(from.Green + (to.Green - from.Green) * amount),
            (byte)Math.Round(from.Blue + (to.Blue - from.Blue) * amount));

    private static Rgba FromRgb(uint rgb) => new((byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);

    internal static Rect TrailBounds(TrailMark mark, TrailSettings settings)
    {
        double extent = settings.Style == TrailStyle.Line
            ? settings.LineWidth * mark.End.Scale / 2
            : settings.ParticleSize * mark.End.Scale * 2.5;
        var cover = new Rect(mark.Start?.Position ?? mark.End.Position, mark.End.Position);
        cover.Inflate(extent, extent);
        return cover;
    }

    internal static Rect CircleBounds(EffectPoint point, double radius)
    {
        double extent = radius * point.Scale;
        return new Rect(point.Position.X - extent, point.Position.Y - extent, 2 * extent, 2 * extent);
    }

    private static SolidColorBrush Brush(Rgba color, double opacity) => new(ToColor(color, opacity));
    private static Color ToColor(Rgba color, double opacity) =>
        Color.FromArgb((byte)Math.Round(color.Alpha * opacity), color.Red, color.Green, color.Blue);
}
