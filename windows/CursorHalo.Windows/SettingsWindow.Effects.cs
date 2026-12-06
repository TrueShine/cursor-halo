using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using Forms = System.Windows.Forms;

namespace CursorHalo.Windows;

internal sealed partial class SettingsWindow
{
    private HighlightSettings Highlight => draft.Effects.Highlight;
    private RippleSettings Ripple => draft.Effects.Ripple;
    private SpotlightSettings Spotlight => draft.Effects.Spotlight;
    private TrailSettings Trail => draft.Effects.Trail;

    private void Set(HighlightSettings value) => draft = draft with { Effects = draft.Effects with { Highlight = value } };
    private void Set(RippleSettings value) => draft = draft with { Effects = draft.Effects with { Ripple = value } };
    private void Set(SpotlightSettings value) => draft = draft with { Effects = draft.Effects with { Spotlight = value } };
    private void Set(TrailSettings value) => draft = draft with { Effects = draft.Effects with { Trail = value } };

    private StackPanel HighlightPane()
    {
        var pane = Pane("Highlight");
        Toggle(pane, "Enable highlight", "HighlightEnabled", () => Highlight.Enabled, v => Set(Highlight with { Enabled = v }));
        Picker(pane, "Shape", "HighlightShape", [new(HighlightShape.FilledCircle, "Filled circle"), new(HighlightShape.Ring, "Ring")],
            () => Highlight.Shape, v => Set(Highlight with { Shape = v }));
        Range(pane, "Diameter", "HighlightDiameter", 20, 200, 1, Distance, () => Highlight.Diameter, v => Set(Highlight with { Diameter = v }));
        var ring = Range(pane, "Ring thickness", "HighlightLineWidth", 1, 20, 1, Distance,
            () => Highlight.LineWidth, v => Set(Highlight with { LineWidth = v }));
        draftChanged += () => ring.Visibility = Highlight.Shape == HighlightShape.Ring ? Visibility.Visible : Visibility.Collapsed;
        ColorField(pane, "Color", "HighlightColor", () => Highlight.Color, v => Set(Highlight with { Color = v }));
        Range(pane, "Opacity", "HighlightOpacity", 0, 1, .01, Percent, () => Highlight.Opacity, v => Set(Highlight with { Opacity = v }));

        Section(pane, "Fade when idle");
        Toggle(pane, "Fade when the cursor stops", "HighlightIdleFade", () => Highlight.IdleFade, v => Set(Highlight with { IdleFade = v }));
        var idle = Range(pane, "Idle delay", "HighlightIdleDelay", .5, 60, .1, Seconds,
            () => Highlight.IdleDelay, v => Set(Highlight with { IdleDelay = v }));
        var fade = Range(pane, "Fade duration", "HighlightFadeDuration", .05, 5, .05, Seconds,
            () => Highlight.FadeDuration, v => Set(Highlight with { FadeDuration = v }));
        draftChanged += () => idle.IsEnabled = fade.IsEnabled = Highlight.IdleFade;
        return pane;
    }

    private StackPanel RipplePane()
    {
        var pane = Pane("Click ripple");
        Toggle(pane, "Enable click ripples", "RippleEnabled", () => Ripple.Enabled, v => Set(Ripple with { Enabled = v }));
        Toggle(pane, "Reverse left and right ripple directions", "RippleReverseDirections",
            () => Ripple.ReverseDirections, v => Set(Ripple with { ReverseDirections = v }));
        var directions = Description("");
        NameControl(directions, "RippleDirections");
        pane.Children.Add(directions);
        draftChanged += () => directions.Text = Ripple.ReverseDirections
            ? "Left click contracts · Right click expands"
            : "Left click expands · Right click contracts";
        Toggle(pane, "Rainbow colors", "RippleRainbow", () => Ripple.Rainbow, v => Set(Ripple with { Rainbow = v }));
        ColorField(pane, "Left click color", "RippleLeftColor", () => Ripple.LeftColor,
            v => Set(Ripple with { LeftColor = v }), () => !Ripple.Rainbow);
        ColorField(pane, "Right click color", "RippleRightColor", () => Ripple.RightColor,
            v => Set(Ripple with { RightColor = v }), () => !Ripple.Rainbow);
        Range(pane, "Maximum diameter", "RippleDiameter", 20, 400, 1, Distance, () => Ripple.Diameter, v => Set(Ripple with { Diameter = v }));
        Range(pane, "Duration", "RippleDuration", .1, 3, .05, Seconds, () => Ripple.Duration, v => Set(Ripple with { Duration = v }));
        Range(pane, "Line thickness", "RippleLineWidth", 1, 20, 1, Distance, () => Ripple.LineWidth, v => Set(Ripple with { LineWidth = v }));
        Range(pane, "Opacity", "RippleOpacity", 0, 1, .01, Percent, () => Ripple.Opacity, v => Set(Ripple with { Opacity = v }));
        return pane;
    }

