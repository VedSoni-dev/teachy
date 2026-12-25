using Teachy.Engine;
using Xunit;

namespace Teachy.Engine.Tests;

public sealed class OpenRouterModelOptionsTests
{
    [Fact]
    public void DefaultsToTheLowCostVisionModel()
    {
        Assert.Equal("google/gemini-2.5-flash", OpenRouterModelOptions.DefaultModelIdentifier);
        Assert.Equal(
            OpenRouterModelOptions.DefaultModelIdentifier,
            OpenRouterModelOptions.SanitizedModelIdentifier(null));
    }

    [Fact]
    public void ReplacesAStaleStoredModelWithTheDefault()
    {
        Assert.Equal(
            OpenRouterModelOptions.DefaultModelIdentifier,
            OpenRouterModelOptions.SanitizedModelIdentifier("vendor/removed-model"));
    }

    [Fact]
    public void KeepsAKnownStoredModel()
    {
        Assert.Equal(
            "anthropic/claude-sonnet-4.6",
            OpenRouterModelOptions.SanitizedModelIdentifier("anthropic/claude-sonnet-4.6"));
    }

    [Fact]
    public void UpgradesANonVisionModelWhenAScreenshotIsAttached()
    {
        Assert.Equal(
            OpenRouterModelOptions.VisionFallbackModelIdentifier,
            OpenRouterModelOptions.ResolvedModelIdentifier("deepseek/deepseek-v4-flash", hasScreenCapture: true));
    }

    [Fact]
    public void KeepsAKnownVisionModelWhenAScreenshotIsAttached()
    {
        Assert.Equal(
            "anthropic/claude-sonnet-4.6",
            OpenRouterModelOptions.ResolvedModelIdentifier("anthropic/claude-sonnet-4.6", hasScreenCapture: true));
    }

    [Fact]
    public void KeepsANonVisionModelWhenThereIsNoScreenshot()
    {
        Assert.Equal(
            "deepseek/deepseek-v4-flash",
            OpenRouterModelOptions.ResolvedModelIdentifier("deepseek/deepseek-v4-flash", hasScreenCapture: false));
    }
}
