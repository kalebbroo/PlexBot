using System.Text.RegularExpressions;

namespace PlexBot.Core.Services.LavaLink;

internal static class YouTubePlaybackFailure
{
    // The plugin includes stack traces and potentially signed stream URLs. Emit only known labels.
    public static string NoticeInput(string? message, string? cause) =>
        Regex.Replace($"{message}\n{cause}", @"https?://\S+", "", RegexOptions.IgnoreCase);

    public static string Describe(string? message, string? cause)
    {
        string error = NoticeInput(message, cause);
        var clients = Regex.Matches(error, @"Client \[([A-Z0-9_]{1,40})\] failed:");
        if (clients.Count == 0)
            return $"YouTube: {Classify(error)}";

        List<string> failures = [];
        for (int index = 0; index < clients.Count; index++)
        {
            Match client = clients[index];
            int end = index + 1 < clients.Count ? clients[index + 1].Index : error.Length;
            failures.Add($"{client.Groups[1].Value}: {Classify(error[client.Index..end])}");
        }
        return $"YouTube: {string.Join("; ", failures.Distinct())}";
    }

    private static string Classify(string error)
    {
        string text = error.ToLowerInvariant();
        if (text.Contains("age-restricted") || text.Contains("confirm your age") || text.Contains("age restricted"))
            return "age restriction";
        if (text.Contains("not a bot")) return "bot check";
        if (text.Contains("sign in") || text.Contains("login") || text.Contains("log in"))
            return "sign-in required";
        Match status = Regex.Match(text, @"\b(?:http(?:/\d(?:\.\d)?)?|status(?: code)?|response code)[:= ]+(403|429)\b");
        if (status.Success) return $"HTTP {status.Groups[1].Value}";
        if (text.Contains("cipher") || text.Contains("signature") || text.Contains("scriptextraction") ||
            text.Contains("sig function"))
            return "signature extraction failed";

        if (text.Contains("unavailable") || text.Contains("private video") || text.Contains("removed"))
            return "video unavailable";
        return "unclassified failure (check Lavalink logs)";
    }
}
