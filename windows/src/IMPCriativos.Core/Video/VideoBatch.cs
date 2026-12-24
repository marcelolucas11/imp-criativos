using System.Globalization;
using System.IO.Compression;
using IMPCriativos.Core.Imaging;
using IMPCriativos.Core.Pipeline;
using IMPCriativos.Core.Storage;
using IMPCriativos.Core.Story;
using IMPCriativos.Core.Util;

namespace IMPCriativos.Core.Video;

/// <summary>
/// 1.0.0-beta.32: estado do Editor de vídeo — lista de vídeos, opções, fila e prévia. Mesmo desenho do <see cref="StoryBatch"/>:
/// objeto único do app, então o lote continua rodando se você trocar de aba. Não usa IA e não gera custo.
/// </summary>
public sealed class VideoBatch
{
    public static VideoBatch Shared { get; } = new();

    public const int MaxItems = 50;
    /// <summary>Vídeos processados ao mesmo tempo (cada um já usa vários núcleos).</summary>
    public const int Concurrency = 2;

    private const string OptionsKey = "videoEditor.options";
    private const string FolderKey = "videoEditor.outputFolder";
    private const string PresetsKey = "videoEditor.presets";

    public sealed class Item
    {
        public Guid Id { get; } = Guid.NewGuid();
        public string Path { get; init; } = "";
        public VideoInfo? Info { get; set; }
        /// <summary>Miniatura em PNG.</summary>
        public byte[]? Thumb { get; set; }
        /// <summary>Por que o arquivo não abre (aparece antes mesmo de processar).</summary>
        public string? Problem { get; set; }
        public StoryBatch.Status Status { get; set; } = StoryBatch.Status.Pending;
        /// <summary>0 a 1, somando as versões deste vídeo.</summary>
        public double Progress { get; set; }
        public string? Output { get; set; }
        public string? Summary { get; set; }
        public int DoneVersions { get; set; }
        public string FileName => System.IO.Path.GetFileName(Path);
    }

    private readonly object _lock = new();
    private readonly List<Item> _items = new();
    private readonly SemaphoreSlim _readers = new(3);
    private VideoOptions _options;
    private Guid? _selectedID;
    private VideoMoment _moment = VideoMoment.Main;
    private double _previewTime = 1;
    private int _previewVersion = 1;
    private CancellationTokenSource? _runCts, _previewCts, _clipCts;
    private DateTime _lastTick;

    /// <summary>Algo mudou (lista, progresso, aviso, prévia). Pode chegar de qualquer thread.</summary>
    public event Action? Changed;
    private void Notify() => Changed?.Invoke();

    private VideoBatch()
    {
        _options = Preferences.Shared.GetObject<VideoOptions>(OptionsKey) ?? new VideoOptions();
        // capa, final, logo ou trilha que saíram do lugar desde a última vez não voltam
        VideoPresets.ForgetMissing(_options, File.Exists);
        Presets = Preferences.Shared.GetObject<List<VideoPreset>>(PresetsKey) ?? new();
        var saved = Preferences.Shared.GetString(FolderKey);
        OutputFolder = saved != null && Directory.Exists(saved)
            ? saved
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
    }

    public List<Item> Items { get { lock (_lock) return _items.ToList(); } }

    public VideoOptions Options
    {
        get { lock (_lock) return _options.Clone(); }
        set
        {
            lock (_lock)
            {
                if (value.Equals(_options)) return;
                _options = value.Clone();
                var versions = Math.Max(1, _options.Versions);
                if (_previewVersion > versions) _previewVersion = versions;
                if (_moment == VideoMoment.Cover && _options.Covers.Count == 0) _moment = VideoMoment.Main;
                if (_moment == VideoMoment.End && (!_options.UsesEnd || _options.EndFile == null)) _moment = VideoMoment.Main;
            }
            Preferences.Shared.SetObject(OptionsKey, value);
            RefreshPreview();
            Notify();
        }
    }

    public void Edit(Action<VideoOptions> change)
    {
        var o = Options;
        change(o);
        Options = o;
    }

    public string? OutputFolder { get; private set; }

    public void SetOutputFolder(string path)
    {
        OutputFolder = path;
        Preferences.Shared.Set(FolderKey, path);
        Notify();
    }

    public bool Running { get; private set; }
    public bool Cancelling { get; private set; }
    public string? LastRunFolder { get; private set; }
    public bool Zipping { get; private set; }
    public int TotalOutputs { get; private set; }
    public int ProcessedOutputs { get; private set; }
    public int WrittenOutputs { get; private set; }
    public string? Notice { get; set; }
    private readonly List<VideoReportRow> _report = new();
    /// <summary>Conferência dos arquivos do último lote (hash e metadados).</summary>
    public List<VideoReportRow> Report { get { lock (_report) return _report.ToList(); } }

