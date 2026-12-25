using Teachy.Engine;
using Xunit;

namespace Teachy.Engine.Tests;

public sealed class PointTagParserTests
{
    [Fact]
    public void ParsesAGridCellTagAndRemovesItFromSpokenText()
    {
        ParsedModelReply reply = PointTagParser.Parse("Click the blue button. [POINT:M7:the Save button]");

        Assert.Equal("Click the blue button.", reply.SpokenText);
        Assert.NotNull(reply.PointTag);
        Assert.Equal("M7", reply.PointTag!.GridCellIdentifier);
        Assert.Equal("the Save button", reply.PointTag.Label);
        Assert.Null(reply.PointTag.AutomationElementId);
        Assert.Null(reply.PointTag.PixelCoordinate);
    }

    [Fact]
    public void ParsesARawPixelTag()
    {
        ParsedModelReply reply = PointTagParser.Parse("It is at the top left. [POINT:120,44:the File menu]");

        Assert.Equal("It is at the top left.", reply.SpokenText);
        Assert.NotNull(reply.PointTag);
        Assert.Equal((120, 44), reply.PointTag!.PixelCoordinate);
        Assert.Equal("the File menu", reply.PointTag.Label);
    }

    [Fact]
    public void PrefersAnAutomationElementOverAGridOrPixelTag()
    {
        ParsedModelReply reply = PointTagParser.Parse(
            "The Sign in button is there. [POINT:M7:M7] [POINT:ax:12:the Sign in button] [POINT:10,10:px]");

        Assert.Equal("The Sign in button is there.", reply.SpokenText);
        Assert.NotNull(reply.PointTag);
        Assert.Equal(12, reply.PointTag!.AutomationElementId);
        Assert.Equal("the Sign in button", reply.PointTag.Label);
    }

    [Fact]
    public void ParsesTheNoneTagWithoutLeavingItInSpokenText()
    {
        ParsedModelReply reply = PointTagParser.Parse("I can answer that from the text. [POINT:none]");

        Assert.Equal("I can answer that from the text.", reply.SpokenText);
        Assert.Null(reply.PointTag);
    }

    [Fact]
    public void StripsMalformedPointTagsBeforeSpeaking()
    {
        ParsedModelReply reply = PointTagParser.Parse("Here is the answer. [POINT:cell:oops:bad]");

        Assert.Equal("Here is the answer.", reply.SpokenText);
        Assert.Null(reply.PointTag);
    }

    [Fact]
    public void AcceptsTheOptionalCellPrefixAndScreenSuffix()
    {
        ParsedModelReply reply = PointTagParser.Parse("Right there. [POINT:cell:M7:the Save button:screen2]");

        Assert.Equal("Right there.", reply.SpokenText);
        Assert.NotNull(reply.PointTag);
        Assert.Equal("M7", reply.PointTag!.GridCellIdentifier);
        Assert.Equal("the Save button", reply.PointTag.Label);
    }
}
