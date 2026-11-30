using System.Text;

namespace IMPCriativos.Core.Story;

/// <summary>
/// 1.0.0-beta.29: Otimizador em Lote — chave "Limpar hash e metadados" desligada.
///
/// O motor sempre redesenha a imagem num buffer novo, então a saída nasce sem metadados. Com a chave desligada,
/// esta classe copia os metadados do arquivo original para a saída, lendo e escrevendo os bytes direto
/// (os mesmos passos do Mac, StoryMetadata.swift):
///
/// - JPEG de entrada: EXIF (APP1 "Exif"), XMP (APP1 do Adobe), IPTC (APP13) e comentários (COM).
/// - PNG de entrada: EXIF (eXIf), XMP (iTXt "XML:com.adobe.xmp") e os outros textos (tEXt, zTXt, iTXt).
/// - Saída JPEG: EXIF, XMP, IPTC e comentários (os textos de um PNG não entram).
/// - Saída PNG: EXIF, XMP, comentários (como tEXt "Comment") e os textos de um PNG (o IPTC não entra).
///
/// A orientação do EXIF vira 1 (normal): a leitura já girou os pixels, e manter o valor antigo giraria a imagem de novo.
/// O perfil de cor não é copiado: os pixels novos são sRGB e a saída já leva o perfil sRGB.
/// </summary>
public static class StoryMetadata
{
    public sealed class Bag
    {
        /// <summary>TIFF do EXIF (sem o cabeçalho "Exif\0\0").</summary>
        public byte[]? Exif { get; set; }
        /// <summary>Pacote XMP (texto XML).</summary>
        public byte[]? Xmp { get; set; }
        /// <summary>Conteúdo do APP13 (Photoshop 3.0 / IPTC).</summary>
        public byte[]? Iptc { get; set; }
        /// <summary>Comentários (COM do JPEG).</summary>
        public List<byte[]> Comments { get; } = new();
        /// <summary>Blocos de texto de um PNG (tipo de 4 letras + dados), menos o XMP.</summary>
        public List<byte[]> PngText { get; } = new();

        public bool IsEmpty => Exif == null && Xmp == null && Iptc == null && Comments.Count == 0 && PngText.Count == 0;
    }

    public static readonly byte[] ExifHeader = { (byte)'E', (byte)'x', (byte)'i', (byte)'f', 0, 0 };
    public static readonly byte[] XmpHeader = Encoding.ASCII.GetBytes("http://ns.adobe.com/xap/1.0/\0");
    public static readonly byte[] XmpKeyword = Encoding.ASCII.GetBytes("XML:com.adobe.xmp");
    public static readonly byte[] PngSignature = { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
    /// <summary>Tamanho máximo do conteúdo de um segmento JPEG (o campo de tamanho tem 16 bits e conta os próprios 2 bytes).</summary>
    public const int MaxSegmentPayload = 65_533;

    /// <summary>
    /// Copia os metadados de <paramref name="original"/> para <paramref name="output"/> (JPEG ou PNG já gravado pelo motor).
    /// Sem metadados no original, ou com um formato que não seja JPEG nem PNG, devolve <paramref name="output"/> como estava.
    /// </summary>
    public static byte[] Carry(byte[] original, byte[] output)
    {
        var bag = Read(original);
        if (bag.IsEmpty) return output;
        if (IsJpeg(output)) return WriteJpeg(output, bag);
        if (IsPng(output)) return WritePng(output, bag);
        return output;
    }

    public static bool IsJpeg(byte[] b) => b.Length > 4 && b[0] == 0xFF && b[1] == 0xD8;
    public static bool IsPng(byte[] b) => b.Length > 8 && b.AsSpan(0, 8).SequenceEqual(PngSignature);

    public static Bag Read(byte[] b) => IsJpeg(b) ? ReadJpeg(b) : IsPng(b) ? ReadPng(b) : new Bag();

    // MARK: - Leitura

    public static Bag ReadJpeg(byte[] b)
    {
        var bag = new Bag();
        var i = 2;
        while (i + 4 <= b.Length && b[i] == 0xFF)
        {
            var marker = b[i + 1];
            if (marker == 0xFF) { i += 1; continue; }
            if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) { i += 2; continue; }
            if (marker == 0xDA || marker == 0xD9) break;
            var len = (b[i + 2] << 8) | b[i + 3];
            if (len < 2 || i + 2 + len > b.Length) break;
            var payload = b[(i + 4)..(i + 2 + len)];
            switch (marker)
            {
                case 0xE1:
                    if (bag.Exif == null && StartsWith(payload, ExifHeader)) bag.Exif = payload[ExifHeader.Length..];
                    else if (bag.Xmp == null && StartsWith(payload, XmpHeader)) bag.Xmp = payload[XmpHeader.Length..];
                    break;
                case 0xED:
                    bag.Iptc ??= payload;
                    break;
                case 0xFE:
                    bag.Comments.Add(payload);
                    break;
            }
            i += 2 + len;
        }
        if (bag.Exif != null) bag.Exif = ResetOrientation(bag.Exif);
        return bag;
    }

