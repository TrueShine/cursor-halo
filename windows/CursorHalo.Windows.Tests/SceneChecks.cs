using System;
using System.Windows;
using System.Windows.Media;
using CursorHalo.Windows;
using static CursorHalo.Windows.NativeMethods;

internal static class SceneChecks
{
    internal static void Run()
    {
        SmokeChecks.Run();
        MixedDpiBoundary();
        DelayedClicks();
        RebuildKeepsQueuedClicksSeparate();
        RebuildUsesWindowsTicks();
        TrailSampling();
        TrailJoin();
        AnimationLifecycle();
        Check(DesktopInput.ButtonDown(0x0005) == (ClickButtons.Left | ClickButtons.Right) &&
            DesktopInput.ButtonDown(0x000A) == ClickButtons.None, "Raw Input button-down decoding");
    }

    private static void MixedDpiBoundary()
    {
        var left = new DisplayInfo("left", "Left", new PixelRect { Left = -320, Top = -120, Right = 0, Bottom = 180 });
        var right = new DisplayInfo("right", "Right", new PixelRect { Left = 0, Top = 0, Right = 320, Bottom = 240 });
        var point = new Point(-5, 60);
        Check(left.Contains(point) && !right.Contains(point) && !left.Contains(new Point(0, 60)) &&
            right.Contains(new Point(0, 60)), "Exactly one monitor owns a shared edge.");
        var leftMatrix = left.ToLocalDips(new Matrix(.5, 0, 0, .5, 0, 0));
        var rightMatrix = right.ToLocalDips(Matrix.Identity);
        Check(leftMatrix.Transform(point) == new Point(157.5, 90) && rightMatrix.Transform(point) == point,
            "Negative virtual coordinates should project into each display's local DIPs.");

        var scene = new EffectScene();
        scene.Configure(Preset.Recording.Effects, true, 0);
        scene.Sample(point, 0, scale: 2);
        var leftImage = SmokeChecks.Render(scene, left.PixelBounds, 0);
        var rightImage = SmokeChecks.Render(scene, right.PixelBounds, 0);
        Check(SmokeChecks.Alpha(leftImage, 319, 180) == 89 &&
            SmokeChecks.Alpha(rightImage, 0, 60) == 89 &&
            SmokeChecks.Alpha(rightImage, 49, 60) == 89 && SmokeChecks.Alpha(rightImage, 53, 60) == 0,
            "A highlight crossing the seam should use one physical radius derived from its cursor monitor.");
    }

    private static void TrailSampling()
    {
        var scene = new EffectScene();
        var trail = new TrailSettings(Enabled: true, ColorMode: TrailColorMode.Sunset);
        var effects = new EffectSettings { Highlight = new(Enabled: false), Trail = trail };
        scene.Configure(effects, true, 0);
        scene.Sample(new Point(10, 10), 0);
        scene.Sample(new Point(50, 10), .008);
        scene.Sample(new Point(52, 10), .009);
        scene.Advance(.024);
        Check(scene.Trail.Count == 1, "The fast line should emit before the normal rate and hold a close endpoint.");
        scene.Advance(.027);
        Check(scene.Trail.Count == 2 && scene.Trail[1].End.Position == new Point(52, 10) &&
            scene.Trail[1].Time == .009, "A stopped cursor should keep the last real endpoint and its sample time.");
        scene.Sample(new Point(100, 10), 1);
        scene.Advance(1);
        Check(scene.Trail.Count == 0, "Movement after an idle gap should start a new stroke.");
        foreach (TrailColorMode mode in Enum.GetValues<TrailColorMode>())
        {
            var palette = trail with { ColorMode = mode };
            bool changes = EffectRenderer.TrailColor(palette, 0) != EffectRenderer.TrailColor(palette, .1);
            Check(changes == (mode != TrailColorMode.Solid), $"Unexpected color progression for {mode}.");
        }

        scene.Configure(effects with { Trail = trail with { Style = TrailStyle.SparkleParticles, BirthRate = 5 } }, true, 2);
        scene.Sample(new Point(12, 16), 2);
        scene.Sample(new Point(30, 16), 2.1);
        scene.Sample(new Point(50, 16), 2.2);
        scene.Advance(2.2);
        Check(scene.Trail.Count == 2, "Sparkles should respect their configured birth rate.");
    }

