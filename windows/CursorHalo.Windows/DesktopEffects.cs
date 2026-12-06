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
        double sampleTime = Math.Min(now, sample.TimeSince(clockStart, NativeMethods.GetTickCount64()));
        if (RouteSample(scene, inputDisplays, sample.Position, sampleTime, sample.Buttons))
            Schedule(now + FrameInterval, now);
        Schedule(scene.NextFrameAt(now), now);
    }

    internal static bool RouteSample(EffectScene scene, ReadOnlySpan<(DisplayInfo Display, double Scale)> displays,
        Point point, double sampleTime, ClickButtons buttons)
    {
        foreach (var (display, scale) in displays)
            if (display.Contains(point))
                return scene.Sample(point, sampleTime, scale, buttons);
        if (scene.Cursor is null) return false;
        // Existing ripples still belong to the display where their button event occurred.
        scene.ClearPointer(clearRipples: false);
        return true;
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
            if (DesktopInput.CursorPosition() is Point point)
                RouteSample(scene, inputDisplays, point, Now, ClickButtons.None);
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
