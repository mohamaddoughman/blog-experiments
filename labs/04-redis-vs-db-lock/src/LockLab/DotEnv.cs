namespace LockLab;

/// <summary>
/// Reads the repo's .env (KEY=VALUE lines) into environment variables, so `dotnet run` picks up
/// ConnectionStrings__Sql without extra setup. Variables already set in the environment win.
/// </summary>
public static class DotEnv
{
    public static void Load()
    {
        var directory = new DirectoryInfo(Directory.GetCurrentDirectory());
        while (directory is not null && !File.Exists(Path.Combine(directory.FullName, ".env")))
        {
            directory = directory.Parent;
        }

        if (directory is null)
        {
            return;
        }

        foreach (var line in File.ReadAllLines(Path.Combine(directory.FullName, ".env")))
        {
            var trimmed = line.Trim();
            var separator = trimmed.IndexOf('=', StringComparison.Ordinal);
            if (trimmed.Length == 0 || trimmed.StartsWith('#') || separator <= 0)
            {
                continue;
            }

            var key = trimmed[..separator].Trim();
            if (Environment.GetEnvironmentVariable(key) is null)
            {
                Environment.SetEnvironmentVariable(key, trimmed[(separator + 1)..].Trim());
            }
        }
    }
}
