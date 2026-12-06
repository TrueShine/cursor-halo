using System;
using System.Windows.Interop;
using System.Windows.Threading;
using CursorHalo.Windows;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        using var input = new DesktopInput();
        var source = HwndSource.FromHwnd(input.Handle)
            ?? throw new InvalidOperationException("The raw input window is unavailable.");
        int messages = 0;
        int samples = 0;
        int buttonDownSamples = 0;

        nint CountMessage(nint window, int message, nint wParam, nint lParam, ref bool handled)
        {
            if (message == NativeMethods.WmInput) messages++;
            return 0;
        }

        source.AddHook(CountMessage);
        input.Sample += sample =>
        {
            samples++;
            if (sample.Buttons != ClickButtons.None) buttonDownSamples++;
        };

        var frame = new DispatcherFrame();
        var timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(5) };
        timer.Tick += (_, _) => { timer.Stop(); frame.Continue = false; };
        timer.Start();
        Dispatcher.PushFrame(frame);
        source.RemoveHook(CountMessage);

        Console.WriteLine($"Passive WM_INPUT observation over 5 seconds: messages={messages}, decoded samples={samples}, button-down samples={buttonDownSamples}");
        if (messages == 0) Console.WriteLine("No OS-delivered WM_INPUT arrived during the passive observation window.");
    }
}
