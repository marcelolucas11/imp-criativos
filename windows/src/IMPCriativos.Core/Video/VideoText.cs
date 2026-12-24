using System.Globalization;
using System.Reflection;
using System.Text;
using System.Text.Json.Serialization;
using IMPCriativos.Core.Story;
using SkiaSharp;

namespace IMPCriativos.Core.Video;

// 1.0.0-beta.33: textos do Editor de vídeo. As opções e as contas são as mesmas de VideoText.swift (Mac); só o desenho das letras
// usa o que cada sistema oferece (SkiaSharp aqui, CoreText lá), com as mesmas fontes.

public enum VideoFont { Impact, Tall, Modern, Fun, Hand, Script }

/// <summary>Os três textos que cabem na tela.</summary>
public enum VideoTextSlot { Title, Call, Cta }

/// <summary>1.0.0-beta.35: como o texto entra na tela. Depois da entrada ele fica parado.</summary>
public enum VideoTextEntry { None, Slide, Bounce }

/// <summary>Um texto da tela: as variações escritas e o estilo, que vale para todas elas.</summary>
public sealed class VideoTextLayer
{
    public bool Enabled { get; set; }
    /// <summary>Uma versão do vídeo por texto.</summary>
    public List<string> Texts { get; set; } = new() { "" };
    public VideoFont Font { get; set; } = VideoFont.Modern;
    /// <summary>Tamanho das letras, em % do lado menor do vídeo.</summary>
    public double Size { get; set; } = 7;
    public bool Uppercase { get; set; }
    public RGBColor Color { get; set; } = new(1, 1, 1);
    public bool Gradient { get; set; }
    public RGBColor Color2 { get; set; } = new(1, 0.8, 0.1);
    /// <summary>Textura dentro das letras.</summary>
    public VideoLevel TextureLevel { get; set; } = VideoLevel.Off;
    public VideoTextTexture Texture { get; set; } = VideoTextTexture.Metal;
    public double TextureAmount { get; set; } = 50;
    /// <summary>Espaço a mais entre as letras, em % do tamanho.</summary>
    public double Spacing { get; set; }
    /// <summary>Grossura do contorno, em % do tamanho.</summary>
    public double Stroke { get; set; }
    public RGBColor StrokeColor { get; set; } = RGBColor.Black;
    public bool Shadow { get; set; } = true;
    public bool Box { get; set; }
    public RGBColor BoxColor { get; set; } = RGBColor.Black;
    /// <summary>Inclinação em graus (positivo sobe para a direita).</summary>
    public double Angle { get; set; }
    /// <summary>0 = no alto da área, 100 = embaixo.</summary>
    public double Position { get; set; } = 50;
    /// <summary>Segundo do vídeo principal em que o texto entra.</summary>
    public double Start { get; set; }
    /// <summary>Quanto tempo fica na tela; 0 = até o fim.</summary>
    public double Seconds { get; set; }
    public bool Fade { get; set; }
    public VideoTextEntry Entry { get; set; } = VideoTextEntry.None;

    public const int MaxTexts = 5;
    public static readonly (double Lo, double Hi) SizeRange = (3, 25);
    public static readonly (double Lo, double Hi) SpacingRange = (-5, 30);
    public static readonly (double Lo, double Hi) StrokeRange = (0, 15);
    public static readonly (double Lo, double Hi) AngleRange = (-15, 15);
    public static readonly (double Lo, double Hi) PositionRange = (0, 100);
    public static readonly (double Lo, double Hi) TimeRange = (0, 30);

    /// <summary>Estilo de fábrica de cada texto.</summary>
    public static VideoTextLayer Standard(VideoTextSlot slot) => slot switch
    {
        VideoTextSlot.Title => new() { Font = VideoFont.Impact, Size = 13, Uppercase = true, Stroke = 6, Position = 0 },
        VideoTextSlot.Call => new() { Box = true },
        _ => new() { Size = 8, Uppercase = true, Box = true, BoxColor = new(0.9, 0.1, 0.1), Position = 100 },
    };

    /// <summary>Os textos escritos de verdade (sem os campos vazios).</summary>
    [JsonIgnore] public List<string> Written => (Texts ?? new()).Take(MaxTexts).Select(t => (t ?? "").Trim()).Where(t => t.Length > 0).ToList();

    public VideoTextLayer Copy() => (VideoTextLayer)MemberwiseClone();
}

