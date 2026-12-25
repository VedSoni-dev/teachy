using Teachy.Engine;
using Xunit;

namespace Teachy.Engine.Tests;

public sealed class GridGeometryTests
{
    [Fact]
    public void BuildsTheSameCellIdentifierForAIndexPair()
    {
        Assert.Equal("A1", GridGeometry.CellIdentifier(0, 0));
        Assert.Equal("M7", GridGeometry.CellIdentifier(12, 6));
        Assert.Equal("X16", GridGeometry.CellIdentifier(23, 15));
    }

    [Fact]
    public void NormalizedCenterIsInsideTheCell()
    {
        (double NormalizedX, double NormalizedY)? center = GridGeometry.NormalizedCenterForCell("M7");

        Assert.NotNull(center);
        Assert.Equal((12 + 0.5) / 24, center!.Value.NormalizedX, precision: 6);
        Assert.Equal((6 + 0.5) / 16, center.Value.NormalizedY, precision: 6);
    }

    [Fact]
    public void RejectsCellsOutsideTheGrid()
    {
        Assert.Null(GridGeometry.NormalizedCenterForCell("Y1"));
        Assert.Null(GridGeometry.NormalizedCenterForCell("A0"));
        Assert.Null(GridGeometry.NormalizedCenterForCell("A17"));
        Assert.Null(GridGeometry.NormalizedCenterForCell(""));
        Assert.Null(GridGeometry.NormalizedCenterForCell("7M"));
    }
}
