namespace IMPCriativos.Core.Story;

/// <summary>
/// 1.0.0-beta.23: efeitos de textura que rodam sobre os pixels já desenhados do Otimizador em Lote (Stories 9:16):
/// serrilhado das bordas e linhas diagonais. C# puro, mesmo algoritmo de <c>Pipeline/StoryTextureEffects.swift</c>.
///
/// O buffer é RGBX de 8 bits, de cima para baixo (4 bytes por pixel). Tudo é inteiro e determinístico:
/// a mesma semente dá o mesmo resultado, no preview e no arquivo final.
/// </summary>
public static class StoryTextureEffects
{
    // MARK: - Linhas diagonais

    public const int BandNone = 0, BandDark = 1, BandLight = 2;

    /// <summary>Cada linha é um par de faixas coladas dentro do período: <c>thickness</c> px escuros e, logo depois, <c>highlight</c> px claros.</summary>
    public static int Band(int k, int thickness, int highlight) =>
        k < thickness ? BandDark : (k < thickness + highlight ? BandLight : BandNone);

    /// <summary>Estado do pixel (x, y) — y de cima para baixo — numa camada. slash false: <c>\</c>; true: <c>/</c>.</summary>
    public static int BandState(int x, int y, int spacing, int thickness, int highlight, bool slash, int phase)
    {
        var s = Math.Max(spacing, 2);
        var k = (((slash ? x + y : x - y) + phase) % s + s) % s;
        return Band(k, thickness, highlight);
    }

    /// <summary>Duas tabelas de 256 entradas: o valor de um canal depois de uma faixa escura e de uma faixa de realce passarem por cima.</summary>
    public static (byte[] Dark, byte[] Light) LineLUTs(StoryLineBlend blend, double opacity, bool cross = false)
    {
        var @base = Math.Min(Math.Max(double.IsFinite(opacity) ? opacity : 0, 0), 1) * (cross ? StoryTexture.LineCrossBalance : 1);
        double aDark = @base, aLight = @base * StoryTexture.LineHighlightRatio;
        var dark = new byte[256];
        var light = new byte[256];
        for (var v = 0; v < 256; v++)
        {
            var b = v / 255.0;
            double darkTarget, lightTarget;
            if (blend == StoryLineBlend.HardLight)
            {
                darkTarget = 0;
                lightTarget = 1;
            }
            else
            {
                darkTarget = b < 0.5 ? 0 : 2 * b - 1;
                lightTarget = b < 0.5 ? 2 * b : 1;
            }
            byte Out(double target, double a) => (byte)Math.Min(Math.Max(R.Round((b + (target - b) * a) * 255), 0), 255);
            dark[v] = Out(darkTarget, aDark);
            light[v] = Out(lightTarget, aLight);
        }
        return (dark, light);
    }