/// <summary>Um texto já desenhado (PNG transparente, no tamanho da saída), pronto para o FFmpeg.</summary>
public sealed record VideoTextPicture
{
    public string Path { get; init; } = "";
    public (int W, int H) Size { get; init; }
    public VideoTextLayer Layer { get; init; } = new();
    public VideoTextSlot Slot { get; init; }
}

public static class VideoText
{
    /// <summary>Faixa da tela em que os textos podem ficar.</summary>
    public static (double Top, double Height, double Width) Area((int W, int H) frame, bool safe)
    {
        double w = frame.W, h = frame.H;
        return safe && VideoPlan.HasSafeArea(frame) ? (h * 0.14, h * 0.51, w * 0.88) : (h * 0.04, h * 0.92, w * 0.92);
    }

    /// <summary>Quebra o texto em linhas que cabem em <paramref name="width"/>. As quebras da pessoa são mantidas; palavra maior que a linha fica sozinha.</summary>
    public static List<string> Wrap(string text, double width, Func<string, double> measure)
    {
        var lines = new List<string>();
        foreach (var paragraph in text.Replace("\r\n", "\n").Split('\n'))
        {
            var line = "";
            foreach (var word in paragraph.Split(' ', StringSplitOptions.RemoveEmptyEntries))
            {
                var longer = line.Length == 0 ? word : line + " " + word;
                if (line.Length == 0 || measure(longer) <= width) line = longer;
                else
                {
                    lines.Add(line);
                    line = word;
                }
            }
            lines.Add(line);
        }
        while (lines.Count > 0 && lines[^1].Length == 0) lines.RemoveAt(lines.Count - 1);
        while (lines.Count > 0 && lines[0].Length == 0) lines.RemoveAt(0);
        return lines;
    }

    /// <summary>Medidas do bloco de texto depois de caber na tela. A altura das maiúsculas é 0,7 de <c>Size</c>.</summary>
    public sealed record Layout(List<string> Lines, double Size, double Width, double Height, double PadX, double PadY);

    /// <summary>Diminui a letra até o bloco caber na área (na largura, na altura e com a inclinação). <paramref name="measure"/> devolve a largura de uma linha num tamanho.</summary>
    public static Layout Fit(string text, VideoTextLayer l, (int W, int H) frame, bool safe, Func<string, double, double> measure)
    {
        var room = Area(frame, safe);
        var a = Math.Abs(l.Angle) * Math.PI / 180;
        var size = Math.Min(frame.W, frame.H) * l.Size / 100;
        var result = new Layout(new(), 0, 0, 0, 0, 0);
        for (var i = 0; i < 60; i++)
        {
            var edge = size * l.Stroke / 100;
            double padX = l.Box ? size * 0.42 : edge, padY = l.Box ? size * 0.36 : edge;
            var now = size;
            var lines = Wrap(text, room.Width - padX * 2, s => measure(s, now));
            var widest = lines.Count == 0 ? 0 : lines.Max(s => measure(s, now));
            var w = widest + padX * 2;
            var h = size * (0.7 + l.Font.Pitch() * Math.Max(lines.Count - 1, 0)) + padY * 2;
            result = new Layout(lines, size, w, h, padX, padY);
            if (w * Math.Cos(a) + h * Math.Sin(a) <= room.Width + 0.5 && w * Math.Sin(a) + h * Math.Cos(a) <= room.Height * 0.9) break;
            size *= 0.94;
        }
        return result;
    }

    // MARK: - Desenho (SkiaSharp)

    private static readonly Dictionary<VideoFont, SKTypeface> Loaded = new();

    /// <summary>As fontes vão dentro da própria biblioteca (Resources/Fonts do repositório).</summary>
    internal static SKTypeface? Load(VideoFont font)
    {
        lock (Loaded)
        {
            if (Loaded.TryGetValue(font, out var hit)) return hit;
            using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream($"Fonts.{font.File()}.ttf");
            if (stream == null) return null;
            using var data = SKData.Create(stream);
            if (SKTypeface.FromData(data) is not SKTypeface made) return null;
            return Loaded[font] = made;
        }
    }

    private static readonly Dictionary<VideoTextTexture, SKImage> Skins = new();

    private static SKImage? Load(VideoTextTexture texture)
    {
        lock (Skins)
        {
            if (Skins.TryGetValue(texture, out var hit)) return hit;
            if (VideoTextures.Bytes(texture.File()) is not byte[] bytes || SKImage.FromEncodedData(bytes) is not SKImage made) return null;
            return Skins[texture] = made;
        }
    }

    /// <summary>Uma letra (ou emoji) já com a largura dela.</summary>
    private readonly record struct Piece(string Text, SKTypeface? Other, double Width);

