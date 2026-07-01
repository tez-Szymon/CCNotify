using System.Runtime.Versioning;

namespace CCNotify.Windows;

[SupportedOSPlatform("windows")]
internal static class Program
{
    [STAThread]
    private static async Task<int> Main(string[] args)
    {
        if (args.Contains("--hook")) return await HookCommand.RunAsync(args.Contains("--from-wsl"));

        var installer = new HookInstaller();
        var wslInstaller = new WslHookInstaller();
        if (args.Contains("--install-hook"))
        {
            try { installer.Install(Environment.ProcessPath!); return 0; }
            catch (Exception error) { MessageBox.Show(error.Message, "CCNotify", MessageBoxButtons.OK, MessageBoxIcon.Error); return 1; }
        }
        if (args.Contains("--uninstall-hook"))
        {
            try { installer.Uninstall(); return 0; }
            catch (Exception error) { MessageBox.Show(error.Message, "CCNotify", MessageBoxButtons.OK, MessageBoxIcon.Error); return 1; }
        }
        if (args.Contains("--install-wsl-hooks"))
        {
            var result = await wslInstaller.InstallAsync(Environment.ProcessPath!);
            return result.IsSuccess ? 0 : 1;
        }
        if (args.Contains("--uninstall-wsl-hooks"))
        {
            var result = await wslInstaller.UninstallAsync();
            return result.IsSuccess ? 0 : 1;
        }

        using var singleInstance = new Mutex(true, "Local\\CCNotify-Desktop-8A7D2F5C", out var ownsMutex);
        if (!ownsMutex) return 0;

        ApplicationConfiguration.Initialize();
        Application.Run(new TrayApplicationContext());
        return 0;
    }
}
