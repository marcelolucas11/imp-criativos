import SwiftUI

/// 1.0.0-beta.35: quadros "Corte e ritmo" (com aberturas e ritmos para testar) e "Versões" (sorteio de combinações) do Editor de vídeo.
extension VideoEditorView {
    var cutSection: some View {
        FormSection("Corte e ritmo") {
            Group {
                ForEach(0..<(o.moreStarts.count + 1), id: \.self) { i in
                    option(i, of: o.moreStarts.count, "Tirar esta abertura", remove: { batch.options.moreStarts.remove(at: $0) }) {
                        slider(o.moreStarts.isEmpty ? "Tirar do início" : "Abertura \(i + 1)", choice(i, \.trimStart, \.moreStarts), VideoOptions.startRange, step: 0.1) { decimal("%.1f s", $0) }
                    }
                }
                Button { batch.options.moreStarts.append(o.nextStart) } label: { Label("Mais uma abertura para testar", systemImage: "plus") }
                    .disabled(o.moreStarts.count >= VideoOptions.maxOpenings - 1)
                hint(VideoLabels.openingHint)
                slider("Tirar do fim", $batch.options.trimEnd, VideoOptions.trimRange, step: 0.1) { decimal("%.1f s", $0) }
            }
            Group {
                ForEach(0..<(o.moreSpeeds.count + 1), id: \.self) { i in
                    option(i, of: o.moreSpeeds.count, "Tirar este ritmo", remove: { batch.options.moreSpeeds.remove(at: $0) }) {
                        slider(o.moreSpeeds.isEmpty ? "Velocidade" : "Ritmo \(i + 1)", choice(i, \.speed, \.moreSpeeds), VideoOptions.speedRange, step: 0.05) { decimal("%.2f×", $0) }
                    }
                }
                Button { batch.options.moreSpeeds.append(o.nextSpeed) } label: { Label("Mais um ritmo para testar", systemImage: "plus") }
                    .disabled(o.moreSpeeds.count >= VideoOptions.maxPaces - 1)
                hint(VideoLabels.paceHint)
            }
            SegmentedRow("Duração máxima") { segmented("Duração máxima", $batch.options.limit, VideoLimit.allCases) { $0.label } }
            hint(VideoLabels.limitHint)
        }
    }

    var versionsSection: some View {
        FormSection("Versões") {
            hint(VideoLabels.versionsHint)
            toggle("Sortear combinações", drawing, VideoLabels.drawHint)
            if o.draw {
                slider("Versões por vídeo", drawCount, 1...Double(VideoOptions.maxVersions), step: 1) { decimal("%.0f", $0) }
                LabeledContent("Seed") {
                    HStack(spacing: 8) {
                        TextField("Seed", text: $batch.options.seed, prompt: Text("1"))
                            .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 160)
                        Button("Nova seed") { batch.options.seed = VideoDraw.newSeed() }
                    }
                }
                hint(VideoLabels.seedHint)
            }
        }
    }

    /// Uma linha da lista de aberturas ou ritmos. A primeira não sai: é o valor principal.
    @ViewBuilder
    private func option<Row: View>(_ i: Int, of extra: Int, _ help: String, remove: @escaping (Int) -> Void, @ViewBuilder row: () -> Row) -> some View {
        HStack(spacing: 8) {
            row()
            if extra > 0 {
                Button { if i > 0 { remove(i - 1) } } label: { Image(systemName: "xmark") }
                    .help(help)
                    .accessibilityLabel("\(help) (\(i + 1))")
                    .opacity(i == 0 ? 0 : 1)
                    .disabled(i == 0)
                    .accessibilityHidden(i == 0)
            }
        }
    }

    /// Valor na posição `i`: o principal (0) ou um dos extras.
    private func choice(_ i: Int, _ first: WritableKeyPath<VideoOptions, Double>, _ more: WritableKeyPath<VideoOptions, [Double]>) -> Binding<Double> {
        Binding(get: {
            if i == 0 { return batch.options[keyPath: first] }
            let list = batch.options[keyPath: more]
            return i - 1 < list.count ? list[i - 1] : 0
        }, set: { value in
            if i == 0 {
                batch.options[keyPath: first] = value
            } else if i - 1 < batch.options[keyPath: more].count {
                batch.options[keyPath: more][i - 1] = value
            }
        })
    }

    /// Ligar o sorteio sem seed já põe uma, para o lote poder ser repetido.
    private var drawing: Binding<Bool> {
        Binding(get: { batch.options.draw }, set: { on in
            var next = batch.options
            next.draw = on
            if on, next.seed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { next.seed = VideoDraw.newSeed() }
            batch.options = next
        })
    }

    private var drawCount: Binding<Double> {
        Binding(get: { Double(batch.options.drawCount) }, set: { batch.options.drawCount = Int($0.rounded()) })
    }
}
