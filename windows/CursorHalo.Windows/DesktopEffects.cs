using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Windows;
using System.Windows.Threading;

namespace CursorHalo.Windows;

internal sealed class DesktopEffects : IDisposable
{
    private const double FrameInterval = 1.0 / 60;
    private readonly List<DesktopOverlay> overlays = new();
    private readonly DesktopInput input;
    private readonly Dispatcher dispatcher;
    private readonly DispatcherTimer timer;
    private readonly ulong clockStart = NativeMethods.GetTickCount64();
    private readonly Stopwatch clock = Stopwatch.StartNew();
    private readonly EffectScene scene = new();
    private (DisplayInfo Display, double Scale)[] inputDisplays = [];
    private (ulong Tick, double FrameTime)? pointerSeed;
    private DispatcherOperation? rebuild;
    private AppSettings settings = new();
    private double frameAt = double.PositiveInfinity;

    internal DesktopEffects(DesktopInput input, Dispatcher dispatcher, AppSettings settings)
    {
        this.input = input;
        this.dispatcher = dispatcher;
        timer = new DispatcherTimer(DispatcherPriority.Render, dispatcher);
        timer.Tick += OnFrame;
        input.Sample += Feed;
        input.DisplaysChanged += QueueRebuild;
        Apply(settings);
        QueueRebuild();
    }

    internal void Apply(AppSettings updated)
    {
        string? previousDisplay = settings.DisplayDevice;
        settings = updated;
        scene.Configure(settings.Effects, settings.Enabled, Now);
        if (previousDisplay != settings.DisplayDevice)
            QueueRebuild();
        else
            Render(Now);
    }

    private void Feed(DesktopMouseSample sample)
    {
        double now = Now;
        if (RouteQueuedSample(scene, inputDisplays, sample, clockStart, NativeMethods.GetTickCount64(), now, pointerSeed))
            Schedule(now + FrameInterval, now);
        Schedule(scene.NextFrameAt(now), now);
    }

    internal static bool RouteQueuedSample(EffectScene scene, ReadOnlySpan<(DisplayInfo Display, double Scale)> displays,
        DesktopMouseSample sample, ulong clockStart, ulong uptime, double now, (ulong Tick, double FrameTime)? seed)
    {
        long tick = sample.WindowsTick(uptime);
        double clickTime = Math.Min(now, (tick - (long)clockStart) / 1000d);
        double? motionTime = clickTime;
        if (seed is { } rebuild)
        {
            // A shared tick cannot establish whether the event followed the cursor snapshot.
            motionTime = tick <= (long)rebuild.Tick ? null : Math.Max(clickTime, rebuild.FrameTime);
        }
        return RouteInput(scene, displays, sample.Position, clickTime, motionTime, sample.Buttons);
    }

    internal static bool RouteSample(EffectScene scene, ReadOnlySpan<(DisplayInfo Display, double Scale)> displays,
        Point? point, double sampleTime, ClickButtons buttons) =>
        RouteInput(scene, displays, point, sampleTime, sampleTime, buttons);

    private static bool RouteInput(EffectScene scene, ReadOnlySpan<(DisplayInfo Display, double Scale)> displays,
        Point? point, double clickTime, double? motionTime, ClickButtons buttons)
    {
        if (point is { } position)
            foreach (var (display, scale) in displays)
                if (display.Contains(position))
                    return scene.SampleInput(position, clickTime, motionTime, scale, buttons);
        return scene.SampleInput(null, clickTime, motionTime, 1, ClickButtons.None);
    }

    private void QueueRebuild()
    {
        rebuild ??= dispatcher.InvokeAsync(() =>
        {
            rebuild = null;
            ClearOverlays();
            scene.ClearPointer();
            foreach (var display in DesktopOverlay.GetDisplays())
                if (settings.DisplayDevice is null || display.DeviceName == settings.DisplayDevice)
                    overlays.Add(new DesktopOverlay(display, QueueRebuild));
            inputDisplays = overlays.ConvertAll(overlay => (overlay.Display, overlay.PixelScale)).ToArray();
            var position = DesktopInput.CursorPosition();
            var seed = (Tick: NativeMethods.GetTickCount64(), FrameTime: Now);
            pointerSeed = seed;
            RouteSample(scene, inputDisplays, position, seed.FrameTime, ClickButtons.None);
            Render(Now);
        }, DispatcherPriority.Normal);
    }

    private double Now => clock.Elapsed.TotalSeconds;

    private void OnFrame(object? sender, EventArgs e) => Render(Now);

    private void Render(double now)
    {
        timer.Stop();
        frameAt = double.PositiveInfinity;
        scene.Advance(now);
        foreach (var overlay in overlays)
            overlay.Present(scene, now);
        Schedule(scene.NextFrameAt(now), now);
    }

    private void Schedule(double deadline, double now)
    {
        if (deadline >= frameAt) return;
        frameAt = deadline;
        timer.Stop();
        timer.Interval = TimeSpan.FromSeconds(Math.Max(.001, deadline - now));
        timer.Start();
    }

    private void ClearOverlays()
    {
        foreach (var overlay in overlays) overlay.Dispose();
        overlays.Clear();
    }

    public void Dispose()
    {
        input.Sample -= Feed;
        input.DisplaysChanged -= QueueRebuild;
        rebuild?.Abort();
        timer.Stop();
        ClearOverlays();
    }
}
