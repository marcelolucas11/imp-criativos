using System.Collections.Concurrent;
using System.Globalization;
using IMPCriativos.Core.Models;
using IMPCriativos.Core.Pipeline;
using IMPCriativos.Core.Providers;
using IMPCriativos.Core.Storage;
using SkiaSharp;
using Xunit;

namespace IMPCriativos.Tests;

/// <summary>
/// 1.0.0-beta.36: com "Limpar logo e nome antes das variações" desligado, nada pode ser gasto antes das variações.
/// Roda lotes inteiros com uma IA de mentira e conta cada chamada.
/// </summary>
[Collection("Preferencias")]
public sealed class LimpezaDesligadaTests : IDisposable
{
    /// <summary>IA de mentira: devolve a própria imagem e guarda o que foi pedido em cada etapa.</summary>
    private sealed class FakeAI : IAIProvider
    {
        public readonly ConcurrentQueue<string> Clean = new(), Variation = new(), Plan = new(), Analysis = new(), Check = new(), Other = new();
        public int Total => Clean.Count + Variation.Count + Plan.Count + Analysis.Count + Check.Count + Other.Count;

        public Task<byte[]> EditImage(byte[] jpeg, string prompt, string aspectRatio, CancellationToken ct = default)
        {
            (prompt.Contains("Create a NEW variation") ? Variation : Clean).Enqueue(prompt);
            return Task.FromResult(jpeg);
        }

        public Task<string> Analyze(byte[] jpeg, string prompt, CancellationToken ct = default)
        {
            if (prompt.Contains("\"needs_cleaning\""))
            {
                Plan.Enqueue(prompt);
                return Task.FromResult("""
                    {"forbidden_terms": ["MARCA"], "original_text": "MARCA\nGANHE GIROS", "final_text": "GANHE GIROS",
                     "clean_instruction": "Erase the logo.", "variation_rules": "", "doubts": "", "needs_cleaning": true}
                    """);
            }
            if (prompt.Contains("EXPECTED TEXT:"))
            {
                Check.Enqueue(prompt);
                return Task.FromResult("""{"match": true, "differences": "", "brand_found": []}""");
            }
            if (prompt.Contains("quality checker"))
            {
                Analysis.Enqueue(prompt);
                return Task.FromResult("""{"clean": true, "found": [], "text": "GANHE GIROS"}""");
            }
            Other.Enqueue(prompt);
            return Task.FromResult("{}");
        }

        public Task<string> Complete(string prompt, CancellationToken ct = default)
        {
            Other.Enqueue(prompt);
            return Task.FromResult("{}");
        }

        public Task TestKey(CancellationToken ct = default) => Task.CompletedTask;
    }

    private sealed class FakeReader : ILocalTextReader
    {
        public string Value = "GANHE GIROS";
        public string? Text(string imagePath) => Value;
        public string? Description => "teste";
    }

    private const int Images = 3, Variations = 2;

    private readonly string _root = Path.Combine(Path.GetTempPath(), "imp-limpeza-" + Guid.NewGuid().ToString("N"));
    private readonly FakeAI _ai = new();
    private readonly FakeReader _ocr = new();
    private readonly ILocalTextReader? _oldReader = LocalOCR.Reader;
    private readonly AppSettings _settings;
    private readonly JobStore _store;
    private readonly JobRunner _runner;

    public LimpezaDesligadaTests()
    {
        Directory.CreateDirectory(_root);
        Paths.OverrideRoot(_root);
        Preferences.Reset(new Preferences(null));
        ApiKeyStore.ResetCache();
        ApiKeyStore.Save("chave-de-teste", ProviderKind.Gemini);
        ApiKeyStore.Save("chave-de-teste", ProviderKind.Openai);
        ProviderFactory.Override = (_, _) => _ai;
        LocalOCR.Reader = _ocr;
        _settings = new AppSettings();
        _store = new JobStore();
        _runner = new JobRunner(_store, _settings);
    }

