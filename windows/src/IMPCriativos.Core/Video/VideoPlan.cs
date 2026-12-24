using System.Globalization;
using IMPCriativos.Core.Story;

namespace IMPCriativos.Core.Video;

/// <summary>Erro que aparece na miniatura do vídeo, já em português.</summary>
public sealed class VideoFailure : Exception
{
    public VideoFailure(string message) : base(message) { }
}

/// <summary>Arquivos de um trabalho. Capa, logo e final em imagem já chegam como PNG (com a rotação aplicada).</summary>
public sealed record VideoSources
{
    public string Main { get; init; } = "";
    public VideoInfo Info { get; init; } = new();
    public string? Cover { get; init; }
    public (int W, int H) CoverSize { get; init; }
    public string? End { get; init; }
    /// <summary>Null quando o final é uma imagem.</summary>
    public VideoInfo? EndInfo { get; init; }
    public (int W, int H) EndSize { get; init; }
    public string? Logo { get; init; }
    /// <summary>Textos desta versão, já desenhados.</summary>
    public List<VideoTextPicture> Texts { get; init; } = new();
    /// <summary>Imagem da textura do Visual de filme.</summary>
    public string? Film { get; init; }
    public string? Music { get; init; }
}

public enum VideoMoment { Cover, Main, End }

/// <summary>
/// 1.0.0-beta.32: transforma as opções do Editor de vídeo nos argumentos do FFmpeg. Não lê disco nem abre programa:
/// a mesma entrada dá a mesma lista de argumentos no Mac (<c>VideoPlan.swift</c>) e aqui, conferida na paridade.
///
/// Cada trecho (capa, principal, final) passa para o mesmo tamanho, quadros por segundo, cor (BT.709) e som (48 kHz estéreo),
/// com a duração contada em quadros, e só depois é emendado. Assim a emenda não perde sincronia.
/// </summary>
public static class VideoPlan
{
    // MARK: - Números

    internal static string N(double v) => v.ToString("F3", CultureInfo.InvariantCulture);
    /// <summary>Número curto para textos: 1,15 · 0,5 · 2.</summary>
    public static string Plain(double v)
    {
        var s = N(v).TrimEnd('0').TrimEnd('.').Replace(".", ",");
        return s == "-0" ? "0" : s;
    }
    internal static string T(double v) => v.ToString("F6", CultureInfo.InvariantCulture);
    internal static int Round(double v) => (int)Math.Round(v, MidpointRounding.AwayFromZero);
    private static int Even(double v) => Math.Max(2, Round(v / 2) * 2);
    private static int EvenUp(double v) => Math.Max(2, (int)Math.Ceiling(v / 2 - 0.001) * 2);

    private static readonly (string Text, double Value)[] Rates =
    {
        ("24000/1001", 24000.0 / 1001), ("24", 24), ("25", 25), ("30000/1001", 30000.0 / 1001), ("30", 30),
        ("50", 50), ("60000/1001", 60000.0 / 1001), ("60", 60),
    };

    /// <summary>Quadros por segundo da saída: o padrão mais próximo do original (até 60), ou um número inteiro.</summary>
    public static (string Text, double Value) Rate(VideoInfo info, VideoRate rate)
    {
        if (rate == VideoRate.Fps30 || info.Fps <= 0) return ("30", 30);
        var best = Rates[0];
        foreach (var r in Rates) if (Math.Abs(r.Value - info.Fps) < Math.Abs(best.Value - info.Fps)) best = r;
        if (Math.Abs(best.Value - info.Fps) < 0.6 || info.Fps > 60) return best;
        var n = Math.Max(10, Round(info.Fps));
        return ($"{n}", n);
    }

    /// <summary>Tamanho da saída.</summary>
    public static (int W, int H) Size(VideoOptions o, VideoInfo info)
    {
        switch (o.Format)
        {
            case VideoFormat.Story: return (1080, 1920);
            case VideoFormat.Feed: return (1080, 1350);
            case VideoFormat.Square: return (1080, 1080);
            case VideoFormat.Wide: return (1920, 1080);
            default:
                var s = Math.Min(1, 1920.0 / Math.Max(Math.Max(info.Width, info.Height), 1));
                return (Even(info.Width * s), Even(info.Height * s));
        }
    }

    /// <summary>A saída é em pé, com os botões da Meta por cima?</summary>
    public static bool HasSafeArea((int W, int H) size) => size.W * 100 <= size.H * 60;

    private static readonly HashSet<string> Decodable = new() { "h264", "hevc", "vp8", "vp9", "mpeg4", "msmpeg4v3", "mpeg2video", "mjpeg", "prores" };

    /// <summary>Por que este arquivo não dá para usar, ou null.</summary>
    public static string? Problem(VideoInfo info, VideoMode mode)
    {
        if (!info.HasVideo) return "Este arquivo não tem imagem de vídeo.";
        if (mode == VideoMode.Edit && !Decodable.Contains(info.VideoCodec))
            return $"O vídeo usa o codec {info.VideoCodec.ToUpperInvariant()}, que o editor ainda não abre. Converta para H.264 ou use Só limpar.";
        return null;
    }

    // MARK: - Linha do tempo

    public sealed record Timeline
    {
        public int W { get; init; }
        public int H { get; init; }
        public string Rate { get; init; } = "30";
        public double Fps { get; init; } = 30;
        public int CoverFrames { get; init; }
        public int MainFrames { get; init; }
        public int EndFrames { get; init; }
        /// <summary>Quadros em que o principal e o final aparecem juntos (Dissolver).</summary>
        public int Overlap { get; init; }
        public VideoJoin Join { get; init; }
        /// <summary>O limite de duração encurtou o vídeo principal.</summary>
        public bool Shortened { get; init; }