    public Guid? SelectedID
    {
        get => _selectedID;
        set
        {
            if (_selectedID == value) return;
            _selectedID = value;
            RefreshPreview();
            Notify();
        }
    }

    public Item? Selected { get { lock (_lock) return _items.FirstOrDefault(i => i.Id == _selectedID); } }
    public int DoneCount { get { lock (_lock) return _items.Count(i => i.Status.Kind == StoryBatch.StatusKind.Done); } }
    public int FailedCount { get { lock (_lock) return _items.Count(i => i.Status.Kind == StoryBatch.StatusKind.Failed); } }
    public int FinishedCount { get { lock (_lock) return _items.Count(i => i.Status.IsFinished); } }
    /// <summary>Progresso do lote inteiro, contando a parte já gravada de cada vídeo.</summary>
    public double OverallProgress
    {
        get { lock (_lock) return _items.Count == 0 ? 0 : _items.Average(i => i.Status.IsFinished ? 1 : i.Progress); }
    }

    // MARK: - Presets

    public List<VideoPreset> Presets { get; private set; }

    private void Keep(List<VideoPreset> list)
    {
        Presets = list;
        Preferences.Shared.SetObject(PresetsKey, list);
    }

    public void SavePreset(string name)
    {
        if (VideoPresets.Problem(Presets, name) is string why) { Notice = why; Notify(); return; }
        Keep(VideoPresets.Save(Presets, name, Options));
        Notice = $"Preset salvo: {VideoPresets.Clean(name)}.";
        Notify();
    }

    public void ApplyPreset(VideoPreset preset)
    {
        if (Running) return;
        var o = preset.Options.Clone();
        var gone = VideoPresets.ForgetMissing(o, File.Exists);
        Options = o;
        Notice = gone.Count == 0 ? $"Preset aplicado: {preset.Name}."
            : $"Preset aplicado: {preset.Name}. Estes arquivos não estão mais no lugar: {string.Join(", ", gone)}.";
        Notify();
    }

    public void RemovePreset(VideoPreset preset)
    {
        Keep(VideoPresets.Remove(Presets, preset.Name));
        Notify();
    }

    // MARK: - Lista

    public void Add(IEnumerable<string> paths)
    {
        if (Running) return;
        var candidates = new List<string>();
        int unsupported = 0, empty = 0;
        foreach (var p in paths)
        {
            if (Directory.Exists(p))
            {
                var inside = Paths.ListVideos(p);
                if (inside.Count == 0) empty++;
                candidates.AddRange(inside);
            }
            else if (Paths.VideoExtensions.Contains(Paths.Ext(p))) candidates.Add(p);
            else unsupported++;
        }
        int duplicated = 0, overLimit = 0;
        var added = new List<Item>();
        lock (_lock)
        {
            var known = _items.Select(i => Path.GetFullPath(i.Path).ToLowerInvariant()).ToHashSet();
            foreach (var p in candidates)
            {
                if (known.Contains(Path.GetFullPath(p).ToLowerInvariant())) { duplicated++; continue; }
                if (_items.Count >= MaxItems) { overLimit++; continue; }
                var item = new Item { Path = p };
                _items.Add(item);
                known.Add(Path.GetFullPath(p).ToLowerInvariant());
                added.Add(item);
            }
        }
        var parts = new List<string>();
        if (overLimit > 0) parts.Add($"Limite de {MaxItems} vídeos por lote: {overLimit} ficaram de fora.");
        if (duplicated > 0) parts.Add($"{duplicated} já estavam na lista.");
        if (unsupported > 0) parts.Add($"{unsupported} arquivo(s) ignorado(s): o editor aceita MP4, MOV, M4V, WebM, MKV e AVI.");
        if (empty > 0) parts.Add($"{empty} pasta(s) sem vídeos.");
        Notice = parts.Count == 0 ? null : string.Join(" ", parts);
        if (added.Count > 0) ResetResults();
        foreach (var item in added) _ = Read(item);
        if (_selectedID == null || Selected == null)
        {
            lock (_lock) _selectedID = _items.FirstOrDefault()?.Id;
            RefreshPreview();
        }
        Notify();
    }

