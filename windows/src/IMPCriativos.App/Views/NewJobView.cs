using System.Windows;
using System.Windows.Controls;
using IMPCriativos.App.Services;
using IMPCriativos.App.UI;
using IMPCriativos.Core.Models;
using IMPCriativos.Core.Pipeline;
using IMPCriativos.Core.Providers;
using IMPCriativos.Core.Storage;

namespace IMPCriativos.App.Views;

/// <summary>
/// Novo lote (limpeza + variações) e, desde a 1.0.0-beta.20, o módulo "Limpar logo" (<c>cleanOnly</c>):
/// a mesma tela sem as variações. Desde a beta.31, o Limpar logo não usa os Prompts de variação.
/// </summary>
public sealed class NewJobView : Page
{
    private readonly bool _cleanOnly;

    private string _name = "";
    private Guid? _clientID;
    private List<string> _files = new();
    private int _variations = 4;
    private bool _axisTest;
    private bool _skipClean;
    private MetaFormat? _cleanSize;
    // null = o que está em Configurações → IA e chaves
    private ModelChoice? _cleanPick, _variationPick, _analysisPick;
    private MetaFormat? _formatPick;
    private ModelChoice _cleanAI => _cleanPick ?? Model.Settings.Stage(AIStage.Clean).Primary;
    private ModelChoice _variationAI => _variationPick ?? Model.Settings.Stage(AIStage.Variation).Primary;
    private ModelChoice _analysisAI => _analysisPick ?? Model.Settings.Stage(AIStage.Analysis).Primary;
    private MetaFormat _metaFormat => _formatPick ?? Model.Settings.DefaultFormat;
    private bool _advancedOpen;
    private OutputFormat _format = OutputFormat.Jpg;
    private bool _verifyText = true;
    private string? _error;

    // Instruções do lote (1.0.0-beta.6)
    private string _instructionsText = "";
    private string? _interpretedRaw;
    private bool _interpreting;
    private string? _interpretNote;
    private string _removeText = "";
    private string _textChangesText = "";
    private string _directionText = "";

    /// <summary>Acima disso, o app pede confirmação antes de iniciar.</summary>
    public const int BigBatch = 60;

    /// <summary>Imagens na lista (teste de fumaça).</summary>
    public int FileCount => _files.Count;

    /// <summary>Anexa imagens sem abrir a janela de arquivos (teste de fumaça).</summary>
    public void AttachForTest(IReadOnlyCollection<string> files) => _files = ImageIntake.Add(files, _files).Files;

    private Button? _startButton;
    private TextBox? _nameField;
    private ContentControl _footer = new();
    private ContentControl _interpretedArea = new();

    public NewJobView(bool cleanOnly)
    {
        _cleanOnly = cleanOnly;
        PickFirstClient();
    }

    /// <summary>Sem conjunto escolhido (ou com um que foi excluído), usa o primeiro da lista.</summary>
    private void PickFirstClient()
    {
        if (_cleanOnly || Model.Clients.Client(_clientID) != null) return;
        _clientID = Model.Clients.Clients.FirstOrDefault()?.Id;
        if (Client is ClientProfile c) _variations = Math.Max(1, c.DefaultVariations);
    }

    protected override void Attach() =>
        Subscribe(() => Model.Clients.Changed += Invalidate, () => Model.Clients.Changed -= Invalidate);

    private static readonly ClientProfile CleanLogo = ClientProfile.CleanLogo;

    /// <summary>Conjunto de prompts em uso (no Limpar logo, o interno do módulo).</summary>
    private ClientProfile? Client => _cleanOnly ? CleanLogo : Model.Clients.Client(_clientID);
    private ProviderKind CleanProvider => _cleanAI.Provider;
    private ProviderKind VariationProvider => _variationAI.Provider;
    private ProviderKind AnalysisProvider => _analysisAI.Provider;

