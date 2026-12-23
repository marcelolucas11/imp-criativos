import SwiftUI

/// 1.0.0-beta.31: janela "Prompts de variação", aberta em Novo lote (até a beta.30 era a aba Clientes).
/// Cada conjunto continua sendo um `ClientProfile`, com os mesmos arquivos (.impcliente) de antes.
struct PromptsSheet: View {
    @Binding var selected: UUID?
    @Environment(\.dismiss) private var dismiss
    @State private var dirty = false
    @State private var saveRequest = 0
    @State private var confirmClose = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Prompts de variação").font(.system(size: 20, weight: .bold))
                    Text("Cada conjunto guarda o que remover, as ideias de variação e as instruções fixas.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Concluir") { if dirty { confirmClose = true } else { dismiss() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            Divider()
            PromptsView(selected: $selected, dirty: $dirty, saveRequest: saveRequest)
        }
        .frame(minWidth: 920, idealWidth: 1040, minHeight: 600, idealHeight: 720)
        .background(Brand.background)
        .confirmationDialog("Salvar as alterações deste conjunto?", isPresented: $confirmClose) {
            Button("Salvar e concluir") {
                saveRequest += 1
                DispatchQueue.main.async { dismiss() }
            }
            Button("Descartar alterações", role: .destructive) { dismiss() }
        }
    }
}