    /// <summary>Lê os dados e a miniatura de um vídeo, fora da tela.</summary>
    private async Task Read(Item item)
    {
        await _readers.WaitAsync().ConfigureAwait(false);
        try
        {
            var info = await VideoTools.Probe(item.Path).ConfigureAwait(false);
            byte[]? thumb = null;
            if (info.HasVideo)
            {
                try { thumb = await VideoTools.Run("ffmpeg", VideoPlan.SourceFrame(info, item.Path, Math.Min(1, info.Duration / 3), 240)).ConfigureAwait(false); }
                catch (VideoFailure) { }
            }
            lock (_lock)
            {
                item.Info = info;
                item.Thumb = thumb;
                item.Problem = VideoPlan.Problem(info, VideoMode.Clean);
            }
        }
        catch (Exception e) { lock (_lock) item.Problem = e.Message; }
        finally { _readers.Release(); }
        if (_selectedID == item.Id) RefreshPreview();
        Notify();
    }

    public void Remove(Guid id)
    {
        if (Running) return;
        lock (_lock) _items.RemoveAll(i => i.Id == id);
        if (_selectedID == id)
        {
            lock (_lock) _selectedID = _items.FirstOrDefault()?.Id;
            RefreshPreview();
        }
        Notify();
    }

    public void Clear()
    {
        if (Running) return;
        lock (_lock) _items.Clear();
        _selectedID = null;
        LastRunFolder = null;
        lock (_report) _report.Clear();
        Notice = null;
        ProcessedOutputs = WrittenOutputs = TotalOutputs = 0;
        RefreshPreview();
        Notify();
    }

    private void ResetResults()
    {
        lock (_lock)
        {
            foreach (var i in _items)
            {
                i.Status = StoryBatch.Status.Pending;
                i.Progress = 0;
                i.Output = null;
                i.Summary = null;
                i.DoneVersions = 0;
            }
        }
        ProcessedOutputs = WrittenOutputs = TotalOutputs = 0;
    }

    // MARK: - Arquivos de apoio (capa, final, logo, textos)

    private readonly Dictionary<string, (string Png, int W, int H)> _images = new();
    private readonly Dictionary<string, VideoInfo> _ends = new();

    private static string TempFolder => Paths.Ensure(Path.Combine(Path.GetTempPath(), "IMP Criativos - vídeo"));

    /// <summary>Imagem pronta para o FFmpeg: PNG com a rotação aplicada, até 4096 px. <paramref name="opaque"/> tira a transparência.</summary>
    private (string Png, int W, int H) Image(string path, bool opaque)
    {
        if (!File.Exists(path)) throw new VideoFailure($"Não encontrei a imagem {Path.GetFileName(path)}.");
        var key = $"{path}|{File.GetLastWriteTimeUtc(path).Ticks}|{opaque}";
        lock (_images) if (_images.TryGetValue(key, out var hit) && File.Exists(hit.Png)) return hit;
        using var loaded = ImageTools.Load(path, 4096) ?? throw new VideoFailure($"Não consegui abrir a imagem {Path.GetFileName(path)}.");
        var flat = opaque ? ImageTools.Flattened(loaded) : loaded;
        try
        {
            var png = Path.Combine(TempFolder, $"{Guid.NewGuid():N}.png");
            File.WriteAllBytes(png, ImageTools.EncodePng(flat) ?? throw new VideoFailure($"Não consegui abrir a imagem {Path.GetFileName(path)}."));
            var made = (png, flat.Width, flat.Height);
            lock (_images) _images[key] = made;
            return made;
        }
        finally { if (!ReferenceEquals(flat, loaded)) flat.Dispose(); }
    }

    /// <summary>A textura sai da biblioteca para a pasta temporária, de onde o FFmpeg consegue ler.</summary>
    private static string TextureFile(VideoFilmTexture texture)
    {
        var file = Path.Combine(TempFolder, texture.File() + ".png");
        lock (typeof(VideoTextures))
        {
            if (File.Exists(file)) return file;
            File.WriteAllBytes(file, VideoTextures.Bytes(texture.File())
                ?? throw new VideoFailure($"Não encontrei a textura {texture.Label()} no app. Instale o IMP Criativos de novo."));
        }
        return file;
    }

    private readonly Dictionary<string, (string Png, int W, int H)> _drawings = new();

    /// <summary>Um texto desenhado em PNG no tamanho da saída. Null se não houver nada para mostrar.</summary>
    private VideoTextPicture? Drawing(string text, VideoTextSlot slot, VideoOptions o, (int W, int H) frame)
    {
        var layer = o[slot];
        var style = layer.Copy();
        // o que não muda o desenho não entra na chave
        style.Texts = new() { text };
        style.Position = style.Start = style.Seconds = 0;
        style.Fade = false;
        style.Entry = VideoTextEntry.None;
        var key = $"{Json.Serialize(style, indented: false)}|{frame.W}x{frame.H}|{o.TextSafe}";
        (string Png, int W, int H) made;
        lock (_drawings) _drawings.TryGetValue(key, out made);
        if (made.Png == null || !File.Exists(made.Png))
        {
            using var image = VideoText.Draw(text, layer, frame, o.TextSafe);
            if (image == null) return null;
            var png = Path.Combine(TempFolder, $"{Guid.NewGuid():N}.png");
            File.WriteAllBytes(png, ImageTools.EncodePng(image) ?? throw new VideoFailure($"Não consegui preparar o texto de {slot.Label()}."));
            made = (png, image.Width, image.Height);
            lock (_drawings) _drawings[key] = made;
        }
        return new VideoTextPicture { Path = made.Png, Size = (made.W, made.H), Layer = layer, Slot = slot };
    }

