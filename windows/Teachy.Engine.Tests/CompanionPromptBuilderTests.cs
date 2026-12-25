using Teachy.Engine;
using Xunit;

namespace Teachy.Engine.Tests;

public sealed class CompanionPromptBuilderTests
{
    [Fact]
    public void IncludesTheScreenshotDimensionsAndGridContract()
    {
        string prompt = CompanionPromptBuilder.BuildSystemPrompt(1920, 1080);

        Assert.Contains("1920x1080", prompt);
        Assert.Contains("columns A-X (24), rows 1-16", prompt);
        Assert.Contains("[POINT:ax:ID:short label]", prompt);
        Assert.Contains("[POINT:M7:short label]", prompt);
        Assert.Contains("[POINT:842,310:short label]", prompt);
        Assert.DoesNotContain("INTERACTIVE ELEMENTS on the active window", prompt);
        Assert.DoesNotContain("USER MOUSE OUTLINE", prompt);
    }

    [Fact]
    public void IncludesTheElementListWhenAvailable()
    {
        string prompt = CompanionPromptBuilder.BuildSystemPrompt(
            1440, 900, "[1] Button: \"Save\" at (100,100)");

        Assert.Contains("INTERACTIVE ELEMENTS", prompt);
        Assert.Contains("[1] Button: \"Save\" at (100,100)", prompt);
    }

    [Fact]
    public void IncludesTheMouseOutlineSectionWhenTheUserCircledSomething()
    {
        string prompt = CompanionPromptBuilder.BuildSystemPrompt(
            1920, 1080, automationElementList: null, circledGridCells: "M6, M7, N7");

        Assert.Contains("USER MOUSE OUTLINE", prompt);
        Assert.Contains("M6, M7, N7", prompt);
    }
}
