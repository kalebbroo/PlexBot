using PlexBot.Core.Services.LavaLink;
using Xunit;

namespace PlexBot.Tests;

public class YouTubePlaybackFailureTests
{
    [Fact]
    public void ReportsEachClientWithoutRawErrorData()
    {
        string message = "All clients failed.\nClient [ANDROID_VR] failed: Sign in to confirm your age" +
            "\nClient [WEB] failed: Not success status code: 403 https://example.org/?signature=secret&login=1";
        Assert.Equal("YouTube: ANDROID_VR: age restriction; WEB: HTTP 403",
            YouTubePlaybackFailure.Describe(message, null));
    }

    [Fact]
    public void NoticeIncludesCauseWithoutStreamUrl()
    {
        string input = YouTubePlaybackFailure.NoticeInput("All clients failed", "Confirm your age https://example.org/?signature=secret");
        Assert.Equal("All clients failed\nConfirm your age ", input);
    }

    [Theory]
    [InlineData("Unknown error (Player.java:403)", "unclassified failure (check Lavalink logs)")]
    [InlineData("This video requires login", "sign-in required")]
    [InlineData("ScriptExtractionException", "signature extraction failed")]
    [InlineData("Must find sig function from script: base.js", "signature extraction failed")]
    [InlineData("Sign in to confirm you’re not a bot", "bot check")]
    [InlineData("Video unavailable", "video unavailable")]
    [InlineData("HTTP 429", "HTTP 429")]
    [InlineData("unknown error with secret", "unclassified failure (check Lavalink logs)")]
    public void ClassifiesCause(string cause, string expected) =>
        Assert.Equal($"YouTube: {expected}", YouTubePlaybackFailure.Describe(null, cause));
}