    /// <summary>Junta tudo o que um vídeo precisa para ser montado.</summary>
    internal async Task<VideoSources> Sources(VideoOptions o, string path, VideoInfo info, VideoVersion version, int index, CancellationToken ct)
    {
        var s = new VideoSources { Main = path, Info = info };
        if (o.Mode == VideoMode.Clean) return s;
        if (o.CoverFor(version, index) is string cover)
        {
            var c = Image(cover, opaque: true);
            s = s with { Cover = c.Png, CoverSize = (c.W, c.H) };
        }
        if (o.UsesEnd && o.EndFile is string end)
        {
            if (Paths.ImageExtensions.Contains(Paths.Ext(end)))
            {
                var e = Image(end, opaque: true);
                s = s with { End = e.Png, EndSize = (e.W, e.H) };
            }
            else
            {
                VideoInfo? ei;
                var key = $"{end}|{(File.Exists(end) ? File.GetLastWriteTimeUtc(end).Ticks : 0)}";
                lock (_ends) _ends.TryGetValue(key, out ei);
                ei ??= await VideoTools.Probe(end, ct).ConfigureAwait(false);
                lock (_ends) _ends[key] = ei;
                if (VideoPlan.Problem(ei, VideoMode.Edit) is string p) throw new VideoFailure("Vídeo final: " + p);
                s = s with { End = end, EndInfo = ei };
            }
        }
        if (o.UsesLogo && o.LogoFile is string logo) s = s with { Logo = Image(logo, opaque: false).Png };
        foreach (var slot in VideoLabels.All<VideoTextSlot>())
            if (o.TextFor(version, slot) is string text && Drawing(text, slot, o, VideoPlan.Size(o, info)) is VideoTextPicture p) s.Texts.Add(p);
        if (o.Mode == VideoMode.Edit && o.Film.UsedTexture is { } texture) s = s with { Film = TextureFile(texture) };
        if (o.MusicFor(version) is string music)
        {
            if (!File.Exists(music)) throw new VideoFailure("A trilha não está mais no lugar.");
            s = s with { Music = music };
        }
        return s;
    }

    // MARK: - Fila

    /// <summary>Por que o lote não pode começar, ou null.</summary>
    public string? Blocker
    {
        get
        {
            if (OutputFolder == null) return "Falta escolher a pasta de saída, na seção Saída.";
            return Options.Missing;
        }
    }

    /// <summary><c>CoverName</c>: nome do JPG da capa, só na primeira versão que usa cada capa.</summary>
    private sealed record Work(Guid Id, string Path, int Index, VideoVersion Version, string Name, string? CoverName);