    /// <summary>Desenha as linhas diagonais. Só os pixels das faixas mudam; o resto fica intacto.</summary>
    public static void ApplyLines(byte[] px, int W, int H, StoryParams p)
    {
        if (!(p.LineOpacity > 0) || W <= 0 || H <= 0 || px.Length < W * H * 4) return;
        if (p.LineStyle == StoryLineStyle.Tone)
        {
            ApplyToneLines(px, W, H, p);
            return;
        }
        if (p.LineStyle == StoryLineStyle.Stripe)
        {
            ApplyStripeLines(px, W, H, p);
            return;
        }
        var s = Math.Min(Math.Max(p.LineSpacing, 4), 64);
        var t = Math.Min(Math.Max(p.LineThickness, 1), s - 2);
        var h = StoryTexture.LineHighlightWidth(s, t);
        var useBack = p.LineDirection != StoryLineDirection.Slash;
        var useFwd = p.LineDirection != StoryLineDirection.Backslash;
        var cross = useBack && useFwd;
        var irr = double.IsFinite(p.LineIrregularity) ? Math.Min(Math.Max(p.LineIrregularity, 0), 1) : 0;
        if (irr > 0)
        {
            var luts = InkLevelLUTs(p.LineBlend, p.LineOpacity, cross);
            var seedFwd = cross ? (p.LineSeed ^ 0x9E3779B97F4A7C15UL) : p.LineSeed;
            if (useBack) InkIrregularLayer(px, W, H, s, t, h, irr, luts, false, p.LinePhase, p.LineSeed);
            if (useFwd) InkIrregularLayer(px, W, H, s, t, h, irr, luts, true, cross ? p.LinePhase2 : p.LinePhase, seedFwd);
            return;
        }
        var (ld, ll) = LineLUTs(p.LineBlend, p.LineOpacity, cross);
        var phaseBack = p.LinePhase;
        // no X a segunda diagonal tem fase própria; sozinha, a `/` usa a mesma fase da `\`
        var phaseFwd = cross ? p.LinePhase2 : p.LinePhase;
        for (var y = 0; y < H; y++)
        {
            var kb = (((phaseBack - y) % s) + s) % s;
            var kf = (((phaseFwd + y) % s) + s) % s;
            var o = y * W * 4;
            for (var x = 0; x < W; x++)
            {
                if (useBack)
                {
                    if (kb < t) { px[o] = ld[px[o]]; px[o + 1] = ld[px[o + 1]]; px[o + 2] = ld[px[o + 2]]; }
                    else if (kb < t + h) { px[o] = ll[px[o]]; px[o + 1] = ll[px[o + 1]]; px[o + 2] = ll[px[o + 2]]; }
                }
                if (useFwd)
                {
                    if (kf < t) { px[o] = ld[px[o]]; px[o + 1] = ld[px[o + 1]]; px[o + 2] = ld[px[o + 2]]; }
                    else if (kf < t + h) { px[o] = ll[px[o]]; px[o + 1] = ll[px[o + 1]]; px[o + 2] = ll[px[o + 2]]; }
                }
                kb++; if (kb == s) kb = 0;
                kf++; if (kf == s) kf = 0;
                o += 4;
            }
        }
    }

    // MARK: - Gravura irregular (beta.30)

    /// <summary>Passos de força da Gravura irregular: cada trecho usa a tabela mais próxima da própria força.</summary>
    public const int InkLevels = 32;

    /// <summary><see cref="LineLUTs"/> para cada força de 0 a <see cref="InkLevels"/>: [força][faixa escura, realce][valor], num vetor só.</summary>
    public static byte[] InkLevelLUTs(StoryLineBlend blend, double opacity, bool cross)
    {
        var outp = new byte[(InkLevels + 1) * 512];
        for (var i = 0; i <= InkLevels; i++)
        {
            var part = (double)i / InkLevels;
            var (dark, light) = LineLUTs(blend, opacity * part, cross);
            dark.CopyTo(outp, i * 512);
            light.CopyTo(outp, i * 512 + 256);
        }
        return outp;
    }

    /// <summary>Quantos px a linha anda dentro do próprio período (0 a <paramref name="room"/>): nunca encosta na vizinha.</summary>
    public static int InkShift(int line, int room, double r, ulong seed)
    {
        var span = (room + 1) * Wander(r);
        return Math.Min(room, (int)(Hash01(line, -7, seed) * span));
    }

    /// <summary>
    /// Uma família de linhas da Gravura com irregularidade: as faixas continuam em pixel exato a 45°, mas cada linha sai um
    /// pouco do lugar e é feita dos mesmos trechos do Tom (<see cref="ToneStrength"/>): força diferente, e alguns somem.
    /// </summary>
    public static void InkIrregularLayer(byte[] buf, int W, int H, int s, int t, int h, double r, byte[] lut, bool slash, int phase, ulong seed)
    {
        var room = Math.Max(0, s - t - h);
        const double segLen = StoryTexture.ToneSegmentLength;
        var diag = Math.Sqrt(0.5);
        for (var y = 0; y < H; y++)
        {
            var start = phase + (slash ? y : -y);
            var k = ((start % s) + s) % s;
            var line = (start - k) / s;
            var shift = InkShift(line, room, r, seed);
            var o = y * W * 4;
            for (var x = 0; x < W; x++)
            {
                var d = k - shift;
                if (d >= 0 && d < t + h)
                {
                    var along = (slash ? x - y : x + y) * diag;
                    var f = ToneStrength(line, along, segLen, r, seed);
                    var level = (int)R.Round(f * InkLevels);
                    if (level > 0)
                    {
                        var b = level * 512 + (d < t ? 0 : 256);
                        buf[o] = lut[b + buf[o]];
                        buf[o + 1] = lut[b + buf[o + 1]];
                        buf[o + 2] = lut[b + buf[o + 2]];
                    }
                }
                k++;
                if (k == s)
                {
                    k = 0;
                    line++;
                    shift = InkShift(line, room, r, seed);
                }
                o += 4;
            }
        }
    }

