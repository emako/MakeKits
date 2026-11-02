using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using System.Net;
using System.Net.Http;
using System.Reflection;

namespace MakeKits.Cli.Helper;

internal static class NuGetUpdateNotifier
{
    private const string PackageId = "MakeKits.Tools";
    private const string VersionIndexUrl = "https://api.nuget.org/v3-flatcontainer/makekits.tools/index.json";

    private static readonly TimeSpan CacheTtl = TimeSpan.FromHours(24);
    private static readonly TimeSpan FailureTtl = TimeSpan.FromHours(1);
    private static readonly TimeSpan RequestTimeout = TimeSpan.FromSeconds(12);

    private static Task<Version?>? _pending;

    public static void Begin()
    {
        if (IsDisabled())
        {
            return;
        }

        _pending = Task.Run(ResolveLatest);
    }

    public static void Notify()
    {
        if (_pending == null)
        {
            return;
        }

        try
        {
            if (!_pending.Wait(RequestTimeout + TimeSpan.FromSeconds(1)))
            {
                return;
            }

            Version? latest = _pending.Result;
            Version? current = Assembly.GetExecutingAssembly().GetName().Version;
            if (latest == null || current == null)
            {
                return;
            }

            Version normalizedCurrent = Normalize(current);
            if (latest <= normalizedCurrent)
            {
                return;
            }

            WriteNotice(normalizedCurrent, latest);
        }
        catch
        {
            // An update check must not change the command result.
        }
    }

    private static Version? ResolveLatest()
    {
        if (TryReadCache(out Version? cached, out bool fresh) && fresh)
        {
            return cached;
        }

        try
        {
            Version? latest = QueryLatest();
            if (latest != null)
            {
                TryWriteCache(latest, true);
                return latest;
            }
        }
        catch
        {
            // Ignore feed failures and fall back to a stale cache when present.
        }

        TryWriteCache(cached, false);
        return cached;
    }

    private static Version? QueryLatest()
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        ServicePointManager.Expect100Continue = false;

        using HttpClient client = new()
        {
            Timeout = RequestTimeout,
        };
        client.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", "MakeKits");

        string json = client.GetStringAsync(VersionIndexUrl).GetAwaiter().GetResult();
        if (JObject.Parse(json)["versions"] is not JArray versions)
        {
            return null;
        }

        Version? latest = null;
        foreach (JToken token in versions)
        {
            if (TryParseStable(token.ToString(), out Version parsed) && (latest == null || parsed > latest))
            {
                latest = parsed;
            }
        }

        return latest;
    }

    private static void WriteNotice(Version current, Version latest)
    {
        bool color = !Console.IsOutputRedirected;
        if (color)
        {
            Console.ForegroundColor = ConsoleColor.Yellow;
        }

        try
        {
            Console.WriteLine();
            Console.WriteLine($"[notice] A new release of makekits is available: {Format(current)} -> {Format(latest)}");
            Console.WriteLine($"[notice] To update, run: nuget install {PackageId} -Source \"https://api.nuget.org/v3/index.json\" -Force -NoHttpCache");
        }
        finally
        {
            if (color)
            {
                Console.ResetColor();
            }
        }
    }

    private static bool TryReadCache(out Version? latest, out bool fresh)
    {
        latest = null;
        fresh = false;

        try
        {
            string? path = CachePath();
            if (path == null || !File.Exists(path))
            {
                return false;
            }

            CacheEntry? entry = JsonConvert.DeserializeObject<CacheEntry>(File.ReadAllText(path));
            if (entry == null)
            {
                return false;
            }

            if (TryParseStable(entry.Latest, out Version parsed))
            {
                latest = parsed;
            }

            long age = DateTimeOffset.UtcNow.ToUnixTimeSeconds() - entry.CheckedAt;
            TimeSpan ttl = entry.Ok ? CacheTtl : FailureTtl;
            fresh = age >= 0 && age < (long)ttl.TotalSeconds;
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static void TryWriteCache(Version? latest, bool ok)
    {
        try
        {
            string? path = CachePath();
            if (path == null)
            {
                return;
            }

            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            CacheEntry entry = new()
            {
                CheckedAt = DateTimeOffset.UtcNow.ToUnixTimeSeconds(),
                Latest = latest == null ? null : Format(latest),
                Ok = ok,
            };
            File.WriteAllText(path, JsonConvert.SerializeObject(entry));
        }
        catch
        {
            // Ignore cache write failures.
        }
    }

    private static string? CachePath()
    {
        string root = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        if (string.IsNullOrWhiteSpace(root))
        {
            return null;
        }

        return Path.Combine(root, "MakeKits", "update-check.json");
    }

    private static bool TryParseStable(string? text, out Version version)
    {
        version = null!;
        if (text == null)
        {
            return false;
        }

        string candidate = text.Trim();
        if (candidate.Length == 0 || candidate.IndexOf('-') >= 0 || candidate.IndexOf('+') >= 0)
        {
            return false;
        }

        if (!Version.TryParse(candidate, out Version? parsed) || parsed == null)
        {
            return false;
        }

        version = Normalize(parsed);
        return true;
    }

    private static Version Normalize(Version version)
    {
        return new Version(
            Math.Max(version.Major, 0),
            Math.Max(version.Minor, 0),
            version.Build < 0 ? 0 : version.Build,
            version.Revision < 0 ? 0 : version.Revision);
    }

    private static string Format(Version version)
    {
        Version normalized = Normalize(version);
        return normalized.Revision == 0 ? normalized.ToString(3) : normalized.ToString(4);
    }

    private static bool IsDisabled()
    {
        string? value = Environment.GetEnvironmentVariable("MAKEKITS_DISABLE_UPDATE_CHECK");
        if (string.IsNullOrWhiteSpace(value))
        {
            return false;
        }

        return value.Equals("1", StringComparison.OrdinalIgnoreCase)
            || value.Equals("true", StringComparison.OrdinalIgnoreCase)
            || value.Equals("yes", StringComparison.OrdinalIgnoreCase);
    }

    private sealed class CacheEntry
    {
        public long CheckedAt { get; set; }

        public string? Latest { get; set; }

        public bool Ok { get; set; }
    }
}
