using IMPCriativos.Core.Pipeline;
using Xunit;

namespace IMPCriativos.Tests;

/// <summary>Imagens arrastadas ou anexadas em Novo lote e Limpar logo (1.0.0-beta.31). Porte de ImageIntakeTests.swift.</summary>
public sealed class ImageIntakeTests : IDisposable
{
    private readonly string _tmp = Path.Combine(Path.GetTempPath(), "intake-" + Guid.NewGuid().ToString("N"));

    public ImageIntakeTests()
    {
        Directory.CreateDirectory(Path.Combine(_tmp, "Campanha"));
        Directory.CreateDirectory(Path.Combine(_tmp, "vazia"));
        foreach (var f in new[] { "Campanha/a2.jpg", "Campanha/a10.png", "Campanha/leia.txt", "solta.webp", "nota.pdf" })
            File.WriteAllBytes(Path.Combine(_tmp, f), new byte[] { 1 });
    }

    public void Dispose() { try { Directory.Delete(_tmp, true); } catch { } }

    private string P(string s) => Path.Combine(_tmp, s);
    private static string[] Names(ImageIntake.Result r) => r.Files.Select(f => Path.GetFileName(f)!).ToArray();

    [Fact]
    public void FolderBringsOnlyItsImagesAndSuggestsTheName()
    {
        var r = ImageIntake.Add(new[] { P("Campanha") }, Array.Empty<string>());
        Assert.Equal(new[] { "a2.jpg", "a10.png" }, Names(r));
        Assert.Equal("Campanha", r.FolderName);
        Assert.Null(r.Notice);
    }

    [Fact]
    public void FilesAreAddedInOrderWithoutRepeatingOrLosingTheCurrentOnes()
    {
        var first = ImageIntake.Add(new[] { P("solta.webp") }, Array.Empty<string>());
        var r = ImageIntake.Add(new[] { P(Path.Combine("Campanha", "a2.jpg")), P("solta.webp"), P("nota.pdf") }, first.Files);
        Assert.Equal(new[] { "solta.webp", "a2.jpg" }, Names(r));
        Assert.Null(r.FolderName);
        Assert.Equal("1 já estavam na lista. 1 arquivo(s) ignorado(s): o app aceita JPG, PNG, WebP e HEIC.", r.Notice);
    }

    [Fact]
    public void EmptyFolderWarnsAndDoesNotNameTheBatch()
    {
        var r = ImageIntake.Add(new[] { P("vazia") }, Array.Empty<string>());
        Assert.Empty(r.Files);
        Assert.Null(r.FolderName);
        Assert.Equal("1 pasta(s) sem imagens.", r.Notice);
    }
}