    // MARK: - Linhas no tom (beta.25)

    /// <summary>Número de 0 a 1 tirado de (a, b, semente): sempre o mesmo para os mesmos valores.</summary>
    public static double Hash01(int a, int b, ulong seed)
    {
        unchecked
        {
            var ka = (ulong)(long)a * 0x9E3779B97F4A7C15UL;
            var kb = (ulong)(long)b * 0xC2B2AE3D27D4EB4FUL;
            var h = seed + ka + kb;
            h ^= h >> 30;
            h *= 0xBF58476D1CE4E5B9UL;
            h ^= h >> 27;
            h *= 0x94D049BB133111EBUL;
            h ^= h >> 31;
            return (h >> 11) * (1.0 / 9_007_199_254_740_992.0);
        }
    }

    public static double Smoothstep(double e0, double e1, double x)
    {
        var t = Math.Min(Math.Max((x - e0) / (e1 - e0), 0), 1);
        return t * t * (3 - 2 * t);
    }

    /// <summary>Força do risco num trecho de uma linha (0 = falha). Sem irregularidade, sempre 1.</summary>
    public static double SegmentStrength(int line, int segment, double r, ulong seed)
    {
        if (!(r > 0)) return 1;
        // beta.30: uma fração r dos trechos some, em lugares sorteados pela semente (antes era 0,3·r)
        if (Hash01(line, segment, seed) < r) return 0;
        return 1 - r * 0.7 * Hash01(line, segment, seed ^ 0x5DEECE66UL);
    }

    /// <summary>beta.30: quanto do espaço livre a linha usa para sair do lugar: tudo a partir de 50% de irregularidade.</summary>
    public static double Wander(double r) => Math.Min(1, 2 * r);

    /// <summary>Perfil de uma linha no Tom: quanto o brilho muda a <paramref name="d"/> px do centro.</summary>
    public static double ToneProfile(double d, double t)
    {
        var half = t / 2;
        var dark = 1 - Smoothstep(half - 0.5, half + 0.5, Math.Abs(d));
        var glow = Math.Max(0, 1 - Math.Abs(d - (half + 1)) / 1.2);
        return -dark + 0.5 * glow;
    }

    /// <summary>Quanto da linha entra num pixel com luminância <paramref name="luma"/> (0 a 1).</summary>
    public static double ToneProtection(double luma) => 1 - Smoothstep(0.72, 0.97, luma);

    /// <summary>Multiplica R, G e B pelo mesmo fator (a cor fica a mesma, só o brilho muda).</summary>
    public static (byte R, byte G, byte B) ToneScale(byte r, byte g, byte b, double factor)
    {
        var f = Math.Max(factor, 0);
        if (f > 1)
        {
            double m = Math.Max(r, Math.Max(g, b));
            if (m > 0) f = Math.Min(f, 255 / m);
        }
        byte C(byte v) => (byte)Math.Min(Math.Max(R.Round(v * f), 0), 255);
        return (C(r), C(g), C(b));
    }

    public sealed record ToneGeometry(double Spacing, double Thickness, double Irregularity, double Sin, double Cos, double Amplitude,
        double MaxShift, double Reach);

