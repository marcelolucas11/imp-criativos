using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using IMPCriativos.App.UI;
using IMPCriativos.Core.Models;
using IMPCriativos.Core.Pipeline;

namespace IMPCriativos.App.Views;

public sealed class HomeView : Page
{
    protected override void Attach() => Subscribe(() => Model.Changed += Invalidate, () => Model.Changed -= Invalidate);

    protected override UIElement Render()
    {
        var jobs = Model.Jobs.Jobs;
        var running = jobs.Count(j => j.State == JobState.Running);
        var review = jobs.Count(j => j.State == JobState.Review);
        var exported = jobs.Any(j => j.State == JobState.Exported);

        var root = new StackPanel();
        U.Add(root, Kit.FieldlessRow(U.Header("O que você quer fazer?", "Criativos de cassino online e bet, em lote."),
            U.Btn("Como usar", () => Model.Selection = new SidebarItem.Settings(SettingsTab.Help), icon: Ico.Book)), 0);

        if (Model.Updater.AvailableRelease is { } r)
        {
            var text = U.T($"Versão {r.Version} disponível", 15, bold: true);
            text.VerticalAlignment = VerticalAlignment.Center;
            U.Add(root, U.Card(U.Row(new UIElement[] { Kit.IconTile(Ico.Download, 34), text },
                new UIElement[] { U.Btn("Ver atualização", () => Model.Selection = new SidebarItem.Settings(SettingsTab.Updates)) }, 12)), 20);
        }

        var actions = new UniformGrid3(4);
        actions.Add(Action(Ico.Batch, "Novo lote", "Limpa os criativos e cria variações de cada um com IA.", new SidebarItem.NewJob()));
        actions.Add(Action(Ico.Eraser, "Limpar logo", "Só tira o logo e os dados da empresa, sem criar variações.", new SidebarItem.CleanOnly()));
        actions.Add(Action(Ico.Mask, "Camuflador", "Prepara até 100 imagens para Stories e Feed com linhas e texturas. Sem IA e sem custo.", new SidebarItem.StoryOptimizer()));
        actions.Add(Action(Ico.Video, "Editor de vídeo", "Capa, vídeo no final, formato e limpeza em até 50 vídeos. Sem IA e sem custo.", new SidebarItem.VideoEditor()));
        U.Add(root, actions.Panel, 20);

        // primeiros passos: somem depois da chave, do primeiro lote e do primeiro download
        if (Model.MissingKeys || jobs.Count == 0 || !exported)
        {
            U.Add(root, U.Card(U.V(12, U.T("Primeiros passos", 16, bold: true),
                Step(!Model.MissingKeys, "Cole uma chave de API", "Gemini ou OpenAI. O Camuflador e o Editor de vídeo funcionam sem chave.",
                    U.Btn("Configurar", () => Model.Selection = new SidebarItem.Settings(SettingsTab.Ai))),
                U.Divider(),
                Step(jobs.Count > 0, "Monte o primeiro lote", "Arraste os criativos e escolha os prompts de variação.",
                    U.Btn("Novo lote", () => Model.Selection = new SidebarItem.NewJob())),
                U.Divider(),
                Step(exported, "Aprove e baixe", "Abra o lote no menu da esquerda, aprove as imagens e clique em Baixar aprovados.", null)), 20), 20);
        }

        var stats = new UniformGrid3();
        stats.Add(Stat("Em processamento", $"{running}", Ico.Refresh, running > 0 ? Brand.Red : Brand.Secondary));
        stats.Add(Stat("Aguardando revisão", $"{review}", Ico.Eye, review > 0 ? Brand.Warning : Brand.Secondary));
        stats.Add(Stat("Gasto estimado no mês", Model.Jobs.MonthCost.Usd(), Ico.Money, Brand.Secondary));
        U.Add(root, stats.Panel, 20);

        if (jobs.Count > 0)
        {
            U.Add(root, U.T("Lotes recentes", 18, bold: true), 26);
            var list = new StackPanel();
            foreach (var job in jobs.Take(10)) U.Add(list, RecentRow(job), 8);
            U.Add(root, list, 12);
        }
        return Kit.PageWith(root, 1080);
    }