    /// <summary>Começa o lote. Devolve a tarefa (o teste de fumaça espera por ela).</summary>
    public Task Start()
    {
        if (Running || Items.Count == 0) return Task.CompletedTask;
        if (Blocker is string why) { Notice = why; Notify(); return Task.CompletedTask; }
        if (!VideoTools.Available) { Notice = "Não encontrei o FFmpeg junto do app. Instale o IMP Criativos de novo."; Notify(); return Task.CompletedTask; }
        var stamp = DateTime.Now.ToString("yyyy-MM-dd_HHmmss", CultureInfo.InvariantCulture);
        var dest = Path.Combine(OutputFolder!, $"videos_{stamp}");
        try { Directory.CreateDirectory(dest); }
        catch (Exception e)
        {
            Notice = $"Não consegui criar a pasta de saída: {e.Message}";
            Notify();
            return Task.CompletedTask;
        }

        _clipCts?.Cancel();
        ResetResults();
        Notice = null;
        LastRunFolder = dest;
        Running = true;
        Cancelling = false;

        var o = Options;
        var items = Items;
        var versions = o.Versions;
        HashSet<string> used = new(StringComparer.OrdinalIgnoreCase), usedCovers = new(StringComparer.OrdinalIgnoreCase);
        var savedCovers = new HashSet<(int, int)>();
        var jobs = new List<Work>();
        for (var i = 0; i < items.Count; i++)
        {
            var original = Path.GetFileNameWithoutExtension(items[i].Path);
            foreach (var v in o.VersionsFor(i))
            {
                var name = VideoNames.Base(i + 1, items.Count, o, original, VideoNames.Tail(o, v));
                string? coverName = null;
                if (o.CoverImage && o.Covers.Count > 0 && savedCovers.Add((i, v.Cover)))
                {
                    var tail = VideoNames.CoverTail(o, v);
                    coverName = VideoNames.Unique(VideoNames.Base(i + 1, items.Count, o, original, tail.Length == 0 ? "_capa" : tail), usedCovers);
                }
                jobs.Add(new Work(items[i].Id, items[i].Path, i, v, VideoNames.Unique(name, used), coverName));
            }
        }
        lock (_report) _report.Clear();
        _originals = new();
        TotalOutputs = jobs.Count;
        var started = DateTime.UtcNow;
        AppLog.Info(LogCategory.Exportacao, $"Editor de vídeo: {items.Count} vídeo(s) → {jobs.Count} arquivo(s) em {Path.GetFileName(dest)}", details: Summary(o));
        Notify();

        var cts = new CancellationTokenSource();
        _runCts = cts;
        var ct = cts.Token;
        return Task.Run(async () =>
        {
            await BoundedParallel.Run(jobs, Concurrency, async job =>
            {
                if (ct.IsCancellationRequested) return (object?)null;
                Update(job.Id, null, i => { if (i.Status.Kind == StoryBatch.StatusKind.Pending) i.Status = StoryBatch.Status.Processing; });
                try
                {
                    var (output, summary) = await Process(o, job, dest, versions, ct).ConfigureAwait(false);
                    Update(job.Id, true, i =>
                    {
                        i.DoneVersions++;
                        i.Progress = i.DoneVersions / (double)versions;
                        i.Output ??= output;
                        i.Summary ??= summary;
                        if (i.DoneVersions >= versions && i.Status.Kind == StoryBatch.StatusKind.Processing) i.Status = StoryBatch.Status.Done;
                    });
                }
                catch (OperationCanceledException) { }
                catch (Exception e) { Update(job.Id, false, i => i.Status = StoryBatch.Status.Failed(e.Message)); }
                return null;
            }, (object _) => Task.CompletedTask, ct).ConfigureAwait(false);
            SaveReport(jobs.Select(j => j.Name).ToList(), dest);
            FinishRun(started);
        });
    }

    private async Task<(string Output, string Summary)> Process(VideoOptions o, Work job, string dest, int versions, CancellationToken ct)
    {
        VideoInfo? info;
        lock (_lock) info = _items.FirstOrDefault(i => i.Id == job.Id)?.Info;
        info ??= await VideoTools.Probe(job.Path, ct).ConfigureAwait(false);
        if (VideoPlan.Problem(info, o.Mode) is string problem) throw new VideoFailure(problem);
        var applied = VideoReport.Applied(o, job.Version, job.Index);
        o = o.Resolved(job.Version);
        var s = await Sources(o, job.Path, info, job.Version, job.Index, ct).ConfigureAwait(false);
        var clean = o.Mode == VideoMode.Clean;
        var output = Path.Combine(dest, job.Name + "." + (clean ? VideoPlan.CleanContainer(info).Ext : "mp4"));
        var duration = clean ? info.Duration : VideoPlan.Plan(o, s).Duration;
        await VideoTools.Write(output, temp => clean ? VideoPlan.Clean(info, job.Path, temp) : VideoPlan.Render(o, s, temp), duration,
            p => Tick(job.Id, p, versions), ct).ConfigureAwait(false);
        if (!clean && s.Cover != null && job.CoverName != null)
        {
            var jpg = Path.Combine(dest, job.CoverName + ".jpg");
            await VideoTools.Write(jpg, temp => VideoPlan.CoverImage(o, s, temp), 0, null, ct).ConfigureAwait(false);
        }
        await Verify(job.Path, output, clean || o.CleanMetadata, applied, ct).ConfigureAwait(false);
        return (output, VideoPlan.Describe(o, s) + " · " + VideoPlan.Megabytes(new FileInfo(output).Length));
    }

    // MARK: - Relatório

    /// <summary>Hash dos originais do lote atual: um cálculo por vídeo, não por versão.</summary>
    private Dictionary<string, Task<VideoHashes>> _originals = new();