    /// <summary>Linhas no tom da imagem (ângulo livre, borda suave, riscos irregulares).</summary>
    public static void ApplyToneLines(byte[] px, int W, int H, StoryParams p)
    {
        if (!(p.LineOpacity > 0) || W <= 0 || H <= 0 || px.Length < W * H * 4) return;
        var spacingPx = Math.Min(Math.Max(p.LineSpacing, 4), 64);
        double s = spacingPx;
        double t = Math.Min(Math.Max(p.LineThickness, 1), spacingPx - 2);
        var irr = double.IsFinite(p.LineIrregularity) ? p.LineIrregularity : 0;
        var r = Math.Min(Math.Max(irr, 0), 1);
        var angle = double.IsFinite(p.LineAngle) ? p.LineAngle : 45;
        var theta = Math.Min(Math.Max(angle, 10), 80) * Math.PI / 180;
        var sn = Math.Sin(theta);
        var cs = Math.Cos(theta);
        var useBack = p.LineDirection != StoryLineDirection.Slash;
        var useFwd = p.LineDirection != StoryLineDirection.Backslash;
        var cross = useBack && useFwd;
        var balance = cross ? StoryTexture.LineCrossBalance : 1;
        var amp = Math.Min(Math.Max(p.LineOpacity, 0), 0.6) * balance;
        // quanto cada linha pode andar para o lado sem encostar na vizinha
        var room = Math.Max(0, (s - t - 2) / 2);
        var maxShift = Wander(r) * room;
        var reach = t / 2 + 2.3;
        double phaseFwd = cross ? p.LinePhase2 : p.LinePhase;
        var seedFwd = cross ? (p.LineSeed ^ 0x9E3779B97F4A7C15UL) : p.LineSeed;
        var geo = new ToneGeometry(s, t, r, sn, cs, amp, maxShift, reach);
        if (useBack) ToneLayer(px, W, H, geo, false, p.LinePhase, p.LineSeed);
        if (useFwd) ToneLayer(px, W, H, geo, true, phaseFwd, seedFwd);
    }

    /// <summary>
    /// Uma família de linhas paralelas no tom. n: posição perpendicular às linhas · u: posição ao longo da linha.
    /// <c>\</c>: n = x·sen − y·cos, u = x·cos + y·sen · <c>/</c>: n = x·sen + y·cos, u = x·cos − y·sen.
    /// </summary>
    public static void ToneLayer(byte[] buf, int W, int H, ToneGeometry g, bool slash, double phase, ulong seed)
    {
        var s = g.Spacing;
        var ny = slash ? g.Cos : -g.Cos;
        var uy = slash ? -g.Sin : g.Sin;
        const double segLen = StoryTexture.ToneSegmentLength;
        for (var y = 0; y < H; y++)
        {
            var n = y * ny + phase;
            var u = y * uy;
            var o = y * W * 4;
            for (var x = 0; x < W; x++)
            {
                var q = n / s;
                var line = (int)Math.Floor(q);
                double shift = 0;
                if (g.MaxShift > 0)
                {
                    var hh = Hash01(line, -7, seed);
                    shift = (hh * 2 - 1) * g.MaxShift;
                }
                var frac = q - line;
                var d = frac * s - s / 2 - shift;
                if (Math.Abs(d) <= g.Reach)
                {
                    var profile = ToneProfile(d, g.Thickness);
                    var strength = ToneStrength(line, u, segLen, g.Irregularity, seed);
                    if (profile != 0 && strength > 0)
                    {
                        byte R0 = buf[o], G0 = buf[o + 1], B0 = buf[o + 2];
                        var lr = 0.299 * R0;
                        var lg = 0.587 * G0;
                        var lb = 0.114 * B0;
                        var luma = (lr + lg + lb) / 255;
                        var k = g.Amplitude * profile * strength * ToneProtection(luma);
                        if (k != 0)
                        {
                            var oc = ToneScale(R0, G0, B0, 1 + k);
                            buf[o] = oc.R;
                            buf[o + 1] = oc.G;
                            buf[o + 2] = oc.B;
                        }
                    }
                }
                n += g.Sin;
                u += g.Cos;
                o += 4;
            }
        }
    }

    /// <summary>Força do risco num ponto da linha: os trechos têm força própria e a passagem de um para o outro é suave.</summary>
    public static double ToneStrength(int line, double u, double segmentLength, double r, ulong seed)
    {
        if (!(r > 0)) return 1;
        var offset = Hash01(line, -3, seed) * 8;
        var a = u / segmentLength + offset;
        var j = (int)Math.Floor(a);
        var f = Smoothstep(0, 1, a - j);
        var s0 = SegmentStrength(line, j, r, seed);
        var s1 = SegmentStrength(line, j + 1, r, seed);
        return s0 + (s1 - s0) * f;
    }

    // MARK: - Listras suaves (beta.28)

    /// <summary>Passos da tabela da onda num período (potência de 2: o índice dá a volta com <c>&amp; (StripeWaveSteps − 1)</c>).</summary>
    public const int StripeWaveSteps = 1024;