    /// <summary>O lote passa pela limpeza? (Sempre no módulo "Limpar logo"; no lote normal, a menos que seja desligada.)</summary>
    private bool Cleaning => _cleanOnly || !_skipClean;

    /// <summary>1.0.0-beta.36: com a limpeza desligada, a IA das checagens só é usada para conferir o texto das variações.</summary>
    private bool UsesAnalysis => Cleaning || _verifyText;

    private List<ProviderKind> UsedProviders
    {
        get
        {
            if (_cleanOnly) return new List<ProviderKind> { CleanProvider, AnalysisProvider };
            var list = new List<ProviderKind>();
            if (Cleaning) list.Add(CleanProvider);
            list.Add(VariationProvider);
            if (UsesAnalysis) list.Add(AnalysisProvider);
            return list;
        }
    }

    private ProviderKind? MissingKey => UsedProviders.Where(p => !ApiKeyStore.HasKey(p)).Cast<ProviderKind?>().FirstOrDefault();

    private OutputSizeMode SizeMode => _cleanOnly ? (_cleanSize?.SizeMode() ?? OutputSizeMode.Original) : _metaFormat.SizeMode();

    private bool HasInstructions => _instructionsText.Trimmed().Length > 0;
    private bool NeedsInterpretation => HasInstructions && _interpretedRaw != _instructionsText;
    private List<string> SavedInstructions =>
        _cleanOnly ? Model.Settings.SavedCleanInstructions : Client?.SavedInstructions ?? new List<string>();

    private BatchInstructions? CurrentInstructions
    {
        get
        {
            if (!HasInstructions || NeedsInterpretation) return null;
            var remove = _removeText.Split('\n', '\r').Select(x => x.Trimmed()).Where(x => x.Length > 0).ToList();
            var ins = new BatchInstructions
            {
                Raw = _instructionsText.Trimmed(), RemoveItems = remove, TextChanges = _textChangesText.Trimmed(),
                Direction = _cleanOnly ? "" : _directionText.Trimmed(),
            };
            return ins.IsEmpty ? null : ins;
        }
    }

    private int AxesCount => Client is ClientProfile c ? (c.Axes.Count == 0 ? ClientProfile.DefaultAxes.Count : c.Axes.Count) : 0;
    private int EffectiveVariations => _cleanOnly ? 0 : (_axisTest ? AxesCount : _variations);
    private int TotalVariations => _files.Count * EffectiveVariations;

    private CostEstimator.Estimate Estimate => CostEstimator.Calculate(_files.Count, EffectiveVariations, CleanProvider, VariationProvider,
        _verifyText && !_cleanOnly, Model.Settings, Cleaning);

    private string TimeLabel
    {
        get
        {
            var snaps = SpeedMonitor.Shared.Snapshots;
            var lat = snaps.TryGetValue(_cleanOnly ? CleanProvider : VariationProvider, out var s) ? s.Latency : null;
            return CostEstimator.MinutesLabel(CostEstimator.Minutes(_files.Count, EffectiveVariations, Model.Settings, lat, Cleaning));
        }
    }

