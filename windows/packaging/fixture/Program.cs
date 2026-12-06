internal static class Program
{
    [System.STAThread]
    private static int Main(string[] args)
    {
        if (args.Length != 1 || args[0] != "--smoke-test")
        {
            return 2;
        }

        var application = new System.Windows.Application();
        application.Startup += (_, _) => application.Shutdown(0);
        return application.Run();
    }
}