    public void Dispose()
    {
        ProviderFactory.Override = null;
        LocalOCR.Reader = _oldReader;
        ApiKeyStore.ResetCache();
        Preferences.Reset();
        Paths.OverrideRoot(null);
        try { Directory.Delete(_root, recursive: true); } catch { }
    }

    private Job Create(bool skipCleaning, bool verify, BatchInstructions? instructions = null)
    {
        var files = new List<string>();
        for (var i = 0; i < Images; i++)
        {
            var path = Path.Combine(_root, $"criativo{i}.png");
            using var bmp = new SKBitmap(new SKImageInfo(80, 100, SKColorType.Rgba8888, SKAlphaType.Premul));
            bmp.Erase(new SKColor((byte)(40 * i), 90, 160));
            using var data = bmp.Encode(SKEncodedImageFormat.Png, 100);
            File.WriteAllBytes(path, data.ToArray());
            files.Add(path);
        }
        var client = new ClientProfile
        {
            Name = "teste",
            RemoveItems = new List<string>(ClientProfile.DefaultRemoveItems) { "Palavra \"MARCA\"" },
            Axes = new List<VariationAxis> { new("Neon", "Neon."), new("Noite", "Night.") },
        };
        return _store.CreateJob("lote", client, _root, files, Variations, ProviderKind.Openai, ProviderKind.Gemini, ProviderKind.Gemini,
            OutputSizeMode.Original, OutputFormat.Jpg, verify, instructions, skipCleaning: skipCleaning);
    }

    private async Task<Job> Run(Guid id)
    {
        await _runner.WaitIdle(TimeSpan.FromSeconds(60));
        Assert.False(_runner.IsRunning(id), "o lote não terminou a tempo");
        var job = _store.Get(id)!;
        Assert.Equal(JobState.Review, job.State);
        Assert.Equal(0, job.FailureCount);
        return job;
    }

    private async Task<Job> CreateAndRun(bool skipCleaning, bool verify, BatchInstructions? instructions = null)
    {
        var job = Create(skipCleaning, verify, instructions);
        _runner.Start(job.Id);
        return await Run(job.Id);
    }

    private CostEstimator.Estimate Estimate(bool verify, bool cleaning) => CostEstimator.Calculate(Images, Variations,
        ProviderKind.Openai, ProviderKind.Gemini, verify, _settings, cleaning);

    [Fact]
    public async Task Desligada_SoAsVariacoesGastam()
    {
        Assert.True(_settings.PlanningEnabled); // o planejamento está ligado de fábrica e mesmo assim não pode rodar
        var job = await CreateAndRun(skipCleaning: true, verify: false);

        Assert.Equal(Images * Variations, _ai.Variation.Count);
        Assert.Equal(_ai.Variation.Count, _ai.Total); // nenhuma outra chamada: planejamento, limpeza, análise ou checagem

        var only = Images * Variations * _settings.ImagePrice(ProviderKind.Gemini);
        Assert.Equal(only, job.CostUSD, 6);
        var est = Estimate(verify: false, cleaning: false);
        Assert.Equal((Images * Variations, 0, 0), (est.ImageCalls, est.AnalysisCalls, est.PlanningCalls));
        Assert.Equal(only, est.Usd, 6);
        Assert.Equal(new[] { ProviderKind.Gemini }, JobRunner.RequiredProviders(job));
    }

    [Fact]
    public async Task Desligada_ComConferenciaDoTexto_PagaSoUmaChecagemPorVariacao()
    {
        var job = await CreateAndRun(skipCleaning: true, verify: true);

        Assert.Equal(Images * Variations, _ai.Variation.Count);
        Assert.Equal(Images * Variations, _ai.Check.Count);
        Assert.Equal(_ai.Variation.Count + _ai.Check.Count, _ai.Total);
        Assert.Equal(Estimate(verify: true, cleaning: false).Usd, job.CostUSD, 6);

        // o texto vem da própria imagem; a leitura do computador só serve de base para a checagem
        Assert.All(_ai.Variation, p => Assert.Contains("the same text as the reference image", p));
        Assert.All(_ai.Variation, p => Assert.DoesNotContain("The reference has no text", p));
        Assert.All(_ai.Check, p => Assert.Contains("read automatically (OCR)", p));
        Assert.All(_ai.Check, p => Assert.Contains("GANHE GIROS", p));
    }