    /// <summary>Uma volta da onda senoidal: faixa clara (positivo) e escura (negativo) com a mesma largura, sem borda dura.</summary>
    public static readonly double[] StripeWave = BuildStripeWave();

    /// <summary>Quanto da faixa CLARA entra conforme a luminância (0–255, já suavizada): nada no preto, 40% perto do branco.</summary>
    public static readonly double[] StripeLightWeight = BuildWeights(true);

    /// <summary>Quanto da faixa ESCURA entra conforme a luminância: nada no preto puro, sumindo nas luzes.</summary>
    public static readonly double[] StripeDarkWeight = BuildWeights(false);

    private static double[] BuildStripeWave()
    {
        var w = new double[StripeWaveSteps];
        for (var i = 0; i < StripeWaveSteps; i++) w[i] = Math.Sin(2 * Math.PI * i / StripeWaveSteps);
        return w;
    }

    private static double[] BuildWeights(bool light)
    {
        static double C(double v) => Math.Min(Math.Max(v, 0), 1);
        var w = new double[256];
        for (var v = 0; v < 256; v++)
        {
            var l = v / 255.0;
            w[v] = light ? C(l / 0.45) * Math.Max(0.4, C((1 - l) / 0.20)) : C((1 - l) / 0.30) * C(l / 0.08);
        }
        return w;
    }

    /// <summary>
    /// Luminância (0–255) suavizada por uma caixa de <paramref name="r"/> px nas duas direções. Serve só para o peso das listras
    /// (o desenho delas não é borrado).
    /// </summary>
    public static byte[] BlurredLuma(byte[] px, int W, int H, int r)
    {
        var n = W * H;
        if (W <= 0 || H <= 0 || px.Length < n * 4) return new byte[Math.Max(n, 0)];
        var lum = new int[n];
        for (var i = 0; i < n; i++)
        {
            var o = i * 4;
            lum[i] = (77 * px[o] + 150 * px[o + 1] + 29 * px[o + 2]) >> 8;
        }
        var outp = new byte[n];
        if (r <= 0)
        {
            for (var i = 0; i < n; i++) outp[i] = (byte)lum[i];
            return outp;
        }
        var win = 2 * r + 1;
        var tmp = new int[n];
        for (var y = 0; y < H; y++)
        {
            var row = y * W;
            var sum = 0;
            for (var k = -r; k <= r; k++) sum += lum[row + Math.Min(Math.Max(k, 0), W - 1)];
            for (var x = 0; x < W; x++)
            {
                tmp[row + x] = sum;
                sum += lum[row + Math.Min(x + r + 1, W - 1)] - lum[row + Math.Max(x - r, 0)];
            }
        }
        var area = win * win;
        for (var x = 0; x < W; x++)
        {
            var sum = 0;
            for (var k = -r; k <= r; k++) sum += tmp[Math.Min(Math.Max(k, 0), H - 1) * W + x];
            for (var y = 0; y < H; y++)
            {
                outp[y * W + x] = (byte)Math.Min(255, (sum + area / 2) / area);
                sum += tmp[Math.Min(y + r + 1, H - 1) * W + x] - tmp[Math.Max(y - r, 0) * W + x];
            }
        }
        return outp;
    }

    /// <summary>beta.30: divisa entre as listras <c>i − 1</c> e <c>i</c>, em períodos: anda até ±0,25·Wander(r) em volta de <c>i</c>.</summary>
    public static double StripeEdge(int i, double r, ulong seed)
    {
        var h = Hash01(i, -7, seed);
        return i + (h * 2 - 1) * 0.25 * Wander(r);
    }

    /// <summary>beta.30: percorre uma linha de pixels guardando a listra atual (as divisas só são recalculadas quando a listra muda).</summary>
    private struct StripeCursor
    {
        private readonly double _r;
        private readonly ulong _seed;
        private int _line;
        private double _lo, _hi;

        public StripeCursor(double n, double r, ulong seed)
        {
            _r = r;
            _seed = seed;
            var i = (int)Math.Floor(n);
            if (n < StripeEdge(i, r, seed)) i--;
            _line = i;
            _lo = StripeEdge(i, r, seed);
            _hi = StripeEdge(i + 1, r, seed);
        }