        public int BodyFrames => CoverFrames + MainFrames;
        public int TotalFrames => BodyFrames + EndFrames - Overlap;
        /// <summary>Base de tempo da saída (1 quadro). Depois de emendar, os quadros são renumerados com ela (um <c>fps</c> ali comeria o último).</summary>
        public string TimeBase
        {
            get
            {
                var p = Rate.Split('/');
                return p.Length == 2 ? $"{p[1]}/{p[0]}" : $"1/{Rate}";
            }
        }

        public double Seconds(int frames) => frames / Fps;
        public double Duration => TotalFrames / Fps;
    }

    public static Timeline Plan(VideoOptions o, VideoSources s)
    {
        if (!s.Info.HasVideo) throw new VideoFailure("Este arquivo não tem imagem de vídeo.");
        var (w, h) = Size(o, s.Info);
        var (rate, fps) = Rate(s.Info, o.Rate);
        var available = s.Info.Duration - o.TrimStart - o.TrimEnd;
        if (available < 0.2) throw new VideoFailure($"O corte é maior que o vídeo, que tem {Clock(s.Info.Duration)}.");
        var main = Math.Max(1, Round(available / o.Speed * fps));
        var cover = 0;
        if (s.Cover != null)
            cover = o.CoverTime switch
            {
                VideoCoverTime.Frame => 1,
                VideoCoverTime.Half => Round(fps * 0.5),
                VideoCoverTime.One => Round(fps),
                _ => Round(fps * 2),
            };
        var end = 0;
        if (s.End != null) end = Math.Max(1, Round((s.EndInfo?.Duration ?? o.EndSeconds) * fps));
        // passagens precisam de pelo menos 1 segundo de cada lado
        var join = end >= Round(fps) && main >= Round(fps) ? o.Join : VideoJoin.Cut;
        var overlap = end > 0 && join == VideoJoin.Fade ? Round(fps * 0.5) : 0;
        var shortened = false;
        if (o.Limit.Seconds() is double limit)
        {
            var room = (int)Math.Floor(limit * fps + 0.001) - cover - end + overlap;
            if (room < Round(fps)) throw new VideoFailure($"A capa e o vídeo final já ocupam o limite de {o.Limit.Label()}.");
            if (main > room) { main = room; shortened = true; }
        }
        return new Timeline
        {
            W = w, H = h, Rate = rate, Fps = fps, CoverFrames = cover, MainFrames = main, EndFrames = end, Overlap = overlap,
            Join = end > 0 ? join : VideoJoin.Cut, Shortened = shortened,
        };
    }

    // MARK: - Filtros

    private const string SoundShape = "aresample=48000:async=1:first_pts=0,aformat=sample_fmts=fltp:channel_layouts=stereo";

    /// <summary>Conversão de cor da entrada para BT.709 SDR. Vídeo sem marcação: HD é BT.709, menor que isso é BT.601.</summary>
    private static string Color(VideoInfo? info)
    {
        var c = "";
        if (info != null && info.Matrix is "" or "unknown" or "unspecified" or "reserved")
            c += Math.Max(info!.Width, info.Height) >= 1280 ? ":in_color_matrix=bt709" : ":in_color_matrix=smpte170m";
        c += ":out_color_matrix=bt709:out_range=tv";
        if (info != null && info.IsHdr) c += ":out_primaries=bt709:out_transfer=bt709:intent=perceptual";
        return c;
    }

    private static string Hex(RGBColor c)
    {
        static int B(double v) => Math.Clamp(Round(v * 255), 0, 255);
        return string.Format(CultureInfo.InvariantCulture, "0x{0:X2}{1:X2}{2:X2}", B(c.R), B(c.G), B(c.B));
    }

    /// <summary>Encaixa uma entrada (vídeo ou imagem) no quadro, do jeito escolhido em Enquadramento.</summary>
    /// <remarks><paramref name="before"/>: filtros aplicados antes (zoom e espelho do vídeo principal), que não mudam a proporção.</remarks>
    private static string Fit(string input, string output, (int W, int H) source, VideoInfo? info, VideoOptions o, int w, int h, string before = "")
    {
        double sw = Math.Max(source.W, 1), sh = Math.Max(source.H, 1);
        var color = Color(info);
        var done = $",setsar=1,format=yuv420p[{output}]";
        // mesma proporção (até 1% de diferença): só redimensiona
        if (Math.Abs(sw / sh / ((double)w / h) - 1) < 0.01)
            return $"[{input}]{before}scale={w}:{h}:flags=lanczos{color}{done}";
        if (o.Fit == VideoFit.Cover)
        {
            var k = Math.Max(w / sw, h / sh);
            return $"[{input}]{before}scale={EvenUp(sw * k)}:{EvenUp(sh * k)}:flags=lanczos{color},crop={w}:{h}{done}";
        }
        var m = Math.Min(w / sw, h / sh);
        int fw = Math.Min(w, Even(sw * m)), fh = Math.Min(h, Even(sh * m));
        if (o.Fit == VideoFit.Solid)
            return $"[{input}]{before}scale={fw}:{fh}:flags=lanczos{color},format=yuv420p,pad={w}:{h}:(ow-iw)/2:(oh-ih)/2:color={Hex(o.BackColor)}{done}";
        // o fundo é feito num quarto do tamanho: fica igual e é bem mais rápido
        int bw = Even(w / 4.0), bh = Even(h / 4.0);
        var z = Math.Max(bw / (double)fw, bh / (double)fh);
        return $"[{input}]{before}scale={fw}:{fh}:flags=lanczos{color},format=yuv420p,split=2[{output}f][{output}b];" +
               $"[{output}b]scale={EvenUp(fw * z)}:{EvenUp(fh * z)},crop={bw}:{bh},gblur=sigma={N(bw * 0.04)},scale={w}:{h}:flags=bicubic,eq=brightness=-0.060[{output}g];" +
               $"[{output}g][{output}f]overlay=(W-w)/2:(H-h)/2{done}";
    }