    protected override UIElement Render()
    {
        PickFirstClient();
        _footer = new ContentControl();
        _interpretedArea = new ContentControl();
        var root = new StackPanel();
        U.Add(root, _cleanOnly
            ? U.Header("Limpar logo", "Tira o logo e os dados da empresa dos criativos. Não cria variações.")
            : U.Header("Novo lote", "Coloque os criativos, escolha os prompts e o app cria as variações."), 0);

        U.Add(root, Kit.StepCard(1, "Criativos", null, new ImageDropArea(_files, (files, folder) =>
        {
            _files = files;
            if (folder != null && _name.Trim().Length == 0 && _nameField != null) _nameField.Text = folder;
            UpdateFooter();
        })), 20);

        if (_cleanOnly) U.Add(root, RemovalStep(), 16);
        else
        {
            U.Add(root, VariationStep(), 16);
            U.Add(root, Kit.StepCard(3, "Instruções (opcional)", "Algo que vale só para este lote. Soma com o que já está nos prompts.", InstructionsEditor()), 16);
        }

        // Saída
        UIElement size = _cleanOnly
            ? U.Combo(new MetaFormat?[] { null, MetaFormat.Feed, MetaFormat.Story }, _cleanSize,
                f => f == null ? "Manter o tamanho original" : f.Value.Label(), f => { _cleanSize = f; }, 300)
            : U.Combo(MetaFormatExt.All, _metaFormat, f => f.Label(), f => { _formatPick = f; }, 300);
        _nameField = U.Field(_name, v => _name = v, _cleanOnly ? "Ex.: Limpeza novembro" : "Ex.: Campanha novembro");
        U.Add(root, Kit.StepCard(_cleanOnly ? 3 : 4, "Saída", null,
            Kit.FieldRow("Tamanho", size),
            Kit.FieldRow("Formato", U.Segmented(new[] { OutputFormat.Jpg, OutputFormat.Png }, _format, f => f.Label(), f => { _format = f; Rerender(); })),
            Kit.FieldRow("Nome do lote", Sized(_nameField, 300),
                "Opcional. Em branco, o app usa a data.")), 16);

        U.Add(root, Advanced(), 16);
        if (_error != null) U.Add(root, U.Error(_error), 12);
        UpdateFooter();
        return Kit.PageWith(root, 920, Kit.ActionBar(_footer));
    }

    private static FrameworkElement Sized(FrameworkElement e, double w) { e.Width = w; return e; }

    /// <summary>Passo 2 do Limpar logo: o que sempre sai e o que mais tirar.</summary>
    private UIElement RemovalStep()
    {
        var chips = new WrapPanel();
        foreach (var i in CleanLogo.RemoveItems) chips.Children.Add(Kit.Chip(i, Ico.Check));
        return Kit.StepCard(2, "O que remover", "Isto sai sempre. Depois, a IA confere a imagem e refaz a limpeza uma vez se ainda sobrar marca.",
            chips, U.V(6, U.T("Algo mais para remover? (opcional)", 13, weight: FontWeights.Medium), InstructionsEditor()));
    }

    /// <summary>Passo 2 do Novo lote: prompts, quantidade e limpeza.</summary>
    private UIElement VariationStep()
    {
        var clients = Model.Clients.Clients;
        var client = Client;
        var pick = U.H(8,
            U.Combo(new Guid?[] { null }.Concat(clients.Select(c => (Guid?)c.Id)), _clientID,
                id => id == null ? "Selecione…" : clients.First(c => c.Id == id).Name,
                id =>
                {
                    _clientID = id;
                    if (Client is ClientProfile c) _variations = Math.Max(1, c.DefaultVariations);
                    Rerender();
                }, 220),
            U.Btn("Editar prompts", EditPrompts, icon: Ico.Edit));
        var rows = new List<UIElement?>
        {
            Kit.FieldRow("Prompts de variação", pick, client != null
                ? $"Remove {client.RemoveItems.Count} itens · {client.Axes.Count} ideias de variação (eixos)" : "Escolha um conjunto para continuar."),
            client?.HasPlaceholderTerms == true
                ? U.Warning("Este conjunto ainda tem os nomes de exemplo (\"Minha Bet\", @minhabet). Clique em Editar prompts e troque pelos nomes reais.") : null,
            U.Divider(),
            Kit.FieldRow("Modo", U.Segmented(new[] { false, true }, _axisTest, t => t ? "Teste de eixos" : "Normal", t => { _axisTest = t; Rerender(); }),
                _axisTest ? $"Cada criativo passa por todos os {AxesCount} eixos do conjunto, na ordem da lista." : "Cada criativo ganha a quantidade de variações que você escolher."),
        };
        if (!_axisTest)
            rows.Add(Kit.FieldRow("Variações por criativo", Kit.Counter(_variations, 1, 10, v => { _variations = v; Rerender(); })));
        else
            rows.Add(U.Caption(_files.Count <= 1
                    ? $"1 imagem → {AxesCount} variações. Na revisão e no arquivo final, cada uma leva o número e o nome do eixo, para comparar."
                    : $"{_files.Count} imagens → {TotalVariations} variações. Para comparar os eixos, o ideal é usar 1 imagem.",
                _files.Count > 1 ? Brand.Warning : Brand.Secondary));
        rows.Add(U.Divider());
        rows.Add(Kit.FieldRow("Limpar logo e nome antes das variações",
            Kit.Switch("Limpar logo e nome antes das variações", !_skipClean, v => { _skipClean = !v; Rerender(); }),
            _skipClean
                ? "Desligado: as imagens já vêm limpas e vão direto para as variações. Nenhuma IA é usada antes delas, então nada é gasto com limpeza. Se ainda houver marca escrita, o app só avisa na revisão."
                : "Ligado: tira o logo e os dados da empresa antes de criar as variações."));
        return Kit.StepCard(2, "Variações", null, rows.ToArray());
    }