    /// <summary>Lê o arquivo gravado de volta: hash antes e depois e o que sobrou de metadados.</summary>
    private async Task Verify(string source, string output, bool cleaned, List<string> applied, CancellationToken ct)
    {
        Task<VideoHashes>? original;
        lock (_report)
        {
            if (!_originals.TryGetValue(source, out original)) _originals[source] = original = Task.Run(() => VideoReport.Hashes(source));
        }
        var row = new VideoReportRow { Source = Path.GetFileName(source), Output = Path.GetFileName(output), Cleaned = cleaned, Applied = applied };
        // o vídeo já está gravado: uma falha aqui aparece no relatório, não como erro do vídeo
        try
        {
            row = row with { Before = await original.ConfigureAwait(false), After = await VideoReport.Hashes(output, ct).ConfigureAwait(false) };
            if (cleaned) row = row with { Leftovers = await VideoReport.Check(output, ct).ConfigureAwait(false) };
        }
        catch (OperationCanceledException) { row = row with { Problem = "lote cancelado" }; }
        catch (Exception e) { row = row with { Problem = e.Message }; }
        lock (_report) _report.Add(row);
    }

    /// <summary>Põe as linhas na ordem dos arquivos e grava a planilha na pasta do lote.</summary>
    private void SaveReport(List<string> names, string folder)
    {
        List<VideoReportRow> rows;
        lock (_report)
        {
            var sorted = _report.OrderBy(r => names.IndexOf(Path.GetFileNameWithoutExtension(r.Output))).ToList();
            _report.Clear();
            _report.AddRange(sorted);
            rows = sorted;
        }
        if (rows.Count == 0) return;
        try { File.WriteAllText(Path.Combine(folder, VideoReport.FileName), VideoReport.Csv(rows), new System.Text.UTF8Encoding(false)); }
        catch (Exception e) { AppLog.Warning(LogCategory.Exportacao, "Editor de vídeo: não consegui gravar o relatório", details: e.Message); }
    }

    /// <summary>Progresso de um arquivo em gravação (avisa a tela no máximo 5 vezes por segundo).</summary>
    private void Tick(Guid id, double p, int versions)
    {
        lock (_lock)
        {
            var it = _items.FirstOrDefault(i => i.Id == id);
            if (it == null) return;
            it.Progress = Math.Max(it.Progress, Math.Min(1, (it.DoneVersions + p) / versions));
            if ((DateTime.UtcNow - _lastTick).TotalMilliseconds < 200) return;
            _lastTick = DateTime.UtcNow;
        }
        Notify();
    }

    /// <summary>As opções em uma linha, para o Histórico.</summary>
    public static string Summary(VideoOptions o)
    {
        if (o.Mode == VideoMode.Clean) return "Só limpar: sem metadados, hash novo, sem recodificar";
        var parts = new List<string> { $"Formato: {o.Format.Label()} ({o.Fit.Label()})" };
        if (o.Covers.Count > 0) parts.Add($"Capas: {o.Covers.Count} ({o.CoverTime.Label()})");
        if (o.UsesEnd) parts.Add($"Final: {Path.GetFileName(o.EndFile ?? "")} ({o.Join.Label()})");
        var texts = VideoLabels.All<VideoTextSlot>().Sum(slot => o.Written(slot).Count);
        if (texts > 0) parts.Add($"Textos: {texts}");
        if (o.Openings.Count > 1) parts.Add($"Aberturas: {string.Join(", ", o.Openings.Select(v => VideoPlan.Plain(v) + " s"))}");
        if (o.Paces.Count > 1) parts.Add($"Ritmos: {string.Join(", ", o.Paces.Select(v => VideoPlan.Plain(v) + "×"))}");
        if (o.Drawing) parts.Add($"Sorteio: {o.Versions} de {o.Combinations} (seed {VideoDraw.Clean(o.Seed)})");
        if (o.Limit != VideoLimit.None) parts.Add($"Limite: {o.Limit.Label()}");
        if (o.UsesLogo) parts.Add("Logo ou selo");
        parts.Add($"Som: {o.Sound.Label()}");
        parts.Add($"Qualidade: {o.Quality.Label()}");
        parts.Add(o.CleanMetadata ? "hash novo, sem metadados" : "metadados mantidos");
        return string.Join(" · ", parts);
    }

    public void Cancel()
    {
        if (!Running) return;
        Cancelling = true;
        _runCts?.Cancel();
        Notify();
    }

    private void Update(Guid id, bool? written, Action<Item> change)
    {
        lock (_lock)
        {
            if (written is bool w)
            {
                ProcessedOutputs++;
                if (w) WrittenOutputs++;
            }
            var it = _items.FirstOrDefault(i => i.Id == id);
            if (it != null) change(it);
        }
        Notify();
    }

