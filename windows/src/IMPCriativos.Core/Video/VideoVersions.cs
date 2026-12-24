using System.Text;
using System.Text.Json.Serialization;
using IMPCriativos.Core.Story;

namespace IMPCriativos.Core.Video;

// 1.0.0-beta.35: versões de cada vídeo (capas × aberturas × ritmos × textos × trilhas) e o sorteio de combinações com seed.
// As mesmas contas de VideoVersions.swift (Mac), conferidas na paridade.

/// <summary>Uma combinação de capa, abertura, ritmo, textos e trilha (posições a partir de 0).</summary>
public sealed record VideoVersion(int Cover = 0, int Title = 0, int Call = 0, int Cta = 0, int Music = 0, int Opening = 0, int Pace = 0)
{
    public int this[VideoTextSlot slot] => slot switch { VideoTextSlot.Title => Title, VideoTextSlot.Call => Call, _ => Cta };
}

/// <summary>Sorteio que se repete: a mesma seed, o mesmo vídeo da lista e as mesmas opções dão sempre as mesmas combinações.</summary>
public static class VideoDraw
{
    public const int MaxSeed = 40;

    /// <summary>A seed como ela é usada. Campo vazio vale "1".</summary>
    public static string Clean(string? seed)
    {
        var s = (seed ?? "").Trim().Normalize(NormalizationForm.FormC);
        if (s.Length > MaxSeed) s = s[..MaxSeed].Trim();
        return s.Length == 0 ? "1" : s;
    }

    /// <summary>Uma seed nova, de seis números.</summary>
    public static string NewSeed() => Random.Shared.Next(100_000, 1_000_000).ToString(System.Globalization.CultureInfo.InvariantCulture);

    /// <summary>FNV-1a de 64 bits do texto em UTF-8.</summary>
    public static ulong Hash(string text)
    {
        var h = 0xCBF29CE484222325UL;
        foreach (var b in Encoding.UTF8.GetBytes(text)) h = unchecked((h ^ b) * 0x100000001B3UL);
        return h;
    }

    /// <summary>Cada vídeo da lista tem o seu sorteio, tirado da mesma seed.</summary>
    public static SeededRandom Generator(string? seed, int index) => new(Hash($"{Clean(seed)}:{index + 1}"));

    /// <summary>Número inteiro de 0 até <paramref name="n"/> − 1.</summary>
    public static int Int(int n, ref SeededRandom random) => (int)(random.Next() % (ulong)Math.Max(n, 1));

    public static List<int> Shuffled(int n, ref SeededRandom random)
    {
        var list = Enumerable.Range(0, Math.Max(n, 0)).ToList();
        for (var i = list.Count - 1; i > 0; i--)
        {
            var j = Int(i + 1, ref random);
            (list[i], list[j]) = (list[j], list[i]);
        }
        return list;
    }

    /// <summary>
    /// Sorteia <paramref name="count"/> combinações diferentes, na ordem em que são gravadas. <paramref name="sizes"/>: quantas opções há de cada coisa
    /// (a última muda mais rápido). Cada opção entra antes de alguma se repetir, então todas aparecem quando cabem.
    /// Faz algumas tentativas e fica com a que mais mistura as opções: se a capa 1 só saísse com a abertura 1, não daria para saber qual das duas fez diferença.
    /// </summary>
    public static List<int> Pick(IReadOnlyList<int> sizes, int count, string? seed, int index)
    {
        var total = sizes.Aggregate(1, (n, s) => n * s);
        var k = Math.Min(Math.Max(count, 0), total);
        var random = Generator(seed, index);
        var best = new List<int>();
        int most = -1, limit = 0;
        for (var i = 0; i < sizes.Count; i++)
            for (var j = i + 1; j < sizes.Count; j++)
                if (sizes[i] > 1 && sizes[j] > 1) limit += Math.Min(k, sizes[i] * sizes[j]);
        for (var attempt = 0; attempt < Attempts && most < limit; attempt++)
        {
            var picked = Try(sizes, total, k, ref random);
            var mixed = Mixed(picked, sizes);
            if (mixed <= most) continue;
            most = mixed;
            best = picked;
        }
        return best;
    }

    private const int Attempts = 40;

    /// <summary>Quantos pares diferentes de opções (capa com abertura, abertura com título…) aparecem juntos.</summary>
    public static int Mixed(IReadOnlyList<int> picked, IReadOnlyList<int> sizes)
    {
        var steps = new int[sizes.Count];
        for (int i = sizes.Count - 1, step = 1; i >= 0; step *= sizes[i], i--) steps[i] = step;
        var count = 0;
        for (var i = 0; i < sizes.Count; i++)
            for (var j = i + 1; j < sizes.Count; j++)
            {
                if (sizes[i] < 2 || sizes[j] < 2) continue;
                var seen = new bool[sizes[i] * sizes[j]];
                foreach (var n in picked)
                {
                    var pair = n / steps[i] % sizes[i] * sizes[j] + n / steps[j] % sizes[j];
                    if (seen[pair]) continue;
                    seen[pair] = true;
                    count++;
                }
            }
        return count;
    }

