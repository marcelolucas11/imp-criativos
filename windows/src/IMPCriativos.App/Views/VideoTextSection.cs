using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using IMPCriativos.App.UI;
using IMPCriativos.Core.Story;
using IMPCriativos.Core.Video;

namespace IMPCriativos.App.Views;

/// <summary>1.0.0-beta.33: quadros "Textos na tela" (Título, Chamada e CTA) e "Presets" do Editor de vídeo.</summary>
public sealed partial class VideoEditorView
{
    private static readonly HashSet<VideoTextSlot> StyleOpen = new();
    private static string _presetName = "";

    /// <summary>Abre o quadro de estilo (só o teste de fumaça usa).</summary>
    internal static void OpenStyleForTest(VideoTextSlot slot) => StyleOpen.Add(slot);

    /// <summary>O que muda o desenho dos quadros de texto (o que é digitado e os sliders não entram, para não perder o foco).</summary>
    private static string TextStructure(VideoOptions o) => string.Join("/", VideoLabels.All<VideoTextSlot>().Select(slot =>
    {
        var l = o[slot];
        return string.Join(",", l.Enabled, l.Texts.Count, l.Font, l.Uppercase, l.Gradient, l.Shadow, l.Box, l.Fade, l.Color, l.Color2, l.StrokeColor, l.BoxColor, l.TextureLevel, l.Texture, l.Entry, StyleOpen.Contains(slot));
    }));

    // MARK: - Presets

    private Border PresetSection()
    {
        var rows = new List<UIElement?>();
        var presets = B.Presets;
        if (presets.Count > 0)
        {
            var wrap = new WrapPanel();
            foreach (var preset in presets)
            {
                var p = preset;
                var row = U.H(2, U.Btn(p.Name, () => { _presetName = p.Name; B.ApplyPreset(p); Rerender(); }, tooltip: $"Aplicar o preset {p.Name}"),
                    U.Btn("", () => { B.RemovePreset(p); Rerender(); }, tooltip: $"Apagar o preset {p.Name}", icon: Ico.Close));
                row.Margin = new Thickness(0, 0, 10, 8);
                wrap.Children.Add(row);
            }
            rows.Add(wrap);
        }
        Button? save = null;
        void Update()
        {
            if (save == null) return;
            save.Content = presets.Any(p => VideoPresets.Same(p.Name, VideoPresets.Clean(_presetName))) ? "Atualizar preset" : "Salvar preset";
            save.IsEnabled = VideoPresets.Clean(_presetName).Length > 0;
        }
        var name = U.Field(_presetName, v => { _presetName = v; Update(); }, "Nome do preset");
        name.Width = 220;
        save = U.Btn("Salvar preset", () => { B.SavePreset(_presetName); Rerender(); });
        Update();
        rows.Add(U.H(10, name, save));
        rows.Add(U.Caption(VideoLabels.PresetHint));
        return U.Section("Presets", rows.ToArray());
    }

    // MARK: - Textos

    private Border TextSection(VideoOptions o)
    {
        var rows = new List<UIElement?> { U.Caption(VideoLabels.TextHint) };
        foreach (var slot in VideoLabels.All<VideoTextSlot>())
        {
            if (slot != VideoTextSlot.Title) rows.Add(U.Divider());
            AddTextLayer(rows, o, slot);
        }
        if (o.Format is VideoFormat.Story or VideoFormat.Original && VideoLabels.All<VideoTextSlot>().Any(s => o[s].Enabled))
        {
            rows.Add(U.Divider());
            rows.Add(Toggle("Manter na área segura", o.TextSafe, (x, v) => x.TextSafe = v, VideoLabels.TextSafeHint));
        }
        return U.Section("Textos na tela", rows.ToArray());
    }