    private void FinishRun(DateTime started)
    {
        lock (_lock)
            foreach (var i in _items.Where(i => !i.Status.IsFinished)) i.Status = StoryBatch.Status.Cancelled;
        var wasCancelled = Cancelling;
        Running = false;
        Cancelling = false;
        _runCts = null;
        var seconds = (int)Math.Round((DateTime.UtcNow - started).TotalSeconds, MidpointRounding.AwayFromZero);
        int done = DoneCount, failed = FailedCount, count = Items.Count;
        var text = TotalOutputs > count
            ? $"{WrittenOutputs} de {TotalOutputs} arquivos ({done} de {count} vídeos completos) em {seconds}s"
            : $"{done} de {count} vídeos prontos em {seconds}s";
        if (failed > 0) text += $" · {failed} com erro";
        if (wasCancelled) text += " · lote cancelado";
        var checkedFiles = VideoReport.Summary(Report);
        Notice = text + "." + (checkedFiles.Length == 0 ? "" : " " + checkedFiles);
        var failures = Items.Where(i => i.Status.Kind == StoryBatch.StatusKind.Failed).Select(i => $"{i.FileName}: {i.Status.Message}").ToList();
        if (failed > 0 || wasCancelled)
            AppLog.Warning(LogCategory.Exportacao, $"Editor de vídeo: {text}", details: failures.Count == 0 ? null : string.Join("\n", failures));
        else
            AppLog.Success(LogCategory.Exportacao, $"Editor de vídeo: {text}", details: LastRunFolder);
        if (!(StoryBatch.AppIsActive?.Invoke() ?? true)) Notifier.Post("Editor de vídeo", text);
        Notify();
    }

    // MARK: - ZIP

    /// <summary>Junta a pasta do último lote num .zip. Devolve null se deu certo, ou o erro.</summary>
    public async Task<string?> MakeZip(string target)
    {
        if (Running || Zipping || LastRunFolder is not string folder) return "Nada para compactar.";
        Zipping = true;
        Notify();
        var failure = await Task.Run(() =>
        {
            try
            {
                if (File.Exists(target)) File.Delete(target);
                // vídeo já é comprimido: só junta, sem gastar tempo comprimindo de novo
                ZipFile.CreateFromDirectory(folder, target, CompressionLevel.NoCompression, includeBaseDirectory: true);
                return null;
            }
            catch (Exception e) { return e.Message; }
        });
        Zipping = false;
        Notice = failure != null ? $"Não consegui criar o ZIP: {failure}" : $"ZIP salvo: {Path.GetFileName(target)}";
        if (failure != null) AppLog.Error(LogCategory.Exportacao, "Editor de vídeo: falha ao criar o ZIP", details: failure);
        Notify();
        return failure;
    }

    // MARK: - Prévia

    public byte[]? PreviewBefore { get; private set; }
    public byte[]? PreviewAfter { get; private set; }
    public string PreviewSummary { get; private set; } = "";
    public List<string> PreviewNotes { get; private set; } = new();
    public string? PreviewError { get; private set; }
    public bool PreviewLoading { get; private set; }

    /// <summary>Trecho mostrado no "Depois".</summary>
    public VideoMoment PreviewMoment
    {
        get => _moment;
        set { if (_moment == value) return; _moment = value; RefreshPreview(); Notify(); }
    }

    /// <summary>Segundo do trecho principal mostrado na prévia.</summary>
    public double PreviewTime
    {
        get => _previewTime;
        set { if (_previewTime == value) return; _previewTime = value; RefreshPreview(); }
    }

    /// <summary>Versão mostrada na prévia (1…versões): combinação de capa, abertura, ritmo, textos e trilha.</summary>
    public int PreviewVersion
    {
        get => _previewVersion;
        set { if (_previewVersion == value) return; _previewVersion = value; RefreshPreview(); Notify(); }
    }

    /// <summary>A combinação mostrada na prévia do vídeo selecionado (cada vídeo tem o seu sorteio).</summary>
    public VideoVersion ShownVersion(VideoOptions o)
    {
        int index;
        lock (_lock) index = Math.Max(0, _items.FindIndex(i => i.Id == _selectedID));
        return o.Version(_previewVersion, index);
    }

