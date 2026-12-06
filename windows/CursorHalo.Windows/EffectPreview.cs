using System;
using System.Diagnostics;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Threading;

namespace CursorHalo.Windows;

internal enum PreviewKind { Highlight, Ripple, Spotlight, Trail }

internal sealed class EffectPreview : DockPanel
{
    private readonly PreviewKind kind;
    private readonly PreviewCanvas canvas;
    private readonly TextBlock sampleNote;
    private readonly DispatcherTimer timer;
    private readonly Stopwatch clock = new();
    private readonly Button play;

    internal EffectPreview(PreviewKind kind)
    {
        this.kind = kind;
        Margin = new Thickness(16, 12, 16, 0);

        var header = new DockPanel { Margin = new Thickness(0, 0, 0, 6) };
        DockPanel.SetDock(header, Dock.Top);
        play = new Button
        {
            Content = "_Play sample",
            MinWidth = 110,
            MinHeight = 28,
            Padding = new Thickness(8, 2, 8, 2),
            Visibility = SystemParameters.ClientAreaAnimation ? Visibility.Visible : Visibility.Collapsed
        };
        DockPanel.SetDock(play, Dock.Right);
        header.Children.Add(play);
        var label = new TextBlock
        {
            Text = "Preview",
            FontWeight = FontWeights.SemiBold,
            VerticalAlignment = VerticalAlignment.Center
        };
        AutomationProperties.SetHeadingLevel(label, AutomationHeadingLevel.Level2);
        header.Children.Add(label);
        Children.Add(header);

        sampleNote = new TextBlock
        {
            Text = "Sample shown with this effect on.",
            FontSize = 12,
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 4, 0, 2)
        };
        DockPanel.SetDock(sampleNote, Dock.Bottom);
        Children.Add(sampleNote);
        canvas = new PreviewCanvas(kind);
        var frame = new Border { Height = 122, BorderThickness = new Thickness(1), Child = canvas };
        frame.SetResourceReference(Border.BorderBrushProperty, SystemColors.ActiveBorderBrushKey);
        Children.Add(frame);

        timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(1.0 / 30) };
        timer.Tick += (_, _) =>
        {
            var elapsed = clock.Elapsed.TotalSeconds;
            if (elapsed >= canvas.PlaybackLength)
                Stop();
            else
                canvas.ShowFrame(elapsed);
        };
        play.Click += (_, _) =>
        {
            if (timer.IsEnabled)
                Stop();
            else
            {
                clock.Restart();
                canvas.ShowFrame(0);
                play.Content = "_Stop sample";
                timer.Start();
            }
        };
        IsVisibleChanged += (_, _) =>
        {
            if (!IsVisible) Stop();
        };
        Unloaded += (_, _) => Stop();
    }

    internal void Update(EffectSettings effects)
    {
        bool enabled = kind switch
        {
            PreviewKind.Highlight => effects.Highlight.Enabled,
            PreviewKind.Ripple => effects.Ripple.Enabled,
            PreviewKind.Spotlight => effects.Spotlight.Enabled,
            _ => effects.Trail.Enabled
        };
        sampleNote.Visibility = enabled ? Visibility.Collapsed : Visibility.Visible;
        canvas.Update(effects);
    }

    private void Stop()
    {
        timer.Stop();
        clock.Reset();
        play.Content = "_Play sample";
        canvas.ShowFrame(null);
    }

    private sealed class PreviewCanvas(PreviewKind kind) : FrameworkElement
    {
        private const double MotionLength = 1.1;
        // The ripple pointer crosses the path in RipplePath seconds; each click lands where the pointer is at that time.
        private const double RipplePath = .94, LeftClick = .29, RightClick = .71;
        private static readonly Geometry Pointer = MakePointer();
        private EffectSettings sample = new();
        private double? elapsed;

        private double IdleDelay => sample.Highlight.IdleDelay / 20;
        internal double PlaybackLength => kind switch
        {
            PreviewKind.Highlight when sample.Highlight.IdleFade => MotionLength + IdleDelay + sample.Highlight.FadeDuration,
            PreviewKind.Ripple => RightClick * RipplePath + sample.Ripple.Duration,
            PreviewKind.Spotlight => Math.Max(MotionLength, sample.Spotlight.FadeDuration) + sample.Spotlight.FadeDuration,
            PreviewKind.Trail => MotionLength + sample.Trail.Lifetime,
            _ => MotionLength
        };

        internal void Update(EffectSettings effects)
        {
            var selected = new EffectSettings
            {
                Highlight = kind == PreviewKind.Highlight ? effects.Highlight with { Enabled = true } : new(Enabled: false),
                Ripple = kind == PreviewKind.Ripple ? effects.Ripple with { Enabled = true } : new(Enabled: false),
                Spotlight = kind == PreviewKind.Spotlight ? effects.Spotlight with { Enabled = true } : new(Enabled: false),
                Trail = kind == PreviewKind.Trail ? effects.Trail with { Enabled = true } : new(Enabled: false)
            };
            if (sample == selected)
                return;
            sample = selected;
            InvalidateVisual();
        }

        internal void ShowFrame(double? time)
        {
            if (elapsed == time)
                return;
            elapsed = time;
            InvalidateVisual();
        }

        protected override void OnRender(DrawingContext context)
        {
            if (RenderSize.Width <= 0 || RenderSize.Height <= 0)
                return;
            var bounds = new Rect(RenderSize);
            context.PushClip(new RectangleGeometry(bounds));
            context.DrawRectangle(SystemColors.WindowBrush, null, bounds);
            var grid = new Pen(SystemColors.ControlBrush, 1);
            for (double x = 12; x < bounds.Width; x += 20)
                context.DrawLine(grid, new Point(x, 0), new Point(x, bounds.Height));
            for (double y = 10; y < bounds.Height; y += 20)
                context.DrawLine(grid, new Point(0, y), new Point(bounds.Width, y));

            var scene = new EffectScene();
            scene.Configure(sample, true, 0);
            double now = Populate(scene, bounds);
            scene.Advance(now);
            EffectRenderer.Draw(context, scene, bounds, now);
            if (scene.Cursor is { } cursor)
            {
                context.PushTransform(new TranslateTransform(cursor.Position.X, cursor.Position.Y));
                context.DrawGeometry(Brushes.White, new Pen(Brushes.Black, 1), Pointer);
                context.Pop();
            }
            context.Pop();
        }

        private double Populate(EffectScene scene, Rect bounds)
        {
            switch (kind)
            {
                case PreviewKind.Ripple:
                    {
                        const double left = LeftClick * RipplePath;
                        double right = elapsed is null ? left + .001 : RightClick * RipplePath;
                        double now = elapsed ?? right + .27 * sample.Ripple.Duration;
                        if (now >= left) scene.Sample(Motion(bounds, LeftClick), left, .28, ClickButtons.Left);
                        if (now >= right) scene.Sample(Motion(bounds, RightClick), right, .28, ClickButtons.Right);
                        scene.Sample(Motion(bounds, elapsed is null ? RightClick : Math.Min(now / RipplePath, 1)), now, .28);
                        return now;
                    }
                case PreviewKind.Spotlight:
                    {
                        double now = elapsed ?? sample.Spotlight.FadeDuration + .01;
                        double fadeOut = Math.Max(MotionLength, sample.Spotlight.FadeDuration);
                        if (elapsed is not null && now >= fadeOut)
                            scene.Configure(sample with { Spotlight = sample.Spotlight with { Enabled = false } }, true, fadeOut);
                        scene.Sample(Motion(bounds, elapsed is null ? .55 : Math.Min(now / MotionLength, 1)), now, .23);
                        return now;
                    }
                case PreviewKind.Trail:
                    {
                        double now = elapsed ?? .86;
                        double end = Math.Min(now, MotionLength);
                        for (int tick = 0; tick / 240.0 < end; ++tick)
                        {
                            double time = tick / 240.0;
                            scene.Sample(Motion(bounds, time / MotionLength), time, .68);
                        }
                        scene.Sample(Motion(bounds, end / MotionLength), end, .68);
                        return now;
                    }
                default:
                    {
                        double now = elapsed ?? .66;
                        double lastMotion = Math.Min(now, MotionLength);
                        scene.Sample(Motion(bounds, lastMotion / MotionLength), lastMotion, .54);
                        // Compress the pause in the sample while keeping the actual fade duration.
                        return sample.Highlight.IdleFade && now > MotionLength + IdleDelay
                            ? now + sample.Highlight.IdleDelay - IdleDelay : lastMotion;
                    }
            }
        }

        private static Point Motion(Rect bounds, double progress) => new(
            bounds.Width * (.1 + .8 * progress),
            bounds.Height * (.50 + .18 * Math.Sin(2.5 * Math.PI * progress)));

        private static Geometry MakePointer()
        {
            var pointer = Geometry.Parse("M 0,0 L 0,17 4,13 7,19 10,17.5 7,11.5 13,11.5 Z");
            pointer.Freeze();
            return pointer;
        }
    }
}
