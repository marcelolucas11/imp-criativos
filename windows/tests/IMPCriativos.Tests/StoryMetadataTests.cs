using System.Text;
using IMPCriativos.Core.Story;
using Xunit;

namespace IMPCriativos.Tests;

/// <summary>
/// 1.0.0-beta.29: cópia dos metadados do original (chave "Limpar hash e metadados" desligada), lendo e escrevendo os bytes.
/// Porte de Tests/IMPCriativosLogicTests/StoryMetadataTests.swift (os mesmos casos).
/// </summary>
public class StoryMetadataTests
{
    private static byte[] B(string s) => Encoding.ASCII.GetBytes(s);
    private static byte[] Cat(params byte[][] parts) => StoryMetadata.Concat(parts);

    private static byte[] Segment(byte marker, byte[] payload)
    {
        var n = payload.Length + 2;
        return Cat(new byte[] { 0xFF, marker, (byte)(n >> 8), (byte)(n & 0xFF) }, payload);
    }

    private static byte[] Chunk(string type, byte[] data)
    {
        var n = data.Length;
        var td = Cat(B(type), data);
        var c = StoryMetadata.Crc32(td);
        return Cat(new[] { (byte)(n >> 24), (byte)(n >> 16), (byte)(n >> 8), (byte)n }, td,
            new[] { (byte)(c >> 24), (byte)(c >> 16), (byte)(c >> 8), (byte)c });
    }

    /// <summary>TIFF mínimo com uma entrada de orientação (valor 6) no IFD0.</summary>
    private static byte[] Tiff(bool little) => little
        ? new byte[] { 0x49, 0x49, 0x2A, 0x00, 0x08, 0x00, 0x00, 0x00, 0x01, 0x00, 0x12, 0x01, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 }
        : new byte[] { 0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, 0x00, 0x01, 0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, 0x00, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };

    private static readonly byte[] Soi = { 0xFF, 0xD8 };
    private static readonly byte[] Eoi = { 0xFF, 0xD9 };
    private static byte[] App0 => Segment(0xE0, Cat(B("JFIF"), new byte[] { 0, 1, 1, 0, 0, 1, 0, 1, 0, 0 }));
    private static byte[] Body => Cat(Segment(0xDB, new byte[] { 0, 1, 2 }), new byte[] { 0xFF, 0xDA, 0x00, 0x02, 9, 9 }, Eoi);

    [Fact]
    public void OrientationBecomesNormalInBothByteOrders()
    {
        Assert.Equal(new byte[] { 1, 0 }, StoryMetadata.ResetOrientation(Tiff(true))[18..20]);
        Assert.Equal(new byte[] { 0, 1 }, StoryMetadata.ResetOrientation(Tiff(false))[18..20]);
        Assert.Equal(new byte[] { 1, 2, 3 }, StoryMetadata.ResetOrientation(new byte[] { 1, 2, 3 }));
    }

    [Fact]
    public void JpegToJpegCopiesExifXmpIptcAndComments()
    {
        var xmp = B("<x:xmpmeta/>");
        var iptc = Cat(B("Photoshop 3.0"), new byte[] { 0, 1, 2 });
        var original = Cat(Soi, App0, Segment(0xE1, Cat(StoryMetadata.ExifHeader, Tiff(true))),
            Segment(0xE1, Cat(StoryMetadata.XmpHeader, xmp)), Segment(0xED, iptc),
            Segment(0xFE, B("ola")), Segment(0xE2, B("ICC_PROFILE")), Body);
        var bag = StoryMetadata.Read(original);
        Assert.Equal(new byte[] { 1, 0 }, bag.Exif![18..20]);
        Assert.Equal(xmp, bag.Xmp);
        Assert.Equal(iptc, bag.Iptc);
        Assert.Single(bag.Comments);
        Assert.Equal(B("ola"), bag.Comments[0]);

        var output = Cat(Soi, App0, Segment(0xE2, Cat(B("ICC_PROFILE"), new byte[] { 7 })), Body);
        var expected = Cat(Soi, App0, Segment(0xE1, Cat(StoryMetadata.ExifHeader, StoryMetadata.ResetOrientation(Tiff(true)))),
            Segment(0xE1, Cat(StoryMetadata.XmpHeader, xmp)), Segment(0xED, iptc), Segment(0xFE, B("ola")),
            Segment(0xE2, Cat(B("ICC_PROFILE"), new byte[] { 7 })), Body);
        Assert.Equal(expected, StoryMetadata.Carry(original, output));
    }

    [Fact]
    public void PngToPngAndAcrossFormats()
    {
        var sig = StoryMetadata.PngSignature;
        var ihdr = Chunk("IHDR", Enumerable.Repeat((byte)1, 13).ToArray());
        var idat = Chunk("IDAT", new byte[] { 9, 9, 9 });
        var iend = Chunk("IEND", Array.Empty<byte>());
        var xmp = B("<x:xmpmeta/>");
        var text = Cat(B("Author"), new byte[] { 0 }, B("Fulano"));
        var original = Cat(sig, ihdr, Chunk("eXIf", Tiff(false)), Chunk("tEXt", text),
            Chunk("iTXt", Cat(StoryMetadata.XmpKeyword, new byte[] { 0, 0, 0, 0, 0 }, xmp)), idat, iend);
        var bag = StoryMetadata.Read(original);
        Assert.Equal(StoryMetadata.ResetOrientation(Tiff(false)), bag.Exif);
        Assert.Equal(xmp, bag.Xmp);
        Assert.Single(bag.PngText);
        Assert.Equal(Cat(B("tEXt"), text), bag.PngText[0]);

        var output = Cat(sig, ihdr, Chunk("sRGB", new byte[] { 0 }), idat, iend);
        Assert.Equal(Cat(sig, ihdr, Chunk("sRGB", new byte[] { 0 }), Chunk("eXIf", StoryMetadata.ResetOrientation(Tiff(false))),
                Chunk("iTXt", Cat(StoryMetadata.XmpKeyword, new byte[] { 0, 0, 0, 0, 0 }, xmp)), Chunk("tEXt", text), idat, iend),
            StoryMetadata.Carry(original, output));

        // PNG → JPEG: EXIF e XMP passam; o texto do PNG não
        Assert.Equal(Cat(Soi, Segment(0xE1, Cat(StoryMetadata.ExifHeader, StoryMetadata.ResetOrientation(Tiff(false)))),
                Segment(0xE1, Cat(StoryMetadata.XmpHeader, xmp)), Body),
            StoryMetadata.Carry(original, Cat(Soi, Body)));

        // JPEG → PNG: comentário vira tEXt "Comment"; IPTC não passa
        var fromJpeg = Cat(Soi, Segment(0xFE, B("oi")), Segment(0xED, new byte[] { 1, 2 }), Body);
        Assert.Equal(Cat(sig, ihdr, Chunk("sRGB", new byte[] { 0 }), Chunk("tEXt", Cat(B("Comment"), new byte[] { 0 }, B("oi"))), idat, iend),
            StoryMetadata.Carry(fromJpeg, output));
    }

    [Fact]
    public void NothingToCarryKeepsTheOutput()
    {
        var output = Cat(Soi, App0, Body);
        Assert.Equal(output, StoryMetadata.Carry(Cat(Soi, App0, Body), output));
        Assert.Equal(output, StoryMetadata.Carry(new byte[] { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }, output));
    }

    [Fact]
    public void Crc32MatchesThePngStandard() => Assert.Equal(0xAE426082u, StoryMetadata.Crc32(B("IEND")));
}
