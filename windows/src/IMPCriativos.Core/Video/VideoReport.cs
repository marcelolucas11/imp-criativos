using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace IMPCriativos.Core.Video;

public sealed record VideoHashes(string Sha256 = "", string Md5 = "");

/// <summary>Uma linha da conferência: o original, o arquivo novo, os hashes e o que sobrou de metadados.</summary>
public sealed record VideoReportRow
{
    public string Source { get; init; } = "";
    public string Output { get; init; } = "";
    public VideoHashes Before { get; init; } = new();
    public VideoHashes After { get; init; } = new();
    /// <summary>A limpeza estava ligada?</summary>
    public bool Cleaned { get; init; } = true;
    /// <summary>Metadados que sobraram no arquivo novo.</summary>
    public List<string> Leftovers { get; init; } = new();
    /// <summary>Por que a conferência não terminou, ou null.</summary>
    public string? Problem { get; init; }
    /// <summary>1.0.0-beta.35: o que esta versão usou, na ordem de <see cref="VideoReport.Columns"/>.</summary>
    public List<string> Applied { get; init; } = new();

    /// <summary>"Capa: a.png · Abertura: 3,5 s · …", para a janela do relatório.</summary>
    public string Choices => string.Join(" · ", VideoReport.Columns.Zip(Applied, (name, value) => (name, value)).Where(p => p.value.Length > 0).Select(p => $"{p.name}: {p.value}"));

    public bool NewHash => Problem == null && Before.Sha256 != After.Sha256 && Before.Md5 != After.Md5;
    public bool Fine => NewHash && (!Cleaned || Leftovers.Count == 0);

    public string Metadata => Problem != null ? "Não conferido: " + Problem
        : !Cleaned ? "Mantidos (limpeza desligada)"
        : Leftovers.Count == 0 ? "Limpos" : "Sobrou: " + string.Join(", ", Leftovers);
}

/// <summary>
/// 1.0.0-beta.33: conferência depois do lote. Compara o arquivo original com o novo (SHA-256 e MD5) e lê de volta os metadados com o ffprobe.
/// Os textos e a planilha são os mesmos de VideoReport.swift (Mac).
/// </summary>
public static class VideoReport
{
    public const string FileName = "relatorio.csv";

    /// <summary>Colunas com o que cada versão usou, depois das de hash e metadados.</summary>
    public static readonly string[] Columns = { "Seed", "Capa", "Abertura", "Velocidade", "Título", "Chamada", "CTA", "Trilha", "Final", "Ajustes" };

    /// <summary>O que a versão <paramref name="v"/> do vídeo na posição <paramref name="index"/> usou, na ordem de <see cref="Columns"/>.</summary>
    public static List<string> Applied(VideoOptions o, VideoVersion v, int index)
    {
        static string File(string? path) => path == null ? "" : path.Split('/', '\\')[^1];
        string Line(VideoTextSlot slot) => (o.TextFor(v, slot) ?? "").Replace("\r\n", " ").Replace("\n", " ");
        var r = o.Resolved(v);
        if (o.Mode == VideoMode.Clean) return Columns.Select((_, i) => i == Columns.Length - 1 ? VideoPlan.Adjustments(r) : "").ToList();
        return new()
        {
            o.Drawing ? $"{VideoDraw.Clean(o.Seed)} (vídeo {index + 1})" : "", File(o.CoverFor(v, index)), $"{VideoPlan.Plain(r.TrimStart)} s", $"{VideoPlan.Plain(r.Speed)}×",
            Line(VideoTextSlot.Title), Line(VideoTextSlot.Call), Line(VideoTextSlot.Cta), File(o.MusicFor(v)), o.UsesEnd ? File(o.EndFile) : "", VideoPlan.Adjustments(r),
        };
    }

