using System.Windows;
using Teachy.Platform;

namespace Teachy.App;

/// <summary>
/// Tray-only application entry point, the Windows equivalent of the macOS
/// LSUIElement menu-bar app. There is no main window: a tray icon opens the
/// panel and a transparent overlay hosts the cursor companion.
/// </summary>
public partial class TeachyApplication : System.Windows.Application
{
    private CompanionManager? companionManager;
    private TrayIconManager? trayIconManager;

    protected override void OnStartup(StartupEventArgs startupEventArgs)
    {
        base.OnStartup(startupEventArgs);

        TeachyDataPaths.EnsureDirectoriesExist();
        TeachyLog.Write("App: starting.");

        companionManager = new CompanionManager();
        companionManager.Start();

        trayIconManager = new TrayIconManager(companionManager);
    }

    protected override void OnExit(ExitEventArgs exitEventArgs)
    {
        trayIconManager?.Dispose();
        companionManager?.Dispose();
        TeachyLog.Write("App: exited.");
        base.OnExit(exitEventArgs);
    }
}