        /// <summary>Onda (−1 a 1) já com a força do trecho. <paramref name="n"/> só pode crescer de uma chamada para a outra.</summary>
        public double Value(double n, double u)
        {
            while (n >= _hi)
            {
                _line++;
                _lo = _hi;
                _hi = StripeEdge(_line + 1, _r, _seed);
            }
            var f = (n - _lo) / (_hi - _lo);
            var step = (int)Math.Floor(f * StripeWaveSteps) & (StripeWaveSteps - 1);
            return StripeWave[step] * ToneStrength(_line, u, StoryTexture.ToneSegmentLength, _r, _seed);
        }
    }

    /// <summary>
    /// Listras suaves e neutras (mesmo algoritmo de <c>applyStripeLines</c> no Mac): onda senoidal de período
    /// <c>LineSpacing</c> px a <c>LineAngle</c> graus; soma o MESMO valor em R, G e B (<c>LineOpacity · onda · peso · 255</c>),
    /// com o peso vindo da luminância suavizada ANTES das listras. No X as duas famílias somam no mesmo passo.
    /// beta.30: com irregularidade, cada listra tem a própria largura (<see cref="StripeEdge"/>) e trechos de força diferente, com falhas.
    /// </summary>
    public static void ApplyStripeLines(byte[] px, int W, int H, StoryParams p)
    {
        if (!(p.LineOpacity > 0) || W <= 0 || H <= 0 || px.Length < W * H * 4) return;
        double spacing = Math.Min(Math.Max(p.LineSpacing, 4), 64);
        var angle = double.IsFinite(p.LineAngle) ? p.LineAngle : 55;
        var theta = Math.Min(Math.Max(angle, 10), 80) * Math.PI / 180;
        var sn = Math.Sin(theta);
        var cs = Math.Cos(theta);
        var useBack = p.LineDirection != StoryLineDirection.Slash;
        var useFwd = p.LineDirection != StoryLineDirection.Backslash;
        var cross = useBack && useFwd;
        var balance = cross ? StoryTexture.LineCrossBalance : 1;
        var amp = Math.Min(Math.Max(p.LineOpacity, 0), 0.3) * balance * 255;
        var radius = Math.Max(1, (int)R.Round(spacing * 0.3));
        var luma = BlurredLuma(px, W, H, radius);
        const int mask = StripeWaveSteps - 1;
        var scale = StripeWaveSteps / spacing;
        var stepX = sn * scale;
        double phaseBack = p.LinePhase;
        double phaseFwd = cross ? p.LinePhase2 : p.LinePhase;
        var irr = double.IsFinite(p.LineIrregularity) ? Math.Min(Math.Max(p.LineIrregularity, 0), 1) : 0;
        if (irr > 0)
        {
            var seedFwd = cross ? (p.LineSeed ^ 0x9E3779B97F4A7C15UL) : p.LineSeed;
            for (var y = 0; y < H; y++)
            {
                var back = new StripeCursor((phaseBack - y * cs) / spacing, irr, p.LineSeed);
                var fwd = new StripeCursor((phaseFwd + y * cs) / spacing, irr, seedFwd);
                for (var x = 0; x < W; x++)
                {
                    var i = y * W + x;
                    int l = luma[i];
                    double w = 0;
                    if (useBack)
                    {
                        var v = back.Value((phaseBack - y * cs + x * sn) / spacing, x * cs + y * sn);
                        w += v * (v > 0 ? StripeLightWeight[l] : StripeDarkWeight[l]);
                    }
                    if (useFwd)
                    {
                        var v = fwd.Value((phaseFwd + y * cs + x * sn) / spacing, x * cs - y * sn);
                        w += v * (v > 0 ? StripeLightWeight[l] : StripeDarkWeight[l]);
                    }
                    if (w != 0)
                    {
                        var d = w * amp;
                        for (var c = 0; c < 3; c++)
                        {
                            var q = R.Round(px[i * 4 + c] + d);
                            px[i * 4 + c] = (byte)Math.Min(Math.Max(q, 0), 255);
                        }
                    }
                }
            }
            return;
        }
        var wave = StripeWave;
        var up = StripeLightWeight;
        var down = StripeDarkWeight;
        for (var y = 0; y < H; y++)
        {
            var nb = (phaseBack - y * cs) * scale;
            var nf = (phaseFwd + y * cs) * scale;
            var o = y * W * 4;
            var i = y * W;
            for (var x = 0; x < W; x++)
            {
                int l = luma[i];
                double w = 0;
                if (useBack)
                {
                    var v = wave[(int)Math.Floor(nb) & mask];
                    w += v * (v > 0 ? up[l] : down[l]);
                }
                if (useFwd)
                {
                    var v = wave[(int)Math.Floor(nf) & mask];
                    w += v * (v > 0 ? up[l] : down[l]);
                }
                if (w != 0)
                {
                    var d = w * amp;
                    for (var c = 0; c < 3; c++)
                    {
                        var xv = R.Round(px[o + c] + d);
                        px[o + c] = (byte)Math.Min(Math.Max(xv, 0), 255);
                    }
                }
                nb += stepX;
                nf += stepX;
                o += 4;
                i++;
            }
        }
    }

