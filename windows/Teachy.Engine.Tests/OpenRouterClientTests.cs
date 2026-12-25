using Teachy.Engine;
using Xunit;

namespace Teachy.Engine.Tests;

public sealed class OpenRouterClientTests
{
    [Fact]
    public void ReadsDeltaTextFromAStreamChunk()
    {
        (string? deltaText, string? errorText) = OpenRouterClient.ReadStreamChunk(
            "{\"choices\":[{\"delta\":{\"content\":\"Hello\"}}]}");

        Assert.Equal("Hello", deltaText);
        Assert.Null(errorText);
    }

    [Fact]
    public void ReadsAnErrorInsideAStreamChunk()
    {
        (string? deltaText, string? errorText) = OpenRouterClient.ReadStreamChunk(
            "{\"error\":{\"message\":\"Insufficient credits\",\"code\":402}}");

        Assert.Null(deltaText);
        Assert.Equal("Insufficient credits", errorText);
    }

    [Fact]
    public void IgnoresMalformedChunks()
    {
        (string? deltaText, string? errorText) = OpenRouterClient.ReadStreamChunk("not json");

        Assert.Null(deltaText);
        Assert.Null(errorText);
    }
}
