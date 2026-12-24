import SwiftUI

/// 1.0.0-beta.34: quadros de acabamento do Editor de vídeo, com os mesmos botões de intensidade do Camuflador.
extension VideoEditorView {
    private func level(_ title: String, _ value: Binding<VideoLevel>) -> some View {
        SegmentedRow(title) { segmented(title, value, VideoLevel.allCases) { $0.label } }
    }

    private func amount(_ title: String, _ value: Binding<Double>) -> some View {
        slider(title, value, VideoOptions.amountRange, step: 1) { $0 == 0 ? "desligado" : decimal("%.0f%%", $0) }
    }

    var finishSection: some View {
        FormSection("Acabamento") {
            level("Intensidade geral", $batch.options.finish)
            hint(VideoLabels.finishHint)
        }
    }

    var voiceSection: some View {
        FormSection("Voz e som") {
            level("Intensidade", $batch.options.voice.level)
            hint(VideoLabels.voiceHint)
            if o.voice.level == .custom {
                amount("Reduzir chiado", $batch.options.voice.denoise)
                amount("Voz mais clara", $batch.options.voice.clarity)
                amount("Baixar a trilha na fala", $batch.options.voice.duck)
            }
            if o.voice.level != .off {
                if o.sound == .mute || o.sound == .replace {
                    Text(VideoLabels.voiceOffHint).font(.caption).foregroundStyle(Brand.warning).fixedSize(horizontal: false, vertical: true)
                } else if o.sound == .keep {
                    hint(VideoLabels.duckHint)
                }
            }
        }
    }

    var filmSection: some View {
        FormSection("Visual de filme") {
            level("Intensidade", $batch.options.film.level)
            hint(VideoLabels.filmHint)
            if o.film.level != .off {
                SegmentedRow("Cor") { segmented("Cor", $batch.options.film.tint, VideoTint.allCases) { $0.label } }
                SegmentedRow("Textura") { segmented("Textura", $batch.options.film.texture, VideoFilmTexture.allCases) { $0.label } }
            }
            if o.film.level == .custom {
                if o.film.tint != .none { amount("Força da cor", $batch.options.film.tintAmount) }
                amount("Vinheta", $batch.options.film.vignette)
                if o.film.texture != .none { amount("Força da textura", $batch.options.film.textureAmount) }
                amount("Grão", $batch.options.film.grain)
            }
        }
    }

    /// Textura das letras, dentro de "Estilo e tempo" de cada texto.
    @ViewBuilder
    func letterTexture(_ slot: VideoTextSlot) -> some View {
        level("Textura nas letras", layer(slot, \.textureLevel))
        if o[slot].textureLevel != .off {
            segmented("Tipo de textura", layer(slot, \.texture), VideoTextTexture.allCases) { $0.label }
            if o[slot].textureLevel == .custom { amount("Força da textura", layer(slot, \.textureAmount)) }
            hint(VideoLabels.letterHint)
        }
    }
}