    /// <summary>Zoom pelo centro e espelho do vídeo principal.</summary>
    private static string Turn(VideoOptions o)
    {
        var z = N(o.Zoom / 100);
        return (o.Zoom > 100 ? $"crop=iw/{z}:ih/{z}," : "") + (o.Mirror ? "hflip," : "");
    }

    /// <summary>Brilho, contraste, saturação, tons médios e nitidez (valores fixos, iguais em todos os vídeos).</summary>
    private static string Adjust(VideoOptions o)
    {
        var parts = new List<string>();
        if (o.Brightness != 0 || o.Contrast != 0 || o.Saturation != 0 || o.Gamma != 0)
            parts.Add($"eq=brightness={N(o.Brightness / 200)}:contrast={N(1 + o.Contrast / 100)}:saturation={N(1 + o.Saturation / 100)}"
                + (o.Gamma != 0 ? $":gamma={N(1 + o.Gamma / 100)}" : ""));
        if (o.Sharpen) parts.Add("unsharp=5:5:0.600:5:5:0.000");
        return string.Join(",", parts);
    }

    private static string Logo(string video, string logo, string output, VideoOptions o, int w, int h)
    {
        var safe = o.LogoSafe && HasSafeArea((w, h));
        var side = Round(w * (safe ? 0.06 : 0.04));
        var top = safe ? Round(h * 0.14) : side;
        var bottom = safe ? Round(h * 0.35) : side;
        var lw = Even(w * o.LogoSize / 100);
        var x = o.LogoPlace switch
        {
            VideoLogoPlace.TopLeft or VideoLogoPlace.BottomLeft => $"{side}",
            VideoLogoPlace.TopRight or VideoLogoPlace.BottomRight => $"W-w-{side}",
            _ => "(W-w)/2",
        };
        var y = o.LogoPlace switch
        {
            VideoLogoPlace.TopLeft or VideoLogoPlace.Top or VideoLogoPlace.TopRight => $"{top}",
            VideoLogoPlace.Center => "(H-h)/2",
            _ => $"H-h-{bottom}",
        };
        return $"[{logo}]format=rgba,colorchannelmixer=aa={N(o.LogoOpacity / 100)},scale={lw}:{Even(h * 0.4)}:force_original_aspect_ratio=decrease:flags=lanczos:out_color_matrix=bt709:out_range=tv,format=yuva420p[{output}l];" +
               $"[{video}][{output}l]overlay={x}:{y}[{output}]";
    }

    /// <summary>Quando um texto fica na tela, em segundos do trecho principal. Null se ele só entraria depois do fim.</summary>
    public static (double From, double To)? Span(VideoTextLayer l, double duration)
    {
        if (l.Start >= duration) return null;
        return (l.Start, l.Seconds > 0 ? Math.Min(l.Start + l.Seconds, duration) : duration);
    }

    /// <summary>Um texto por cima do vídeo. <paramref name="clock"/> é null no quadro solto da prévia, que já sabe que o texto está na tela.</summary>
    private static string Text(string video, int input, string output, VideoTextPicture p, VideoOptions o, int w, int h, (int W, int H) full, Timeline? clock)
    {
        var k = w / (double)Math.Max(full.W, 1);
        var room = VideoText.Area((w, h), o.TextSafe);
        var shape = $"[{input}:v]format=rgba,scale={Even(p.Size.W * k)}:{Even(p.Size.H * k)}:flags=lanczos:out_color_matrix=bt709:out_range=tv,format=yuva420p";
        string enable = "", x = "(W-w)/2", y = $"{N(room.Top)}+({N(room.Height)}-h)*{N(p.Layer.Position / 100)}";
        if (clock != null && Span(p.Layer, clock.Seconds(clock.MainFrames)) is { } span)
        {
            var (from, to) = span;
            var ends = p.Layer.Seconds > 0 && to < clock.Seconds(clock.MainFrames);
            // o salto surge no meio da tela: uma passagem curta tira o aparecimento seco
            var soft = p.Layer.Fade ? 0.3 : p.Layer.Entry == VideoTextEntry.Bounce ? 0.15 : 0;
            if (soft > 0)
            {
                shape += $",loop=loop=-1:size=1:start=0,fps={clock.Rate},trim=end_frame={clock.MainFrames},fade=t=in:st={T(from)}:d={N(soft)}:alpha=1";
                if (ends && p.Layer.Fade) shape += $",fade=t=out:st={T(Math.Max(from, to - 0.3))}:d=0.300:alpha=1";
            }
            if (from > 0 || ends) enable = $":enable='gte(t,{T(from)})" + (ends ? $"*lt(t,{T(to)})'" : "'");
            var u = $"(t-{T(from)})";
            // meio segundo, freando até parar no lugar
            if (p.Layer.Entry == VideoTextEntry.Slide) x = $"'(W-w)/2-(W+w)/2*pow(1-clip({u}/0.500,0,1),3)'";
            // cai de 12% da altura e quica duas vezes, cada vez menos, até 0,833 s
            if (p.Layer.Entry == VideoTextEntry.Bounce) y = $"'{y}-{N(h * 0.12)}*between({u},0,0.833)*exp(-4*{u})*abs(cos(9.425*{u}))'";
        }
        return shape + $"[{output}t];[{video}][{output}t]overlay={x}:{y}{enable}[{output}]";
    }