    public static Bag ReadPng(byte[] b)
    {
        var bag = new Bag();
        var i = 8;
        while (i + 12 <= b.Length)
        {
            var len = Be32(b, i);
            var end = i + 12 + len;
            if (len < 0 || end > b.Length) break;
            var type = Encoding.ASCII.GetString(b, i + 4, 4);
            var data = b[(i + 8)..(i + 8 + len)];
            if (type == "IEND") break;
            switch (type)
            {
                case "eXIf":
                    bag.Exif ??= data;
                    break;
                case "iTXt":
                    var x = bag.Xmp == null ? XmpFromITxt(data) : null;
                    if (x != null) bag.Xmp = x;
                    else bag.PngText.Add(b[(i + 4)..(i + 8 + len)]);
                    break;
                case "tEXt":
                case "zTXt":
                    bag.PngText.Add(b[(i + 4)..(i + 8 + len)]);
                    break;
            }
            i = end;
        }
        if (bag.Exif != null) bag.Exif = ResetOrientation(bag.Exif);
        return bag;
    }

    /// <summary>Texto XMP de um bloco iTXt "XML:com.adobe.xmp" sem compressão (null se for outro bloco ou estiver comprimido).</summary>
    public static byte[]? XmpFromITxt(byte[] d)
    {
        var k = Array.IndexOf(d, (byte)0);
        if (k < 0 || !d.AsSpan(0, k).SequenceEqual(XmpKeyword) || k + 2 >= d.Length || d[k + 1] != 0) return null;
        var j = k + 3;
        // idioma e palavra-chave traduzida, cada um terminado em zero
        for (var n = 0; n < 2; n++)
        {
            if (j > d.Length) return null;
            var z = Array.IndexOf(d, (byte)0, j);
            if (z < 0) return null;
            j = z + 1;
        }
        return d[j..];
    }

    /// <summary>Põe a orientação do EXIF (tag 0x0112 do IFD0) em 1. Qualquer coisa fora do esperado devolve o TIFF como estava.</summary>
    public static byte[] ResetOrientation(byte[] tiff)
    {
        var t = (byte[])tiff.Clone();
        if (t.Length < 8) return t;
        bool little;
        if (t[0] == 0x49 && t[1] == 0x49) little = true;
        else if (t[0] == 0x4D && t[1] == 0x4D) little = false;
        else return t;
        int U16(int o) => little ? t[o] | (t[o + 1] << 8) : (t[o] << 8) | t[o + 1];
        long U32(int o) => little
            ? t[o] | ((long)t[o + 1] << 8) | ((long)t[o + 2] << 16) | ((long)t[o + 3] << 24)
            : ((long)t[o] << 24) | ((long)t[o + 1] << 16) | ((long)t[o + 2] << 8) | t[o + 3];
        var ifd = U32(4);
        if (ifd < 8 || ifd + 2 > t.Length) return t;
        var at = (int)ifd;
        var n = U16(at);
        for (var k = 0; k < n; k++)
        {
            var e = at + 2 + k * 12;
            if (e + 12 > t.Length) break;
            if (U16(e) == 0x0112 && U16(e + 2) == 3)
            {
                t[e + 8] = (byte)(little ? 1 : 0);
                t[e + 9] = (byte)(little ? 0 : 1);
            }
        }
        return t;
    }

    // MARK: - Escrita

