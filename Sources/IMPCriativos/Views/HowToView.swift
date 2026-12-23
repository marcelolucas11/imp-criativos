import SwiftUI

/// 1.0.0-beta.31: aba Configurações → Como usar. Os textos ficam em `HelpGuide` (iguais no Windows).
struct HowToView: View {
    @State private var open: Set<String> = Set(HelpGuide.topics.map(\.id))

    private static func symbol(_ k: HelpTopic.Kind) -> String {
        switch k {
        case .key: return "key"
        case .batch: return "plus.square.on.square"
        case .prompts: return "text.badge.star"
        case .clean: return "eraser"
        case .stories: return "theatermasks"
        case .video: return "film"
        case .review: return "checkmark.circle"
        case .help: return "lifepreserver"
        case .update: return "arrow.triangle.2.circlepath"
        case .keyboard: return "keyboard"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("O caminho é sempre o mesmo: colocar as imagens, escolher o que fazer, revisar e baixar.")
                .foregroundStyle(.secondary)
            ForEach(HelpGuide.topics) { t in topic(t) }
        }
    }

    private func topic(_ t: HelpTopic) -> some View {
        let isOpen = open.contains(t.id)
        return Card(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if isOpen { open.remove(t.id) } else { open.insert(t.id) }
                    }
                } label: {
                    HStack(spacing: 12) {
                        IconTile(symbol: Self.symbol(t.kind), size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.title).font(.system(size: 15, weight: .semibold))
                            Text(HelpGuide.localized(t.intro)).font(.callout).foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if isOpen {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(Array(t.steps.enumerated()), id: \.offset) { i, step in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(i + 1)").font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(Brand.red)
                                    .frame(width: 18, alignment: .trailing)
                                Text(HelpGuide.localized(step)).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if let tip = t.tip {
                            Label(HelpGuide.localized(tip), systemImage: "lightbulb")
                                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 4)
                        }
                    }
                    .textSelection(.enabled)
                    .padding(.leading, 18)
                }
            }
        }
    }
}
