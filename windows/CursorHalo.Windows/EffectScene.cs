using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Media;

namespace CursorHalo.Windows;

[Flags]
internal enum ClickButtons { None = 0, Left = 1, Right = 2 }

internal readonly record struct EffectPoint(Point Position, double Scale);
internal readonly record struct Ripple(EffectPoint Point, ClickButtons Button, double Time);
internal readonly record struct TrailMark(EffectPoint? Start, EffectPoint End, double Time, Geometry? Line = null);

internal sealed class EffectScene
{
    private const double FrameInterval = 1.0 / 60;
    private const double FastLineInterval = .008;
    private readonly List<Ripple> ripples = new(64);
    private readonly List<TrailMark> trail = new(256);
    private (EffectPoint Point, double Time)? lastSample;
    private (EffectPoint Point, double Time)? pendingSample;
    private double pointerTime = double.NegativeInfinity;
    private double lastActivity;
    private double spotlightFrom;
    private double spotlightStart;
    private bool enabled;

    internal EffectSettings Effects { get; private set; } = new();
    internal EffectPoint? Cursor { get; private set; }
    internal IReadOnlyList<Ripple> Ripples => ripples;
    internal IReadOnlyList<TrailMark> Trail => trail;

    internal void Configure(EffectSettings effects, bool enabled, double now)
    {
        bool wasEnabled = this.enabled;
        bool wasSpotlight = SpotlightTarget;
        double currentSpotlight = SpotlightFraction(now);
        if (!enabled || Effects.Ripple != effects.Ripple) ripples.Clear();
        if (!enabled || Effects.Trail != effects.Trail) ClearTrail();
        if (!wasEnabled || Effects.Highlight != effects.Highlight) lastActivity = now;
        this.enabled = enabled;
        Effects = effects;
        if (!enabled || wasSpotlight != SpotlightTarget)
        {
            spotlightFrom = enabled ? currentSpotlight : 0;
            spotlightStart = now;
        }
    }

    internal bool Sample(Point? point, double now, double scale = 1, ClickButtons buttons = ClickButtons.None) =>
        SampleInput(point, now, now, scale, buttons);

    internal bool SampleInput(Point? point, double clickTime, double? motionTime, double scale, ClickButtons buttons)
    {
        EffectPoint? cursor = point is { } position ? new EffectPoint(position, scale) : null;
        bool changed = false;
        // A queued click can still be visible after its pointer position becomes stale.
        if (enabled && cursor is { } click)
        {
            if ((buttons & ClickButtons.Left) != 0) changed |= AddRipple(click, ClickButtons.Left, clickTime);
            if ((buttons & ClickButtons.Right) != 0) changed |= AddRipple(click, ClickButtons.Right, clickTime);
        }
        if (motionTime is not { } now || now < pointerTime) return changed;
        pointerTime = now;
        if (cursor is not { } sample)
        {
            if (Cursor is null) return false;
            ClearPointer(clearRipples: false);
            return true;
        }

        bool moved = Cursor != cursor;
        Cursor = cursor;
        if (!enabled || (!moved && buttons == ClickButtons.None)) return changed;
        changed |= Effects.Highlight is { Enabled: true, Opacity: > 0 };
        lastActivity = now;
        if (moved && Effects.Trail is { Enabled: true, Opacity: > 0 })
            changed |= RecordTrail(sample, now);
        return changed || (moved && SpotlightOpacity(now) > 0);
    }

    internal void ClearPointer(bool clearRipples = true)
    {
        Cursor = null;
        ClearTrail();
        if (clearRipples) ripples.Clear();
    }

    internal void Advance(double now)
    {
        ripples.RemoveAll(ripple => now - ripple.Time >= Effects.Ripple.Duration);
        trail.RemoveAll(mark => now - mark.Time >= Effects.Trail.Lifetime);
        if (pendingSample is { } pending && now >= TrailDeadline() && lastSample is { } previous)
        {
            pendingSample = null;
            if (now - pending.Time < Effects.Trail.Lifetime && pending.Time - previous.Time < Effects.Trail.Lifetime)
                EmitTrail(pending.Point, pending.Time);
        }
        if (Effects.Trail.Style == TrailStyle.Line)
            PrepareLineGeometry();
    }

    internal double NextFrameAt(double now)
    {
        double next = TrailFrameAt(now);
        if (ripples.Count > 0 || SpotlightIsFading(now))
            next = Math.Min(next, now + FrameInterval);
        if (enabled && Cursor is not null && Effects.Highlight is { Enabled: true, Opacity: > 0, IdleFade: true } hl)
        {
            double fadeStart = lastActivity + hl.IdleDelay;
            double fadeEnd = fadeStart + hl.FadeDuration;
            if (now < fadeStart) next = Math.Min(next, fadeStart);
            else if (now < fadeEnd) next = Math.Min(next, Math.Min(fadeEnd, now + FrameInterval));
        }
        return next;
    }

