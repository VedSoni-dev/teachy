namespace Teachy.Platform;

/// <summary>
/// Append-only diagnostic log at %USERPROFILE%\.teachy\windows-log.txt.
/// Voice and capture failures are otherwise invisible in a tray app with no
/// console, so this is the first place to look when something does not work.
/// </summary>
public static class TeachyLog
{
    private static readonly object logWriteLock = new();

    public static string LogFilePath => Path.Combine(TeachyDataPaths.TeachyHomeDirectory, "windows-log.txt");

    public static void Write(string message)
    {
        try
        {
            lock (logWriteLock)
            {
                TeachyDataPaths.EnsureDirectoriesExist();
                File.AppendAllText(LogFilePath, $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} {message}{Environment.NewLine}");
            }
        }
        catch (Exception)
        {
            // Logging must never take down the app.
        }
    }
}
