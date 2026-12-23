using System.Text.Json;
using IMPCriativos.Core.Story;
using IMPCriativos.Core.Util;
using SkiaSharp;
using Xunit;
using Xunit.Abstractions;

namespace IMPCriativos.Tests;

/// <summary>
/// Texturas, linhas e bordas: sorteio e opções (puros), efeitos nos pixels (CPU) e o motor (aberração e bloom).
/// Porte de Tests/IMPCriativosLogicTests/StoryTextureTests.swift. As duas folhas de amostra com texto de verdade
/// (níveis e direções das linhas) só existem no Mac, porque dependem do CoreText; o resto é o mesmo.
/// </summary>
[Collection("Preferencias")]
public sealed class StoryTextureTests : IDisposable
{
    private readonly ITestOutputHelper _out;
    private readonly string _tmp;
    private static readonly string? Samples = Environment.GetEnvironmentVariable("IMP_STORY_SAMPLES");

    public StoryTextureTests(ITestOutputHelper output)
    {
        _out = output;
        _tmp = Path.Combine(Path.GetTempPath(), "texture-tests-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(_tmp);
    }

    public void Dispose()
    {
        try { Directory.Delete(_tmp, true); } catch { }
    }

    // MARK: - Ajudantes

    private static byte[] Buffer(int w, int h, byte value = 128) => Enumerable.Repeat(value, w * h * 4).ToArray();

    private static void SetPixel(byte[] px, int x, int y, int width, byte v)
    {
        var o = (y * width + x) * 4;
        px[o] = v; px[o + 1] = v; px[o + 2] = v;
    }

    private static int Gray(byte[] px, int x, int y, int width) => px[(y * width + x) * 4 + 1];

    /// <summary>Opções com as linhas ligadas (Tom, direção aleatória) e o nível de texturas ainda em Desligado.</summary>
    private static StoryOptions TextureOptions => new() { Fit = StoryFit.Cover, LinesEnabled = true };

    private static StoryParams LinesParams(StoryLineDirection direction, StoryLineBlend blend = StoryLineBlend.HardLight) => new()
    {
        LineOpacity = 0.85, LineSpacing = 8, LineThickness = 4, LineDirection = direction, LineBlend = blend, LinePhase = 3, LinePhase2 = 5,
    };

    private static void Near(double expected, double actual, double accuracy, string? msg = null) =>
        Assert.True(Math.Abs(expected - actual) <= accuracy, $"{msg} esperado {expected} ± {accuracy}, veio {actual}");

    private static StoryOptions Decode(string json) => JsonSerializer.Deserialize<StoryOptions>(json, Json.Compact)!;

    private static StoryOptions RoundTrip(StoryOptions o) => Decode(JsonSerializer.Serialize(o, Json.Compact));

    // MARK: - Opções e sorteio

    [Fact]
    public void TexturesAreOffByDefaultAndDoNotChangeOlderValues()
    {
        var off = TextureOptions;
        off.LinesEnabled = false;
        var on = TextureOptions;
        on.TexturePreset = StoryTexturePreset.Intense;
        Assert.Equal(StoryTexturePreset.Off, off.TexturePreset);
        Assert.False(off.Texture.IsActive);
        foreach (var seed in new ulong[] { 1, 2, 3, 99, 12345, 987_654_321 })
        {
            var a = StoryParams.Sample(off, seed);
            var b = StoryParams.Sample(on, seed);
            Assert.False(a.HasTexture, "desligado de fábrica");
            Assert.True(b.HasTexture);
            Assert.Equal(a.Code, b.Code);
            Assert.Equal(a.CropFraction, b.CropFraction);
            Assert.Equal(a.RotationDegrees, b.RotationDegrees);
            Assert.Equal(a.NoiseAmplitude, b.NoiseAmplitude);
            Assert.Equal(a.Quality, b.Quality);
            Assert.Equal(a.DiagonalAmplitude, b.DiagonalAmplitude);
            Assert.Equal(a.Vignette, b.Vignette);
            Assert.Equal(a.GrainOpacity, b.GrainOpacity);
            Assert.False(b.WithoutTexture.HasTexture);
        }
    }

    [Fact]
    public void PresetsActivateTheEffectsTheyPromise()
    {
        for (ulong seed = 1; seed <= 40; seed++)
        {
            var o = TextureOptions;
            o.TexturePreset = StoryTexturePreset.Subtle;
            var s = StoryParams.Sample(o, seed);
            Assert.True(s.LineOpacity > 0);
            Assert.Equal(StoryLineStyle.Tone, s.LineStyle);
            Assert.True(s.LineOpacity <= StoryTexture.ToneAmplitude(0.3) + 1e-9, "linhas leves");
            Assert.Equal(10, s.LineSpacing);
            Assert.Equal(2, s.LineThickness);
            Near(55, s.LineAngle, 3.0001);
            Near(0.15, s.LineIrregularity, 1e-9);
            Assert.True(s.JitterLevel > 0);
            Assert.True(s.JitterLevel <= 0.15 + 1e-9, "serrilhado mínimo");
            Assert.True(s.AberrationDX != 0 || s.AberrationDY != 0);
            Assert.True(Math.Max(Math.Abs(s.AberrationDX), Math.Abs(s.AberrationDY)) <= 2, "micro-aberração");
            Assert.Equal(0, s.BloomLevel);

            o.TexturePreset = StoryTexturePreset.Balanced;
            var b = StoryParams.Sample(o, seed);
            Assert.Equal(StoryLineStyle.Tone, b.LineStyle);
            Assert.True(b.LineOpacity >= StoryTexture.ToneAmplitude(0.54) - 1e-9, "60%: visível");
            Assert.True(b.LineOpacity <= StoryTexture.ToneAmplitude(0.6) + 1e-9);
            Assert.Equal(9, b.LineSpacing);
            Assert.Equal(3, b.LineThickness);
            Assert.True(b.JitterLevel >= 0.45 * 0.7 - 1e-9);
            Assert.True(b.JitterLevel <= 0.45 + 1e-9);
            Assert.Equal(0, b.BloomLevel);
            Assert.True(Math.Max(Math.Abs(b.AberrationDX), Math.Abs(b.AberrationDY)) >= 1);

            o.TexturePreset = StoryTexturePreset.Intense;
            o.LineStyle = StoryLineStyle.Ink;
            o.LineDirection = StoryLineDirection.Cross;
            var i = StoryParams.Sample(o, seed);
            Assert.Equal(StoryLineDirection.Cross, i.LineDirection);
            Assert.Equal(StoryLineStyle.Ink, i.LineStyle);
            Assert.Equal(4, i.LineThickness);
            Assert.Equal(8, i.LineSpacing);
            Assert.True(i.BloomLevel >= 0.7 * 0.7 - 1e-9);
            Assert.True(i.BloomLevel <= 0.7 + 1e-9);
            Assert.True(i.JitterLevel >= 0.8 * 0.7 - 1e-9);
            Assert.True(i.LineOpacity <= StoryTexture.LineAlpha(0.85) + 1e-9);
            Assert.True(i.LineOpacity > b.LineOpacity, "Intenso marca mais que Equilibrado");
            Assert.True(StoryTexture.LineOpacityCap < 1);
        }
    }

    [Fact]
    public void RandomLineDirectionCoversAllThreeAndFixedOnesStayFixed()
    {
        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Subtle;
        var seen = new HashSet<StoryLineDirection>();
        for (ulong seed = 1; seed <= 80; seed++) seen.Add(StoryParams.Sample(o, seed).LineDirection);
        Assert.True(seen.SetEquals(new[] { StoryLineDirection.Backslash, StoryLineDirection.Slash, StoryLineDirection.Cross }));
        o.TexturePreset = StoryTexturePreset.Custom;
        o.CustomTexture = StoryTexture.Balanced;
        foreach (var direction in new[] { StoryLineDirection.Backslash, StoryLineDirection.Slash, StoryLineDirection.Cross })
        {
            o.LineDirection = direction;
            for (ulong seed = 1; seed <= 20; seed++) Assert.Equal(direction, StoryParams.Sample(o, seed).LineDirection);
        }
    }

    [Fact]
    public void AberrationStaysBetweenOneAndSixPixels()
    {
        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Custom;
        o.CustomTexture = new StoryTexture { Aberration = true, AberrationPercent = 100 };
        var biggest = 0;
        for (ulong seed = 1; seed <= 200; seed++)
        {
            var p = StoryParams.Sample(o, seed);
            var m = Math.Max(Math.Abs(p.AberrationDX), Math.Abs(p.AberrationDY));
            Assert.True(m >= 1, "sempre desloca pelo menos 1px");
            Assert.True(m <= StoryTexture.AberrationMaxPixels);
            biggest = Math.Max(biggest, m);
        }
        Assert.True(biggest >= 5, "no nível máximo chega perto dos 6px");
        o.CustomTexture.AberrationPercent = 1;
        for (ulong seed = 1; seed <= 50; seed++)
        {
            var p = StoryParams.Sample(o, seed);
            Assert.True(Math.Max(Math.Abs(p.AberrationDX), Math.Abs(p.AberrationDY)) <= 1);
        }
    }

    [Fact]
    public void EachEffectTurnsOffByItself()
    {
        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Custom;
        o.CustomTexture = StoryTexture.Intense;
        o.LinesEnabled = false;
        var p = StoryParams.Sample(o, 5);
        Assert.Equal(0, p.LineOpacity);
        Assert.True(p.JitterLevel > 0);
        o.CustomTexture.Jitter = false;
        p = StoryParams.Sample(o, 5);
        Assert.Equal(0, p.JitterLevel);
        Assert.True(p.AberrationDX != 0 || p.AberrationDY != 0);
        o.CustomTexture.Aberration = false;
        o.CustomTexture.Bloom = false;
        p = StoryParams.Sample(o, 5);
        Assert.False(p.HasTexture);
        Assert.False(o.Texture.IsActive);
        o.CustomTexture = StoryTexture.Intense;
        o.LinesEnabled = true;
        o.CustomToneLines.OpacityPercent = 0;
        Assert.Equal(0, StoryParams.Sample(o, 5).LineOpacity);
    }

    [Fact]
    public void CustomTextureIsClampedAndThicknessStaysBelowSpacing()
    {
        var t = new StoryTexture { LineSpacing = 2, LineThickness = 1, LineOpacityPercent = 250, JitterPercent = -10, AberrationPercent = double.NaN };
        var c = t.Clamped();
        Assert.Equal(4, c.LineSpacing);
        Assert.Equal(2, c.LineThickness);
        Assert.Equal(100, c.LineOpacityPercent);
        Assert.Equal(0, c.JitterPercent);
        Assert.Equal(0, c.AberrationPercent);
        t.LineSpacing = 18;
        t.LineThickness = 8;
        Assert.Equal(8, t.Clamped().LineThickness);
        t.LineSpacing = 99;
        Assert.Equal(18, t.Clamped().LineSpacing);
        t.LineSpacing = 8;
        Assert.Equal(6, t.Clamped().LineThickness);
        Assert.Equal(10, new StoryTexture().LineSpacing);
        Assert.Equal(2, new StoryTexture().LineThickness);
        Assert.Equal(StoryLineStyle.Tone, new StoryTexture().LineStyle);
        t.LineAngle = 5;
        t.LineIrregularity = 300;
        Assert.Equal(30, t.Clamped().LineAngle);
        Assert.Equal(80, t.Clamped().LineIrregularity);
        t.LineAngle = 120;
        Assert.Equal(75, t.Clamped().LineAngle);
        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Custom;
        o.CustomToneLines = StoryLineSettings.FromTexture(t);
        var p = StoryParams.Sample(o, 3);
        Assert.True(p.LineThickness <= p.LineSpacing - 2);
        Assert.True(p.LineThickness >= 2);
    }

    [Fact]
    public void ChoosingCustomStartsFromThePresetInUse()
    {
        var o = new StoryOptions { TexturePreset = StoryTexturePreset.Intense };
        o.SelectTexturePreset(StoryTexturePreset.Custom);
        Assert.Equal(StoryTexturePreset.Custom, o.TexturePreset);
        Assert.Equal(StoryTexture.Intense, o.CustomTexture);
        o.CustomTexture.JitterPercent = 10;
        o.SelectTexturePreset(StoryTexturePreset.Subtle);
        o.SelectTexturePreset(StoryTexturePreset.Custom);
        Assert.Equal(StoryTexture.Subtle, o.CustomTexture);

        var fresh = new StoryOptions();
        fresh.SelectTexturePreset(StoryTexturePreset.Custom);
        Assert.Equal(StoryTexture.Balanced, fresh.CustomTexture);
        Assert.Equal(StoryLineSettings.Preset(StoryTexturePreset.Balanced, StoryLineStyle.Tone), fresh.CustomToneLines);
        Assert.Equal(StoryLineSettings.Preset(StoryTexturePreset.Balanced, StoryLineStyle.Ink), fresh.CustomInkLines);
        fresh.CustomTexture.BloomPercent = 55;
        fresh.SelectTexturePreset(StoryTexturePreset.Custom);
        Assert.Equal(55, fresh.CustomTexture.BloomPercent);
    }

    // MARK: - Linhas escolhidas antes do nível (beta.26)

    [Fact]
    public void LinesAreChosenBeforeTheLevelAndEachStyleHasItsOwnLevels()
    {
        Assert.False(new StoryOptions().LinesEnabled);
        var o = TextureOptions;
        foreach (var level in new[] { StoryTexturePreset.Subtle, StoryTexturePreset.Balanced, StoryTexturePreset.Intense })
        {
            o.TexturePreset = level;
            foreach (var style in StoryLabels.Styles)
            {
                o.LineStyle = style;
                o.LineDirection = StoryLineDirection.Slash;
                var t = o.Texture;
                var expected = StoryLineSettings.Preset(level, style);
                Assert.True(t.Lines);
                Assert.Equal(style, t.LineStyle);
                Assert.Equal(StoryLineDirection.Slash, t.LineDirection);
                Assert.Equal(expected.OpacityPercent, t.LineOpacityPercent);
                Assert.Equal(expected.Spacing, t.LineSpacing);
                Assert.Equal(expected.Thickness, t.LineThickness);
                Assert.Equal(StoryOptions.BaseTexture(level).JitterPercent, t.JitterPercent);
                var p = StoryParams.Sample(o, 11);
                Assert.Equal(style, p.LineStyle);
                Assert.Equal(StoryLineDirection.Slash, p.LineDirection);
            }
        }
        foreach (var style in StoryLabels.Styles)
        {
            var s = StoryLineSettings.Preset(StoryTexturePreset.Subtle, style);
            var b = StoryLineSettings.Preset(StoryTexturePreset.Balanced, style);
            var i = StoryLineSettings.Preset(StoryTexturePreset.Intense, style);
            Assert.True(s.OpacityPercent < b.OpacityPercent);
            Assert.True(b.OpacityPercent < i.OpacityPercent);
        }
        Assert.NotEqual(StoryLineSettings.Preset(StoryTexturePreset.Balanced, StoryLineStyle.Tone), StoryLineSettings.Preset(StoryTexturePreset.Balanced, StoryLineStyle.Ink));

        o.LinesEnabled = false;
        o.TexturePreset = StoryTexturePreset.Intense;
        Assert.False(o.Texture.Lines);
        Assert.Equal(0, StoryParams.Sample(o, 3).LineOpacity);
        Assert.True(StoryParams.Sample(o, 3).JitterLevel > 0);

        var fresh = new StoryOptions();
        fresh.SetLinesEnabled(true);
        Assert.Equal(StoryTexturePreset.Balanced, fresh.TexturePreset);
        fresh.TexturePreset = StoryTexturePreset.Subtle;
        fresh.SetLinesEnabled(false);
        fresh.SetLinesEnabled(true);
        Assert.Equal(StoryTexturePreset.Subtle, fresh.TexturePreset);
    }

    [Fact]
    public void CustomLinesAreKeptSeparatelyForEachStyle()
    {
        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Subtle;
        o.SelectTexturePreset(StoryTexturePreset.Custom);
        Assert.Equal(StoryLineSettings.Preset(StoryTexturePreset.Subtle, StoryLineStyle.Tone), o.CustomToneLines);
        Assert.Equal(StoryLineSettings.Preset(StoryTexturePreset.Subtle, StoryLineStyle.Ink), o.CustomInkLines);
        o.LineStyle = StoryLineStyle.Tone;
        o.CustomLines.OpacityPercent = 77;
        o.CustomLines.Angle = 65;
        o.LineStyle = StoryLineStyle.Ink;
        Assert.Equal(StoryLineSettings.Preset(StoryTexturePreset.Subtle, StoryLineStyle.Ink), o.CustomLines);
        o.CustomLines.Blend = StoryLineBlend.Overlay;
        Assert.Equal(StoryLineBlend.Overlay, o.Texture.LineBlend);
        o.LineStyle = StoryLineStyle.Tone;
        Assert.Equal(77, o.Texture.LineOpacityPercent);
        Assert.Equal(65, o.Texture.LineAngle);
        Assert.Equal(StoryLineBlend.Overlay, o.CustomInkLines.Blend);
    }

    [Fact]
    public void OptionsSavedBeforeBeta26MoveTheirLinesOut()
    {
        var c = Decode("""{"texturePreset":"custom","customTexture":{"lines":true,"lineStyle":"tone","lineDirection":"slash","lineOpacityPercent":42,"lineSpacing":11,"lineThickness":3,"lineAngle":62,"lineIrregularity":20}}""");
        Assert.True(c.LinesEnabled);
        Assert.Equal(StoryLineStyle.Tone, c.LineStyle);
        Assert.Equal(StoryLineDirection.Slash, c.LineDirection);
        Assert.Equal(42, c.CustomToneLines.OpacityPercent);
        Assert.Equal(62, c.CustomToneLines.Angle);
        Assert.Equal(11, c.Texture.LineSpacing);
        var i = Decode("""{"texturePreset":"intense"}""");
        Assert.True(i.LinesEnabled);
        Assert.Equal(StoryLineStyle.Ink, i.LineStyle);
        Assert.Equal(StoryLineDirection.Cross, i.LineDirection);
        Assert.False(Decode("""{"texturePreset":"custom","customTexture":{"lines":false}}""").LinesEnabled);
        var n = new StoryOptions { LinesEnabled = true, LineStyle = StoryLineStyle.Ink, LineDirection = StoryLineDirection.Backslash };
        n.CustomInkLines.Blend = StoryLineBlend.Overlay;
        Assert.Equal(n, RoundTrip(n));
    }

    [Fact]
    public void OldSavedOptionsStillDecodeWithTexturesOff()
    {
        var o = Decode("""{"fit":"cover","intensity":"normal","format":"png","versionsPerImage":3}""");
        Assert.Equal(StoryTexturePreset.Off, o.TexturePreset);
        Assert.Equal(StoryIntensity.Normal, o.Intensity);
        Assert.Equal(3, o.Versions);
        Assert.Equal(StoryTexture.Balanced, o.CustomTexture);

        var n = new StoryOptions { TexturePreset = StoryTexturePreset.Custom, CustomTexture = StoryTexture.Intense };
        n.CustomTexture.LineDirection = StoryLineDirection.Slash;
        n.CustomTexture.LineBlend = StoryLineBlend.Overlay;
        Assert.Equal(n, RoundTrip(n));

        var p = Decode("""{"texturePreset":"balanced","customTexture":{"lines":true,"lineSpacing":9}}""");
        Assert.Equal(StoryTexturePreset.Balanced, p.TexturePreset);
        Assert.Equal(9, p.CustomTexture.LineSpacing);
        Assert.Equal(StoryLineStyle.Ink, p.CustomTexture.LineStyle);
        Assert.True(p.LinesEnabled);
        Assert.Equal(StoryLineStyle.Tone, p.LineStyle);
        Assert.False(o.LinesEnabled);
        n.CustomTexture.LineStyle = StoryLineStyle.Tone;
        n.CustomTexture.LineAngle = 62;
        n.CustomTexture.LineIrregularity = 35;
        Assert.Equal(n, RoundTrip(n));
        var q = Decode("""{"customTexture":{"lines":true,"lineBlend":"softLight"}}""");
        Assert.Equal(StoryLineBlend.HardLight, q.CustomTexture.LineBlend);
        Assert.True(q.CustomTexture.Lines);
        Assert.Equal(new StoryTexture().JitterPercent, p.CustomTexture.JitterPercent);
    }

    [Fact]
    public void SummaryMentionsTheActiveTextures()
    {
        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Intense;
        var s = StoryParams.Sample(o, 8).Summary;
        Assert.Contains("linhas", s);
        Assert.Contains("serrilhado", s);
        Assert.Contains("aberração", s);
        Assert.Contains("ofuscação", s);
        Assert.DoesNotContain("serrilhado", StoryParams.Sample(TextureOptions, 8).Summary);
    }

    // MARK: - Linhas (CPU)

    [Fact]
    public void LinesMatchTheirGeometryInEveryDirection()
    {
        const int W = 96, H = 80;
        foreach (var direction in new[] { StoryLineDirection.Backslash, StoryLineDirection.Slash, StoryLineDirection.Cross })
        {
            var px = Buffer(W, H, 200);
            var p = LinesParams(direction);
            StoryTextureEffects.ApplyLines(px, W, H, p);
            var cross = direction == StoryLineDirection.Cross;
            var luts = StoryTextureEffects.LineLUTs(p.LineBlend, p.LineOpacity, cross);
            var h = StoryTexture.LineHighlightWidth(8, 4);
            Assert.Equal(1, h);
            int dark = 0, light = 0;
            for (var y = 0; y < H; y++)
            {
                for (var x = 0; x < W; x++)
                {
                    var expected = 200;
                    if (direction != StoryLineDirection.Slash)
                    {
                        var st = StoryTextureEffects.BandState(x, y, 8, 4, h, false, 3);
                        if (st == StoryTextureEffects.BandDark) expected = luts.Dark[expected];
                        else if (st == StoryTextureEffects.BandLight) expected = luts.Light[expected];
                    }
                    if (direction != StoryLineDirection.Backslash)
                    {
                        var st = StoryTextureEffects.BandState(x, y, 8, 4, h, true, cross ? 5 : 3);
                        if (st == StoryTextureEffects.BandDark) expected = luts.Dark[expected];
                        else if (st == StoryTextureEffects.BandLight) expected = luts.Light[expected];
                    }
                    var got = Gray(px, x, y, W);
                    Assert.True(expected == got, $"({x},{y}) {direction}: esperado {expected}, veio {got}");
                    if (got < 200) dark++; else if (got > 200) light++;
                }
            }
            if (!cross)
            {
                Near(0.5, dark / (double)(W * H), 0.01, "faixa escura = 4 de cada 8 px");
                Near(0.125, light / (double)(W * H), 0.01, "realce = 1 de cada 8 px");
            }
            Assert.True(light > 0);
            Assert.True(dark > 0);
        }
    }

    private static Dictionary<int, int> Histogram(byte[] px, int n)
    {
        var h = new Dictionary<int, int>();
        for (var i = 0; i < n; i++) { var v = px[i * 4 + 1]; h[v] = h.GetValueOrDefault(v) + 1; }
        return h;
    }

    [Fact]
    public void BackslashAndSlashHaveExactlyTheSameStrength()
    {
        const int W = 96, H = 80;
        var back = Buffer(W, H, 150);
        var fwd = Buffer(W, H, 150);
        StoryTextureEffects.ApplyLines(back, W, H, LinesParams(StoryLineDirection.Backslash));
        StoryTextureEffects.ApplyLines(fwd, W, H, LinesParams(StoryLineDirection.Slash));
        Assert.Equal(Histogram(back, W * H).OrderBy(k => k.Key), Histogram(fwd, W * H).OrderBy(k => k.Key));
        var mirrored = new byte[back.Length];
        for (var y = 0; y < H; y++)
            for (var x = 0; x < W; x++)
                for (var c = 0; c < 4; c++) mirrored[(y * W + (W - 1 - x)) * 4 + c] = back[(y * W + x) * 4 + c];
        Assert.Equal(Histogram(mirrored, W * H).OrderBy(k => k.Key), Histogram(fwd, W * H).OrderBy(k => k.Key));
    }

    [Fact]
    public void LinesAreClearlyVisibleOnDarkMidAndLightColours()
    {
        var luts = StoryTextureEffects.LineLUTs(StoryLineBlend.HardLight, StoryTexture.LineAlpha(0.5));
        for (var v = 0; v < 256; v++)
        {
            var delta = Math.Max(Math.Abs(luts.Dark[v] - v), Math.Abs(luts.Light[v] - v));
            Assert.True(delta >= 30, $"em {v} pelo menos uma das faixas se destaca");
        }
        Assert.Equal(0, luts.Dark[0]);
        Assert.True(luts.Light[0] > 60);
        Assert.Equal(255, luts.Light[255]);
        Assert.True(luts.Dark[255] < 150);
    }

    private static double Mean(byte[] px, int n)
    {
        long sum = 0;
        for (var i = 0; i < n; i++) sum += px[i * 4 + 1];
        return sum / (double)n;
    }

    [Fact]
    public void CrossKeepsTheOverallBrightnessCloseToASingleDirection()
    {
        const int W = 96, H = 80;
        var p = LinesParams(StoryLineDirection.Backslash);
        p.LineOpacity = StoryTexture.LineAlpha(0.5);
        var single = Buffer(W, H, 128);
        var cross = Buffer(W, H, 128);
        StoryTextureEffects.ApplyLines(single, W, H, p);
        p.LineDirection = StoryLineDirection.Cross;
        StoryTextureEffects.ApplyLines(cross, W, H, p);
        double ms = Mean(single, W * H), mc = Mean(cross, W * H);
        _out.WriteLine($"brilho médio de 128: uma direção {ms} · X {mc}");
        Assert.True(ms > 85 && ms < 128);
        Assert.True(mc > 85 && mc < 128);
        Assert.True(Math.Abs(mc - ms) < 12);
        Assert.NotEqual(single, cross);
    }

    [Fact]
    public void LineCurveMatchesTheRequestedFeel()
    {
        Assert.Equal(0, StoryTexture.LineAlpha(0));
        Near(StoryTexture.LineOpacityCap, StoryTexture.LineAlpha(1), 1e-9);
        var last = -1.0;
        for (var i = 0; i <= 100; i++)
        {
            var a = StoryTexture.LineAlpha(i / 100.0);
            Assert.True(a >= last);
            Assert.True(a <= StoryTexture.LineOpacityCap + 1e-9);
            last = a;
        }
        Assert.True(StoryTexture.LineAlpha(0.10) > 0.12);
        Assert.True(StoryTexture.LineAlpha(0.25) < 0.40);
        Near(0.52, StoryTexture.LineAlpha(0.5), 0.05);
        Assert.True(StoryTexture.LineAlpha(0.8) > 0.68);
        Assert.True(StoryTexture.LineAlpha(1) < 0.9);
    }

    [Fact]
    public void LinePhaseChangesFromImageToImage()
    {
        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Balanced;
        var phases = new HashSet<int>();
        for (ulong seed = 1; seed <= 60; seed++) phases.Add(StoryParams.Sample(o, seed).LinePhase);
        Assert.True(phases.Count >= 5);
        Assert.True(phases.All(x => x is >= 0 and < 9));
        o.TexturePreset = StoryTexturePreset.Intense;
        var phases2 = new HashSet<int>();
        for (ulong seed = 1; seed <= 60; seed++)
        {
            var p = StoryParams.Sample(o, seed);
            Assert.True(p.LinePhase2 < p.LineSpacing);
            phases2.Add(p.LinePhase2);
        }
        Assert.True(phases2.Count >= 5);
    }

    // MARK: - Linhas no tom (beta.25)

    private static StoryParams ToneParams(StoryLineDirection direction, double amplitude = 0.3, double angle = 55, double irregularity = 0) => new()
    {
        LineStyle = StoryLineStyle.Tone, LineOpacity = amplitude, LineSpacing = 10, LineThickness = 3, LineDirection = direction,
        LineAngle = angle, LineIrregularity = irregularity, LinePhase = 2, LinePhase2 = 7, LineSeed = 42,
    };

    private static byte[] Coloured(int w, int h, byte r, byte g, byte b)
    {
        var px = Enumerable.Repeat((byte)255, w * h * 4).ToArray();
        for (var i = 0; i < w * h; i++) { px[i * 4] = r; px[i * 4 + 1] = g; px[i * 4 + 2] = b; }
        return px;
    }

    private static (double H, double S, double V) Hsv(byte r, byte g, byte b)
    {
        double R = r / 255.0, G = g / 255.0, B = b / 255.0;
        double mx = Math.Max(R, Math.Max(G, B)), mn = Math.Min(R, Math.Min(G, B)), d = mx - mn;
        var h = 0.0;
        if (d > 0)
        {
            if (mx == R) h = ((G - B) / d) % 6;
            else if (mx == G) h = (B - R) / d + 2;
            else h = (R - G) / d + 4;
            h *= 60;
            if (h < 0) h += 360;
        }
        return (h, mx > 0 ? d / mx : 0, mx);
    }

    [Fact]
    public void ToneLinesKeepTheColourAndOnlyChangeBrightness()
    {
        const int W = 120, H = 90;
        foreach (var (r, g, b) in new (byte, byte, byte)[] { (30, 110, 100), (200, 140, 40), (90, 20, 150), (40, 40, 40) })
        {
            foreach (var direction in new[] { StoryLineDirection.Backslash, StoryLineDirection.Slash, StoryLineDirection.Cross })
            {
                var px = Coloured(W, H, r, g, b);
                StoryTextureEffects.ApplyLines(px, W, H, ToneParams(direction, 0.35, irregularity: 0.6));
                var orig = Hsv(r, g, b);
                int darker = 0, lighter = 0;
                var minV = 1.0;
                for (var i = 0; i < W * H; i++)
                {
                    var o = i * 4;
                    var c = Hsv(px[o], px[o + 1], px[o + 2]);
                    if (c.V < orig.V - 0.01) darker++;
                    if (c.V > orig.V + 0.01) lighter++;
                    minV = Math.Min(minV, c.V);
                    if (orig.S > 0.2 && c.V > 0.08)
                    {
                        var dh = Math.Abs(c.H - orig.H);
                        Assert.True(Math.Min(dh, 360 - dh) < 4, $"matiz em ({r},{g},{b}) {direction}");
                        Near(orig.S, c.S, 0.05, $"saturação em ({r},{g},{b}) {direction}");
                    }
                }
                Assert.True(darker > W * H / 20, $"tem linha escura ({r},{g},{b}) {direction}");
                Assert.True(lighter > 0, $"tem brilho claro colado ({r},{g},{b}) {direction}");
                Assert.True(minV > orig.V * (direction == StoryLineDirection.Cross ? 1 - 0.42 : 1 - 0.36), "nunca vira preto");
            }
        }
    }

    [Fact]
    public void ToneLinesLeaveVeryBrightAreasAlmostUntouched()
    {
        const int W = 120, H = 90;
        var white = Coloured(W, H, 255, 255, 255);
        StoryTextureEffects.ApplyLines(white, W, H, ToneParams(StoryLineDirection.Cross, 0.35));
        Assert.True(white.Select((v, i) => i % 4 == 3 || v >= 253).All(x => x), "texto branco fica limpo");
        var mid = Coloured(W, H, 120, 120, 120);
        StoryTextureEffects.ApplyLines(mid, W, H, ToneParams(StoryLineDirection.Cross, 0.35));
        Assert.True(mid.Where((_, i) => i % 4 == 1).Min() < 100, "no meio-tom a linha aparece");
    }

    [Fact]
    public void ToneLinesFollowTheChosenAngleAndDirection()
    {
        const int W = 160, H = 160;
        int[] Pattern(StoryLineDirection direction, double angle)
        {
            var px = Coloured(W, H, 140, 140, 140);
            StoryTextureEffects.ApplyLines(px, W, H, ToneParams(direction, 0.35, angle));
            return Enumerable.Range(0, W * H).Select(i => (int)px[i * 4 + 1]).ToArray();
        }
        double MeanDiff(int[] v, double dx, double dy)
        {
            long sum = 0, n = 0;
            for (var y = 20; y < H - 20; y++)
                for (var x = 20; x < W - 20; x++)
                {
                    var x2 = x + (int)Math.Round(dx, MidpointRounding.AwayFromZero);
                    var y2 = y + (int)Math.Round(dy, MidpointRounding.AwayFromZero);
                    sum += Math.Abs(v[y * W + x] - v[y2 * W + x2]); n++;
                }
            return sum / (double)n;
        }
        foreach (var angle in new[] { 45.0, 55.0, 70.0 })
        {
            double t = angle * Math.PI / 180, d = 12;
            var back = Pattern(StoryLineDirection.Backslash, angle);
            var fwd = Pattern(StoryLineDirection.Slash, angle);
            Assert.True(MeanDiff(back, d * Math.Cos(t), d * Math.Sin(t)) * 2.5 < MeanDiff(back, d * Math.Cos(t), -d * Math.Sin(t)), $"\\ a {angle}°");
            Assert.True(MeanDiff(fwd, d * Math.Cos(t), -d * Math.Sin(t)) * 2.5 < MeanDiff(fwd, d * Math.Cos(t), d * Math.Sin(t)), $"/ a {angle}°");
            Near(back.Average(), fwd.Average(), 3, $"\\ e / com a mesma força a {angle}°");
        }
    }

    [Fact]
    public void ToneIrregularityBreaksTheLinesAndSeedChangesTheDrawing()
    {
        const int W = 200, H = 200;
        byte[] Render(double irregularity, ulong seed = 42)
        {
            var px = Coloured(W, H, 120, 120, 120);
            var p = ToneParams(StoryLineDirection.Backslash, 0.35, irregularity: irregularity);
            p.LineSeed = seed;
            StoryTextureEffects.ApplyLines(px, W, H, p);
            return px;
        }
        int DarkCount(byte[] px) => Enumerable.Range(0, W * H).Count(i => px[i * 4 + 1] < 100);
        var regular = Render(0);
        var irregular = Render(0.4);
        Assert.True(DarkCount(irregular) < DarkCount(regular) * 0.85);
        Assert.True(DarkCount(irregular) > DarkCount(regular) / 5);
        Assert.Equal(Render(0.4), Render(0.4));
        Assert.NotEqual(Render(0.4, 1), Render(0.4, 2));
        Assert.Equal(Render(0, 1), Render(0, 2));
    }

    [Fact]
    public void ToneCrossStaysBalanced()
    {
        const int W = 120, H = 120;
        double M(StoryLineDirection d)
        {
            var px = Coloured(W, H, 128, 128, 128);
            StoryTextureEffects.ApplyLines(px, W, H, ToneParams(d, 0.35));
            return Mean(px, W * H);
        }
        double single = M(StoryLineDirection.Backslash), cross = M(StoryLineDirection.Cross);
        _out.WriteLine($"tom: brilho médio de 128 → uma direção {single} · X {cross}");
        Assert.True(single < 128 && single > 100);
        Assert.True(Math.Abs(cross - single) < 8);
    }

    [Fact]
    public void ToneSamplingKeepsTheOlderDrawsAndVariesTheAngle()
    {
        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Custom;
        o.CustomTexture = StoryTexture.Balanced;
        var inkOnly = o.Clone();
        inkOnly.LineStyle = StoryLineStyle.Ink;
        inkOnly.CustomInkLines.Spacing = o.CustomToneLines.Spacing;
        o.LineStyle = StoryLineStyle.Tone;
        var angles = new HashSet<int>();
        for (ulong seed = 1; seed <= 40; seed++)
        {
            var tone = StoryParams.Sample(o, seed);
            var ink = StoryParams.Sample(inkOnly, seed);
            Assert.Equal(tone.Code, ink.Code);
            Assert.Equal(tone.LineDirection, ink.LineDirection);
            Assert.Equal(tone.LinePhase, ink.LinePhase);
            Assert.Equal(tone.JitterSeed, ink.JitterSeed);
            Assert.Equal(45, ink.LineAngle);
            Assert.True(tone.LineAngle >= 52 - 1e-9 && tone.LineAngle <= 58 + 1e-9);
            Assert.NotEqual(0UL, tone.LineSeed);
            angles.Add((int)(tone.LineAngle * 10));
            Assert.Contains("linhas no tom", tone.Summary);
        }
        Assert.True(angles.Count > 10);
        Assert.Equal(0, StoryTexture.ToneAmplitude(0));
        Near(StoryTexture.ToneAmplitudeCap, StoryTexture.ToneAmplitude(1), 1e-9);
        Near(0.20, StoryTexture.ToneAmplitude(0.5), 0.01);
    }

    // MARK: - Listras suaves (beta.28)

    private static StoryParams StripeParams(StoryLineDirection direction, double? amplitude = null, int spacing = 12, double angle = 55) => new()
    {
        LineStyle = StoryLineStyle.Stripe, LineOpacity = amplitude ?? StoryTexture.StripeAmplitude(0.6), LineSpacing = spacing, LineThickness = 2,
        LineDirection = direction, LineAngle = angle, LinePhase = 3, LinePhase2 = 8,
    };

    private static double Luma(byte[] px, int i) => (0.299 * px[i * 4] + 0.587 * px[i * 4 + 1] + 0.114 * px[i * 4 + 2]) / 255;

    /// <summary>Força da onda de período <paramref name="period"/> a <paramref name="angle"/> graus no canal verde, sem as bordas.</summary>
    private static double WaveStrength(byte[] px, int w, int h, double period, double angle, bool slash = true)
    {
        var t = angle * Math.PI / 180;
        double sn = Math.Sin(t), cs = Math.Cos(t), re = 0, im = 0, mean = 0, n = 0;
        for (var y = 8; y < h - 8; y++) for (var x = 8; x < w - 8; x++) { mean += px[(y * w + x) * 4 + 1]; n++; }
        mean /= n;
        for (var y = 8; y < h - 8; y++)
            for (var x = 8; x < w - 8; x++)
            {
                var v = px[(y * w + x) * 4 + 1] - mean;
                var a = 2 * Math.PI * (x * sn + (slash ? 1 : -1) * y * cs) / period;
                re += v * Math.Cos(a); im += v * Math.Sin(a);
            }
        return Math.Sqrt(re * re + im * im) / n;
    }

    [Fact]
    public void StripeLinesMatchTheReferenceStrengthOnMidGray()
    {
        const int W = 200, H = 200;
        var px = Coloured(W, H, 128, 128, 128);
        StoryTextureEffects.ApplyLines(px, W, H, StripeParams(StoryLineDirection.Slash));
        var values = Enumerable.Range(0, W * H).Select(i => Luma(px, i)).ToArray();
        var spread = values.Max() - values.Min();
        _out.WriteLine($"listras suaves: cinza médio, Equilibrado → {spread * 100:0.0}% entre a faixa clara e a escura");
        Assert.True(spread > 0.15 && spread < 0.23, $"spread {spread}");
        Near(128.0 / 255, values.Average(), 0.005, "média");
        var lighter = values.Count(v => v > 128.0 / 255 + 0.01);
        var darker = values.Count(v => v < 128.0 / 255 - 0.01);
        Near(lighter, darker, W * H * 0.03, "mesma largura");
    }

    [Fact]
    public void StripeLinesHaveTheReferencePeriodAndAngle()
    {
        const int W = 160, H = 160;
        var px = Coloured(W, H, 128, 128, 128);
        StoryTextureEffects.ApplyLines(px, W, H, StripeParams(StoryLineDirection.Slash));
        double bestP = 0, bestV = -1;
        for (var p = 8.0; p <= 16.0001; p += 0.1) { var v = WaveStrength(px, W, H, p, 55); if (v > bestV) { bestV = v; bestP = p; } }
        Near(12, bestP, 0.2, "período");
        double bestA = 0; bestV = -1;
        for (var a = 45.0; a <= 65.0001; a += 0.5) { var v = WaveStrength(px, W, H, 12, a); if (v > bestV) { bestV = v; bestA = a; } }
        Near(55, bestA, 1, "ângulo");
        Assert.True(WaveStrength(px, W, H, 12, 55) > 8 * WaveStrength(px, W, H, 12, 55, slash: false));
        var back = Coloured(W, H, 128, 128, 128);
        StoryTextureEffects.ApplyLines(back, W, H, StripeParams(StoryLineDirection.Backslash));
        Assert.True(WaveStrength(back, W, H, 12, 55, slash: false) > 8 * WaveStrength(back, W, H, 12, 55));
        Near(WaveStrength(px, W, H, 12, 55), WaveStrength(back, W, H, 12, 55, slash: false), 0.3, "\\ e / com a mesma força");
    }

    [Fact]
    public void StripeLinesAddTheSameValueToTheThreeChannels()
    {
        const int W = 120, H = 90;
        foreach (var (r, g, b) in new (byte, byte, byte)[] { (220, 120, 40), (50, 120, 110), (90, 40, 150) })
            foreach (var direction in new[] { StoryLineDirection.Slash, StoryLineDirection.Backslash, StoryLineDirection.Cross })
            {
                var px = Coloured(W, H, r, g, b);
                StoryTextureEffects.ApplyLines(px, W, H, StripeParams(direction));
                var changed = 0;
                for (var i = 0; i < W * H; i++)
                {
                    var o = i * 4;
                    Assert.Equal(r - g, px[o] - px[o + 1]);
                    Assert.Equal(g - b, px[o + 1] - px[o + 2]);
                    if (px[o + 1] != g) changed++;
                }
                Assert.True(changed > W * H / 2, $"as listras aparecem em ({r},{g},{b}) {direction}");
            }
    }

    [Fact]
    public void StripeLinesLeavePureBlackAndWhiteAlone()
    {
        const int W = 100, H = 100;
        foreach (byte v in new byte[] { 0, 255 })
        {
            var px = Coloured(W, H, v, v, v);
            var before = (byte[])px.Clone();
            StoryTextureEffects.ApplyLines(px, W, H, StripeParams(StoryLineDirection.Cross, StoryTexture.StripeAmplitudeCap));
            Assert.Equal(before, px);
        }
        var light = Coloured(W, H, 245, 245, 245);
        StoryTextureEffects.ApplyLines(light, W, H, StripeParams(StoryLineDirection.Slash));
        Assert.True(Enumerable.Range(0, W * H).Min(i => light[i * 4 + 1]) >= 238);
    }

    [Fact]
    public void StripeCrossKeepsTheOverallBrightness()
    {
        const int W = 150, H = 150;
        var px = Coloured(W, H, 128, 128, 128);
        StoryTextureEffects.ApplyLines(px, W, H, StripeParams(StoryLineDirection.Cross));
        Near(128, Enumerable.Range(0, W * H).Average(i => px[i * 4 + 1]), 1.3, "brilho médio");
        Assert.True(WaveStrength(px, W, H, 12, 55) > 1);
        Assert.True(WaveStrength(px, W, H, 12, 55, slash: false) > 1);
    }

    [Fact]
    public void StripeStyleOptionsSamplingAndSavedFiles()
    {
        foreach (var level in new[] { StoryTexturePreset.Subtle, StoryTexturePreset.Balanced, StoryTexturePreset.Intense })
        {
            var s = StoryLineSettings.Preset(level, StoryLineStyle.Stripe);
            Assert.Equal(12, s.Spacing);
            Assert.Equal(55, s.Angle);
        }
        Near(0.096, StoryTexture.StripeAmplitude(0.6), 1e-9);
        Near(StoryTexture.StripeAmplitudeCap, StoryTexture.StripeAmplitude(1), 1e-9);

        var o = TextureOptions;
        o.TexturePreset = StoryTexturePreset.Balanced;
        o.SelectLineStyle(StoryLineStyle.Stripe);
        Assert.Equal(StoryLineStyle.Stripe, o.LineStyle);
        Assert.Equal(StoryLineDirection.Slash, o.LineDirection);
        o.LineDirection = StoryLineDirection.Backslash;
        o.SelectLineStyle(StoryLineStyle.Tone);
        o.SelectLineStyle(StoryLineStyle.Stripe);
        Assert.Equal(StoryLineDirection.Backslash, o.LineDirection);

        var tone = o.Clone();
        tone.LineStyle = StoryLineStyle.Tone;
        tone.TexturePreset = StoryTexturePreset.Custom;
        tone.CustomToneLines.Spacing = 12;
        var stripe = tone.Clone();
        stripe.LineStyle = StoryLineStyle.Stripe;
        stripe.CustomStripeLines = StoryLineSettings.Preset(StoryTexturePreset.Balanced, StoryLineStyle.Stripe);
        for (ulong seed = 1; seed <= 30; seed++)
        {
            var a = StoryParams.Sample(tone, seed);
            var b = StoryParams.Sample(stripe, seed);
            Assert.Equal(a.Code, b.Code);
            Assert.Equal(a.LinePhase, b.LinePhase);
            Near(a.LineAngle, b.LineAngle, 1e-9, "mesmo ±3° do Tom");
            Assert.Equal(StoryLineStyle.Stripe, b.LineStyle);
            Assert.Equal(12, b.LineSpacing);
            Assert.True(b.LineOpacity >= 0.096 * 0.9 - 1e-9 && b.LineOpacity <= 0.096 + 1e-9);
            Assert.Contains("listras suaves", b.Summary);
        }

        var c = TextureOptions;
        c.TexturePreset = StoryTexturePreset.Subtle;
        c.SelectTexturePreset(StoryTexturePreset.Custom);
        Assert.Equal(StoryLineSettings.Preset(StoryTexturePreset.Subtle, StoryLineStyle.Stripe), c.CustomStripeLines);
        c.LineStyle = StoryLineStyle.Stripe;
        var cl = c.CustomLines; cl.Spacing = 15; c.CustomLines = cl;
        c.LineStyle = StoryLineStyle.Tone;
        Assert.NotEqual(15, c.CustomLines.Spacing);
        c.LineStyle = StoryLineStyle.Stripe;
        Assert.Equal(15, c.Texture.LineSpacing);
        Assert.Equal(c.Key, RoundTrip(c).Key);
        Assert.Contains("\"lineStyle\":\"stripe\"", c.Key);
        var old = Decode("{\"texturePreset\":\"balanced\",\"linesEnabled\":true,\"lineStyle\":\"tone\"}");
        Assert.Equal(StoryLineSettings.Preset(StoryTexturePreset.Balanced, StoryLineStyle.Stripe), old.CustomStripeLines);
    }

    // MARK: - Irregularidade nos três estilos (beta.30)

    [Fact]
    public void EveryStyleAndLevelIsIrregular()
    {
        var o = TextureOptions;
        foreach (var style in StoryLabels.Styles)
        {
            o.LineStyle = style;
            foreach (var (level, percent) in new[] { (StoryTexturePreset.Off, 0.10), (StoryTexturePreset.Subtle, 0.15), (StoryTexturePreset.Balanced, 0.20), (StoryTexturePreset.Intense, 0.30) })
            {
                o.TexturePreset = level;
                var p = StoryParams.Sample(o, 9);
                Assert.True(p.LineOpacity > 0, "as linhas aparecem em qualquer nível");
                Near(percent, p.LineIrregularity, 1e-9);
                Assert.NotEqual(0UL, p.LineSeed);
            }
            o.TexturePreset = StoryTexturePreset.Custom;
            var cl = o.CustomLines; cl.Irregularity = 0; o.CustomLines = cl;
            Near(0.05, StoryParams.Sample(o, 9).LineIrregularity, 1e-9);
        }
        // Desligado com as linhas ligadas: só elas; com as linhas desligadas, nada
        o.TexturePreset = StoryTexturePreset.Off;
        Assert.Equal(0.0, StoryParams.Sample(o, 9).JitterLevel);
        o.LinesEnabled = false;
        Assert.False(StoryParams.Sample(o, 9).HasTexture);
    }

    [Fact]
    public void ThePercentageIsTheShareOfTheLinesThatFailsAtRandomPlaces()
    {
        foreach (var r in new[] { 0.1, 0.3, 0.6 })
        {
            bool[] Gaps(ulong seed) => Enumerable.Range(0, 4000).Select(i => StoryTextureEffects.SegmentStrength(i / 40, i % 40, r, seed) == 0).ToArray();
            var a = Gaps(11);
            var b = Gaps(12);
            Near(r, a.Count(x => x) / 4000.0, 0.03);
            Assert.NotEqual(a, b);
        }
    }

    [Fact]
    public void RegularLinesSavedByOlderVersionsOpenIrregular()
    {
        var o = Decode("""{"texturePreset":"custom","linesEnabled":true,"lineStyle":"stripe","customInkLines":{"opacityPercent":44,"irregularity":0},"customStripeLines":{"opacityPercent":70,"irregularity":0},"customToneLines":{"irregularity":35}}""");
        Assert.Equal(20, o.CustomInkLines.Irregularity);
        Assert.Equal(20, o.CustomStripeLines.Irregularity);
        Assert.Equal(35, o.CustomToneLines.Irregularity);
        Assert.Equal(44, o.CustomInkLines.OpacityPercent);
        Assert.Equal(70, o.CustomStripeLines.OpacityPercent);
    }

    [Fact]
    public void InkAndStripeIrregularityBreaksTheLinesAndSeedChangesTheDrawing()
    {
        const int W = 240, H = 240;
        foreach (var style in new[] { StoryLineStyle.Ink, StoryLineStyle.Stripe })
        foreach (var direction in new[] { StoryLineDirection.Backslash, StoryLineDirection.Slash, StoryLineDirection.Cross })
        {
            byte[] Render(double irregularity, ulong seed = 42)
            {
                var px = Coloured(W, H, 128, 128, 128);
                var p = style == StoryLineStyle.Ink ? LinesParams(direction) : StripeParams(direction, 0.136);
                p.LineIrregularity = irregularity;
                p.LineSeed = seed;
                StoryTextureEffects.ApplyLines(px, W, H, p);
                return px;
            }
            int Marked(byte[] px) => Enumerable.Range(0, W * H).Count(i => Math.Abs(px[i * 4 + 1] - 128) > 10);
            var regular = Render(0);
            var irregular = Render(0.3);
            Assert.True(Marked(irregular) < Marked(regular) * (direction == StoryLineDirection.Cross ? 1 : 0.95), $"há falhas: {style} {direction}");
            Assert.True(Marked(irregular) > Marked(regular) / 3, $"as linhas continuam lá: {style} {direction}");
            Assert.Equal(irregular, Render(0.3));
            Assert.NotEqual(Render(0.6, 1), Render(0.6, 2));
            Assert.Equal(Render(0, 1), Render(0, 2));
        }
    }

    [Fact]
    public void IrregularStripesVaryInWidthButKeepNeutralColourAndBrightness()
    {
        var widths = new HashSet<int>();
        for (var i = -50; i < 50; i++)
        {
            var w = StoryTextureEffects.StripeEdge(i + 1, 0.6, 5) - StoryTextureEffects.StripeEdge(i, 0.6, 5);
            Assert.True(w > 0.499 && w < 1.501);
            widths.Add((int)(w * 20));
        }
        Assert.True(widths.Count > 5);
        const int W = 240, H = 240;
        var px = Coloured(W, H, 150, 120, 90);
        var p = StripeParams(StoryLineDirection.Cross);
        p.LineIrregularity = 0.6;
        p.LineSeed = 7;
        StoryTextureEffects.ApplyLines(px, W, H, p);
        for (var i = 0; i < W * H; i++)
        {
            Assert.Equal(30, px[i * 4] - px[i * 4 + 1]);
            Assert.Equal(30, px[i * 4 + 1] - px[i * 4 + 2]);
        }
        Near(120, Mean(px, W * H), 1.5, "o brilho geral não muda");
        foreach (byte v in new byte[] { 0, 255 })
        {
            var flat = Coloured(60, 60, v, v, v);
            var before = (byte[])flat.Clone();
            StoryTextureEffects.ApplyLines(flat, 60, 60, p);
            Assert.Equal(before, flat);
        }
    }

    [Fact]
    public void BackslashRunsTopLeftToBottomRightAndSlashTheOtherWay()
    {
        const int W = 96, H = 80;
        var back = Buffer(W, H, 200);
        var fwd = Buffer(W, H, 200);
        StoryTextureEffects.ApplyLines(back, W, H, LinesParams(StoryLineDirection.Backslash));
        StoryTextureEffects.ApplyLines(fwd, W, H, LinesParams(StoryLineDirection.Slash));
        for (var y = 1; y < H - 1; y++)
            for (var x = 1; x < W - 1; x++)
            {
                Assert.Equal(Gray(back, x, y, W), Gray(back, x + 1, Math.Min(y + 1, H - 1), W));
                Assert.Equal(Gray(fwd, x, y, W), Gray(fwd, Math.Min(x + 1, W - 1), y - 1, W));
            }
        Assert.NotEqual(back, fwd);
    }

    [Fact]
    public void LineBlendModesAndOpacity()
    {
        var identity = Enumerable.Range(0, 256).Select(v => (byte)v).ToArray();
        var off = StoryTextureEffects.LineLUTs(StoryLineBlend.HardLight, 0);
        Assert.Equal(identity, off.Dark);
        Assert.Equal(identity, off.Light);
        var full = StoryTextureEffects.LineLUTs(StoryLineBlend.HardLight, 1);
        Assert.Equal(0, full.Dark[200]);
        Near(193, full.Light[100], 1);
        Near(100, StoryTextureEffects.LineLUTs(StoryLineBlend.HardLight, 0.5).Dark[200], 1);
        var overlay = StoryTextureEffects.LineLUTs(StoryLineBlend.Overlay, 1);
        Near(145, overlay.Dark[200], 1);
        Assert.Equal(0, overlay.Dark[100]);
        Near(160, overlay.Light[100], 1);
        Near(233, overlay.Light[200], 1);
        var cross = StoryTextureEffects.LineLUTs(StoryLineBlend.HardLight, 1, true);
        Near(200 * (1 - StoryTexture.LineCrossBalance), cross.Dark[200], 1);
        foreach (var blend in StoryLabels.Blends)
        {
            var l = StoryTextureEffects.LineLUTs(blend, 0.6);
            for (var v = 1; v < 256; v++)
            {
                Assert.True(l.Dark[v] >= l.Dark[v - 1]);
                Assert.True(l.Light[v] >= l.Light[v - 1]);
            }
            for (var v = 0; v < 256; v++)
            {
                Assert.True(l.Dark[v] <= v);
                Assert.True(l.Light[v] >= v);
            }
        }
    }

    [Fact]
    public void LinesOnlyChangeLinePixelsAndLeaveTheRestIntact()
    {
        const int W = 64, H = 64;
        var px = Buffer(W, H, 90);
        for (var i = 0; i < W * H; i++) px[i * 4 + 3] = 7;
        var p = LinesParams(StoryLineDirection.Cross, StoryLineBlend.Overlay);
        p.LineOpacity = 0;
        var same = (byte[])px.Clone();
        StoryTextureEffects.ApplyLines(px, W, H, p);
        Assert.Equal(same, px);
        p.LineOpacity = 0.5;
        StoryTextureEffects.ApplyLines(px, W, H, p);
        for (var i = 0; i < W * H; i++) Assert.Equal(7, px[i * 4 + 3]);
    }

    // MARK: - Serrilhado (CPU)

    /// <summary>Ruído determinístico de ±amp em volta de <paramref name="baseV"/> (o mesmo xorshift do Mac).</summary>
    private static byte[] Noisy(int w, int h, int baseV, int amp)
    {
        var px = Buffer(w, h);
        ulong state = 88_172_645_463_325_252;
        for (var i = 0; i < w * h; i++)
        {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17;
            var v = (byte)(baseV + (int)(state % (ulong)(2 * amp + 1)) - amp);
            px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v;
        }
        return px;
    }

    [Fact]
    public void EdgeJitterLeavesFlatAndNoisyAreasAlone()
    {
        const int W = 200, H = 120;
        var flat = Buffer(W, H, 120);
        var flatBefore = (byte[])flat.Clone();
        StoryTextureEffects.ApplyEdgeJitter(flat, W, H, 1, 11);
        Assert.Equal(flatBefore, flat);
        var grain = Noisy(W, H, 120, 6);
        var grainBefore = (byte[])grain.Clone();
        StoryTextureEffects.ApplyEdgeJitter(grain, W, H, 1, 11);
        Assert.Equal(grainBefore, grain);
        var soft = Buffer(W, H);
        for (var y = 0; y < H; y++) for (var x = 0; x < W; x++) SetPixel(soft, x, y, W, (byte)(40 + x));
        var softBefore = (byte[])soft.Clone();
        StoryTextureEffects.ApplyEdgeJitter(soft, W, H, 1, 11);
        Assert.Equal(softBefore, soft);
    }

    [Fact]
    public void EdgeJitterOnlyTouchesTheNeighbourhoodOfStrongEdgesAndBreaksThem()
    {
        const int W = 200, H = 120;
        var px = Buffer(W, H);
        for (var y = 0; y < H; y++) for (var x = 0; x < W; x++) SetPixel(px, x, y, W, (byte)(x < 100 ? 20 : 235));
        var before = (byte[])px.Clone();
        StoryTextureEffects.ApplyEdgeJitter(px, W, H, 1, 7);
        var changed = new HashSet<int>();
        for (var y = 0; y < H; y++) for (var x = 0; x < W; x++) if (Gray(px, x, y, W) != Gray(before, x, y, W)) changed.Add(x);
        Assert.NotEmpty(changed);
        Assert.True(changed.Min() >= 95);
        Assert.True(changed.Max() <= 104);
        var positions = new HashSet<int>();
        for (var y = 0; y < H; y++)
            for (var x = 0; x < W; x++)
                if (Gray(px, x, y, W) > 127) { positions.Add(x); break; }
        Assert.True(positions.Count >= 3, "a borda deixou de ser reta");
        Assert.Equal(20, Gray(px, 10, 50, W));
        Assert.Equal(235, Gray(px, 190, 50, W));
    }

    [Fact]
    public void EdgeJitterAlsoBreaksHorizontalEdges()
    {
        const int W = 200, H = 120;
        var px = Buffer(W, H);
        for (var y = 0; y < H; y++) for (var x = 0; x < W; x++) SetPixel(px, x, y, W, (byte)(y < 60 ? 15 : 240));
        StoryTextureEffects.ApplyEdgeJitter(px, W, H, 1, 21);
        var positions = new HashSet<int>();
        for (var x = 0; x < W; x++)
            for (var y = 0; y < H; y++)
                if (Gray(px, x, y, W) > 127) { positions.Add(y); break; }
        Assert.True(positions.Count >= 3);
    }

    [Fact]
    public void EdgeJitterLevelControlsStrengthAndIsDeterministic()
    {
        const int W = 200, H = 120;
        var baseImg = Buffer(W, H);
        for (var y = 0; y < H; y++) for (var x = 0; x < W; x++) SetPixel(baseImg, x, y, W, (byte)((x / 20 + y / 20) % 2 == 0 ? 30 : 225));
        (byte[] Px, int Count) Changed(double level, ulong seed)
        {
            var p = (byte[])baseImg.Clone();
            StoryTextureEffects.ApplyEdgeJitter(p, W, H, level, seed);
            var n = 0;
            for (var i = 0; i < W * H; i++) if (p[i * 4 + 1] != baseImg[i * 4 + 1]) n++;
            return (p, n);
        }
        Assert.Equal(0, Changed(0, 1).Count);
        var low = Changed(0.15, 4);
        var mid = Changed(0.5, 4);
        var high = Changed(1, 4);
        Assert.True(high.Count > low.Count, $"{low.Count} → {mid.Count} → {high.Count}");
        Assert.Equal(mid.Px, Changed(0.5, 4).Px);
        Assert.NotEqual(mid.Px, Changed(0.5, 5).Px);
    }

    [Fact]
    public void EdgeMaskFindsTextLikeBarsOnly()
    {
        const int W = 200, H = 120;
        var px = Buffer(W, H, 60);
        for (var y = 40; y < 60; y++) for (var x = 30; x < 170; x++) SetPixel(px, x, y, W, 250);
        var mask = StoryTextureEffects.EdgeMask(px, W, H);
        Assert.Equal(0, mask[10 * W + 10]);
        Assert.Equal(0, mask[50 * W + 100]);
        Assert.True(mask[40 * W + 100] > StoryTextureEffects.EdgeHigh);
        Assert.True(mask[38 * W + 100] > StoryTextureEffects.EdgeLow);
    }

    // MARK: - Motor (Skia + CPU)

    private static SKBitmap MakeImage(int width, int height, Action<SKCanvas> draw)
    {
        var bmp = new SKBitmap(new SKImageInfo(width, height, SKColorType.Rgba8888, SKAlphaType.Premul));
        using var c = new SKCanvas(bmp);
        c.Clear(SKColors.Black);
        draw(c);
        return bmp;
    }

    private static SKBitmap HalfBlackHalfWhite() => MakeImage(1080, 1920, c =>
    {
        using var p = new SKPaint { Color = SKColors.White };
        c.DrawRect(540, 0, 540, 1920, p);
    });

    private static byte[] Composed(SKBitmap img, StoryParams p)
    {
        var o = TextureOptions;
        return StoryOptimizer.Rasterize(StoryOptimizer.Compose(img, o, p, StoryOptimizer.BackgroundColor(img, o)));
    }

    [Fact]
    public void AberrationMovesRedAndBlueInOppositeDirections()
    {
        using var img = HalfBlackHalfWhite();
        var px = Composed(img, new StoryParams { AberrationDX = 3, AberrationDY = 0 });
        int Edge(int ch)
        {
            for (var x = 0; x < 1079; x++) if (px[(960 * 1080 + x) * 4 + ch] > 127) return x;
            throw new Exception("sem borda");
        }
        int r = Edge(0), g = Edge(1), b = Edge(2);
        _out.WriteLine($"aberração 3px: R {r} G {g} B {b}");
        Assert.Equal(3, r - g);
        Assert.Equal(3, g - b);
        Assert.Equal(540, g);
    }

    [Fact]
    public void BloomGlowsAroundBrightAreasAndKeepsTheFarBackgroundDark()
    {
        using var img = HalfBlackHalfWhite();
        var px = Composed(img, new StoryParams { BloomLevel = 1, BlurAngle = 0 });
        int near = Gray(px, 536, 960, 1080), far = Gray(px, 100, 960, 1080), inside = Gray(px, 900, 960, 1080);
        _out.WriteLine($"ofuscação 100%: perto {near} longe {far} dentro {inside}");
        Assert.True(near > 8);
        Assert.True(far < 3);
        Assert.True(inside > 235);
        var soft = Composed(img, new StoryParams { BloomLevel = 0.1 });
        Assert.True(Gray(soft, 536, 960, 1080) < near);
    }

    [Fact]
    public void RasterPassRunsAfterDrawingAndNeutralParamsSkipIt()
    {
        using var flat = MakeImage(1080, 1920, c => c.Clear(new SKColor(153, 153, 153)));
        var neutral = Composed(flat, new StoryParams());
        var copy = (byte[])neutral.Clone();
        StoryOptimizer.ApplyTexture(copy, new StoryParams());
        Assert.Equal(neutral, copy);
        var lined = (byte[])neutral.Clone();
        StoryOptimizer.ApplyTexture(lined, LinesParams(StoryLineDirection.Backslash));
        Assert.Equal(neutral.Length, lined.Length);
        foreach (var (x, y) in new[] { (10, 10), (11, 10), (12, 10), (13, 10), (14, 10), (15, 10), (500, 900), (501, 900), (502, 900), (503, 900) })
        {
            var on = StoryTextureEffects.BandState(x, y, 8, 4, 1, false, 3) != StoryTextureEffects.BandNone;
            Assert.Equal(on, Gray(lined, x, y, 1080) != Gray(neutral, x, y, 1080));
        }
    }

    // MARK: - Arquivo final e amostras

    private static SKBitmap Creative() => MakeImage(1600, 1200, c =>
    {
        using (var shader = SKShader.CreateLinearGradient(new SKPoint(0, 1200), new SKPoint(1600, 0),
                   new[] { new SKColor(115, 13, 153), new SKColor(13, 26, 89) }, SKShaderTileMode.Clamp))
        using (var p = new SKPaint { Shader = shader })
            c.DrawRect(0, 0, 1600, 1200, p);
        using (var p = new SKPaint { Color = new SKColor(255, 204, 26), IsAntialias = true }) c.DrawOval(new SKRect(540, 340, 1060, 860), p);
        using (var p = new SKPaint { Color = new SKColor(230, 38, 51) }) c.DrawRect(80, 1000, 300, 120, p);
        using (var p = new SKPaint { Color = SKColors.White })
            for (var i = 0; i < 4; i++) c.DrawRect(120, 124 + i * 70, 1360 - i * 180, 36, p);
    });

    private string WritePng(SKBitmap bmp, string name)
    {
        var path = Path.Combine(_tmp, name);
        using var img = SKImage.FromBitmap(bmp);
        using var data = img.Encode(SKEncodedImageFormat.Png, 100);
        File.WriteAllBytes(path, data.ToArray());
        return path;
    }

    /// <summary>Cada preset, no arquivo final: JPEG válido de 1080×1920, sem metadados, e com tempo razoável.</summary>
    [Fact]
    public void PresetsWriteValidFilesAndSamples()
    {
        using var creative = Creative();
        var source = WritePng(creative, "criativo.png");
        var folder = Samples ?? Path.Combine(_tmp, "amostras");
        Directory.CreateDirectory(folder);
        var timings = new List<double>();
        foreach (var preset in new[] { StoryTexturePreset.Off, StoryTexturePreset.Subtle, StoryTexturePreset.Balanced, StoryTexturePreset.Intense })
        {
            var o = new StoryOptions { Fit = StoryFit.BlurFit, Intensity = StoryIntensity.Light, TexturePreset = preset };
            var p = StoryParams.Sample(o, 2026);
            Assert.Equal(preset != StoryTexturePreset.Off, p.HasTexture);
            var output = Path.Combine(folder, $"texturas-{preset.ToString().ToLowerInvariant()}.jpg");
            var sw = System.Diagnostics.Stopwatch.StartNew();
            var bytes = StoryOptimizer.Process(source, o, p, output);
            timings.Add(sw.Elapsed.TotalSeconds);
            _out.WriteLine($"textura {preset}: {bytes} bytes · {p.Summary}");
            Assert.True(bytes > 20_000);
            using var decoded = SKBitmap.Decode(output);
            Assert.Equal(1080, decoded.Width);
            Assert.Equal(1920, decoded.Height);
        }
        _out.WriteLine("Otimizador: tempos por preset " + string.Join(", ", timings.Select(t => t.ToString("0.00"))));
        Assert.True(timings.Skip(1).Average() < 60);
    }

    [Fact]
    public void TextureFileIsReproducibleFromTheSameSeed()
    {
        using var creative = Creative();
        var source = WritePng(creative, "repro.png");
        var o = new StoryOptions { Fit = StoryFit.Cover, Format = StoryOutputFormat.Png, TexturePreset = StoryTexturePreset.Balanced };
        var p = StoryParams.Sample(o, 31);
        string a = Path.Combine(_tmp, "a.png"), b = Path.Combine(_tmp, "b.png"), c = Path.Combine(_tmp, "c.png");
        StoryOptimizer.Process(source, o, p, a);
        StoryOptimizer.Process(source, o, p, b);
        Assert.Equal(File.ReadAllBytes(a), File.ReadAllBytes(b));
        StoryOptimizer.Process(source, o, StoryParams.Sample(o, 32), c);
        Assert.NotEqual(File.ReadAllBytes(a), File.ReadAllBytes(c));
    }

    // MARK: - beta.29: hash novo

    /// <summary>Blocos sorteados pela semente 12345 (os mesmos valores estão no teste do Mac).</summary>
    [Fact]
    public void HashNudgeChangesTheExpectedBlocksByTwoLevels()
    {
        const int w = 1080, h = 1920;
        var px = new byte[w * h * 4];
        Array.Fill(px, (byte)128);
        StoryTextureEffects.ApplyHashNudge(px, w, h, 12345);
        var expected = new (int X, int Y, bool Up)[]
        {
            (16, 1872, true), (848, 48, false), (672, 1088, true), (400, 1232, false),
            (256, 848, false), (160, 832, false), (944, 1840, true), (672, 752, true),
        };
        var changed = 0;
        for (var i = 0; i < w * h; i++)
        {
            var o = i * 4;
            if (px[o] != 128 || px[o + 1] != 128 || px[o + 2] != 128) changed++;
            Assert.True(px[o] == px[o + 1] && px[o + 1] == px[o + 2]);
        }
        Assert.Equal(8 * 16 * 16, changed);
        foreach (var (bx, by, up) in expected)
        foreach (var (x, y) in new[] { (bx, by), (bx + 15, by + 15) })
            Assert.Equal(up ? 130 : 126, px[(y * w + x) * 4]);
        Assert.Equal(128, px[0]);
    }

    [Fact]
    public void HashNudgeStaysInsideTheRangeAndIsDeterministic()
    {
        const int w = 64, h = 48;
        var white = Enumerable.Repeat((byte)255, w * h * 4).ToArray();
        var black = new byte[w * h * 4];
        StoryTextureEffects.ApplyHashNudge(white, w, h, 9);
        StoryTextureEffects.ApplyHashNudge(black, w, h, 9);
        Assert.Contains((byte)253, white);
        Assert.All(white, v => Assert.True(v >= 255 - 2 * 8));
        Assert.Contains((byte)2, black);
        Assert.All(black, v => Assert.True(v <= 2 * 8));
        byte[] Fresh() => Enumerable.Repeat((byte)77, w * h * 4).ToArray();
        byte[] a = Fresh(), b = Fresh(), c = Fresh(), d = Fresh();
        StoryTextureEffects.ApplyHashNudge(a, w, h, 5);
        StoryTextureEffects.ApplyHashNudge(b, w, h, 5);
        StoryTextureEffects.ApplyHashNudge(c, w, h, 6);
        StoryTextureEffects.ApplyHashNudge(d, w, h, 0);
        Assert.Equal(a, b);
        Assert.NotEqual(a, c);
        Assert.Equal(Fresh(), d);
    }
}