    private static List<int> Try(IReadOnlyList<int> sizes, int total, int k, ref SeededRandom random)
    {
        var columns = new List<List<int>>();
        foreach (var size in sizes)
        {
            // cada opção entra o mesmo número de vezes (ou uma a mais), em ordem embaralhada
            List<int> order = Shuffled(size, ref random), places = Shuffled(k, ref random);
            columns.Add(places.Select(p => order[p % size]).ToList());
        }
        var used = new SortedSet<int>();
        for (var i = 0; i < k; i++)
        {
            var number = 0;
            for (var c = 0; c < sizes.Count; c++) number = number * sizes[c] + columns[c][i];
            while (used.Contains(number)) number = Int(total, ref random);
            used.Add(number);
        }
        return used.ToList();
    }

    /// <summary>Tira da lista o que está perto demais de um valor anterior: duas opções quase iguais não valem um teste.</summary>
    public static List<double> Apart(IEnumerable<double> list, double gap)
    {
        var kept = new List<double>();
        foreach (var v in list) if (kept.All(k => Math.Abs(k - v) >= gap - 0.001)) kept.Add(v);
        return kept;
    }
}

public sealed partial class VideoOptions
{
    /// <summary>Capas em uso (só no modo Editar e com a chave ligada).</summary>
    [JsonIgnore] public List<string> Covers => Mode == VideoMode.Edit && CoverEnabled ? CoverFiles.Take(MaxCovers).ToList() : new List<string>();
    /// <summary>Trilhas em uso.</summary>
    [JsonIgnore] public List<string> Musics => UsesMusic ? MusicFiles.Take(MaxMusics).ToList() : new List<string>();
    /// <summary>Textos em uso num campo (só no modo Editar e com a chave ligada).</summary>
    public List<string> Written(VideoTextSlot slot) => Mode == VideoMode.Edit && this[slot].Enabled ? this[slot].Written : new List<string>();
    /// <summary>Pontos de início em uso, em segundos do original.</summary>
    [JsonIgnore] public List<double> Openings => Mode == VideoMode.Edit ? VideoDraw.Apart(MoreStarts.Take(MaxOpenings - 1).Prepend(TrimStart), OpeningGap) : new() { TrimStart };
    /// <summary>Velocidades em uso.</summary>
    [JsonIgnore] public List<double> Paces => Mode == VideoMode.Edit ? VideoDraw.Apart(MoreSpeeds.Take(MaxPaces - 1).Prepend(Speed), PaceGap) : new() { Speed };

    /// <summary>Ponto de partida de uma abertura nova: 2 s depois da última, ou o primeiro lugar livre.</summary>
    [JsonIgnore]
    public double NextStart
    {
        get
        {
            var list = MoreStarts.Prepend(TrimStart).ToList();
            var after = list.Max() + 2;
            if (after <= StartRange.Hi) return after;
            return Enumerable.Range(0, (int)StartRange.Hi + 1).Select(i => (double)i).FirstOrDefault(c => list.All(v => Math.Abs(v - c) >= OpeningGap));
        }
    }

    /// <summary>Velocidade de um ritmo novo: a primeira destas que ainda não está em uso.</summary>
    [JsonIgnore]
    public double NextSpeed
    {
        get
        {
            var list = MoreSpeeds.Prepend(Speed).ToList();
            foreach (var c in new[] { 1, 1.15, 1.3, 1.5, 0.85 }) if (list.All(v => Math.Abs(v - c) >= PaceGap - 0.001)) return c;
            return 2;
        }
    }

    private int CoverVersions => CoverUse == VideoCoverUse.All ? Math.Max(1, Covers.Count) : 1;
    /// <summary>Quantas opções há de cada coisa, da que muda por último para a que muda primeiro.</summary>
    private int[] Sizes => new[]
    {
        CoverVersions, Openings.Count, Paces.Count, Math.Max(1, Written(VideoTextSlot.Title).Count), Math.Max(1, Written(VideoTextSlot.Call).Count),
        Math.Max(1, Written(VideoTextSlot.Cta).Count), Math.Max(1, Musics.Count),
    };

    /// <summary>Todas as combinações possíveis de cada vídeo.</summary>
    [JsonIgnore] public int Combinations => Sizes.Aggregate(1, (n, s) => n * s);
    /// <summary>O sorteio só entra quando há mais combinações do que versões pedidas.</summary>
    [JsonIgnore] public bool Drawing => Mode == VideoMode.Edit && Draw && Combinations > Math.Max(DrawCount, 1);
    /// <summary>Quantos arquivos saem de cada vídeo.</summary>
    [JsonIgnore] public int Versions => Drawing ? Math.Max(DrawCount, 1) : Combinations;