    /// <summary>Separa o texto em letras. O que a fonte não tem (emojis) é desenhado com uma fonte do Windows que tenha.</summary>
    private static List<Piece> Pieces(string text, SKTypeface face, SKFont font, double emojiSize)
    {
        var list = new List<Piece>();
        foreach (var rune in text.EnumerateRunes())
        {
            // seletor de variação e união de emojis não têm desenho próprio
            if (rune.Value is 0xFE0F or 0xFE0E or 0x200D) continue;
            var s = rune.ToString();
            if (face.ContainsGlyph(rune.Value)) { list.Add(new Piece(s, null, font.MeasureText(s))); continue; }
            var other = SKFontManager.Default.MatchCharacter(rune.Value);
            if (other == null) continue;
            using var f = new SKFont(other, (float)emojiSize);
            list.Add(new Piece(s, other, f.MeasureText(s)));
        }
        return list;
    }

    private static SKFont Font(SKTypeface face, VideoTextLayer l, double size) => new(face, (float)(size * 0.7 / l.Font.Cap())) { Subpixel = true, Hinting = SKFontHinting.None };

    private static double Measure(string text, VideoTextLayer l, SKTypeface face, double size)
    {
        using var font = Font(face, l, size);
        var pieces = Pieces(text, face, font, size);
        // o espaço depois da última letra não conta
        return pieces.Count == 0 ? 0 : Math.Max(0, pieces.Sum(p => p.Width) + size * l.Spacing / 100 * (pieces.Count - 1));
    }

    private static SKColor Rgb(RGBColor c, byte alpha = 255)
    {
        static byte B(double v) => (byte)Math.Clamp(Math.Round(v * 255, MidpointRounding.AwayFromZero), 0, 255);
        return new SKColor(B(c.R), B(c.G), B(c.B), alpha);
    }