    private StackPanel SpotlightPane()
    {
        var pane = Pane("Spotlight");
        Toggle(pane, "Enable spotlight", "SpotlightEnabled", () => Spotlight.Enabled, v => Set(Spotlight with { Enabled = v }));
        Range(pane, "Clear area radius", "SpotlightRadius", 60, 600, 1, Distance, () => Spotlight.Radius, v => Set(Spotlight with { Radius = v }));
        Range(pane, "Dim opacity", "SpotlightDimOpacity", 0, .95, .01, Percent, () => Spotlight.DimOpacity, v => Set(Spotlight with { DimOpacity = v }));
        Range(pane, "Edge softness", "SpotlightEdgeSoftness", 0, 200, 1, Distance,
            () => Spotlight.EdgeSoftness, v => Set(Spotlight with { EdgeSoftness = v }));
        ColorField(pane, "Dim color", "SpotlightColor", () => Spotlight.Color, v => Set(Spotlight with { Color = v }));
        Range(pane, "Fade duration", "SpotlightFadeDuration", 0, 2, .05, Seconds,
            () => Spotlight.FadeDuration, v => Set(Spotlight with { FadeDuration = v }));
        return pane;
    }

    private StackPanel TrailPane()
    {
        var pane = Pane("Trail");
        Toggle(pane, "Enable trail", "TrailEnabled", () => Trail.Enabled, v => Set(Trail with { Enabled = v }));
        Picker(pane, "Style", "TrailStyle", [new(TrailStyle.Line, "Line"), new(TrailStyle.SparkleParticles, "Sparkle particles")],
            () => Trail.Style, v => Set(Trail with { Style = v }));
        var line = Range(pane, "Line thickness", "TrailLineWidth", 1, 40, 1, Distance,
            () => Trail.LineWidth, v => Set(Trail with { LineWidth = v }));
        var size = Range(pane, "Particle size", "TrailParticleSize", 1, 32, 1, Distance,
            () => Trail.ParticleSize, v => Set(Trail with { ParticleSize = v }));
        var rate = Range(pane, "Particle rate", "TrailBirthRate", 5, 200, 1, PerSecond,
            () => Trail.BirthRate, v => Set(Trail with { BirthRate = v }));
        draftChanged += () =>
        {
            bool particles = Trail.Style == TrailStyle.SparkleParticles;
            line.Visibility = particles ? Visibility.Collapsed : Visibility.Visible;
            size.Visibility = rate.Visibility = particles ? Visibility.Visible : Visibility.Collapsed;
        };
        Range(pane, "Fade time", "TrailLifetime", .2, 2, .05, Seconds, () => Trail.Lifetime, v => Set(Trail with { Lifetime = v }));
        Range(pane, "Starting opacity", "TrailOpacity", 0, 1, .01, Percent, () => Trail.Opacity, v => Set(Trail with { Opacity = v }));
        Picker(pane, "Color preset", "TrailColorMode",
            [
                new(TrailColorMode.Solid, "Solid"), new(TrailColorMode.Rainbow, "Rainbow"),
                new(TrailColorMode.Sunset, "Sunset"), new(TrailColorMode.Ocean, "Ocean"),
                new(TrailColorMode.Aurora, "Aurora"), new(TrailColorMode.CottonCandy, "Cotton candy")
            ],
            () => Trail.ColorMode, v => Set(Trail with { ColorMode = v }));
        ColorField(pane, "Solid color", "TrailColor", () => Trail.Color, v => Set(Trail with { Color = v }),
            () => Trail.ColorMode == TrailColorMode.Solid);
        return pane;
    }

    private DockPanel EffectPane(PreviewKind effect, StackPanel pane)
    {
        var preview = new EffectPreview(effect);
        previews.Add(preview);
        var panel = new DockPanel();
        DockPanel.SetDock(preview, Dock.Top);
        panel.Children.Add(preview);
        panel.Children.Add(Scroll(pane));
        return panel;
    }

    private static StackPanel Pane(string title)
    {
        var pane = new StackPanel { Margin = new Thickness(16, 10, 16, 16) };
        var heading = Text(title);
        heading.FontSize = 19;
        heading.FontWeight = FontWeights.SemiBold;
        heading.Margin = new Thickness(0, 0, 0, 8);
        AutomationProperties.SetHeadingLevel(heading, AutomationHeadingLevel.Level1);
        pane.Children.Add(heading);
        return pane;
    }

