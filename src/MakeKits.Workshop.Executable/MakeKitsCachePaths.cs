using System;
using System.IO;

namespace MakeKits.Workshop.Executable;

/// <summary>
/// MakeKits plugin cache paths: extract into %LOCALAPPDATA%\MakeKits\Caches.
/// Hosts prefer LOCALAPPDATA when present, otherwise fall back to %TEMP%\MakeKits\Caches.
/// </summary>
public static class MakeKitsCachePaths
{
    private const string MakeKitsFolderName = "MakeKits";
    private const string CachesFolderName = "Caches";

    /// <summary>
    /// Cache root used for writes: %LOCALAPPDATA%\MakeKits\Caches.
    /// </summary>
    public static string CachesRoot =>
        Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            MakeKitsFolderName,
            CachesFolderName);

    /// <summary>
    /// Package cache directory for a workshop: %LOCALAPPDATA%\MakeKits\Caches\&lt;workshopId&gt;.
    /// </summary>
    public static string GetPackageDirectory(string workshopId)
    {
        return Path.Combine(CachesRoot, workshopId);
    }
}