    private UIElement Advanced()
    {
        var rows = new List<UIElement?>();
        if (Cleaning)
            rows.Add(Kit.FieldRow("IA da limpeza", ModelMenu.Create(ModelRole.Image, _cleanAI, c => { if (c != null) { _cleanPick = c; Rerender(); } })));
        if (!_cleanOnly)
            rows.Add(Kit.FieldRow("IA das variações", ModelMenu.Create(ModelRole.Image, _variationAI, c => { if (c != null) { _variationPick = c; Rerender(); } })));
        if (UsesAnalysis)
            rows.Add(Kit.FieldRow("IA das checagens", ModelMenu.Create(ModelRole.Text, _analysisAI, c => { if (c != null) { _analysisPick = c; Rerender(); } })));
        if (!_cleanOnly)
            rows.Add(Kit.FieldRow("Conferir o texto de cada variação", Kit.Switch("Conferir o texto de cada variação", _verifyText, v => { _verifyText = v; Rerender(); }),
                "Avisa na revisão quando o texto sai diferente do original."));
        var summary = _cleanOnly
            ? $"Limpeza: {_cleanAI.Model} · Checagem: {_analysisAI.Model}"
            : $"Variações: {_variationAI.Model} · Limpeza: {(Cleaning ? _cleanAI.Model : "desligada")} · Checagem: {(UsesAnalysis ? _analysisAI.Model : "desligada")}";
        return Kit.AdvancedCard("Opções avançadas", summary, _advancedOpen, v => { _advancedOpen = v; Rerender(); }, rows.ToArray());
    }

    /// <summary>Abre a janela Prompts de variação (até a beta.30 era a aba Clientes).</summary>
    private void EditPrompts()
    {
        var w = new PromptsWindow(_clientID) { Owner = Window.GetWindow(this) };
        w.ShowDialog();
        if (w.Selected != _clientID)
        {
            _clientID = w.Selected;
            if (Client is ClientProfile c) _variations = Math.Max(1, c.DefaultVariations);
        }
        Rerender();
    }