    // MARK: - Serrilhado das bordas

    /// <summary>Força da borda (diferença de luminância, 0–255) a partir da qual o serrilhado começa e onde chega ao máximo.</summary>
    public const int EdgeLow = 30;
    public const int EdgeHigh = 90;

    private static ulong Mix(ulong v)
    {
        unchecked
        {
            var z = v + 0x9E3779B97F4A7C15UL;
            z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL;
            z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL;
            return z ^ (z >> 31);
        }
    }

    /// <summary>Máscara de bordas (0–255): Sobel na luminância, depois uma dilatação de 2px.</summary>
    public static byte[] EdgeMask(byte[] px, int W, int H)
    {
        var n = W * H;
        if (W < 3 || H < 3 || px.Length < n * 4) return new byte[Math.Max(n, 0)];
        var lum = new byte[n];
        for (var i = 0; i < n; i++)
        {
            var o = i * 4;
            lum[i] = unchecked((byte)((77 * px[o] + 150 * px[o + 1] + 29 * px[o + 2]) >> 8));
        }
        var edge = new byte[n];
        for (var y = 1; y < H - 1; y++)
        {
            int r0 = (y - 1) * W, r1 = y * W, r2 = (y + 1) * W;
            for (var x = 1; x < W - 1; x++)
            {
                int tl = lum[r0 + x - 1], tc = lum[r0 + x], tr = lum[r0 + x + 1];
                int ml = lum[r1 + x - 1], mr = lum[r1 + x + 1];
                int bl = lum[r2 + x - 1], bc = lum[r2 + x], br = lum[r2 + x + 1];
                var gx = (tr + 2 * mr + br) - (tl + 2 * ml + bl);
                var gy = (bl + 2 * bc + br) - (tl + 2 * tc + tr);
                // um degrau de altura D dá |gx| = 4D, então /4 devolve a altura do degrau
                edge[r1 + x] = (byte)Math.Min(255, (Math.Abs(gx) + Math.Abs(gy)) / 4);
            }
        }
        const int radius = 2;
        var wide = new byte[n];
        for (var y = 0; y < H; y++)
        {
            var row = y * W;
            for (var x = 0; x < W; x++)
            {
                byte m = 0;
                int lo = Math.Max(0, x - radius), hi = Math.Min(W - 1, x + radius);
                for (var k = lo; k <= hi; k++) if (edge[row + k] > m) m = edge[row + k];
                wide[row + x] = m;
            }
        }
        var mask = new byte[n];
        for (var y = 0; y < H; y++)
        {
            int lo = Math.Max(0, y - radius), hi = Math.Min(H - 1, y + radius);
            for (var x = 0; x < W; x++)
            {
                byte v = 0;
                for (var k = lo; k <= hi; k++) if (wide[k * W + x] > v) v = wide[k * W + x];
                mask[y * W + x] = v;
            }
        }
        return mask;
    }

