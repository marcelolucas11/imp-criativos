using System.Windows;
using System.Windows.Controls;
using IMPCriativos.App.UI;
using IMPCriativos.Core.Video;

namespace IMPCriativos.App.Views;

/// <summary>1.0.0-beta.35: quadros "Corte e ritmo" (com aberturas e ritmos para testar) e "Versões" (sorteio de combinações) do Editor de vídeo.</summary>
public sealed partial class VideoEditorView
{
    /// <summary>O que muda o desenho destes quadros (os sliders e a seed digitada não entram).</summary>
    private static string VersionStructure(VideoOptions o) => string.Join(",", o.MoreStarts.Count, o.MoreSpeeds.Count, o.Draw);

    private Border CutSection(VideoOptions o)
    {
        var rows = new List<UIElement?>();
        for (var i = 0; i <= o.MoreStarts.Count; i++)
        {
            var at = i - 1;
            rows.Add(Option(at, o.MoreStarts.Count, "Tirar esta abertura", x => x.MoreStarts.RemoveAt(at),
                SliderRow(o.MoreStarts.Count == 0 ? "Tirar do início" : $"Abertura {i + 1}", at < 0 ? o.TrimStart : o.MoreStarts[at], VideoOptions.StartRange, 0.1, "{0:0.0} s", (x, v) =>
                {
                    if (at < 0) x.TrimStart = v;
                    else if (at < x.MoreStarts.Count) x.MoreStarts[at] = v;
                }, o.MoreStarts.Count == 0 ? 92 : 46)));
        }
        rows.Add(More("Mais uma abertura para testar", o.MoreStarts.Count < VideoOptions.MaxOpenings - 1, x => x.MoreStarts.Add(x.NextStart)));
        rows.Add(U.Caption(VideoLabels.OpeningHint));
        rows.Add(SliderRow("Tirar do fim", o.TrimEnd, VideoOptions.TrimRange, 0.1, "{0:0.0} s", (x, v) => x.TrimEnd = v));
        for (var i = 0; i <= o.MoreSpeeds.Count; i++)
        {
            var at = i - 1;
            rows.Add(Option(at, o.MoreSpeeds.Count, "Tirar este ritmo", x => x.MoreSpeeds.RemoveAt(at),
                SliderRow(o.MoreSpeeds.Count == 0 ? "Velocidade" : $"Ritmo {i + 1}", at < 0 ? o.Speed : o.MoreSpeeds[at], VideoOptions.SpeedRange, 0.05, "{0:0.00}×", (x, v) =>
                {
                    if (at < 0) x.Speed = v;
                    else if (at < x.MoreSpeeds.Count) x.MoreSpeeds[at] = v;
                }, o.MoreSpeeds.Count == 0 ? 92 : 46)));
        }
        rows.Add(More("Mais um ritmo para testar", o.MoreSpeeds.Count < VideoOptions.MaxPaces - 1, x => x.MoreSpeeds.Add(x.NextSpeed)));
        rows.Add(U.Caption(VideoLabels.PaceHint));
        rows.Add(Kit.Stacked("Duração máxima", U.Segmented(VideoLabels.All<VideoLimit>(), o.Limit, l => l.Label(), v => Edit(x => x.Limit = v))));
        rows.Add(U.Caption(VideoLabels.LimitHint));
        return U.Section("Corte e ritmo", rows.ToArray());
    }

    private Border VersionsSection(VideoOptions o)
    {
        var rows = new List<UIElement?>
        {
            U.Caption(VideoLabels.VersionsHint),
            Toggle("Sortear combinações", o.Draw, (x, v) =>
            {
                x.Draw = v;
                // ligar o sorteio sem seed já põe uma, para o lote poder ser repetido
                if (v && x.Seed.Trim().Length == 0) x.Seed = VideoDraw.NewSeed();
            }, VideoLabels.DrawHint),
        };
        if (o.Draw)
        {
            rows.Add(SliderRow("Versões por vídeo", o.DrawCount, (1, VideoOptions.MaxVersions), 1, "{0:0}", (x, v) => x.DrawCount = (int)Math.Round(v)));
            var seed = U.Field(o.Seed, v => Edit(x => x.Seed = v, rebuild: false), "1");
            seed.Width = 160;
            seed.MaxLength = VideoDraw.MaxSeed;
            System.Windows.Automation.AutomationProperties.SetName(seed, "Seed");
            rows.Add(Kit.FieldRow("Seed", U.H(8, seed, U.Btn("Nova seed", () => seed.Text = VideoDraw.NewSeed()))));
            rows.Add(U.Caption(VideoLabels.SeedHint));
        }
        return U.Section("Versões", rows.ToArray());
    }

    private Button More(string text, bool enabled, Action<VideoOptions> add)
    {
        var b = U.Btn(text, () => Edit(add), enabled: enabled, icon: Ico.Add);
        b.HorizontalAlignment = HorizontalAlignment.Left;
        return b;
    }

    /// <summary>Uma linha da lista de aberturas ou ritmos. A primeira (<paramref name="at"/> −1) não sai: é o valor principal.</summary>
    private UIElement Option(int at, int extra, string help, Action<VideoOptions> remove, UIElement row)
    {
        if (extra == 0) return row;
        var b = U.Btn("", () => { if (at >= 0) Edit(remove); }, tooltip: help, icon: Ico.Close);
        b.VerticalAlignment = VerticalAlignment.Center;
        b.Margin = new Thickness(8, 0, 0, 0);
        // na primeira linha o botão só guarda o lugar, para os controles ficarem alinhados
        if (at < 0) b.Visibility = Visibility.Hidden;
        var line = new DockPanel { LastChildFill = true };
        DockPanel.SetDock(b, Dock.Right);
        line.Children.Add(b);
        line.Children.Add(row);
        return line;
    }
}