    private static void DelayedClicks()
    {
        var left = new DisplayInfo("left", "Left", new PixelRect { Left = -320, Top = -120, Right = 0, Bottom = 180 });
        var right = new DisplayInfo("right", "Right", new PixelRect { Left = 0, Top = 0, Right = 320, Bottom = 240 });
        (DisplayInfo Display, double Scale)[] screens = [(left, 1.5), (right, 1)];
        var scene = new EffectScene();
        var selected = new EffectScene();
        var effects = new EffectSettings { Trail = new(Enabled: true) };
        scene.Configure(effects, true, 0);
        selected.Configure(effects, true, 0);
        const ulong start = (1UL << 32) - 60;
        const ulong dispatch = start + 170;

        void Deliver(int handle, int x, uint time, ushort flags)
        {
            var queued = new QueuedMessage
            {
                Id = WmInput, LParam = handle, Time = unchecked((uint)(start + time)),
                Cursor = new PixelPoint { X = x, Y = 60 }
            };
            Check(!DesktopInput.TakeQueuedInput(ref queued, handle + 100, out _),
                "A different raw input handle must not borrow the queued position.");
            Check(DesktopInput.TakeQueuedInput(ref queued, handle, out var message) &&
                !DesktopInput.TakeQueuedInput(ref queued, handle, out _), "A raw input message should be consumed once.");
            var sample = DesktopMouseSample.FromRawInput(message, flags);
            DesktopEffects.RouteQueuedSample(scene, screens, sample, start, dispatch, .17, null);
            DesktopEffects.RouteQueuedSample(selected, screens.AsSpan(0, 1), sample, start, dispatch, .17, null);
        }

        Deliver(1, -80, 16, 0);
        Deliver(2, -52, 28, 0);
        Deliver(3, -24, 40, 0x0001);
        Deliver(4, 0, 60, 0x0004);
        Deliver(5, 40, 80, 0x000A);
        scene.Advance(.17);
        Check(scene.Cursor == new EffectPoint(new Point(40, 60), 1) &&
            scene.Ripples is [var leftRipple, var rightRipple] &&
            leftRipple == new Ripple(new EffectPoint(new Point(-24, 60), 1.5), ClickButtons.Left, .04) &&
            rightRipple == new Ripple(new EffectPoint(new Point(0, 60), 1), ClickButtons.Right, .06),
            "Each delayed button-down should keep its own position, monitor DPI and wrapped event time.");
        Check(scene.Trail.Count == 4 && scene.Trail[2].Start?.Scale == 1.5 &&
            scene.Trail[2].End == new EffectPoint(new Point(0, 60), 1) &&
            scene.Trail[3].End.Position == new Point(40, 60),
            "Queued pointer motion should preserve normal trail sampling across the DPI boundary.");
        Check(selected.Cursor is null && selected.Ripples is [var selectedRipple] &&
            selectedRipple.Point.Position == new Point(-24, 60) && selectedRipple.Button == ClickButtons.Left,
            "Moving onto an excluded monitor should leave the earlier click on the selected display.");
    }

    private static void AnimationLifecycle()
    {
        var scene = new EffectScene();
        scene.Configure(new EffectSettings { Highlight = new(IdleFade: true, IdleDelay: 2, FadeDuration: 1) }, true, 0);
        var point = new Point(16, 16);
        scene.Sample(point, 1);
        Check(scene.NextFrameAt(1) == 3 && scene.HighlightOpacity(3.5) == .175 &&
            scene.HighlightOpacity(4) == 0 && double.IsPositiveInfinity(scene.NextFrameAt(4)),
            "Idle fade should schedule its own start and stop at zero opacity.");
        scene.Sample(point, 5, buttons: ClickButtons.Left);
        Check(scene.HighlightOpacity(5) == .35 && scene.Ripples.Count == 1, "A stationary click restarts the idle fade.");
        scene.ClearPointer();
        Check(scene.Cursor is null && scene.Ripples.Count == 0 &&
            double.IsPositiveInfinity(scene.NextFrameAt(5)), "Resetting the pointer should stop pending frames.");
    }

