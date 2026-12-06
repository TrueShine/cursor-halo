using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;

namespace CursorHalo.Windows;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (args is ["--smoke-test"] or ["--diagnostics"] or ["--diagnostics", _])
            return CheckApplication(args);
        if (args.Length != 0)
            return 2;

        using var instance = new Mutex(true, @"Local\CursorHalo.Windows", out bool firstInstance);
        if (!firstInstance)
            return 0;

        try
        {
            TrayApplication.Run();
            return 0;
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Cursor Halo", MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
        finally
        {
            instance.ReleaseMutex();
        }
    }

    private static int CheckApplication(string[] args)
    {
        try
        {
            SmokeChecks.Run();
            string result = "Cursor Halo smoke test passed.";
            if (args[0] == "--diagnostics")
            {
                string version = typeof(Program).Assembly.GetName().Version?.ToString(3) ?? "unknown";
                result = $"Cursor Halo {version}{Environment.NewLine}" +
                    $"{RuntimeInformation.OSDescription} ({RuntimeInformation.ProcessArchitecture}){Environment.NewLine}" +
                    $"{RuntimeInformation.FrameworkDescription}{Environment.NewLine}{result}";
            }
            if (args.Length == 2) File.WriteAllText(args[1], result + Environment.NewLine);
            else Console.WriteLine(result);
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }
}