    /// <summary>Serrilhado: quebra a suavidade (anti-aliasing) só onde há borda forte. Fora das bordas, nada muda.</summary>
    public static void ApplyEdgeJitter(byte[] px, int W, int H, double level, ulong seed)
    {
        if (!(level > 0) || !double.IsFinite(level) || W < 8 || H < 8 || px.Length < W * H * 4) return;
        var L = Math.Min(level, 1);
        var mask = EdgeMask(px, W, H);

        var weight = new int[256];
        for (var v = 0; v < 256; v++)
            weight[v] = Math.Min(256, Math.Max(0, (v - EdgeLow) * 256 / (EdgeHigh - EdgeLow)));

        var f = 1 - 0.5 * L;
        var mapX = new int[W];
        var mapY = new int[H];
        for (var x = 0; x < W; x++) mapX[x] = Math.Min(W - 1, (int)R.Round((int)(x * f) / f));
        for (var y = 0; y < H; y++) mapY[y] = Math.Min(H - 1, (int)R.Round((int)(y * f) / f));

        var J = (int)R.Round(L * 3);
        var rowOff = new int[H];
        var colOff = new int[W];
        if (J > 0)
        {
            var span = (ulong)(2 * J + 1);
            unchecked
            {
                for (var y = 0; y < H; y++) rowOff[y] = (int)(Mix(seed ^ ((ulong)y * 0xD6E8FEB86659FD93UL)) % span) - J;
                for (var x = 0; x < W; x++) colOff[x] = (int)(Mix(~seed ^ ((ulong)x * 0xA24BAED4963EE407UL)) % span) - J;
            }
        }

        var src = (byte[])px.Clone();
        for (var y = 0; y < H; y++)
        {
            int ro = rowOff[y], sy0 = mapY[y];
            for (var x = 0; x < W; x++)
            {
                var w = weight[mask[y * W + x]];
                if (w == 0) continue;
                var sx = Math.Min(Math.Max(mapX[x] + ro, 0), W - 1);
                var sy = Math.Min(Math.Max(sy0 + colOff[x], 0), H - 1);
                var so = (sy * W + sx) * 4;
                var d = (y * W + x) * 4;
                for (var c = 0; c < 3; c++)
                    px[d + c] = (byte)((src[d + c] * (256 - w) + src[so + c] * w) >> 8);
            }
        }
    }

    // MARK: - Hash novo (beta.29)

    /// <summary>Quantos blocos mudam e o tamanho de cada um (alinhado aos blocos 16×16 do JPEG 4:2:0).</summary>
    public const int HashBlocks = 8;
    public const int HashBlockSize = 16;
    /// <summary>
    /// Quanto cada canal anda no bloco (em níveis de 0–255). ±2 num quadrado de 16 px é invisível, mas muda o
    /// coeficiente DC do JPEG mesmo com qualidade 93, então o arquivo sai com bytes (e hash) diferentes.
    /// </summary>
    public const int HashDelta = 2;

    /// <summary>
    /// Troca invisível de pixels para o arquivo ter um hash novo (MD5/SHA), diferente do original e de outra versão.
    /// Sorteia <see cref="HashBlocks"/> blocos de 16×16 (posição e sentido) a partir de <paramref name="seed"/> e soma ou tira
    /// <see cref="HashDelta"/> nos três canais de cada pixel do bloco (sem passar de 0 nem de 255: perto da ponta, anda para o
    /// outro lado). A mesma semente dá sempre os mesmos blocos, no Mac e no Windows.
    /// </summary>
    public static void ApplyHashNudge(byte[] px, int w, int h, ulong seed)
    {
        if (seed == 0 || w <= 0 || h <= 0 || px.Length < w * h * 4) return;
        var rng = new SeededRandom(seed);
        const int b = HashBlockSize, d = HashDelta;
        var cols = (ulong)Math.Max(1, w / b);
        var rows = (ulong)Math.Max(1, h / b);
        for (var n = 0; n < HashBlocks; n++)
        {
            var bx = (int)(rng.Next() % cols) * b;
            var by = (int)(rng.Next() % rows) * b;
            var up = (rng.Next() & 1) == 1;
            for (var y = by; y < Math.Min(by + b, h); y++)
            for (var x = bx; x < Math.Min(bx + b, w); x++)
            {
                var o = (y * w + x) * 4;
                for (var c = 0; c < 3; c++)
                {
                    int v = px[o + c];
                    px[o + c] = (byte)(up ? (v <= 255 - d ? v + d : v - d) : (v >= d ? v - d : v + d));
                }
            }
        }
    }
}