struct PromptsView: View {
    @Binding var selected: UUID?
    @Binding var dirty: Bool
    let saveRequest: Int
    @EnvironmentObject var clients: ClientStore
    @State private var message: String?

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selected) {
                    ForEach(clients.clients) { c in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name)
                            Text("\(c.removeItems.count) itens · \(c.axes.count) eixos").font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(c.id)
                    }
                }
                Divider()
                HStack {
                    Button {
                        let p = ClientProfile.newProfile()
                        clients.save(p)
                        selected = p.id
                        AppLog.info(.clientes, "Novo conjunto de prompts criado.")
                    } label: { Label("Novo", systemImage: "plus") }
                    .help("Novo conjunto de prompts")
                    Button {
                        guard let url = Pickers.openFile(title: "Importar conjunto de prompts", extensions: ["impcliente", "json"]) else { return }
                        do {
                            let p = try clients.importProfile(from: url)
                            selected = p.id
                            AppLog.info(.clientes, "Conjunto \"\(p.name)\" importado.", details: url.lastPathComponent)
                        } catch {
                            message = "Arquivo inválido: \(error.localizedDescription)"
                            AppLog.error(.clientes, "Falha ao importar conjunto: \(error.localizedDescription)", details: url.path)
                        }
                    } label: { Label("Importar", systemImage: "square.and.arrow.down") }
                    .help("Importar um conjunto (.impcliente)")
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
            .frame(width: 230)
            .background(Brand.bar)

            Divider()

            if let id = selected, let c = clients.client(id) {
                PromptsEditor(original: c, dirtyFlag: $dirty, saveRequest: saveRequest, onDeleted: { selected = clients.clients.first?.id })
                    .id(id)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "text.badge.star").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("Selecione ou crie um conjunto").foregroundStyle(.secondary)
                    Text("Os conjuntos ficam só no seu Mac.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { if selected == nil { selected = clients.clients.first?.id } }
        .alert("Prompts de variação", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }
}

struct PromptsEditor: View {
    let original: ClientProfile
    @Binding var dirtyFlag: Bool
    let saveRequest: Int
    var onDeleted: () -> Void
    @EnvironmentObject var clients: ClientStore
    @EnvironmentObject var customAxes: CustomAxisStore
    @State private var draft: ClientProfile
    @State private var confirmDelete = false
    @State private var savedFlash = false
    @State private var showCatalog = false
    @State private var showCustomAxes = false

    init(original: ClientProfile, dirtyFlag: Binding<Bool>, saveRequest: Int, onDeleted: @escaping () -> Void) {
        self.original = original
        _dirtyFlag = dirtyFlag
        self.saveRequest = saveRequest
        self.onDeleted = onDeleted
        _draft = State(initialValue: original)
    }

    private var dirty: Bool { draft != original }

    private func itemBinding(_ i: Int) -> Binding<String> {
        Binding(get: { i < draft.removeItems.count ? draft.removeItems[i] : "" },
                set: { if i < draft.removeItems.count { draft.removeItems[i] = $0 } })
    }

    private func axisPosition(_ id: VariationAxis.ID) -> Int {
        draft.axes.firstIndex { $0.id == id } ?? 0
    }

    /// Sobe (-1) ou desce (+1) um eixo na ordem de uso das variações.
    private func moveAxis(_ id: VariationAxis.ID, by offset: Int) {
        guard let from = draft.axes.firstIndex(where: { $0.id == id }) else { return }
        let to = from + offset
        guard draft.axes.indices.contains(to) else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            draft.axes.swapAt(from, to)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
              VStack(alignment: .leading, spacing: 18) {
                FormSection("Conjunto") {
                    LabeledContent("Nome") {
                        TextField("Nome", text: $draft.name).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 300)
                    }
                    StepperRow(value: $draft.defaultVariations, in: 1...10) {
                        Text("Variações padrão por criativo: **\(draft.defaultVariations)**")
                    }
                }

                FormSection {
                    ForEach(Array(draft.removeItems.indices), id: \.self) { i in
                        HStack {
                            TextField(text: itemBinding(i), prompt: Text("Item a remover")) { EmptyView() }
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                            Button(role: .destructive) {
                                if i < draft.removeItems.count { draft.removeItems.remove(at: i) }
                            } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                        }
                    }
                    Button { draft.removeItems.append("") } label: { Label("Adicionar item", systemImage: "plus") }
                        .buttonStyle(.borderless)
                } header: {
                    Text("O que remover")
                } footer: {
                    Text("Seja específico: \"Nome MinhaBet\", \"@minhabet\", \"site minhabet.bet.br\", \"logo da coroa dourada no topo\". Quanto mais claro, melhor a limpeza. Os avisos 18+ e de jogo responsável seguem a opção em Configurações → Geral (de fábrica, são removidos).")
                }

                FormSection {
                    ForEach($draft.axes) { $axis in
                        let position = axisPosition(axis.id)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(position + 1)º")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 22, alignment: .trailing)
                                    .help("Ordem de uso: v\(position + 1) usa este eixo")
                                TextField(text: $axis.name, prompt: Text("Nome do eixo")) { EmptyView() }
                                    .labelsHidden()
                                    .textFieldStyle(.roundedBorder)
                                    .font(.headline)
                                if let entry = AxisCatalog.entry(matching: axis) {
                                    Text("Catálogo nº \(entry.number)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .help("\(entry.family) · \(entry.change) · risco de texto \(entry.textRisk)")
                                } else {
                                    Text("Meu eixo")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Button {
                                    moveAxis(axis.id, by: -1)
                                } label: { Image(systemName: "chevron.up") }
                                .buttonStyle(.borderless)
                                .disabled(position == 0)
                                .help("Subir (usar antes)")
                                Button {
                                    moveAxis(axis.id, by: 1)
                                } label: { Image(systemName: "chevron.down") }
                                .buttonStyle(.borderless)
                                .disabled(position >= draft.axes.count - 1)
                                .help("Descer (usar depois)")
                                Button(role: .destructive) {
                                    draft.axes.removeAll { $0.id == axis.id }
                                } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                            }
                            TextField(text: $axis.instruction, prompt: Text("Instrução para a IA"), axis: .vertical) { EmptyView() }
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                                .lineLimit(2...5)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    HStack(spacing: 16) {
                        Button { showCatalog = true } label: { Label("Catálogo do app", systemImage: "square.grid.2x2") }
                            .help("Abre os \(AxisCatalog.builtIn.count) eixos que vêm com o app, com família, o que muda e risco de texto")
                        Button { showCustomAxes = true } label: { Label("Meus eixos", systemImage: "person.crop.square") }
                            .help("Abre a biblioteca dos eixos que você criou")
                        Button {
                            draft.axes.append(VariationAxis(name: "Novo eixo", instruction: "Describe how this variation should differ."))
                        } label: { Label("Adicionar eixo", systemImage: "plus") }
                        Spacer()
                        Button("Usar os \(ClientProfile.defaultAxes.count) padrão") { draft.axes = ClientProfile.defaultAxes }
                            .help("Troca a lista deste conjunto pelos \(ClientProfile.defaultAxes.count) eixos do catálogo. Só vale depois de Salvar.")
                    }
                    .buttonStyle(.borderless)
                } header: {
                    HStack {
                        Text("Eixos de variação")
                        Text("· \(draft.axes.count) na lista")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Toggle(isOn: $draft.rotatesAxes) { Text("Rodízio") }
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .help("Ligado: cada criativo do lote usa os próximos eixos da lista. Desligado: todo criativo usa os primeiros eixos da lista.")
                    }
                } footer: {
                    Text(draft.rotatesAxes
                         ? "Rodízio ligado: com 4 variações, o 1º criativo usa os eixos 1 a 4, o 2º usa 5 a 8, e assim por diante; no fim da lista, recomeça. Cada eixo é uma direção de arte completa; o app já garante o mesmo jogo ou esporte, o mesmo personagem 3D, o texto exato e nenhuma promessa nova."
                         : "Rodízio desligado: todo criativo usa os primeiros eixos da lista, na ordem (v1 = 1º eixo, v2 = 2º…). Os demais eixos da lista não são usados. O app já garante o mesmo jogo ou esporte, o mesmo personagem 3D, o texto exato e nenhuma promessa nova.")
                }

                FormSection {
                    TextField(text: $draft.extraInstructions, prompt: Text("Ex.: nunca mudar as odds nem o valor do bônus; manter o mascote do jogo"), axis: .vertical) { EmptyView() }
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(3...8)
                } header: {
                    Text("Instruções extras")
                } footer: {
                    Text("Vão junto em todas as etapas dos lotes que usam este conjunto.")
                }
              }
              .padding(20)
              .frame(maxWidth: 860)
              .frame(maxWidth: .infinity)
            }

            Divider()
            HStack {
                Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir", systemImage: "trash") }
                Button {
                    guard let url = Pickers.saveFile(title: "Exportar conjunto", name: "\(Paths.slug(draft.name)).impcliente") else { return }
                    do {
                        try clients.export(draft, to: url)
                        AppLog.info(.clientes, "Conjunto \"\(draft.name)\" exportado.", details: url.path)
                    } catch {
                        AppLog.error(.clientes, "Falha ao exportar conjunto: \(error.localizedDescription)", details: url.path)
                    }
                } label: { Label("Exportar", systemImage: "square.and.arrow.up") }
                .help("Gera um arquivo .impcliente para enviar ao seu sócio")
                Spacer()
                if savedFlash { Text("Salvo").foregroundStyle(Brand.success).transition(.opacity) }
                Button("Desfazer") { draft = original }.disabled(!dirty)
                Button("Salvar") { save() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!dirty)
            }
            .padding(12)
        }
        .onAppear { dirtyFlag = dirty }
        .onChange(of: dirty) { _, new in dirtyFlag = new }
        .onChange(of: saveRequest) { _, _ in if dirty { save() } }
        .sheet(isPresented: $showCatalog) {
            AxisCatalogSheet(axes: $draft.axes)
        }
        .sheet(isPresented: $showCustomAxes) {
            CustomAxesSheet(axes: $draft.axes)
                .environmentObject(customAxes)
        }
        .confirmationDialog("Excluir \(draft.name)?", isPresented: $confirmDelete) {
            Button("Excluir", role: .destructive) {
                clients.delete(original)
                AppLog.warning(.clientes, "Conjunto \"\(original.name)\" excluído.")
                onDeleted()
            }
        } message: { Text("Lotes já criados não são afetados.") }
    }

    private func save() {
        draft.removeItems = draft.removeItems.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { draft.name = "Sem nome" }
        clients.save(draft)
        customAxes.absorb(draft.axes)
        AppLog.info(.clientes, "Conjunto \"\(draft.name)\" salvo.",
                    details: "Remover (\(draft.removeItems.count)): \(draft.removeItems.joined(separator: ", "))\nEixos de variação: \(draft.axes.count) · rodízio \(draft.rotatesAxes ? "ligado" : "desligado")")
        withAnimation { savedFlash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { withAnimation { savedFlash = false } }
    }
}