    private static void Section(Panel pane, string title)
    {
        var heading = Text(title);
        heading.FontWeight = FontWeights.SemiBold;
        heading.Margin = new Thickness(0, 10, 0, 8);
        AutomationProperties.SetHeadingLevel(heading, AutomationHeadingLevel.Level2);
        pane.Children.Add(heading);
    }

    private static ScrollViewer Scroll(UIElement content) => new()
    {
        Content = content,
        VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
        HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
        Focusable = false
    };

    private static TextBlock Text(string value, bool wrap = false) => new()
    {
        Text = value,
        TextWrapping = wrap ? TextWrapping.Wrap : TextWrapping.NoWrap,
        VerticalAlignment = VerticalAlignment.Center
    };

    private static TextBlock Description(string value)
    {
        var text = Text(value, wrap: true);
        text.Margin = new Thickness(0, 4, 0, 8);
        return text;
    }

    private static Button ActionButton(string label, Action action, string? id = null)
    {
        var button = new Button { Content = label, MinHeight = 30, Padding = new Thickness(12, 2, 12, 2) };
        if (id is not null)
            NameControl(button, id);
        button.Click += (_, _) => action();
        return button;
    }

    private static void NameControl(DependencyObject element, string id, string? name = null)
    {
        AutomationProperties.SetAutomationId(element, id);
        if (name is not null)
            AutomationProperties.SetName(element, name);
    }