    /// <summary>Segmentos novos logo depois do SOI (e do APP0 JFIF, se houver), na ordem EXIF, XMP, IPTC, comentários.</summary>
    public static byte[] WriteJpeg(byte[] jpeg, Bag bag)
    {
        var segments = new List<byte>();
        void Add(byte marker, byte[] payload)
        {
            if (payload.Length > MaxSegmentPayload) return;
            var len = payload.Length + 2;
            segments.AddRange(new byte[] { 0xFF, marker, (byte)(len >> 8), (byte)(len & 0xFF) });
            segments.AddRange(payload);
        }
        if (bag.Exif != null) Add(0xE1, Concat(ExifHeader, bag.Exif));
        if (bag.Xmp != null) Add(0xE1, Concat(XmpHeader, bag.Xmp));
        if (bag.Iptc != null) Add(0xED, bag.Iptc);
        foreach (var c in bag.Comments) Add(0xFE, c);
        if (segments.Count == 0) return jpeg;
        var at = 2;
        if (jpeg.Length > 6 && jpeg[2] == 0xFF && jpeg[3] == 0xE0)
        {
            var len = (jpeg[4] << 8) | jpeg[5];
            if (4 + len <= jpeg.Length) at = 4 + len;
        }
        return Concat(jpeg[..at], segments.ToArray(), jpeg[at..]);
    }

    /// <summary>Blocos novos logo antes do primeiro IDAT, na ordem eXIf, XMP, comentários, textos do PNG original.</summary>
    public static byte[] WritePng(byte[] png, Bag bag)
    {
        var chunks = new List<byte>();
        void Add(byte[] typeAndData)
        {
            var len = typeAndData.Length - 4;
            chunks.AddRange(new[] { (byte)((len >> 24) & 0xFF), (byte)((len >> 16) & 0xFF), (byte)((len >> 8) & 0xFF), (byte)(len & 0xFF) });
            chunks.AddRange(typeAndData);
            var c = Crc32(typeAndData);
            chunks.AddRange(new[] { (byte)((c >> 24) & 0xFF), (byte)((c >> 16) & 0xFF), (byte)((c >> 8) & 0xFF), (byte)(c & 0xFF) });
        }
        if (bag.Exif != null) Add(Concat(Encoding.ASCII.GetBytes("eXIf"), bag.Exif));
        if (bag.Xmp != null) Add(Concat(Encoding.ASCII.GetBytes("iTXt"), XmpKeyword, new byte[] { 0, 0, 0, 0, 0 }, bag.Xmp));
        foreach (var c in bag.Comments)
            Add(Concat(Encoding.ASCII.GetBytes("tEXt"), Encoding.ASCII.GetBytes("Comment"), new byte[] { 0 }, c.Where(x => x != 0).ToArray()));
        foreach (var t in bag.PngText) Add(t);
        if (chunks.Count == 0 || !IsPng(png)) return png;
        var i = 8;
        while (i + 12 <= png.Length)
        {
            var len = Be32(png, i);
            var type = Encoding.ASCII.GetString(png, i + 4, 4);
            if (type == "IDAT" || type == "IEND") return Concat(png[..i], chunks.ToArray(), png[i..]);
            if (len < 0 || i + 12 + len > png.Length) break;
            i += 12 + len;
        }
        return png;
    }

    // MARK: - Utilidades

    public static bool StartsWith(byte[] b, byte[] prefix) => b.Length >= prefix.Length && b.AsSpan(0, prefix.Length).SequenceEqual(prefix);

    public static int Be32(byte[] b, int i) => (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];

    public static byte[] Concat(params byte[][] parts)
    {
        var o = new byte[parts.Sum(p => p.Length)];
        var at = 0;
        foreach (var p in parts) { Buffer.BlockCopy(p, 0, o, at, p.Length); at += p.Length; }
        return o;
    }

    private static readonly uint[] CrcTable = Enumerable.Range(0, 256).Select(n =>
    {
        var c = (uint)n;
        for (var k = 0; k < 8; k++) c = (c & 1) == 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        return c;
    }).ToArray();

    /// <summary>CRC-32 do PNG (sobre o tipo e os dados do bloco).</summary>
    public static uint Crc32(byte[] bytes)
    {
        var c = 0xFFFFFFFFu;
        foreach (var b in bytes) c = CrcTable[(c ^ b) & 0xFF] ^ (c >> 8);
        return c ^ 0xFFFFFFFFu;
    }
}