    private Border Action(string icon, string title, string text, SidebarItem target)
    {
        var arrow = Kit.Icon(Ico.ArrowRight, 14);
        DockPanel.SetDock(arrow, Dock.Right);
        var top = new DockPanel { LastChildFill = false };
        top.Children.Add(arrow);
        var tile = Kit.IconTile(icon, 44);
        DockPanel.SetDock(tile, Dock.Left);
        top.Children.Add(tile);
        var card = U.Card(U.V(14, top, U.V(5, U.T(title, 18, bold: true), U.T(text, 12.5, color: Brand.Secondary))), 20);
        card.Cursor = Cursors.Hand;
        card.MouseEnter += (_, _) => { card.Background = Brand.SurfaceRaised; card.BorderBrush = Brand.Red; arrow.Foreground = Brand.Red; };
        card.MouseLeave += (_, _) => { card.Background = Brand.Surface; card.BorderBrush = Brand.Stroke; arrow.Foreground = Brand.Secondary; };
        Kit.Clickable(card, () => Model.Selection = target, title);
        return card;
    }

    private static UIElement Step(bool done, string title, string text, Button? button)
    {
        var icon = Kit.Icon(done ? Ico.Done : Ico.Circle, 18, done ? Brand.Success : Brand.Secondary);
        var texts = U.V(2, U.T(title, 13.5, weight: FontWeights.Medium, color: done ? Brand.Secondary : Brand.Text), U.Caption(text));
        texts.VerticalAlignment = VerticalAlignment.Center;
        var d = new DockPanel { LastChildFill = true };
        icon.Margin = new Thickness(0, 0, 12, 0);
        DockPanel.SetDock(icon, Dock.Left);
        d.Children.Add(icon);
        if (!done && button != null)
        {
            DockPanel.SetDock(button, Dock.Right);
            button.VerticalAlignment = VerticalAlignment.Center;
            d.Children.Add(button);
        }
        d.Children.Add(texts);
        return d;
    }

    private static Border Stat(string label, string value, string symbol, System.Windows.Media.Brush tint) =>
        U.Card(U.V(8, U.H(8, Kit.Icon(symbol, 14, tint), U.T(label, 13, color: tint)), U.T(value, 26, weight: FontWeights.SemiBold)));

    public static System.Windows.Media.Color StateColor(JobState s) => s switch
    {
        JobState.Running => Brand.RedColor,
        JobState.Review => Brand.Warning.Color,
        JobState.Exported => Brand.Success.Color,
        JobState.Cancelled => System.Windows.Media.Color.FromRgb(90, 90, 90),
        _ => System.Windows.Media.Colors.Gray,
    };

    private UIElement RecentRow(Job job)
    {
        var right = new List<UIElement>();
        if (job.State == JobState.Running) right.Add(U.Progress(job.Progress, 120));
        right.Add(U.Caption(job.CostUSD.Usd()));
        right.Add(U.Pill(job.State.Label(), StateColor(job.State)));
        var card = U.Card(U.Row(new UIElement[]
        {
            U.V(3, U.T(job.Name, 15, bold: true, wrap: false),
                U.Caption($"{job.Client.Name} · {job.Items.Count} criativos · {(job.IsCleanOnly ? "só limpeza" : $"{job.VariationsPerItem} variações")} · {Short(job.CreatedAt)}")),
        }, right, 14), 14);
        card.Cursor = Cursors.Hand;
        var id = job.Id;
        card.MouseEnter += (_, _) => card.Background = Brand.SurfaceRaised;
        card.MouseLeave += (_, _) => card.Background = Brand.Surface;
        Kit.Clickable(card, () => Model.Selection = new SidebarItem.JobItem(id), job.Name);
        return card;
    }
}

/// <summary>Colunas iguais (os cartões e os quadros de números do Início).</summary>
public sealed class UniformGrid3
{
    public Grid Panel { get; } = new();
    private int _n;

    public UniformGrid3(int columns = 3)
    {
        for (var i = 0; i < columns; i++)
            Panel.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
    }

    public void Add(FrameworkElement e)
    {
        e.Margin = new Thickness(_n == 0 ? 0 : 7, 0, _n == Panel.ColumnDefinitions.Count - 1 ? 0 : 7, 0);
        Grid.SetColumn(e, _n++);
        Panel.Children.Add(e);
    }
}