    /// <summary>Visual de filme: cor e vinheta, textura e grão. A poeira muda de lugar 12 vezes por segundo, num passeio fixo.</summary>
    private static (string Graph, string Last) Film(string video, int input, string output, VideoFilm f, bool textured, int w, int h)
    {
        string g = "", last = video;
        void Step(string filters, string name)
        {
            if (filters.Length == 0) return;
            g += $";[{last}]{filters}[{output}{name}]";
            last = output + name;
        }
        Step(f.Before, "f");
        if (textured && f.UsedTexture is { } kind)
        {
            var v = f.Level.Amount(f.TextureAmount) / 100;
            string shape = $"[{input}:v]format=rgba,colorchannelmixer=aa={N(kind == VideoFilmTexture.Dust ? 0.4 + 0.6 * v : 0.1 + 0.3 * v)},", place = "0:0";
            if (kind == VideoFilmTexture.Dust)
            {
                // a imagem (1440×2160) é maior que a tela, para sobrar espaço para o passeio
                var k = Math.Max(w * 1.3 / 1440, h * 1.1 / 2160);
                int tw = EvenUp(1440 * k), th = EvenUp(2160 * k);
                shape += $"scale={tw}:{th}:flags=lanczos:out_color_matrix=bt709:out_range=tv,format=yuva420p";
                place = $"x='-mod(floor(t*12)*137,{tw - w})':y='-mod(floor(t*12)*331,{th - h})'";
            }
            else shape += $"scale={w}:{h}:force_original_aspect_ratio=increase:flags=lanczos:out_color_matrix=bt709:out_range=tv,crop={w}:{h},format=yuva420p";
            g += $";{shape}[{output}m];[{last}][{output}m]overlay={place}[{output}n]";
            last = output + "n";
        }
        Step(f.After, "o");
        return (g, last);
    }

    /// <summary>Trecho principal enquadrado, com ajustes, visual de filme, logo e textos: <paramref name="input"/> → [<paramref name="output"/>].</summary>
    private static string MainPicture(string input, string output, VideoOptions o, VideoSources s, int w, int h, int logoInput, int filmInput,
        List<(int Input, VideoTextPicture Picture)> texts, Timeline? clock)
    {
        var g = Fit(input, output + "a", (s.Info.Width, s.Info.Height), s.Info, o, w, h, Turn(o));
        var last = output + "a";
        var adjust = Adjust(o);
        if (adjust.Length > 0)
        {
            g += $";[{last}]{adjust}[{output}c]";
            last = output + "c";
        }
        var look = Film(last, filmInput, output, o.Film, s.Film != null, w, h);
        g += look.Graph;
        last = look.Last;
        if (s.Logo != null)
        {
            g += ";" + Logo(last, $"{logoInput}:v", output + "d", o, w, h);
            last = output + "d";
        }
        var full = Size(o, s.Info);
        for (var i = 0; i < texts.Count; i++)
        {
            var next = $"{output}x{i}";
            g += ";" + Text(last, texts[i].Input, next, texts[i].Picture, o, w, h, full, clock);
            last = next;
        }
        return g + $";[{last}]null[{output}]";
    }

    // MARK: - Vídeo completo