    private void AddTextLayer(List<UIElement?> rows, VideoOptions o, VideoTextSlot slot)
    {
        var l = o[slot];
        rows.Add(Toggle(slot.Label(), l.Enabled, (x, v) => x[slot].Enabled = v, slot.Hint()));
        if (!l.Enabled) return;
        for (var i = 0; i < l.Texts.Count; i++)
        {
            var at = i;
            var field = U.Field(l.Texts[i], v => Edit(x => { if (at < x[slot].Texts.Count) x[slot].Texts[at] = v.Replace("\r\n", "\n"); }, rebuild: false),
                l.Texts.Count > 1 ? $"Texto {i + 1}" : "Escreva o texto", multiline: true, minHeight: 46);
            field.MaxHeight = 90;
            if (l.Texts.Count == 1) { rows.Add(field); continue; }
            var remove = U.Btn("", () => Edit(x => x[slot].Texts.RemoveAt(at)), tooltip: "Tirar este texto", icon: Ico.Close);
            remove.VerticalAlignment = VerticalAlignment.Top;
            remove.Margin = new Thickness(8, 0, 0, 0);
            var row = new DockPanel { LastChildFill = true };
            DockPanel.SetDock(remove, Dock.Right);
            row.Children.Add(remove);
            row.Children.Add(field);
            rows.Add(row);
        }
        var more = U.Btn("Mais um texto para testar", () => Edit(x => x[slot].Texts.Add("")), enabled: l.Texts.Count < VideoTextLayer.MaxTexts, icon: Ico.Add);
        more.HorizontalAlignment = HorizontalAlignment.Left;
        rows.Add(more);
        rows.Add(U.Labeled("Fonte", U.Combo(VideoLabels.All<VideoFont>(), l.Font, f => f.Label(), v => Edit(x => x[slot].Font = v), 160), 90));
        rows.Add(SliderRow("Tamanho", l.Size, VideoTextLayer.SizeRange, 0.5, "{0:0.0}%", (x, v) => x[slot].Size = v));
        rows.Add(SliderRow("Altura na tela", l.Position, VideoTextLayer.PositionRange, 1, "{0:0}%", (x, v) => x[slot].Position = v));
        var open = StyleOpen.Contains(slot);
        var style = U.Btn(open ? "Fechar estilo e tempo" : "Estilo e tempo", () =>
        {
            if (!StyleOpen.Remove(slot)) StyleOpen.Add(slot);
            Rerender();
        }, icon: Ico.Sliders);
        style.HorizontalAlignment = HorizontalAlignment.Left;
        rows.Add(style);
        if (!open) return;
        rows.Add(Toggle("Tudo em maiúsculas", l.Uppercase, (x, v) => x[slot].Uppercase = v));
        rows.Add(ColorRow("Cor das letras", l.Color, (x, c) => x[slot].Color = c));
        rows.Add(Toggle("Degradê", l.Gradient, (x, v) => x[slot].Gradient = v));
        if (l.Gradient) rows.Add(ColorRow("Cor de baixo do degradê", l.Color2, (x, c) => x[slot].Color2 = c));
        AddLetterTexture(rows, l, slot);
        rows.Add(SliderRow("Espaço entre letras", l.Spacing, VideoTextLayer.SpacingRange, 1, "{0:0}%", (x, v) => x[slot].Spacing = v));
        rows.Add(SliderRow("Contorno", l.Stroke, VideoTextLayer.StrokeRange, 0.5, "{0:0.0}%", (x, v) => x[slot].Stroke = v));
        rows.Add(ColorRow("Cor do contorno", l.StrokeColor, (x, c) => x[slot].StrokeColor = c));
        rows.Add(Toggle("Sombra", l.Shadow, (x, v) => x[slot].Shadow = v));
        rows.Add(Toggle("Faixa atrás do texto", l.Box, (x, v) => x[slot].Box = v));
        if (l.Box) rows.Add(ColorRow("Cor da faixa", l.BoxColor, (x, c) => x[slot].BoxColor = c));
        rows.Add(SliderRow("Inclinação", l.Angle, VideoTextLayer.AngleRange, 1, "{0:0}°", (x, v) => x[slot].Angle = v));
        rows.Add(SliderRow("Entra em", l.Start, VideoTextLayer.TimeRange, 0.5, "{0:0.0} s", (x, v) => x[slot].Start = v));
        rows.Add(SliderRow("Tempo na tela", l.Seconds, VideoTextLayer.TimeRange, 0.5, "{0:0.0 's';;'até o fim'}", (x, v) => x[slot].Seconds = v));
        rows.Add(Kit.Stacked("Entrada", U.Segmented(VideoLabels.All<VideoTextEntry>(), l.Entry, e => e.Label(), v => Edit(x => x[slot].Entry = v))));
        if (l.Entry != VideoTextEntry.None) rows.Add(U.Caption(VideoLabels.EntryHint));
        rows.Add(Toggle("Entrar e sair suave", l.Fade, (x, v) => x[slot].Fade = v));
        rows.Add(U.Caption(VideoLabels.TextTimeHint));
    }

    /// <summary>Amostra da cor e o botão que abre a paleta do Windows.</summary>
    private UIElement ColorRow(string title, RGBColor c, Action<VideoOptions, RGBColor> set)
    {
        static int B255(double v) => (int)Math.Round(Math.Clamp(v, 0, 1) * 255);
        var swatch = new Border
        {
            Width = 40, Height = 22, CornerRadius = new CornerRadius(4), BorderBrush = Brand.Stroke, BorderThickness = new Thickness(1), VerticalAlignment = VerticalAlignment.Center,
            Background = new SolidColorBrush(Color.FromRgb((byte)B255(c.R), (byte)B255(c.G), (byte)B255(c.B))),
        };
        var pick = U.Btn("Escolher cor…", () =>
        {
            using var dlg = new System.Windows.Forms.ColorDialog { FullOpen = true, Color = System.Drawing.Color.FromArgb(B255(c.R), B255(c.G), B255(c.B)) };
            if (dlg.ShowDialog() != System.Windows.Forms.DialogResult.OK) return;
            var k = dlg.Color;
            Edit(x => set(x, new RGBColor(k.R / 255.0, k.G / 255.0, k.B / 255.0)), rebuild: false);
            Rerender();
        });
        return Kit.FieldRow(title, U.H(8, swatch, pick));
    }
}
