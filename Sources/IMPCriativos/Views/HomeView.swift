import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var jobs: JobStore
    @EnvironmentObject var updater: Updater

    private var runningCount: Int { jobs.jobs.filter { $0.state == .running }.count }
    private var reviewCount: Int { jobs.jobs.filter { $0.state == .review }.count }
    private var hasExported: Bool { jobs.jobs.contains { $0.state == .exported } }
    /// Mostra os primeiros passos até a pessoa ter chave, um lote e um download.
    private var showFirstSteps: Bool { model.missingKeys || jobs.jobs.isEmpty || !hasExported }

    var body: some View {
        ScrollView {
            PageColumn(maxWidth: 1080, spacing: 20) {
                HStack(alignment: .top) {
                    PageHeader(title: "O que você quer fazer?", subtitle: "Criativos de cassino online e bet, em lote.")
                    Button { model.openSettings(.help) } label: { Label("Como usar", systemImage: "book") }
                        .controlSize(.large)
                }

                if let r = updater.available {
                    Card {
                        HStack(spacing: 12) {
                            IconTile(symbol: "arrow.down", size: 34)
                            Text("Versão \(r.version) disponível").font(.headline)
                            Spacer()
                            Button("Ver atualização") { model.openSettings(.updates) }
                        }
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    ActionCard(symbol: "plus.square.on.square", title: "Novo lote",
                               text: "Limpa os criativos e cria variações de cada um com IA.", action: { model.selection = .newJob })
                    ActionCard(symbol: "eraser", title: "Limpar logo",
                               text: "Só tira o logo e os dados da empresa, sem criar variações.", action: { model.selection = .cleanOnly })
                    ActionCard(symbol: "theatermasks", title: "Camuflador",
                               text: "Prepara até 100 imagens para Stories e Feed com linhas e texturas. Sem IA e sem custo.", action: { model.selection = .storyOptimizer })
                    ActionCard(symbol: "film", title: "Editor de vídeo",
                               text: "Capa, vídeo no final, formato e limpeza em até 50 vídeos. Sem IA e sem custo.", action: { model.selection = .videoEditor })
                }
                .fixedSize(horizontal: false, vertical: true)

                if showFirstSteps { firstSteps }

                HStack(spacing: 14) {
                    StatTile(label: "Em processamento", value: "\(runningCount)", symbol: "gearshape.2", tint: runningCount > 0 ? Brand.red : .secondary)
                    StatTile(label: "Aguardando revisão", value: "\(reviewCount)", symbol: "eye", tint: reviewCount > 0 ? Brand.warning : .secondary)
                    StatTile(label: "Gasto estimado no mês", value: jobs.monthCost.usd, symbol: "dollarsign.circle")
                }

                if !jobs.jobs.isEmpty {
                    Text("Lotes recentes").font(.system(size: 18, weight: .semibold)).padding(.top, 6)
                    VStack(spacing: 8) {
                        ForEach(jobs.jobs.prefix(10)) { job in
                            Button { model.selection = .job(job.id) } label: { RecentJobRow(job: job) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var firstSteps: some View {
        Card(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Primeiros passos").font(.system(size: 16, weight: .semibold))
                FirstStep(done: !model.missingKeys, title: "Cole uma chave de API",
                          text: "Gemini ou OpenAI. O Camuflador e o Editor de vídeo funcionam sem chave.", button: "Configurar") { model.openSettings(.ai) }
                Divider()
                FirstStep(done: !jobs.jobs.isEmpty, title: "Monte o primeiro lote",
                          text: "Arraste os criativos e escolha os prompts de variação.", button: "Novo lote") { model.selection = .newJob }
                Divider()
                FirstStep(done: hasExported, title: "Aprove e baixe",
                          text: "Abra o lote no menu da esquerda, aprove as imagens e clique em Baixar aprovados.", button: nil) {}
            }
        }
    }
}

private struct FirstStep: View {
    let done: Bool
    let title: String
    let text: String
    let button: String?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18))
                .foregroundStyle(done ? Brand.success : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium).foregroundStyle(done ? .secondary : .primary)
                Text(text).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !done, let button { Button(button, action: action) }
        }
    }
}

/// Cartão grande de uma das funções do app.
struct ActionCard: View {
    let symbol: String
    let title: String
    let text: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    IconTile(symbol: symbol, size: 44)
                    Spacer()
                    Image(systemName: "arrow.right").foregroundStyle(hover ? Brand.red : .secondary)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 18, weight: .semibold))
                    Text(text).font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(hover ? Brand.surfaceRaised : Brand.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(hover ? Brand.red.opacity(0.6) : Brand.stroke))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

struct RecentJobRow: View {
    let job: Job
    var body: some View {
        Card(padding: 14) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(job.name).font(.headline)
                    Text("\(job.client.name) · \(job.items.count) criativos · \(job.isCleanOnly ? "só limpeza" : "\(job.variationsPerItem) variações") · \(job.createdAt.short)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if job.state == .running {
                    ProgressView(value: job.progress).frame(width: 120)
                }
                Text(job.costUSD.usd).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                StatePill(state: job.state)
            }
        }
        .contentShape(Rectangle())
    }
}