    /// <summary>Redesenha o antes/depois do vídeo selecionado com as opções atuais.</summary>
    public void RefreshPreview()
    {
        _previewCts?.Cancel();
        Item? item;
        int index;
        lock (_lock)
        {
            index = _items.FindIndex(i => i.Id == _selectedID);
            item = index >= 0 ? _items[index] : null;
        }
        if (item?.Info is not VideoInfo info || item.Problem != null)
        {
            PreviewBefore = PreviewAfter = null;
            PreviewSummary = "";
            PreviewNotes = new();
            PreviewError = item?.Problem;
            PreviewLoading = item != null && item.Problem == null;
            Notify();
            return;
        }
        var o = Options;
        var moment = _moment;
        var time = _previewTime;
        var version = ShownVersion(o);
        o = o.Resolved(version);
        PreviewLoading = true;
        var cts = new CancellationTokenSource();
        _previewCts = cts;
        var ct = cts.Token;
        Notify();
        _ = Task.Run(async () =>
        {
            byte[]? before = null, after = null;
            var summary = "";
            var notes = new List<string>();
            string? error = null;
            try
            {
                // espera um instante: arrastar um controle não redesenha a cada passo
                await Task.Delay(180, ct).ConfigureAwait(false);
                var at = o.Mode == VideoMode.Clean ? time : o.TrimStart + time * o.Speed;
                before = await VideoTools.Run("ffmpeg", VideoPlan.SourceFrame(info, item.Path, at, 960), ct: ct).ConfigureAwait(false);
                if (VideoPlan.Problem(info, o.Mode) is string problem) throw new VideoFailure(problem);
                var s = await Sources(o, item.Path, info, version, index, ct).ConfigureAwait(false);
                summary = VideoPlan.Describe(o, s);
                notes = VideoPlan.Notes(o, s);
                after = o.Mode == VideoMode.Clean ? before
                    : await VideoTools.Run("ffmpeg", VideoPlan.ResultFrame(moment, o, s, moment == VideoMoment.End ? 0.5 : time), ct: ct).ConfigureAwait(false);
            }
            catch (OperationCanceledException) { return; }
            catch (Exception e) { error = e.Message; }
            if (ct.IsCancellationRequested) return;
            PreviewBefore = before;
            PreviewAfter = after;
            PreviewSummary = summary;
            PreviewNotes = notes;
            PreviewError = error;
            PreviewLoading = false;
            Notify();
        });
    }

    // MARK: - Assistir prévia

    public bool ClipLoading { get; private set; }
    public double ClipProgress { get; private set; }
    /// <summary>Vídeo leve pronto para tocar.</summary>
    public string? ClipPath { get; private set; }
    public string? ClipError { get; private set; }

    /// <summary>Monta o vídeo selecionado em tamanho reduzido, com capa, final, som e tudo o mais.</summary>
    public async Task MakeClip()
    {
        _clipCts?.Cancel();
        DropClip();
        Item? item;
        int index;
        lock (_lock)
        {
            index = _items.FindIndex(i => i.Id == _selectedID);
            item = index >= 0 ? _items[index] : null;
        }
        if (item?.Info is not VideoInfo info) return;
        var o = Options;
        var cts = new CancellationTokenSource();
        _clipCts = cts;
        var ct = cts.Token;
        ClipLoading = true;
        ClipProgress = 0;
        ClipError = null;
        Notify();
        try
        {
            if (VideoPlan.Problem(info, VideoMode.Edit) is string problem) throw new VideoFailure(problem);
            var version = ShownVersion(o);
            o = o.Resolved(version);
            var s = await Sources(o, item.Path, info, version, index, ct).ConfigureAwait(false);
            var plain = o.Mode == VideoMode.Clean ? new VideoOptions { Format = VideoFormat.Original } : o;
            var path = Path.Combine(TempFolder, $"previa_{Guid.NewGuid():N}.mp4");
            await VideoTools.Write(path, temp => VideoPlan.Render(plain, s, temp, preview: true), VideoPlan.Plan(plain, s).Duration, p =>
            {
                ClipProgress = p;
                Notify();
            }, ct).ConfigureAwait(false);
            ClipPath = path;
        }
        catch (OperationCanceledException) { return; }
        catch (Exception e) { ClipError = e.Message; }
        ClipLoading = false;
        Notify();
    }

    /// <summary>Para a montagem e apaga a prévia (ao fechar a janela).</summary>
    public void DropClip()
    {
        _clipCts?.Cancel();
        var old = ClipPath;
        ClipPath = null;
        ClipLoading = false;
        ClipError = null;
        if (old != null) try { File.Delete(old); } catch { }
    }

    /// <summary>Ao sair do app: para os processos do FFmpeg, espera os parciais sumirem e apaga os provisórios.</summary>
    public void StopForQuit()
    {
        _previewCts?.Cancel();
        DropClip();
        Cancel();
        for (var i = 0; i < 40 && Running; i++) Thread.Sleep(75);
        CleanTemp();
    }

    /// <summary>Apaga as imagens e prévias provisórias.</summary>
    public static void CleanTemp()
    {
        try { if (Directory.Exists(TempFolder)) Directory.Delete(TempFolder, true); } catch { }
    }
}