    [Fact]
    public async Task Desligada_MarcaNaImagem_SoAvisa()
    {
        _ocr.Value = "MARCA\nGANHE GIROS";
        var job = await CreateAndRun(skipCleaning: true, verify: false);

        Assert.Equal(Images * Variations, _ai.Total); // não refaz a variação nem limpa sozinha
        Assert.All(job.Items, i => Assert.Contains("MARCA", i.CleanWarning));
        Assert.All(job.Items.SelectMany(i => i.Variations), v => Assert.Contains("MARCA", v.TextWarning));
        Assert.All(job.Items, i => Assert.Equal("GANHE GIROS", i.Transcript));
        Assert.All(_ai.Variation, p => Assert.Contains("FORBIDDEN TERMS", p));
    }

    [Fact]
    public async Task Desligada_SemTextoLido_NaoChamaAChecagem()
    {
        _ocr.Value = "";
        await CreateAndRun(skipCleaning: true, verify: true);
        Assert.Equal(Images * Variations, _ai.Total);
        // sem leitura do computador, a variação ainda recebe a ordem de copiar o texto da imagem
        Assert.All(_ai.Variation, p => Assert.Contains("the same text as the reference image", p));
    }

    [Fact]
    public async Task Desligada_AlteracoesDeTextoContinuamValendo()
    {
        var ins = new BatchInstructions { Raw = "trocar", TextChanges = "Trocar \"GIROS\" por \"BÔNUS\"" };
        await CreateAndRun(skipCleaning: true, verify: true, ins);
        Assert.Equal(0, _ai.Plan.Count + _ai.Analysis.Count + _ai.Clean.Count + _ai.Other.Count);
        Assert.All(_ai.Variation, p => Assert.Contains("applying only these changes", p));
        Assert.All(_ai.Check, p => Assert.Contains("so they are expected:\nTrocar \"GIROS\" por \"BÔNUS\"", p));
    }

    [Fact]
    public async Task Desligada_RefazerALimpeza_LimpaSoAquelaImagem()
    {
        var job = await CreateAndRun(skipCleaning: true, verify: false);
        _runner.RedoClean(job.Id, job.Items[0].Id, null);
        var after = await Run(job.Id);

        Assert.Equal(1, _ai.Plan.Count);
        Assert.Equal(1, _ai.Clean.Count);
        Assert.Equal(1, _ai.Analysis.Count);
        Assert.False(after.UsesSentImage(after.Items[0]));
        Assert.True(after.UsesSentImage(after.Items[1]));
    }

    [Fact]
    public async Task Ligada_ContinuaComPlanejamentoLimpezaEAnalise()
    {
        var job = await CreateAndRun(skipCleaning: false, verify: true);
        Assert.Equal(Images, _ai.Plan.Count);
        Assert.Equal(Images, _ai.Clean.Count);
        Assert.Equal(Images, _ai.Analysis.Count);
        Assert.Equal(Images * Variations, _ai.Variation.Count);
        Assert.Equal(Images * Variations, _ai.Check.Count);
        Assert.Equal(0, _ai.Other.Count);
        Assert.All(_ai.Variation, p => Assert.Contains("must contain exactly this text", p));
        var est = Estimate(verify: true, cleaning: true);
        Assert.Equal(Images, est.PlanningCalls);
        Assert.Equal(est.Usd.ToString("F6", CultureInfo.InvariantCulture), job.CostUSD.ToString("F6", CultureInfo.InvariantCulture));
    }
}