    /// <summary>Desenha o texto num quadro de <paramref name="frame"/> e devolve só a parte pintada, com fundo transparente. Null se não houver nada para desenhar.</summary>
    public static SKBitmap? Draw(string text, VideoTextLayer l, (int W, int H) frame, bool safe)
    {
        var face = Load(l.Font) ?? throw new VideoFailure($"Não encontrei a fonte {l.Font.Label()} no app. Instale o IMP Criativos de novo.");
        var clean = (l.Uppercase ? text.ToUpper(CultureInfo.GetCultureInfo("pt-BR")) : text).Normalize(NormalizationForm.FormC);
        var m = Fit(clean, l, frame, safe, (s, size) => Measure(s, l, face, size));
        if (m.Lines.Count == 0 || m.Size <= 0) return null;

        // folga para acentos, pernas das letras, sombra e inclinação
        var slack = m.Size * 1.2;
        var side = (int)Math.Ceiling(Math.Max(m.Width, 1) + m.Height + slack * 2);
        var w = Math.Min(side + side % 2, frame.W * 2);
        var h = Math.Min((int)Math.Ceiling(m.Height + m.Width * Math.Sin(Math.Abs(l.Angle) * Math.PI / 180) + slack * 2), frame.H * 2);
        using var full = new SKBitmap(new SKImageInfo(w, h, SKColorType.Rgba8888, SKAlphaType.Premul, SKColorSpace.CreateSrgb()));
        using (var canvas = new SKCanvas(full))
        {
            canvas.Clear(SKColors.Transparent);
            // a sombra vale para o conjunto: as das partes não se somam
            using var layer = new SKPaint();
            using var shadow = l.Shadow ? SKImageFilter.CreateDropShadow(0, (float)(m.Size * 0.05), (float)(m.Size * 0.07), (float)(m.Size * 0.07), new SKColor(0, 0, 0, 153)) : null;
            layer.ImageFilter = shadow;
            canvas.SaveLayer(layer);
            canvas.Translate(w / 2f, h / 2f);
            canvas.RotateDegrees((float)-l.Angle);
            if (l.Box)
            {
                var r = (float)Math.Min(m.Size * 0.3, m.Height / 2);
                using var paint = new SKPaint { Color = Rgb(l.BoxColor), IsAntialias = true };
                canvas.DrawRoundRect(new SKRect((float)(-m.Width / 2), (float)(-m.Height / 2), (float)(m.Width / 2), (float)(m.Height / 2)), r, r, paint);
            }

            using var font = Font(face, l, m.Size);
            var gap = m.Size * l.Spacing / 100;
            var rows = new List<(SKPath Path, List<(Piece Piece, double X)> Emoji, double Base)>();
            for (var i = 0; i < m.Lines.Count; i++)
            {
                var pieces = Pieces(m.Lines[i], face, font, m.Size);
                var x = -Measure(m.Lines[i], l, face, m.Size) / 2;
                var baseline = -m.Height / 2 + m.PadY + m.Size * 0.7 + m.Size * l.Font.Pitch() * i;
                var path = new SKPath();
                var emoji = new List<(Piece, double)>();
                foreach (var p in pieces)
                {
                    if (p.Other != null) emoji.Add((p, x));
                    else
                    {
                        using var shape = font.GetTextPath(p.Text, new SKPoint((float)x, (float)baseline));
                        if (shape != null) path.AddPath(shape);
                    }
                    x += p.Width + gap;
                }
                rows.Add((path, emoji, baseline));
            }
            var depth = l.TextureLevel.Amount(l.TextureAmount) / 100;
            var skin = depth > 0 ? Load(l.Texture) : null;
            if (l.Stroke > 0)
            {
                using var paint = new SKPaint
                {
                    Color = Rgb(l.StrokeColor), IsAntialias = true, Style = SKPaintStyle.Stroke, StrokeJoin = SKStrokeJoin.Round, StrokeWidth = (float)(m.Size * l.Stroke / 100 * 2),
                };
                foreach (var row in rows) canvas.DrawPath(row.Path, paint);
            }
            foreach (var row in rows)
            {
                using var paint = new SKPaint { Color = Rgb(l.Color), IsAntialias = true };
                using var shade = l.Gradient
                    ? SKShader.CreateLinearGradient(new SKPoint(0, (float)(row.Base - m.Size * 0.7)), new SKPoint(0, (float)row.Base), new[] { Rgb(l.Color), Rgb(l.Color2) }, null, SKShaderTileMode.Clamp)
                    : null;
                paint.Shader = shade;
                canvas.DrawPath(row.Path, paint);
                if (skin != null)
                {
                    // a imagem tem a altura da linha, com folga para acentos e pernas, e se repete na horizontal
                    double high = m.Size * 1.2, wide = high * skin.Width / skin.Height;
                    using var ink = new SKPaint { Color = new SKColor(255, 255, 255, (byte)Math.Round((0.25 + 0.75 * depth) * 255)), IsAntialias = true };
                    canvas.Save();
                    canvas.ClipPath(row.Path, SKClipOperation.Intersect, true);
                    var top = row.Base - m.Size * 0.95;
                    for (var x = -m.Width / 2 - m.Size * 0.2; x < m.Width / 2 + m.Size * 0.2; x += wide)
                        canvas.DrawImage(skin, new SKRect((float)x, (float)top, (float)(x + wide), (float)(top + high)), new SKSamplingOptions(SKFilterMode.Linear, SKMipmapMode.Linear), ink);
                    canvas.Restore();
                }
                foreach (var (piece, x) in row.Emoji)
                {
                    using var other = new SKFont(piece.Other, (float)m.Size);
                    using var ink = new SKPaint { Color = Rgb(l.Color), IsAntialias = true };
                    canvas.DrawText(piece.Text, (float)x, (float)row.Base, SKTextAlign.Left, other, ink);
                }
                row.Path.Dispose();
            }
            canvas.Restore();
        }
        if (Painted(full.GetPixelSpan(), w, h) is not { } box) return null;
        var cut = new SKBitmap(new SKImageInfo(box.W, box.H, SKColorType.Rgba8888, SKAlphaType.Premul, SKColorSpace.CreateSrgb()));
        using (var canvas = new SKCanvas(cut))
        {
            canvas.Clear(SKColors.Transparent);
            canvas.DrawBitmap(full, -box.X, -box.Y);
        }
        return cut;
    }

    /// <summary>Menor retângulo com algo pintado (4 bytes por pixel, opacidade no último).</summary>
    internal static (int X, int Y, int W, int H)? Painted(ReadOnlySpan<byte> p, int w, int h)
    {
        int left = w, right = -1, top = h, bottom = -1;
        for (var y = 0; y < h; y++)
            for (var x = 0; x < w; x++)
            {
                if (p[(y * w + x) * 4 + 3] <= 2) continue;
                if (x < left) left = x;
                if (x > right) right = x;
                if (y < top) top = y;
                bottom = y;
            }
        if (right < 0) return null;
        // número par de pixels: o vídeo não precisa redimensionar o texto
        int cw = right - left + 1, ch = bottom - top + 1;
        return (left, top, Math.Min(cw + cw % 2, w - left), Math.Min(ch + ch % 2, h - top));
    }
}