    /// <summary>Estimativa e botão de iniciar (atualizados sem redesenhar a tela, para não perder o que está sendo digitado).</summary>
    private void UpdateFooter()
    {
        var est = Estimate;
        var price = U.T(est.Usd.Usd(), 22, weight: FontWeights.SemiBold);
        var label = U.T(_files.Count == 0 ? "custo estimado" : $"custo estimado · {TimeLabel}", 13, color: Brand.Secondary);
        label.VerticalAlignment = VerticalAlignment.Bottom;
        label.Margin = new Thickness(0, 0, 0, 4);
        var left = U.V(2, U.H(8, price, label),
            U.Caption($"{est.ImageCalls} imagens geradas · {est.AnalysisCalls} checagens" + (Cleaning && Model.Settings.PlanningEnabled ? $" · {est.PlanningCalls} planejamentos" : "")));
        left.ToolTip = "Estimativa com a tabela de preços de Configurações → IA e chaves. O custo real é cobrado pelo Google ou pela OpenAI na sua conta.";
        var right = new List<UIElement>();
        if (MissingKey is ProviderKind k)
            right.Add(U.Btn($"Configurar chave do {k.Label()}", () => Model.Selection = new SidebarItem.Settings(SettingsTab.Ai), icon: Ico.Key));
        else if (_files.Count == 0 || Client == null)
        {
            var t = U.T(_files.Count == 0 ? "Coloque os criativos para começar" : "Escolha os prompts de variação", color: Brand.Secondary);
            t.VerticalAlignment = VerticalAlignment.Center;
            right.Add(t);
        }
        _startButton = U.Btn(NeedsInterpretation ? "Interpretar instruções" : (_cleanOnly ? "Iniciar limpeza" : "Iniciar lote"), OnStart,
            primary: true, enabled: Client != null && _files.Count > 0 && MissingKey == null && !_interpreting,
            icon: NeedsInterpretation ? Ico.Search : Ico.Play);
        _startButton.Padding = new Thickness(18, 9, 18, 9);
        right.Add(_startButton);
        _footer.Content = U.Row(new UIElement[] { left }, right, 16);
    }

    private void OnStart()
    {
        if (NeedsInterpretation) { Interpret(); return; }
        if (TotalVariations > BigBatch)
        {
            var est = Estimate;
            if (!Confirm($"Lote grande: {TotalVariations} variações",
                    $"{_files.Count} criativo(s) × {EffectiveVariations} variações. Custo estimado {est.Usd.Usd()} e tempo {TimeLabel}. Dá para pausar a qualquer momento sem perder o que já foi feito.\n\nIniciar ({est.Usd.Usd()}, {TimeLabel})?"))
                return;
        }
        StartJob();
    }

    private void StartJob()
    {
        if (Client is not ClientProfile client || _files.Count == 0) return;
        _error = null;
        var axisTest = !_cleanOnly && _axisTest;
        var auto = _cleanOnly ? "Limpeza" : (axisTest ? $"{client.Name} teste de eixos" : client.Name);
        var jobName = _name.Trim().Length == 0 ? $"{auto} {Short(DateTime.UtcNow)}" : _name.Trim();
        var folder = Path.GetDirectoryName(Path.GetFullPath(_files[0])) ?? "";
        try
        {
            var job = Model.Jobs.CreateJob(jobName, client, folder, _files, _variations, CleanProvider, VariationProvider, AnalysisProvider,
                SizeMode, _format, _verifyText && !_cleanOnly, CurrentInstructions, axisTest, _cleanOnly, !_cleanOnly && _skipClean);
            var info = new List<string>();
            if (_cleanOnly) info.Add("Só limpeza (módulo Limpar logo)");
            else
            {
                info.Add($"Prompts: {client.Name}");
                info.Add(axisTest ? $"teste de eixos: {job.VariationsPerItem} eixos por criativo" : $"{_variations} variações");
                info.Add($"checagem de texto: {(_verifyText ? "sim" : "não")}");
            }
            info.Add(Cleaning ? "limpeza ligada" : "limpeza desligada (nenhuma IA antes das variações)");
            info.Add($"{SizeMode.Label} {_format.Label()}");
            AppLog.Info(LogCategory.Lote, $"Lote criado: {_files.Count} criativos.",
                details: string.Join(" · ", info) + (job.Instructions is BatchInstructions ins ? $"\nInstruções: {ins.Raw}\n{ins.Summary}" : ""),
                jobID: job.Id, jobName: job.Name);
            // a escolha do lote vira a principal de cada etapa (a reserva continua a de Configurações)
            if (Cleaning && _cleanPick != null) Model.Settings.AdoptForBatch(_cleanPick, AIStage.Clean);
            if (!_cleanOnly)
            {
                if (_variationPick != null) Model.Settings.AdoptForBatch(_variationPick, AIStage.Variation);
                if (_formatPick is MetaFormat f) Model.Settings.DefaultFormat = f;
            }
            if (UsesAnalysis && _analysisPick != null) Model.Settings.AdoptForBatch(_analysisPick, AIStage.Analysis);
            Model.Runner.Start(job.Id);
            // limpa o formulário para o próximo lote
            _files = new List<string>();
            _name = "";
            _cleanPick = _variationPick = _analysisPick = null;
            _formatPick = null;
            ClearInstructions();
            Model.Selection = new SidebarItem.JobItem(job.Id);
        }
        catch (Exception e)
        {
            _error = $"Não foi possível criar o lote: {e.Message}";
            AppLog.Error(LogCategory.Lote, $"Não foi possível criar o lote: {e.Message}", details: folder);
            Rerender();
        }
    }

