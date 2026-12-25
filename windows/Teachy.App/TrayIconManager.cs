using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace Teachy.App;

/// <summary>
/// System tray icon, the Windows stand-in for the macOS NSStatusItem menu-bar
/// icon. Left-click toggles the Teachy panel; the context menu offers Open and
/// Quit. The icon is loaded from Assets, with a drawn triangle as a fallback.
/// </summary>
public sealed class TrayIconManager : IDisposable
{
    private readonly NotifyIcon trayNotifyIcon;
    private readonly CompanionManager companionManager;

    public TrayIconManager(CompanionManager companionManager)
    {
        this.companionManager = companionManager;

        trayNotifyIcon = new NotifyIcon
        {
            Icon = LoadTeachyAppIcon(),
            Text = "Teachy - hold Ctrl+Alt to talk",
            Visible = true,
        };

        trayNotifyIcon.MouseClick += (_, mouseEventArgs) =>
        {
            if (mouseEventArgs.Button == MouseButtons.Left)
            {
                companionManager.TogglePanel();
            }
        };

        var trayContextMenu = new ContextMenuStrip();
        trayContextMenu.Items.Add("Open Teachy", null, (_, _) => companionManager.ShowPanel());
        trayContextMenu.Items.Add(new ToolStripSeparator());
        trayContextMenu.Items.Add("Quit Teachy", null, (_, _) => companionManager.QuitApplication());
        trayNotifyIcon.ContextMenuStrip = trayContextMenu;
    }

    /// <summary>
    /// Loads the Teachy tray icon. Falls back to a drawn triangle if the asset
    /// is missing from the output folder.
    /// </summary>
    private static Icon LoadTeachyAppIcon()
    {
        string appIconPath = Path.Combine(AppContext.BaseDirectory, "Assets", "tray-icon-32.png");
        if (File.Exists(appIconPath))
        {
            using var iconBitmap = new Bitmap(appIconPath);
            return Icon.FromHandle(iconBitmap.GetHicon());
        }

        using var fallbackBitmap = new Bitmap(32, 32);
        using (Graphics iconGraphics = Graphics.FromImage(fallbackBitmap))
        {
            iconGraphics.SmoothingMode = SmoothingMode.AntiAlias;
            using var triangleBrush = new SolidBrush(Color.FromArgb(255, 10, 132, 255));
            iconGraphics.FillPolygon(triangleBrush, new[]
            {
                new PointF(16, 4),
                new PointF(28, 28),
                new PointF(4, 28),
            });
        }
        return Icon.FromHandle(fallbackBitmap.GetHicon());
    }

    public void Dispose()
    {
        trayNotifyIcon.Visible = false;
        trayNotifyIcon.Dispose();
    }
}