    private static VideoVersion Combination(int number, int[] sizes)
    {
        var at = new int[sizes.Length];
        for (var i = sizes.Length - 1; i >= 0; i--)
        {
            at[i] = number % sizes[i];
            number /= sizes[i];
        }
        return new VideoVersion(at[0], at[3], at[4], at[5], at[6], at[1], at[2]);
    }

    /// <summary>As versões do vídeo na posição <paramref name="index"/> (a partir de 0), na ordem em que são gravadas: a capa muda por último.</summary>
    public List<VideoVersion> VersionsFor(int index)
    {
        var sizes = Sizes;
        var numbers = Drawing ? VideoDraw.Pick(sizes, Versions, Seed, index) : Enumerable.Range(0, sizes.Aggregate(1, (n, s) => n * s));
        return numbers.Select(n => Combination(n, sizes)).ToList();
    }

    /// <summary>As versões do primeiro vídeo.</summary>
    [JsonIgnore] public List<VideoVersion> VersionList => VersionsFor(0);

    /// <summary>A versão de número <paramref name="number"/> (a partir de 1) do vídeo na posição <paramref name="index"/>.</summary>
    public VideoVersion Version(int number, int index)
    {
        var at = Math.Clamp(number - 1, 0, Versions - 1);
        return Drawing ? VersionsFor(index)[at] : Combination(at, Sizes);
    }

    /// <summary>As opções com a abertura e o ritmo desta versão: é com elas que o vídeo é montado.</summary>
    public VideoOptions Resolved(VideoVersion v)
    {
        List<double> openings = Openings, paces = Paces;
        var o = Clone();
        o.TrimStart = openings[Math.Min(v.Opening, openings.Count - 1)];
        o.Speed = paces[Math.Min(v.Pace, paces.Count - 1)];
        o.MoreStarts = new();
        o.MoreSpeeds = new();
        return o;
    }

    /// <summary>Capa do vídeo na posição <paramref name="index"/> (a partir de 0).</summary>
    public string? CoverFor(VideoVersion v, int index)
    {
        var list = Covers;
        if (list.Count == 0) return null;
        return CoverUse == VideoCoverUse.All ? list[Math.Min(v.Cover, list.Count - 1)] : list[index % list.Count];
    }

    public string? TextFor(VideoVersion v, VideoTextSlot slot)
    {
        var list = Written(slot);
        return list.Count == 0 ? null : list[Math.Min(v[slot], list.Count - 1)];
    }

    public string? MusicFor(VideoVersion v)
    {
        var list = Musics;
        return list.Count == 0 ? null : list[Math.Min(v.Music, list.Count - 1)];
    }

    /// <summary>"12 versões (2 capas × 3 títulos × 2 trilhas)", "10 versões sorteadas de 48 (…)" ou vazio quando não há o que combinar.</summary>
    [JsonIgnore]
    public string VersionsText
    {
        get
        {
            var parts = new List<string>();
            if (CoverVersions > 1) parts.Add($"{CoverVersions} capas");
            if (Openings.Count > 1) parts.Add($"{Openings.Count} aberturas");
            if (Paces.Count > 1) parts.Add($"{Paces.Count} ritmos");
            foreach (var (slot, name) in new[] { (VideoTextSlot.Title, "títulos"), (VideoTextSlot.Call, "chamadas"), (VideoTextSlot.Cta, "CTAs") })
                if (Written(slot).Count > 1) parts.Add($"{Written(slot).Count} {name}");
            if (Musics.Count > 1) parts.Add($"{Musics.Count} trilhas");
            if (parts.Count == 0) return "";
            var count = !Drawing ? $"{Versions} versões" : Versions == 1 ? $"1 versão sorteada de {Combinations}" : $"{Versions} versões sorteadas de {Combinations}";
            return $"{count} ({string.Join(" × ", parts)})";
        }
    }

    /// <summary>"capa 2 · abertura 1 (3,5 s) · título 1", para a prévia.</summary>
    public string VersionLabel(VideoVersion v)
    {
        var parts = new List<string>();
        List<double> openings = Openings, paces = Paces;
        if (CoverVersions > 1) parts.Add($"capa {v.Cover + 1}");
        if (openings.Count > 1) parts.Add($"abertura {v.Opening + 1} ({VideoPlan.Plain(openings[Math.Min(v.Opening, openings.Count - 1)])} s)");
        if (paces.Count > 1) parts.Add($"ritmo {v.Pace + 1} ({VideoPlan.Plain(paces[Math.Min(v.Pace, paces.Count - 1)])}×)");
        foreach (var (slot, name) in new[] { (VideoTextSlot.Title, "título"), (VideoTextSlot.Call, "chamada"), (VideoTextSlot.Cta, "CTA") })
            if (Written(slot).Count > 1) parts.Add($"{name} {v[slot] + 1}");
        if (Musics.Count > 1) parts.Add($"trilha {v.Music + 1}");
        return string.Join(" · ", parts);
    }
}
