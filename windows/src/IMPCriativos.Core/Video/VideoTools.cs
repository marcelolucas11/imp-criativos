using System.Diagnostics;
using System.Globalization;
using System.Text;

namespace IMPCriativos.Core.Video;

/// <summary>1.0.0-beta.32: chama o ffmpeg e o ffprobe que vão junto do app (compilados por scripts/build_ffmpeg.sh).</summary>
public static class VideoTools
{
    /// <summary>Pasta dos programas: a variável <c>IMP_FFMPEG_DIR</c> (testes) ou a do próprio app.</summary>
    public static string? Find(string tool)
    {
        var name = OperatingSystem.IsWindows() ? tool + ".exe" : tool;
        foreach (var dir in new[] { Environment.GetEnvironmentVariable("IMP_FFMPEG_DIR"), AppContext.BaseDirectory, Path.GetDirectoryName(Environment.ProcessPath) })
        {
            if (string.IsNullOrEmpty(dir)) continue;
            var p = Path.Combine(dir, name);
            if (File.Exists(p)) return p;
        }
        return null;
    }

    public static bool Available => Find("ffmpeg") != null && Find("ffprobe") != null;

    /// <summary>Roda um programa até o fim e devolve o que ele escreveu na saída. Cancelar mata o processo.</summary>
    public static async Task<byte[]> Run(string tool, IEnumerable<string> args, Action<double>? onSeconds = null, CancellationToken ct = default)
    {
        var exe = Find(tool) ?? throw new VideoFailure($"Não encontrei o {tool} junto do app. Instale o IMP Criativos de novo.");
        var psi = new ProcessStartInfo(exe)
        {
            RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true, UseShellExecute = false, CreateNoWindow = true,
            StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var a in args) psi.ArgumentList.Add(a);
        ct.ThrowIfCancellationRequested();
        using var p = Process.Start(psi) ?? throw new VideoFailure($"Não consegui abrir o {tool}.");
        try { p.PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
        try { p.StandardInput.Close(); } catch { }
        using var stop = ct.Register(() => { try { p.Kill(entireProcessTree: true); } catch { } });
        var errors = p.StandardError.ReadToEndAsync(CancellationToken.None);
        var output = new MemoryStream();
        if (onSeconds != null)
        {
            // -progress pipe:1 escreve linhas "chave=valor"
            using var reader = new StreamReader(p.StandardOutput.BaseStream, Encoding.UTF8);
            while (await reader.ReadLineAsync(CancellationToken.None).ConfigureAwait(false) is string line)
                if (Seconds(line) is double s) onSeconds(s);
        }
        else
        {
            await p.StandardOutput.BaseStream.CopyToAsync(output, CancellationToken.None).ConfigureAwait(false);
        }
        await p.WaitForExitAsync(CancellationToken.None).ConfigureAwait(false);
        var err = await errors.ConfigureAwait(false);
        ct.ThrowIfCancellationRequested();
        if (p.ExitCode != 0) throw new VideoFailure(Explain(err));
        return output.ToArray();
    }

    /// <summary>Segundos já gravados em uma linha do <c>-progress</c>.</summary>
    public static double? Seconds(string line)
    {
        const string key = "out_time_us=";
        if (!line.StartsWith(key, StringComparison.Ordinal)) return null;
        return double.TryParse(line.AsSpan(key.Length), NumberStyles.Float, CultureInfo.InvariantCulture, out var us) ? Math.Max(0, us / 1_000_000) : null;
    }

    /// <summary>Troca a mensagem do FFmpeg por uma que ajude a resolver.</summary>
    public static string Explain(string error)
    {
        if (error.Contains("No space left", StringComparison.OrdinalIgnoreCase)) return "Acabou o espaço no disco.";
        if (error.Contains("Permission denied", StringComparison.OrdinalIgnoreCase)) return "Sem permissão para ler o vídeo ou gravar na pasta de saída.";
        if (error.Contains("moov atom not found", StringComparison.OrdinalIgnoreCase) || error.Contains("Invalid data found", StringComparison.OrdinalIgnoreCase))
            return "O arquivo parece incompleto ou corrompido.";
        if (error.Contains("no decoder found", StringComparison.OrdinalIgnoreCase)) return "O vídeo usa um codec que o editor ainda não abre. Converta para H.264.";
        if (error.Contains("No such file", StringComparison.OrdinalIgnoreCase)) return "O arquivo não está mais no lugar.";
        // as últimas linhas costumam só repetir que falhou; a causa vem antes delas
        var last = error.Split('\n').Select(l => l.Trim())
            .LastOrDefault(l => l.Length > 0 && !l.StartsWith("Error opening output", StringComparison.Ordinal) && !l.StartsWith("Conversion failed", StringComparison.Ordinal)) ?? "sem detalhes";
        return "Não consegui processar o vídeo: " + (last.Length > 200 ? last[..200] : last);
    }

    public static async Task<VideoInfo> Probe(string path, CancellationToken ct = default)
    {
        if (!File.Exists(path)) throw new VideoFailure("O arquivo não está mais no lugar.");
        var json = await Run("ffprobe", new[] { "-v", "error", "-of", "json", "-show_format", "-show_streams", path }, ct: ct).ConfigureAwait(false);
        return VideoInfo.Parse(Encoding.UTF8.GetString(json)) ?? throw new VideoFailure("Não consegui ler este vídeo.");
    }

    /// <summary>Grava num arquivo provisório e só troca para o nome final quando dá certo.</summary>
    public static async Task Write(string output, Func<string, List<string>> args, double duration, Action<double>? onProgress, CancellationToken ct)
    {
        var temp = Path.Combine(Path.GetDirectoryName(output)!, $".{Path.GetFileName(output)}.parcial");
        try
        {
            await Run("ffmpeg", args(temp), s => onProgress?.Invoke(duration > 0 ? Math.Clamp(s / duration, 0, 1) : 0), ct).ConfigureAwait(false);
            File.Move(temp, output, overwrite: true);
        }
        finally
        {
            // no Windows, o processo morto pode segurar o arquivo por um instante
            for (var i = 0; i < 20 && File.Exists(temp); i++)
            {
                try { File.Delete(temp); } catch { await Task.Delay(100, CancellationToken.None).ConfigureAwait(false); }
            }
        }
    }
}