    private static Grid AddField(Panel pane, string label, UIElement field, UIElement? target = null)
    {
        var row = new Grid { Margin = new Thickness(0, 0, 0, 8) };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(176) });
        row.ColumnDefinitions.Add(new ColumnDefinition());
        row.Children.Add(new Label
        {
            Content = Text(label, wrap: true),
            Target = target ?? field,
            Padding = new Thickness(0, 0, 12, 0),
            VerticalAlignment = VerticalAlignment.Center
        });
        Grid.SetColumn(field, 1);
        row.Children.Add(field);
        pane.Children.Add(row);
        return row;
    }

    private void Toggle(Panel pane, string label, string id, Func<bool> read, Action<bool> write)
    {
        var check = new CheckBox
        {
            Content = label,
            MinHeight = 28,
            VerticalContentAlignment = VerticalAlignment.Center,
            Margin = new Thickness(0, 0, 0, 4)
        };
        NameControl(check, id);
        check.Checked += (_, _) => Edit(true);
        check.Unchecked += (_, _) => Edit(false);
        refreshInputs.Add(() => check.IsChecked = read());
        pane.Children.Add(check);

        void Edit(bool value)
        {
            if (refreshing)
                return;
            write(value);
            UpdateDraft();
        }
    }

    private sealed record Choice<T>(T Value, string Label);

    private static ComboBox ChoiceBox<T>(IReadOnlyList<Choice<T>> choices) => new()
    {
        ItemsSource = choices,
        DisplayMemberPath = nameof(Choice<T>.Label),
        MinHeight = 28,
        VerticalContentAlignment = VerticalAlignment.Center
    };

    private ComboBox Picker<T>(Panel pane, string label, string id, IReadOnlyList<Choice<T>> choices,
        Func<T> read, Action<T> write)
    {
        var picker = ChoiceBox(choices);
        NameControl(picker, id, label);
        AddField(pane, label, picker);
        refreshInputs.Add(() => picker.SelectedItem = ((IEnumerable<Choice<T>>)picker.ItemsSource)
            .FirstOrDefault(item => EqualityComparer<T>.Default.Equals(item.Value, read())));
        picker.SelectionChanged += (_, _) =>
        {
            if (refreshing || picker.SelectedItem is not Choice<T> option)
                return;
            write(option.Value);
            UpdateDraft();
        };
        return picker;
    }

    private static string Distance(double value) => Number(value) + " DIP";
    private static string Seconds(double value) => Number(value) + " s";
    private static string Percent(double value) => value.ToString("0.##%", CultureInfo.CurrentCulture);
    private static string PerSecond(double value) => Number(value) + " / s";
    private static string Number(double value) => value.ToString("0.##", CultureInfo.CurrentCulture);

    private Grid Range(Panel pane, string label, string id, double minimum, double maximum, double step,
        Func<double, string> format, Func<double> read, Action<double> write)
    {
        var slider = new Slider
        {
            Minimum = minimum,
            Maximum = maximum,
            SmallChange = step,
            LargeChange = step * 5,
            TickFrequency = step,
            TickPlacement = TickPlacement.None,
            IsSnapToTickEnabled = true,
            IsMoveToPointEnabled = true,
            MinHeight = 24
        };
        NameControl(slider, id, label);
        var value = Text("", wrap: true);
        value.TextAlignment = TextAlignment.Right;
        value.FontWeight = FontWeights.SemiBold;
        value.Margin = new Thickness(8, 0, 0, 0);
        NameControl(value, id + "Value");
        var endpoints = new DockPanel { LastChildFill = false };
        var low = Text(format(minimum));
        var high = Text(format(maximum));
        low.FontSize = high.FontSize = 12;
        NameControl(low, id + "Minimum");
        NameControl(high, id + "Maximum");
        DockPanel.SetDock(high, Dock.Right);
        endpoints.Children.Add(low);
        endpoints.Children.Add(high);

        var track = new StackPanel();
        track.Children.Add(slider);
        track.Children.Add(endpoints);
        var control = new Grid();
        control.ColumnDefinitions.Add(new ColumnDefinition());
        control.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(88) });
        control.Children.Add(track);
        Grid.SetColumn(value, 1);
        control.Children.Add(value);
        slider.ValueChanged += (_, args) =>
        {
            value.Text = format(args.NewValue);
            if (refreshing)
                return;
            write(args.NewValue);
            UpdateDraft();
        };
        refreshInputs.Add(() =>
        {
            slider.Value = read();
            value.Text = format(slider.Value);
        });
        return AddField(pane, label, control, slider);
    }

    private void ColorField(Panel pane, string label, string id, Func<string> read, Action<string> write,
        Func<bool>? enabled = null)
    {
        var input = new TextBox { MinHeight = 28, MaxLength = 9, VerticalContentAlignment = VerticalAlignment.Center };
        NameControl(input, id, label);
        AutomationProperties.SetHelpText(input, "Use #RRGGBB or #RRGGBBAA.");
        var swatch = new Border { Width = 20, Height = 20, BorderThickness = new Thickness(1) };
        swatch.SetResourceReference(Border.BorderBrushProperty, SystemColors.ActiveBorderBrushKey);
        var choose = ActionButton("Choose…", () =>
        {
            var color = Rgba.Parse(read());
            using var dialog = new Forms.ColorDialog
            {
                FullOpen = true,
                Color = System.Drawing.Color.FromArgb(color.Red, color.Green, color.Blue)
            };
            if (dialog.ShowDialog() == Forms.DialogResult.OK)
            {
                var selected = dialog.Color;
                input.Text = $"#{selected.R:X2}{selected.G:X2}{selected.B:X2}" +
                    (color.Alpha == 255 ? "" : $"{color.Alpha:X2}");
                input.Focus();
            }
        });
        AutomationProperties.SetName(choose, $"Choose {label.ToLowerInvariant()}");
        var field = new DockPanel();
        KeyboardNavigation.SetTabNavigation(field, KeyboardNavigationMode.Local);
        input.TabIndex = 0;
        choose.TabIndex = 1;
        var help = Text("Use #RRGGBB or #RRGGBBAA.", wrap: true);
        help.Margin = new Thickness(0, 4, 0, 0);
        DockPanel.SetDock(help, Dock.Bottom);
        field.Children.Add(help);
        DockPanel.SetDock(swatch, Dock.Left);
        swatch.Margin = new Thickness(0, 0, 8, 0);
        field.Children.Add(swatch);
        DockPanel.SetDock(choose, Dock.Right);
        choose.Margin = new Thickness(8, 0, 0, 0);
        field.Children.Add(choose);
        field.Children.Add(input);
        var row = AddField(pane, label, field, input);

        void CheckColor()
        {
            Rgba color;
            try
            {
                color = Rgba.Parse(input.Text);
            }
            catch (InvalidDataException)
            {
                invalidColors.Add(input);
                help.Visibility = Visibility.Visible;
                swatch.Background = null;
                return;
            }
            invalidColors.Remove(input);
            help.Visibility = Visibility.Collapsed;
            swatch.Background = new SolidColorBrush(Color.FromArgb(color.Alpha, color.Red, color.Green, color.Blue));
            if (!refreshing && row.IsEnabled && !string.Equals(read(), input.Text, StringComparison.OrdinalIgnoreCase))
                write(input.Text.ToUpperInvariant());
        }

        input.TextChanged += (_, _) =>
        {
            CheckColor();
            if (!refreshing && row.IsEnabled)
                UpdateDraft();
        };
        refreshInputs.Add(() =>
        {
            input.Text = read();
            CheckColor();
        });
        if (enabled is not null)
        {
            draftChanged += () =>
            {
                row.IsEnabled = enabled();
                if (!row.IsEnabled && invalidColors.Contains(input))
                    input.Text = read();
            };
        }
    }
}