    private static void RebuildKeepsQueuedClicksSeparate()
    {
        var left = new DisplayInfo("left", "Left", new PixelRect { Left = -320, Top = -120, Right = 0, Bottom = 180 });
        var right = new DisplayInfo("right", "Right", new PixelRect { Left = 0, Top = 0, Right = 320, Bottom = 240 });
        (DisplayInfo Display, double Scale)[] displays = [(left, 1.5), (right, 1)];
        var scene = new EffectScene();
        scene.Configure(new EffectSettings { Highlight = new(Enabled: false), Trail = new(Enabled: true) }, true, 0);

        void Deliver(int x, double time, ClickButtons buttons = ClickButtons.None) =>
            DesktopEffects.RouteSample(scene, displays, new Point(x, 60), time, buttons);

        scene.ClearPointer();
        Deliver(40, .17);
        Deliver(-24, .04, ClickButtons.Left);
        byte earlyAlpha = RippleColumnAlpha(.17);
        byte laterAlpha = RippleColumnAlpha(.32);
        Check(earlyAlpha > laterAlpha && laterAlpha > 0,
            "A delayed ripple should fade from its original event time.");

        Deliver(0, .06, ClickButtons.Right);
        Deliver(-500, .07);
        scene.Advance(.18);
        Check(scene.Cursor == new EffectPoint(new Point(40, 60), 1) && scene.Trail.Count == 0 &&
            scene.Ripples is [var leftClick, var rightClick] &&
            leftClick == new Ripple(new EffectPoint(new Point(-24, 60), 1.5), ClickButtons.Left, .04) &&
            rightClick == new Ripple(new EffectPoint(new Point(0, 60), 1), ClickButtons.Right, .06),
            "A rebuild should retain its new pointer and each queued click's original point, DPI and age.");

        Deliver(38, .185);
        Deliver(-48, .1);
        scene.Advance(.205);
        Deliver(-4, .23);
        scene.Advance(.23);
        Check(scene.Trail is [var first, var seam] &&
            first.Start == new EffectPoint(new Point(40, 60), 1) &&
            first.End == new EffectPoint(new Point(38, 60), 1) &&
            seam.Start == first.End && seam.End == new EffectPoint(new Point(-4, 60), 1.5),
            "Stale motion should leave the pending endpoint and the next mixed-DPI trail segment intact.");

        Deliver(-500, .24);
        Deliver(-12, .235);
        Check(scene.Cursor is null && scene.Trail.Count == 0 && scene.Ripples.Count == 2,
            "A stale sample should not restore a pointer cleared by newer off-display motion.");
        scene.Advance(.545);
        Check(scene.Ripples is [var remaining] && remaining.Button == ClickButtons.Right,
            "The left ripple should expire first on its original schedule.");
        scene.Advance(.565);
        Check(scene.Ripples.Count == 0, "Both ripples should expire based on their event times.");

        scene.ClearPointer();
        DesktopEffects.RouteSample(scene, displays, null, .57, ClickButtons.None);
        Deliver(-24, .56, ClickButtons.Left);
        Check(scene.Cursor is null && scene.Trail.Count == 0 && scene.Ripples is [var unseeded] && unseeded.Time == .56,
            "A rebuild with no current cursor should still reject stale motion and retain a valid click.");

        byte RippleColumnAlpha(double time)
        {
            var frame = SmokeChecks.Render(scene, left.PixelBounds, time);
            var column = new byte[frame.PixelHeight * 4];
            frame.CopyPixels(new Int32Rect(296, 0, 1, frame.PixelHeight), column, 4, 0);
            byte peak = 0;
            for (int index = 3; index < column.Length; index += 4)
                peak = Math.Max(peak, column[index]);
            return peak;
        }
    }

    private static void TrailJoin()
    {
        var scene = new EffectScene();
        scene.Configure(new EffectSettings
        {
            Highlight = new(Enabled: false),
            Trail = new(Enabled: true, LineWidth: 10, Lifetime: 1, ColorMode: TrailColorMode.Sunset)
        }, true, 0);
        scene.Sample(new Point(16, 16), 0);
        scene.Sample(new Point(54, 16), .02);
        scene.Sample(new Point(54, 54), .04);
        scene.Advance(.04);
        var frame = SmokeChecks.Render(scene, new Rect(0, 0, 80, 80), .04);
        Check(SmokeChecks.Alpha(frame, 54, 16) == 204 && SmokeChecks.Alpha(frame, 53, 17) <= 204 &&
            SmokeChecks.Alpha(frame, 32, 16) is > 0 and <= 204, "Adjacent trail segments should not compound opacity.");
    }