    // MARK: Instruções do lote

    private UIElement InstructionsEditor()
    {
        var box = U.Field(_instructionsText, v =>
            {
                _instructionsText = v;
                UpdateInstructionButtons();
                UpdateInterpreted();
                UpdateFooter();
            },
            _cleanOnly ? "Ex.: tirar também o nome Aviator e o selo do canto"
                       : "Ex.: tirar todo nome Aviator, adicionar o nome Y no topo, criar ângulos bem diferentes",
            multiline: true, minHeight: 70);
        box.MaxHeight = 140;

        var saved = SavedInstructions;
        var savedMenu = new Button { Content = "Instruções salvas  ▾", IsEnabled = saved.Count > 0, Padding = new Thickness(12, 5, 12, 5) };
        savedMenu.Click += (_, _) =>
        {
            var m = new ContextMenu { PlacementTarget = savedMenu };
            foreach (var t in saved)
            {
                var mi = new MenuItem { Header = MenuTitle(t) };
                var text = t;
                mi.Click += (_, _) => { box.Text = text; };
                m.Items.Add(mi);
            }
            if (saved.Count > 0)
            {
                m.Items.Add(new Separator());
                var del = new MenuItem { Header = "Apagar" };
                foreach (var t in saved)
                {
                    var mi = new MenuItem { Header = MenuTitle(t) };
                    var text = t;
                    mi.Click += (_, _) => DeleteSaved(text);
                    del.Items.Add(mi);
                }
                m.Items.Add(del);
            }
            m.IsOpen = true;
        };
        _saveButton = U.Btn("Salvar para usar depois", SaveInstructions, tooltip: "Guarda este texto para usar em outros lotes");
        _interpretButton = U.Btn("Interpretar", Interpret, icon: Ico.Search, tooltip: "A IA lê o texto e separa o que é para remover, alterar ou variar");
        UpdateInstructionButtons();
        var actions = U.Row(new UIElement?[] { _interpretButton, _interpreting ? U.Caption("Lendo as instruções…") : null },
            new UIElement?[] { saved.Count > 0 ? savedMenu : null, _saveButton });

        UpdateInterpreted();
        return U.V(10, box, actions, _interpretedArea);
    }

    private Button? _saveButton, _interpretButton;

    private void UpdateInstructionButtons()
    {
        if (_interpretButton != null) _interpretButton.IsEnabled = HasInstructions && !_interpreting;
        if (_saveButton != null)
            _saveButton.IsEnabled = Client != null && HasInstructions && !SavedInstructions.Contains(_instructionsText.Trimmed());
    }