    /// <summary>
    /// Argumentos para gravar um vídeo editado em <paramref name="output"/> (MP4).
    /// <paramref name="preview"/>: metade do tamanho e compressão rápida, para assistir antes de processar.
    /// </summary>
    public static List<string> Render(VideoOptions o, VideoSources s, string output, bool preview = false)
    {
        var t = Plan(o, s);
        int w = preview ? Even(t.W / 2.0) : t.W, h = preview ? Even(t.H / 2.0) : t.H;
        var a = new List<string> { "-hide_banner", "-nostdin", "-y", "-v", "error", "-progress", "pipe:1", "-nostats" };
        var inputs = 0;
        int Add(params string[] args) { a.AddRange(args); return inputs++; }

        var mainIn = Add("-ss", T(o.TrimStart), "-t", T(t.Seconds(t.MainFrames) * o.Speed + 0.1), "-i", s.Main);
        var coverIn = s.Cover != null ? Add("-framerate", t.Rate, "-i", s.Cover) : -1;
        var endIn = s.End == null ? -1 : s.EndInfo != null ? Add("-i", s.End) : Add("-framerate", t.Rate, "-i", s.End);
        var logoIn = s.Logo != null ? Add("-i", s.Logo) : -1;
        var texts = s.Texts.Where(p => Span(p.Layer, t.Seconds(t.MainFrames)) != null).Select(p => (Input: Add("-i", p.Path), Picture: p)).ToList();
        var filmIn = s.Film != null ? Add("-i", s.Film) : -1;
        var musicIn = s.Music != null && o.UsesMusic ? Add("-stream_loop", "-1", "-i", s.Music) : -1;

        var g = new List<string>();
        // imagem
        var speed = o.Speed != 1 ? $"setpts=PTS/{N(o.Speed)}," : "";
        g.Add($"[{mainIn}:{s.Info.VideoIndex}]{speed}fps={t.Rate}:start_time=0[m0]");
        g.Add(MainPicture("m0", "m1", o, s, w, h, logoIn, filmIn, texts, t));
        g.Add($"[m1]tpad=stop=-1:stop_mode=clone,trim=end_frame={t.MainFrames}[mv]");
        var body = "mv";
        if (coverIn >= 0)
        {
            g.Add(Fit($"{coverIn}:v", "c0", s.CoverSize, null, o, w, h));
            g.Add($"[c0]loop=loop=-1:size=1:start=0,fps={t.Rate},trim=end_frame={t.CoverFrames}[cv]");
            g.Add($"[cv][mv]concat=n=2:v=1:a=0,settb={t.TimeBase},setpts=N[bv]");
            body = "bv";
        }
        if (endIn >= 0)
        {
            var size = s.EndInfo != null ? (s.EndInfo.Width, s.EndInfo.Height) : s.EndSize;
            if (s.EndInfo != null)
            {
                g.Add($"[{endIn}:{s.EndInfo.VideoIndex}]fps={t.Rate}:start_time=0[e0]");
                g.Add(Fit("e0", "e1", size, s.EndInfo, o, w, h));
                g.Add($"[e1]tpad=stop=-1:stop_mode=clone,trim=end_frame={t.EndFrames}[ev]");
            }
            else
            {
                g.Add(Fit($"{endIn}:v", "e1", size, null, o, w, h));
                g.Add($"[e1]loop=loop=-1:size=1:start=0,fps={t.Rate},trim=end_frame={t.EndFrames}[ev]");
            }
            if (t.Join == VideoJoin.Fade)
            {
                g.Add($"[{body}][ev]xfade=transition=fade:duration={T(t.Seconds(t.Overlap))}:offset={T(t.Seconds(t.BodyFrames - t.Overlap))}[jv]");
            }
            else
            {
                var left = body;
                var right = "ev";
                if (t.Join == VideoJoin.Black)
                {
                    g.Add($"[{body}]fade=t=out:st={T(t.Seconds(t.BodyFrames) - 0.3)}:d=0.300[lv]");
                    g.Add("[ev]fade=t=in:st=0:d=0.300[rv]");
                    left = "lv";
                    right = "rv";
                }
                g.Add($"[{left}][{right}]concat=n=2:v=1:a=0,settb={t.TimeBase},setpts=N[jv]");
            }
            body = "jv";
        }
        g.Add($"[{body}]format=yuv420p,setsar=1[v]");

        // som
        var ownSound = s.Info.HasAudio && o.Sound is VideoSound.Keep or VideoSound.Mix;
        var endSound = endIn >= 0 && s.EndInfo is { HasAudio: true };
        var sound = o.Sound != VideoSound.Mute && ((ownSound && s.Info.HasAudio) || endSound || musicIn >= 0);
        if (sound)
        {
            var bodyTime = T(t.Seconds(t.BodyFrames));
            if (ownSound && s.Info.HasAudio)
            {
                var tempo = o.Speed != 1 ? $",atempo={N(o.Speed)}" : "";
                var voice = o.UsesVoice && o.Voice.Filters.Length > 0 ? "," + o.Voice.Filters : "";
                g.Add($"[{mainIn}:{s.Info.AudioIndex}]{SoundShape}{tempo}{voice},apad,atrim=end={T(t.Seconds(t.MainFrames))}[ma]");
            }
            else g.Add($"anullsrc=r=48000:cl=stereo,atrim=end={T(t.Seconds(t.MainFrames))}[ma]");
            var ba = "ma";
            if (coverIn >= 0)
            {
                g.Add($"anullsrc=r=48000:cl=stereo,atrim=end={T(t.Seconds(t.CoverFrames))}[ca]");
                g.Add("[ca][ma]concat=n=2:v=0:a=1[ba]");
                ba = "ba";
            }
            if (musicIn >= 0)
            {
                var fadeAt = T(Math.Max(0, t.Seconds(t.BodyFrames) - 0.8));
                g.Add($"[{musicIn}:a:0]{SoundShape},atrim=end={bodyTime},volume={N(o.MusicVolume / 100)},afade=t=out:st={fadeAt}:d=0.800[mu]");
                var music = "mu";
                if (ownSound && o.UsesVoice && o.Voice.Ducking.Length > 0)
                {
                    g.Add($"[{ba}]asplit=2[vo][vk]");
                    g.Add($"[mu][vk]{o.Voice.Ducking}[md]");
                    ba = "vo";
                    music = "md";
                }
                g.Add($"[{ba}][{music}]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.950:level=disabled[xa]");
                ba = "xa";
            }
            if (endIn >= 0)
            {
                var endTime = T(t.Seconds(t.EndFrames));
                g.Add(endSound
                    ? $"[{endIn}:{s.EndInfo!.AudioIndex}]{SoundShape},apad,atrim=end={endTime}[ea]"
                    : $"anullsrc=r=48000:cl=stereo,atrim=end={endTime}[ea]");
                if (t.Join == VideoJoin.Fade)
                {
                    g.Add($"[{ba}][ea]acrossfade=d={T(t.Seconds(t.Overlap))}[ja]");
                }
                else
                {
                    var left = ba;
                    var right = "ea";
                    if (t.Join == VideoJoin.Black)
                    {
                        g.Add($"[{ba}]afade=t=out:st={T(t.Seconds(t.BodyFrames) - 0.3)}:d=0.300[la]");
                        g.Add("[ea]afade=t=in:st=0:d=0.300[ra]");
                        left = "la";
                        right = "ra";
                    }
                    g.Add($"[{left}][{right}]concat=n=2:v=0:a=1[ja]");
                }
                ba = "ja";
            }
            g.Add($"[{ba}]{(o.LevelSound ? "loudnorm=I=-14:TP=-1.5:LRA=11," : "")}aresample=48000,atrim=end={T(t.Duration)}[a]");
        }

        a.AddRange(new[] { "-filter_complex", string.Join(";", g), "-map", "[v]" });
        if (sound) a.AddRange(new[] { "-map", "[a]" });
        else a.Add("-an");

        var (crf, max) = o.Quality switch { VideoQuality.Light => (26, 4), VideoQuality.Standard => (21, 10), _ => (17, 20) };
        a.AddRange(new[] { "-c:v", "libx264", "-preset", preview ? "ultrafast" : "medium", "-crf", preview ? "28" : $"{crf}" });
        if (!preview) a.AddRange(new[] { "-profile:v", "high", "-maxrate", $"{max}M", "-bufsize", $"{max * 2}M" });
        a.AddRange(new[] { "-pix_fmt", "yuv420p", "-g", $"{Round(t.Fps * 2)}", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv" });
        if (sound) a.AddRange(new[] { "-c:a", "aac", "-b:a", "160k", "-ar", "48000", "-ac", "2" });
        a.AddRange(new[] { "-map_chapters", "-1" });
        if (o.CleanMetadata || preview)
        {
            a.AddRange(CleanFlags);
            // o nome do codificador e as mensagens SEI da x264 também saem
            a.AddRange(new[] { "-metadata:s:v:0", "encoder=H.264", "-bsf:v", "filter_units=remove_types=6", "-movflags", "+faststart" });
        }
        else
        {
            a.AddRange(new[] { "-map_metadata", $"{mainIn}", "-movflags", "+faststart+use_metadata_tags" });
        }
        a.AddRange(new[] { "-f", "mp4", output });
        return a;
    }

    private static readonly string[] CleanFlags = { "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:v", "+bitexact", "-flags:a", "+bitexact" };

    // MARK: - Só limpar

    /// <summary>Contêiner da cópia sem recodificar: MP4 quando o conteúdo cabe nele; senão, o do próprio formato.</summary>
    public static (string Ext, string Muxer) CleanContainer(VideoInfo info)
    {
        var a = info.AudioCodec;
        if (info.VideoCodec is "h264" or "hevc" or "mpeg4" && a is null or "aac" or "mp3" or "ac3" or "eac3" or "alac") return ("mp4", "mp4");
        if (info.VideoCodec is "vp8" or "vp9" or "av1" && a is null or "opus" or "vorbis") return ("webm", "webm");
        if (info.VideoCodec is "h264" or "hevc" or "mpeg4" or "prores" or "mjpeg") return ("mov", "mov");
        return ("mkv", "matroska");
    }

    /// <summary>Copia imagem e som sem recodificar, só trocando o contêiner e deixando os metadados para trás.</summary>
    public static List<string> Clean(VideoInfo info, string input, string output)
    {
        if (!info.HasVideo) throw new VideoFailure("Este arquivo não tem imagem de vídeo.");
        var a = new List<string>
        {
            "-hide_banner", "-nostdin", "-y", "-v", "error", "-progress", "pipe:1", "-nostats", "-i", input, "-map", $"0:{info.VideoIndex}",
        };
        if (info.AudioIndex is int audio) a.AddRange(new[] { "-map", $"0:{audio}" });
        a.AddRange(new[] { "-c", "copy", "-map_chapters", "-1" });
        a.AddRange(CleanFlags);
        if (info.VideoCodec == "h264") a.AddRange(new[] { "-bsf:v", "filter_units=remove_types=6" });
        var (_, muxer) = CleanContainer(info);
        if (info.VideoCodec == "hevc" && muxer is "mp4" or "mov") a.AddRange(new[] { "-tag:v", "hvc1" });
        if (muxer is "mp4" or "mov") a.AddRange(new[] { "-movflags", "+faststart" });
        a.AddRange(new[] { "-f", muxer, output });
        return a;
    }

    // MARK: - Quadros soltos

    private static readonly string[] PngOut = { "-frames:v", "1", "-c:v", "png", "-f", "image2pipe", "pipe:1" };

    /// <summary>Um quadro do original, para a miniatura e para o "Antes".</summary>
    public static List<string> SourceFrame(VideoInfo info, string input, double time, int maxSide)
    {
        var k = Math.Min(1, maxSide / (double)Math.Max(Math.Max(info.Width, info.Height), 1));
        var a = new List<string>
        {
            "-hide_banner", "-nostdin", "-v", "error", "-ss", T(Math.Max(0, Math.Min(time, info.Duration - 0.1))), "-i", input, "-filter_complex",
            $"[0:{info.VideoIndex}]scale={Even(info.Width * k)}:{Even(info.Height * k)}{Color(info)},setsar=1,format=yuv420p,scale=in_color_matrix=bt709:in_range=tv,format=rgb24[v]", "-map", "[v]",
        };
        a.AddRange(PngOut);
        return a;
    }

    /// <summary>Um quadro do resultado, com o mesmo caminho do arquivo final. <paramref name="time"/> conta do começo do trecho.</summary>
    public static List<string> ResultFrame(VideoMoment moment, VideoOptions o, VideoSources s, double time, int divide = 2)
    {
        var size = Size(o, s.Info);
        int w = Even(size.W / (double)divide), h = Even(size.H / (double)divide);
        var a = new List<string> { "-hide_banner", "-nostdin", "-v", "error" };
        string g;
        if (moment == VideoMoment.Cover && s.Cover != null)
        {
            a.AddRange(new[] { "-i", s.Cover });
            g = Fit("0:v", "p", s.CoverSize, null, o, w, h);
        }
        else if (moment == VideoMoment.End && s.End != null)
        {
            if (s.EndInfo != null)
            {
                a.AddRange(new[] { "-ss", T(Math.Max(0, Math.Min(time, s.EndInfo.Duration - 0.1))), "-i", s.End });
                g = Fit($"0:{s.EndInfo.VideoIndex}", "p", (s.EndInfo.Width, s.EndInfo.Height), s.EndInfo, o, w, h);
            }
            else
            {
                a.AddRange(new[] { "-i", s.End });
                g = Fit("0:v", "p", s.EndSize, null, o, w, h);
            }
        }
        else
        {
            var at = Math.Max(0, Math.Min(o.TrimStart + time * o.Speed, s.Info.Duration - 0.1));
            a.AddRange(new[] { "-ss", T(at), "-i", s.Main });
            if (s.Logo != null) a.AddRange(new[] { "-i", s.Logo });
            var length = Math.Max(0.1, (s.Info.Duration - o.TrimStart - o.TrimEnd) / o.Speed);
            var texts = new List<(int Input, VideoTextPicture Picture)>();
            foreach (var p in s.Texts)
            {
                if (Span(p.Layer, length) is not { } on || time < on.From || (time >= on.To && on.To < length)) continue;
                a.AddRange(new[] { "-i", p.Path });
                texts.Add(((s.Logo == null ? 1 : 2) + texts.Count, p));
            }
            var filmIn = (s.Logo == null ? 1 : 2) + texts.Count;
            if (s.Film != null) a.AddRange(new[] { "-i", s.Film });
            g = MainPicture($"0:{s.Info.VideoIndex}", "p", o, s, w, h, 1, filmIn, texts, null);
        }
        a.AddRange(new[] { "-filter_complex", g + ";[p]scale=in_color_matrix=bt709:in_range=tv,format=rgb24[v]", "-map", "[v]" });
        a.AddRange(PngOut);
        return a;
    }

    /// <summary>A capa enquadrada, em JPG, para subir como miniatura do anúncio.</summary>
    public static List<string> CoverImage(VideoOptions o, VideoSources s, string output)
    {
        var (w, h) = Size(o, s.Info);
        return new List<string>
        {
            "-hide_banner", "-nostdin", "-y", "-v", "error", "-i", s.Cover ?? "", "-filter_complex",
            Fit("0:v", "p", s.CoverSize, null, o, w, h) + ";[p]scale=in_color_matrix=bt709:in_range=tv:out_color_matrix=smpte170m:out_range=pc,format=yuvj420p[v]",
            "-map", "[v]", "-frames:v", "1", "-c:v", "mjpeg", "-q:v", "2", "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:v", "+bitexact",
            "-f", "image2", "-update", "1", output,
        };
    }

    // MARK: - Textos

    /// <summary>0:07, 1:23.</summary>
    public static string Clock(double seconds)
    {
        var s = Math.Max(0, Round(seconds));
        return $"{s / 60}:{s % 60:00}";
    }

    public static string Megabytes(long bytes)
    {
        var mb = bytes / 1048576.0;
        return (mb >= 10 ? mb.ToString("F0", CultureInfo.InvariantCulture) : mb.ToString("F1", CultureInfo.InvariantCulture)).Replace(".", ",") + " MB";
    }

    /// <summary>Dados do arquivo original em uma linha.</summary>
    public static string Describe(VideoInfo info)
    {
        var parts = new List<string> { $"{info.Width}×{info.Height}", Clock(info.Duration) };
        if (info.Fps > 0) parts.Add($"{Round(info.Fps)} fps");
        if (info.Bytes > 0) parts.Add(Megabytes(info.Bytes));
        parts.Add(info.HasAudio ? "com som" : "sem som");
        return string.Join(" · ", parts);
    }

    /// <summary>O que vai sair, em uma linha.</summary>
    public static string Describe(VideoOptions o, VideoSources s)
    {
        if (o.Mode == VideoMode.Clean)
            return $"Cópia sem recodificar em {CleanContainer(s.Info).Ext.ToUpperInvariant()}, sem metadados e com hash novo.";
        var t = Plan(o, s);
        var parts = new List<string> { $"{t.W}×{t.H}", Clock(t.Duration), $"{Round(t.Fps)} fps" };
        if (t.CoverFrames > 0) parts.Add($"capa de {o.CoverTime.Label()}");
        if (t.EndFrames > 0) parts.Add($"final de {Clock(t.Seconds(t.EndFrames))}");
        if (s.Texts.Count > 0) parts.Add(s.Texts.Count == 1 ? "1 texto" : $"{s.Texts.Count} textos");
        if (o.Film.Level != VideoLevel.Off) parts.Add("visual de filme");
        if (o.UsesVoice && s.Info.HasAudio) parts.Add("voz tratada");
        if (o.Speed != 1) parts.Add($"{Plain(o.Speed)}×");
        parts.Add(o.CleanMetadata ? "sem metadados" : "com os metadados do original");
        return string.Join(" · ", parts);
    }

    /// <summary>1.0.0-beta.35: o que foi ajustado, com os valores, em uma linha do relatório. Recebe as opções já com a abertura e o ritmo da versão.</summary>
    public static string Adjustments(VideoOptions o)
    {
        if (o.Mode == VideoMode.Clean) return "só limpeza, sem recodificar";
        static string Signed(double v) => (v > 0 ? "+" : "−") + Plain(Math.Abs(v)) + "%";
        var parts = new List<string> { $"formato {o.Format.Label()}", o.Fit.Label().ToLowerInvariant() };
        if (o.TrimEnd > 0) parts.Add($"{Plain(o.TrimEnd)} s a menos no fim");
        if (o.Limit != VideoLimit.None) parts.Add($"até {o.Limit.Label()}");
        foreach (var (name, v) in new[] { ("brilho", o.Brightness), ("contraste", o.Contrast), ("saturação", o.Saturation), ("tons médios", o.Gamma) })
            if (v != 0) parts.Add($"{name} {Signed(v)}");
        if (o.Sharpen) parts.Add("mais nitidez");
        if (o.Zoom > 100) parts.Add($"zoom {Plain(o.Zoom)}%");
        if (o.Mirror) parts.Add("espelhado");
        var f = o.Film;
        if (f.Level != VideoLevel.Off)
        {
            var own = f.Level == VideoLevel.Custom ? $", cor {Plain(f.TintAmount)}, vinheta {Plain(f.Vignette)}, textura {Plain(f.TextureAmount)}, grão {Plain(f.Grain)}" : "";
            parts.Add($"visual de filme {f.Level.Label()} ({f.Tint.Label()}, {f.Texture.Label()}{own})");
        }
        if (o.UsesVoice)
        {
            var own = o.Voice.Level == VideoLevel.Custom ? $" (chiado {Plain(o.Voice.Denoise)}, clareza {Plain(o.Voice.Clarity)}, trilha {Plain(o.Voice.Duck)})" : "";
            parts.Add($"voz e som {o.Voice.Level.Label()}{own}");
        }
        foreach (var slot in VideoLabels.All<VideoTextSlot>())
            if (o.Written(slot).Count > 0 && o[slot].Entry != VideoTextEntry.None) parts.Add($"{slot.Label()} com entrada {o[slot].Entry.Label()}");
        if (o.UsesLogo) parts.Add("logo ou selo");
        parts.Add(o.Sound == VideoSound.Mute ? "sem som" : $"som: {o.Sound.Label()}" + (o.UsesMusic ? $" a {Plain(o.MusicVolume)}%" : ""));
        if (o.LevelSound && o.Sound != VideoSound.Mute) parts.Add("volume nivelado");
        if (o.Rate == VideoRate.Fps30) parts.Add("30 fps");
        parts.Add($"qualidade {o.Quality.Label()}");
        parts.Add(o.CleanMetadata ? "sem metadados" : "metadados mantidos");
        return string.Join(" · ", parts);
    }

    /// <summary>Avisos sobre um vídeo com as opções atuais.</summary>
    public static List<string> Notes(VideoOptions o, VideoSources s)
    {
        var notes = new List<string>();
        if (o.Mode == VideoMode.Clean) return notes;
        var t = Plan(o, s);
        double k = o.Fit == VideoFit.Cover ? Math.Max(t.W / (double)s.Info.Width, t.H / (double)s.Info.Height)
            : Math.Min(t.W / (double)s.Info.Width, t.H / (double)s.Info.Height);
        if (k > 1.6) notes.Add($"Resolução baixa ({s.Info.Width}×{s.Info.Height}): a imagem vai ser ampliada e pode ficar borrada.");
        if (s.Info.IsHdr) notes.Add("Vídeo em HDR: as cores passam para SDR, o padrão dos anúncios.");
        if (t.Shortened) notes.Add($"Passa do limite de {o.Limit.Label()}: o vídeo principal fica com {Clock(t.Seconds(t.MainFrames))}.");
        foreach (var p in s.Texts.Where(p => Span(p.Layer, t.Seconds(t.MainFrames)) == null))
            notes.Add($"O texto de {p.Slot.Label()} não aparece: ele entra em {Clock(p.Layer.Start)} e o vídeo principal tem {Clock(t.Seconds(t.MainFrames))}.");
        if (!s.Info.HasAudio && o.Sound == VideoSound.Keep) notes.Add("O original não tem som.");
        return notes;
    }
}

public static class VideoNames
{
    /// <summary>O que diferencia uma versão das outras: <c>_capa2_titulo1_trilha3</c>. Só entra o que tem mais de uma opção.</summary>
    public static string Tail(VideoOptions o, VideoVersion v)
    {
        var tail = CoverTail(o, v);
        if (o.Openings.Count > 1) tail += $"_abertura{v.Opening + 1}";
        if (o.Paces.Count > 1) tail += $"_ritmo{v.Pace + 1}";
        foreach (var slot in VideoLabels.All<VideoTextSlot>())
            if (o.Written(slot).Count > 1) tail += $"_{slot.Tag()}{v[slot] + 1}";
        if (o.Musics.Count > 1) tail += $"_trilha{v.Music + 1}";
        return tail;
    }

    /// <summary>Só a parte da capa, para o JPG dela.</summary>
    public static string CoverTail(VideoOptions o, VideoVersion v) => o.CoverUse == VideoCoverUse.All && o.Covers.Count > 1 ? $"_capa{v.Cover + 1}" : "";

    /// <summary>Nome de um arquivo, sem extensão: <c>video_001</c>, <c>video_001_capa2</c> ou o nome original.</summary>
    public static string Base(int index, int total, VideoOptions o, string original, string tail = "")
    {
        if (o.Naming == VideoNaming.Original) return StoryNames.CleanPrefix(original, "video") + tail;
        var width = Math.Max(3, Math.Max(total, 1).ToString(CultureInfo.InvariantCulture).Length);
        return $"{StoryNames.CleanPrefix(o.Prefix, "video")}_{Math.Max(index, 0).ToString(CultureInfo.InvariantCulture).PadLeft(width, '0')}{tail}";
    }

    /// <summary>Dois arquivos com o mesmo nome (de pastas diferentes): o segundo ganha _2.</summary>
    public static string Unique(string name, ISet<string> used)
    {
        var o = name;
        for (var n = 2; !used.Add(o); n++) o = $"{name}_{n}";
        return o;
    }
}
