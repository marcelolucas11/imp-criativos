using System.Windows;
using System.Windows.Controls;
using IMPCriativos.App.UI;
using IMPCriativos.Core.Video;

namespace IMPCriativos.App.Views;

/// <summary>1.0.0-beta.34: quadros de acabamento do Editor de vídeo, com os mesmos botões de intensidade do Camuflador.</summary>
public sealed partial class VideoEditorView
{
    /// <summary>O que muda o desenho dos quadros de acabamento (os sliders não entram).</summary>
    private static string FinishStructure(VideoOptions o) => string.Join(",", o.Voice.Level, o.Film.Level, o.Film.Tint, o.Film.Texture);

    private UIElement Level(string title, VideoLevel value, Action<VideoOptions, VideoLevel> set) =>
        Kit.Stacked(title, U.Segmented(VideoLabels.All<VideoLevel>(), value, l => l.Label(), v => Edit(x => set(x, v))));

    private UIElement Amount(string title, double value, Action<VideoOptions, double> set) =>
        SliderRow(title, value, VideoOptions.AmountRange, 1, "{0:0'%';;'desligado'}", set);

    private Border FinishSection(VideoOptions o) => U.Section("Acabamento", Level("Intensidade geral", o.Finish, (x, v) => x.Finish = v), U.Caption(VideoLabels.FinishHint));

    private Border VoiceSection(VideoOptions o)
    {
        var rows = new List<UIElement?> { Level("Intensidade", o.Voice.Level, (x, v) => x.Voice.Level = v), U.Caption(VideoLabels.VoiceHint) };
        if (o.Voice.Level == VideoLevel.Custom)
        {
            rows.Add(Amount("Reduzir chiado", o.Voice.Denoise, (x, v) => x.Voice.Denoise = v));
            rows.Add(Amount("Voz mais clara", o.Voice.Clarity, (x, v) => x.Voice.Clarity = v));
            rows.Add(Amount("Baixar a trilha na fala", o.Voice.Duck, (x, v) => x.Voice.Duck = v));
        }
        if (o.Voice.Level != VideoLevel.Off)
        {
            if (o.Sound is VideoSound.Mute or VideoSound.Replace) rows.Add(U.Caption(VideoLabels.VoiceOffHint, Brand.Warning));
            else if (o.Sound == VideoSound.Keep) rows.Add(U.Caption(VideoLabels.DuckHint));
        }
        return U.Section("Voz e som", rows.ToArray());
    }

    private Border FilmSection(VideoOptions o)
    {
        var f = o.Film;
        var rows = new List<UIElement?> { Level("Intensidade", f.Level, (x, v) => x.Film.Level = v), U.Caption(VideoLabels.FilmHint) };
        if (f.Level != VideoLevel.Off)
        {
            rows.Add(Kit.Stacked("Cor", U.Segmented(VideoLabels.All<VideoTint>(), f.Tint, t => t.Label(), v => Edit(x => x.Film.Tint = v))));
            rows.Add(Kit.Stacked("Textura", U.Segmented(VideoLabels.All<VideoFilmTexture>(), f.Texture, t => t.Label(), v => Edit(x => x.Film.Texture = v))));
        }
        if (f.Level == VideoLevel.Custom)
        {
            if (f.Tint != VideoTint.None) rows.Add(Amount("Força da cor", f.TintAmount, (x, v) => x.Film.TintAmount = v));
            rows.Add(Amount("Vinheta", f.Vignette, (x, v) => x.Film.Vignette = v));
            if (f.Texture != VideoFilmTexture.None) rows.Add(Amount("Força da textura", f.TextureAmount, (x, v) => x.Film.TextureAmount = v));
            rows.Add(Amount("Grão", f.Grain, (x, v) => x.Film.Grain = v));
        }
        return U.Section("Visual de filme", rows.ToArray());
    }

    /// <summary>Textura das letras, dentro de "Estilo e tempo" de cada texto.</summary>
    private void AddLetterTexture(List<UIElement?> rows, VideoTextLayer l, VideoTextSlot slot)
    {
        rows.Add(Level("Textura nas letras", l.TextureLevel, (x, v) => x[slot].TextureLevel = v));
        if (l.TextureLevel == VideoLevel.Off) return;
        rows.Add(U.Segmented(VideoLabels.All<VideoTextTexture>(), l.Texture, t => t.Label(), v => Edit(x => x[slot].Texture = v)));
        if (l.TextureLevel == VideoLevel.Custom) rows.Add(Amount("Força da textura", l.TextureAmount, (x, v) => x[slot].TextureAmount = v));
        rows.Add(U.Caption(VideoLabels.LetterHint));
    }
}