    internal double HighlightOpacity(double now)
    {
        if (!enabled || !Effects.Highlight.Enabled) return 0;
        var hl = Effects.Highlight;
        return hl.Opacity * (hl.IdleFade ? 1 - Progress(now - lastActivity - hl.IdleDelay, hl.FadeDuration) : 1);
    }

    internal double SpotlightOpacity(double now) => Effects.Spotlight.DimOpacity * SpotlightFraction(now);

    internal bool Affects(Rect bounds, double now)
    {
        if (Cursor is { } cursor && (SpotlightOpacity(now) > 0 ||
            (HighlightOpacity(now) > 0 && EffectRenderer.CircleBounds(cursor, Effects.Highlight.Diameter / 2)
                .IntersectsWith(bounds))))
            return true;
        foreach (var ripple in ripples)
            if (EffectRenderer.CircleBounds(ripple.Point, Effects.Ripple.Diameter / 2).IntersectsWith(bounds))
                return true;
        foreach (var mark in trail)
            if (EffectRenderer.TrailBounds(mark, Effects.Trail).IntersectsWith(bounds))
                return true;
        return false;
    }

    private double SpotlightFraction(double now)
    {
        double target = SpotlightTarget ? 1 : 0;
        return spotlightFrom + (target - spotlightFrom) * Progress(now - spotlightStart, Effects.Spotlight.FadeDuration);
    }

    private bool SpotlightTarget => enabled && Effects.Spotlight.Enabled;

    private bool SpotlightIsFading(double now) =>
        Effects.Spotlight.DimOpacity > 0 && spotlightFrom != (SpotlightTarget ? 1 : 0) &&
        now < spotlightStart + Effects.Spotlight.FadeDuration;

    private bool AddRipple(EffectPoint point, ClickButtons button, double now)
    {
        if (!Effects.Ripple.Enabled || Effects.Ripple.Opacity <= 0) return false;
        if (ripples.Count == 64) ripples.RemoveAt(0);
        ripples.Add(new Ripple(point, button, now));
        return true;
    }

    private bool RecordTrail(EffectPoint point, double now)
    {
        var settings = Effects.Trail;
        if (lastSample is { } previous && now - previous.Time < settings.Lifetime &&
            now - previous.Time + 1e-9 < TrailInterval(previous.Point, point))
        {
            if (settings.Style == TrailStyle.Line)
                pendingSample = point == previous.Point ? null : (point, now);
            return false;
        }
        pendingSample = null;
        return EmitTrail(point, now);
    }

    private bool EmitTrail(EffectPoint point, double now)
    {
        var settings = Effects.Trail;
        EffectPoint? start = lastSample is { } previous && now - previous.Time < settings.Lifetime
            ? previous.Point : null;
        lastSample = (point, now);
        if (settings.Style == TrailStyle.Line && (start is null || start == point)) return false;
        if (trail.Count == 256) trail.RemoveAt(0);
        trail.Add(new TrailMark(start, point, now));
        return true;
    }

    private void ClearTrail()
    {
        lastSample = null;
        pendingSample = null;
        trail.Clear();
    }

    private void PrepareLineGeometry()
    {
        for (int index = 0; index < trail.Count; index++)
        {
            var mark = trail[index];
            if (mark.Line is not null || mark.Start is not { } start) continue;
            var delta = mark.End.Position - start.Position;
            double length = delta.Length;
            double radius = Effects.Trail.LineWidth * mark.End.Scale / 2;
            var along = length > 0 ? delta / length : new Vector(1, 0);
            var transform = new Matrix(along.X, along.Y, -along.Y, along.X, start.Position.X, start.Position.Y);
            var capsule = new RectangleGeometry(new Rect(-radius, -radius, length + 2 * radius, 2 * radius),
                radius, radius, new MatrixTransform(transform));
            capsule.Freeze();
            for (int olderIndex = 0; olderIndex < index; olderIndex++)
            {
                var older = trail[olderIndex];
                if (older.Line is not { } line || !line.Bounds.IntersectsWith(capsule.Bounds)) continue;
                // The newer mark owns their shared pixels, with no double opacity at a join.
                var trimmed = Geometry.Combine(line, capsule, GeometryCombineMode.Exclude, null);
                trimmed.Freeze();
                trail[olderIndex] = older with { Line = trimmed };
            }
            trail[index] = mark with { Line = capsule };
        }
    }

    private double TrailDeadline() =>
        pendingSample is { } pending && lastSample is { } previous
            ? pending.Time + TrailInterval(previous.Point, pending.Point)
            : double.PositiveInfinity;

    private double TrailFrameAt(double now) =>
        Math.Min(TrailDeadline(), trail.Count == 0 ? double.PositiveInfinity : now + FrameInterval);

    private double TrailInterval(EffectPoint from, EffectPoint to)
    {
        if (Effects.Trail.Style == TrailStyle.SparkleParticles) return 1 / Effects.Trail.BirthRate;
        return (to.Position - from.Position).LengthSquared >= 64 * to.Scale * to.Scale
            ? FastLineInterval : FrameInterval;
    }

    internal static double Progress(double elapsed, double duration) =>
        duration <= 0 ? 1 : Math.Clamp(elapsed / duration, 0, 1);
}
