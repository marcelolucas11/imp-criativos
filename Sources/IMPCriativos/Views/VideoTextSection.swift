import SwiftUI

/// 1.0.0-beta.33: quadro "Textos na tela" do Editor de vídeo (Título, Chamada e CTA) e o de presets.
extension VideoEditorView {
    // MARK: - Presets

    var presetSection: some View {
        FormSection("Presets") {
            if !batch.presets.isEmpty {
                FlowLayout {
                    ForEach(batch.presets) { preset in
                        HStack(spacing: 2) {
                            Button(preset.name) {
                                batch.applyPreset(preset)
                                presetName = preset.name
                            }
                            .help("Aplicar o preset \(preset.name)")
                            Button { batch.removePreset(preset) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.borderless)
                                .help("Apagar o preset \(preset.name)")
                                .accessibilityLabel("Apagar o preset \(preset.name)")
                        }
                        .padding(.trailing, 6)
                    }
                }
            }
            HStack(spacing: 10) {
                TextField("Nome do preset", text: $presetName, prompt: Text("Nome do preset"))
                    .labelsHidden().textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                    .onSubmit { batch.savePreset(presetName) }
                Button(knownPreset ? "Atualizar preset" : "Salvar preset") { batch.savePreset(presetName) }
                    .disabled(VideoPresets.clean(presetName).isEmpty)
                Spacer(minLength: 0)
            }
            hint(VideoLabels.presetHint)
        }
    }

    private var knownPreset: Bool { batch.presets.contains { VideoPresets.same($0.name, VideoPresets.clean(presetName)) } }

    // MARK: - Textos

    var textSection: some View {
        FormSection("Textos na tela") {
            hint(VideoLabels.textHint)
            ForEach(VideoTextSlot.allCases) { slot in
                if slot != .title { Divider() }
                textLayer(slot)
            }
            if (o.format == .story || o.format == .original) && VideoTextSlot.allCases.contains(where: { o[$0].enabled }) {
                Divider()
                toggle("Manter na área segura", $batch.options.textSafe, VideoLabels.textSafeHint)
            }
        }
    }

    func layer<T>(_ slot: VideoTextSlot, _ key: WritableKeyPath<VideoTextLayer, T>) -> Binding<T> {
        Binding(get: { batch.options[slot][keyPath: key] }, set: { batch.options[slot][keyPath: key] = $0 })
    }

    @ViewBuilder
    private func textLayer(_ slot: VideoTextSlot) -> some View {
        toggle(slot.label, layer(slot, \.enabled), slot.hint)
        if o[slot].enabled {
            textFields(slot)
            LabeledContent("Fonte") {
                Picker("Fonte", selection: layer(slot, \.font)) {
                    ForEach(VideoFont.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            slider("Tamanho", layer(slot, \.size), VideoTextLayer.sizeRange, step: 0.5) { decimal("%.1f%%", $0) }
            slider("Altura na tela", layer(slot, \.position), VideoTextLayer.positionRange, step: 1) { decimal("%.0f%%", $0) }
            Button {
                if styleOpen.contains(slot) { styleOpen.remove(slot) } else { styleOpen.insert(slot) }
            } label: {
                Label(styleOpen.contains(slot) ? "Fechar estilo e tempo" : "Estilo e tempo", systemImage: "slider.horizontal.3")
            }
            if styleOpen.contains(slot) {
                textStyle(slot)
                textTime(slot)
            }
        }
    }

    private func textFields(_ slot: VideoTextSlot) -> some View {
        let count = o[slot].texts.count
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                HStack(alignment: .top, spacing: 8) {
                    ScreenTextBox(text: textBinding(slot, i), prompt: count > 1 ? "Texto \(i + 1)" : "Escreva o texto")
                    if count > 1 {
                        Button { batch.options[slot].texts.remove(at: i) } label: { Image(systemName: "xmark") }
                            .help("Tirar este texto")
                            .accessibilityLabel("Tirar o texto \(i + 1)")
                    }
                }
            }
            Button { batch.options[slot].texts.append("") } label: { Label("Mais um texto para testar", systemImage: "plus") }
                .disabled(count >= VideoTextLayer.maxTexts)
        }
    }

    private func textBinding(_ slot: VideoTextSlot, _ i: Int) -> Binding<String> {
        Binding(get: {
            let list = batch.options[slot].texts
            return i < list.count ? list[i] : ""
        }, set: { value in
            if i < batch.options[slot].texts.count { batch.options[slot].texts[i] = value }
        })
    }

    @ViewBuilder
    private func textStyle(_ slot: VideoTextSlot) -> some View {
        Group {
            Toggle("Tudo em maiúsculas", isOn: layer(slot, \.uppercase))
            ColorPicker("Cor das letras", selection: color(layer(slot, \.color)), supportsOpacity: false)
            Toggle("Degradê", isOn: layer(slot, \.gradient))
            if o[slot].gradient { ColorPicker("Cor de baixo do degradê", selection: color(layer(slot, \.color2)), supportsOpacity: false) }
            letterTexture(slot)
        }
        Group {
            slider("Espaço entre letras", layer(slot, \.spacing), VideoTextLayer.spacingRange, step: 1) { decimal("%.0f%%", $0) }
            slider("Contorno", layer(slot, \.stroke), VideoTextLayer.strokeRange, step: 0.5) { decimal("%.1f%%", $0) }
            ColorPicker("Cor do contorno", selection: color(layer(slot, \.strokeColor)), supportsOpacity: false)
            Toggle("Sombra", isOn: layer(slot, \.shadow))
            Toggle("Faixa atrás do texto", isOn: layer(slot, \.box))
            if o[slot].box { ColorPicker("Cor da faixa", selection: color(layer(slot, \.boxColor)), supportsOpacity: false) }
            slider("Inclinação", layer(slot, \.angle), VideoTextLayer.angleRange, step: 1) { decimal("%.0f°", $0) }
        }
    }

    @ViewBuilder
    private func textTime(_ slot: VideoTextSlot) -> some View {
        slider("Entra em", layer(slot, \.start), VideoTextLayer.timeRange, step: 0.5) { decimal("%.1f s", $0) }
        slider("Tempo na tela", layer(slot, \.seconds), VideoTextLayer.timeRange, step: 0.5) { $0 == 0 ? "até o fim" : decimal("%.1f s", $0) }
        SegmentedRow("Entrada") { segmented("Entrada", layer(slot, \.entry), VideoTextEntry.allCases) { $0.label } }
        if o[slot].entry != .none { hint(VideoLabels.entryHint) }
        Toggle("Entrar e sair suave", isOn: layer(slot, \.fade))
        hint(VideoLabels.textTimeHint)
    }
}

/// Campo de duas linhas em que Enter quebra a linha (o TextField do macOS usa Enter para confirmar).
private struct ScreenTextBox: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 13))
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .padding(.horizontal, 4)
            .padding(.vertical, 7)
            .frame(height: 50)
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Brand.stroke))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt).font(.system(size: 13)).foregroundStyle(.tertiary).padding(.horizontal, 9).padding(.vertical, 7).allowsHitTesting(false)
                }
            }
            .accessibilityLabel(prompt)
    }
}