    /// <summary>Lê o arquivo em pedaços: vídeo grande não vai inteiro para a memória.</summary>
    public static async Task<VideoHashes> Hashes(string path, CancellationToken ct = default)
    {
        if (!File.Exists(path)) throw new VideoFailure("O arquivo não está mais no lugar.");
        using var sha = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        using var md5 = IncrementalHash.CreateHash(HashAlgorithmName.MD5);
        await using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, 1 << 16, useAsync: true);
        var part = new byte[1 << 20];
        int n;
        while ((n = await file.ReadAsync(part, ct).ConfigureAwait(false)) > 0)
        {
            sha.AppendData(part, 0, n);
            md5.AppendData(part, 0, n);
        }
        return new VideoHashes(Convert.ToHexStringLower(sha.GetHashAndReset()), Convert.ToHexStringLower(md5.GetHashAndReset()));
    }

    /// <summary>
    /// O que ainda identifica a origem do arquivo, na resposta do <c>ffprobe -show_format -show_streams -show_chapters</c>.
    /// Os campos que todo MP4 tem, com valores neutros, não contam.
    /// </summary>
    public static List<string> Leftovers(string json)
    {
        JsonElement root;
        try { root = JsonDocument.Parse(json).RootElement; } catch { return new() { "não consegui ler o arquivo" }; }
        if (root.ValueKind != JsonValueKind.Object) return new() { "não consegui ler o arquivo" };
        var found = new HashSet<string>();
        void Look(JsonElement e)
        {
            if (e.ValueKind != JsonValueKind.Object || !e.TryGetProperty("tags", out var tags) || tags.ValueKind != JsonValueKind.Object) return;
            foreach (var t in tags.EnumerateObject())
                if (!Neutral(t.Name.ToLowerInvariant(), t.Value.ToString())) found.Add(t.Name.ToLowerInvariant());
        }
        if (root.TryGetProperty("format", out var format)) Look(format);
        if (root.TryGetProperty("streams", out var streams) && streams.ValueKind == JsonValueKind.Array)
            foreach (var s in streams.EnumerateArray())
            {
                Look(s);
                if (!(s.TryGetProperty("codec_type", out var type) && type.ToString() is "video" or "audio")) found.Add("faixa de dados");
            }
        if (root.TryGetProperty("chapters", out var chapters) && chapters.ValueKind == JsonValueKind.Array && chapters.GetArrayLength() > 0) found.Add("capítulos");
        return found.OrderBy(k => k, StringComparer.Ordinal).ToList();
    }

    private static bool Neutral(string key, string value) => key switch
    {
        "major_brand" or "minor_version" or "compatible_brands" or "duration" => true,
        "language" => value == "und",
        "handler_name" => value is "VideoHandler" or "SoundHandler",
        "vendor_id" => value == "[0][0][0][0]",
        "encoder" => value is "H.264" or "Lavf" or "Lavc",
        _ => false,
    };

    public static async Task<List<string>> Check(string path, CancellationToken ct = default) =>
        Leftovers(Encoding.UTF8.GetString(await VideoTools.Run("ffprobe", new[] { "-v", "error", "-of", "json", "-show_format", "-show_streams", "-show_chapters", path }, ct: ct).ConfigureAwait(false)));

    /// <summary>Planilha do lote (ponto e vírgula, como o Excel em português espera).</summary>
    public static string Csv(IReadOnlyList<VideoReportRow> rows)
    {
        // aspas, ponto e vírgula e quebra de linha precisam de aspas em volta; texto que começa como fórmula ganha um apóstrofo para o Excel não calcular
        static string Cell(string s)
        {
            if (s.Length > 0 && s[0] is '=' or '+' or '-' or '@') s = "'" + s;
            return s.IndexOfAny(new[] { '"', ';', '\n', '\r' }) >= 0 ? "\"" + s.Replace("\"", "\"\"") + "\"" : s;
        }
        var lines = new List<string> { "Original;Arquivo novo;SHA-256 original;SHA-256 novo;MD5 original;MD5 novo;Hash novo;Metadados;" + string.Join(";", Columns) };
        foreach (var r in rows)
            lines.Add(string.Join(";", new[] { r.Source, r.Output, r.Before.Sha256, r.After.Sha256, r.Before.Md5, r.After.Md5, r.NewHash ? "sim" : "não", r.Metadata }
                .Concat(Columns.Select((_, i) => i < r.Applied.Count ? r.Applied[i] : "")).Select(Cell)));
        return "\uFEFF" + string.Join("\r\n", lines) + "\r\n";
    }

    /// <summary>"12 arquivos conferidos: hash novo e metadados limpos em todos."</summary>
    public static string Summary(IReadOnlyList<VideoReportRow> rows)
    {
        if (rows.Count == 0) return "";
        var count = rows.Count == 1 ? "1 arquivo conferido" : $"{rows.Count} arquivos conferidos";
        var bad = rows.Count(r => !r.Fine);
        if (bad > 0) return $"{count}: {bad} com algo a rever.";
        return count + (rows.All(r => r.Cleaned) ? ": hash novo e metadados limpos em todos." : ": hash novo em todos, metadados mantidos.");
    }
}