    private void UpdateInterpreted()
    {
        if (HasInstructions && !NeedsInterpretation)
        {
            var s = U.V(8, U.Divider(), U.Caption("Confira como o app entendeu. Você pode editar antes de iniciar."),
                InstructionField("Remover também (limpeza e checagens)", _removeText, v => _removeText = v, "Um item por linha. Ex.: Nome Aviator (em qualquer lugar)"),
                InstructionField("Alterar o texto dos criativos", _textChangesText, v => _textChangesText = v, "Ex.: incluir o nome \"Nome Novo\" no topo"),
                _cleanOnly ? null : InstructionField("Direção das variações", _directionText, v => _directionText = v, "Ex.: ângulos bem diferentes e variados"),
                _interpretNote != null ? U.Warning(_interpretNote) : null);
            _interpretedArea.Content = s;
        }
        else if (NeedsInterpretation && _interpretedRaw != null)
        {
            _interpretedArea.Content = U.Warning("O texto mudou. Clique em Interpretar de novo.");
        }
        else _interpretedArea.Content = null;
    }

    private static UIElement InstructionField(string title, string value, Action<string> set, string prompt) =>
        U.V(4, U.T(title, 11.5, bold: true), U.Field(value, set, prompt, multiline: true, minHeight: 30));

    private static string MenuTitle(string t)
    {
        var one = t.Replace("\n", " ");
        return one.Length > 70 ? one[..70] + "…" : one;
    }

    private void Apply(BatchInstructions ins)
    {
        _removeText = string.Join("\n", ins.RemoveItems);
        _textChangesText = ins.TextChanges;
        _directionText = ins.Direction;
    }

    private async void Interpret()
    {
        var raw = _instructionsText;
        if (raw.Trimmed().Length == 0 || _interpreting) return;
        _interpreting = true;
        _interpretNote = null;
        Rerender();
        try
        {
            var (ins, used) = await InstructionInterpreter.Interpret(raw.Trimmed(), AnalysisProvider, Model.Settings);
            if (_instructionsText != raw) return; // mudou enquanto interpretava
            Apply(ins);
            if (ins.IsEmpty) _interpretNote = "Nada aproveitável nessas instruções. Preencha os campos à mão se quiser.";
            _interpretedRaw = raw;
            AppLog.Info(LogCategory.Lote, $"Instruções do lote interpretadas com {used.Label()}.", details: $"{raw.Trimmed()}\n\n{ins.Summary}");
        }
        catch (Exception e)
        {
            if (_instructionsText != raw) return;
            Apply(_cleanOnly
                ? new BatchInstructions { Raw = raw.Trimmed(), RemoveItems = new List<string> { raw.Trimmed() } }
                : new BatchInstructions { Raw = raw.Trimmed(), Direction = raw.Trimmed() });
            _interpretNote = $"Não consegui interpretar ({e.Message}). Coloquei tudo em {(_cleanOnly ? "Remover também" : "Direção das variações")}; ajuste os campos se precisar.";
            _interpretedRaw = raw;
            AppLog.Warning(LogCategory.Lote, "Não foi possível interpretar as instruções do lote.",
                details: string.Join("\n\n", new[] { raw.Trimmed(), e.Message, e.AiDetails() }.Where(x => x != null)));
        }
        finally
        {
            _interpreting = false;
            Rerender();
        }
    }

    private void ClearInstructions()
    {
        _instructionsText = "";
        _interpretedRaw = null;
        _interpretNote = null;
        _removeText = "";
        _textChangesText = "";
        _directionText = "";
    }

    private void SaveInstructions()
    {
        var t = _instructionsText.Trimmed();
        Store(new[] { t }.Concat(SavedInstructions.Where(x => x != t)).Take(20).ToList());
        AppLog.Info(LogCategory.Clientes, _cleanOnly ? "Instrução salva em Limpar logo." : $"Instrução de lote salva no conjunto {Client?.Name}.", details: t);
    }

    private void DeleteSaved(string t) => Store(SavedInstructions.Where(x => x != t).ToList());

    private void Store(List<string> list)
    {
        if (_cleanOnly) Model.Settings.SavedCleanInstructions = list;
        else if (Client is ClientProfile c)
        {
            c.SavedInstructions = list;
            Model.Clients.Save(c);
        }
        Rerender();
    }
}