    private static void RebuildUsesWindowsTicks()
    {
        var left = new DisplayInfo("left", "Left", new PixelRect { Left = -320, Top = -120, Right = 0, Bottom = 180 });
        var right = new DisplayInfo("right", "Right", new PixelRect { Left = 0, Top = 0, Right = 320, Bottom = 240 });
        (DisplayInfo Display, double Scale)[] screens = [(left, 1.5), (right, 1)];
        var effects = new EffectSettings { Highlight = new(Enabled: false), Trail = new(Enabled: true) };
        var newPointer = new Point(40, 60);

        foreach (ulong offset in new[] { 0UL, (1UL << 32) - 1049 })
        {
            const ulong clockStart = 1000;
            const ulong stopwatchStart = 1014;
            const ulong rebuild = 1049;
            const ulong dispatch = 1059;
            const double rebuildFrame = (rebuild - stopwatchStart) / 1000d;
            const double dispatchFrame = (dispatch - stopwatchStart) / 1000d;
            var seed = (Tick: offset + rebuild, FrameTime: rebuildFrame);
            var scene = new EffectScene();
            scene.Configure(effects, true, 0);
            DesktopEffects.RouteSample(scene, screens, newPointer, rebuildFrame, ClickButtons.None);

            void Deliver(int x, ulong tick, ulong uptime, double now, ClickButtons buttons = ClickButtons.None)
            {
                var sample = new DesktopMouseSample(new Point(x, 60), buttons, unchecked((uint)(offset + tick)));
                DesktopEffects.RouteQueuedSample(scene, screens, sample, offset + clockStart, offset + uptime, now, seed);
            }

            Deliver(-24, 1045, dispatch, dispatchFrame, ClickButtons.Left);
            Deliver(0, rebuild, dispatch, dispatchFrame, ClickButtons.Right);
            Deliver(-500, rebuild, dispatch, dispatchFrame);
            scene.Advance(.055);
            Check(scene.Cursor == new EffectPoint(newPointer, 1) && scene.Trail.Count == 0 &&
                scene.Ripples is [var leftClick, var rightClick] &&
                leftClick == new Ripple(new EffectPoint(new Point(-24, 60), 1.5), ClickButtons.Left, .045) &&
                rightClick == new Ripple(new EffectPoint(new Point(0, 60), 1), ClickButtons.Right, .045),
                "Past and same-tick events should retain their click data without moving the rebuilt cursor, even across wrap.");

            Deliver(-4, 1050, 1066, .052);
            Deliver(-8, 1050, 1068, .054);
            scene.Advance(.07);
            Check(scene.Cursor == new EffectPoint(new Point(-8, 60), 1.5) &&
                scene.Trail is [var boundary, var endpoint] &&
                boundary.Start == new EffectPoint(newPointer, 1) &&
                boundary.End == new EffectPoint(new Point(-4, 60), 1.5) &&
                endpoint.End.Position == new Point(-8, 60),
                "A newer tick should cross the DPI boundary, with further samples in that tick following queue order.");
        }

        var clockAhead = new EffectScene();
        clockAhead.Configure(effects, true, 0);
        DesktopEffects.RouteSample(clockAhead, screens, newPointer, .07, ClickButtons.None);
        DesktopEffects.RouteQueuedSample(clockAhead, screens, new DesktopMouseSample(new Point(-24, 60),
            ClickButtons.Left, 1050), 1000, 1059, .08, (1049, .07));
        Check(clockAhead.Cursor == new EffectPoint(new Point(-24, 60), 1.5) && clockAhead.Trail.Count == 0 &&
            clockAhead.Ripples is [var newer] && newer.Time == .05,
            "A post-rebuild tick should move the pointer even when its projected click time is behind the frame clock.");
    }

    internal static void Check(bool result, string message)
    {
        if (!result) throw new InvalidOperationException(message);
    }
}
