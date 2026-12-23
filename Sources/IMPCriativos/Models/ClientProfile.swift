import Foundation
import CryptoKit

/// Um eixo de variação: a "direção" que diferencia uma variação das outras.
struct VariationAxis: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var instruction: String
}

/// Perfil de um cliente (operador de cassino ou bet): o que remover, como variar e instruções extras.
/// Fica salvo só no Mac do usuário (Application Support), nunca no repositório.
struct ClientProfile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var removeItems: [String]
    var axes: [VariationAxis]
    var defaultVariations: Int
    var extraInstructions: String
    var createdAt = Date()
    /// 1.0.0-beta.6: instruções de lote salvas para reaproveitar (opcional para abrir perfis antigos).
    var savedInstructions: [String]?
    /// 1.0.0-beta.18: rodízio dos eixos entre os criativos do lote (nil = ligado, como desde a beta.14).
    var axisRotation: Bool?

    /// Ligado: o 1º criativo usa os eixos 1–N, o 2º os seguintes… Desligado: todo criativo usa os N primeiros.
    var rotatesAxes: Bool {
        get { axisRotation ?? true }
        set { axisRotation = newValue }
    }

    static let defaultRemoveItems: [String] = [
        "Logotipo da empresa",
        "Nome da empresa (escrito em qualquer lugar da imagem)",
        "@ de Instagram ou outras redes sociais",
        "Site / endereço de internet",
        "Telefone ou WhatsApp",
        "CNPJ",
        "Marca d'água ou selo da empresa",
    ]

    // Os eixos padrão (50, de cassino e bet) ficam em DefaultAxes.swift, gerado junto com docs/EIXOS-DE-VARIACAO.md.

    /// Eixos padrão da beta.1 à beta.13. Guardados só para reconhecer perfis que nunca mexeram neles
    /// e trocá-los sozinhos pelos 50 eixos de cassino e bet (ver `ClientStore.migrateLegacyDefaults`).
    static let legacyDefaultAxes: [VariationAxis] = [
        VariationAxis(name: "Fundo e paleta",
                      instruction: "Replace the background and the color palette with a fresh, vibrant combination. Keep high contrast and perfect legibility."),
        VariationAxis(name: "Composição",
                      instruction: "Rearrange the composition: change the position and scale of the main subject (the prize/product) and of the text block."),
        VariationAxis(name: "Iluminação e clima",
                      instruction: "Change the lighting and mood (for example: night scene with neon lights, golden sunset, or a clean studio look)."),
        VariationAxis(name: "Ângulo do prêmio",
                      instruction: "Show the main subject from a different angle or perspective, without changing any of its real characteristics."),
        VariationAxis(name: "Estilo gráfico",
                      instruction: "Apply a different ad graphic style (for example: 3D elements, geometric shapes, glow effects), keeping it professional and premium."),
        VariationAxis(name: "Cenário",
                      instruction: "Place the main subject in a different setting or environment that is coherent with the theme of the ad."),
    ]

    /// true quando o perfil ainda usa exatamente os eixos padrão antigos (sem nenhuma edição).
    var usesLegacyDefaultAxes: Bool {
        guard axes.count == Self.legacyDefaultAxes.count else { return false }
        let legacy = Set(Self.legacyDefaultAxes.map { "\($0.name)|\($0.instruction)" })
        return Set(axes.map { "\($0.name)|\($0.instruction)" }) == legacy
    }

    /// Impressões digitais de listas padrão antigas, para reconhecer perfis que nunca editaram os eixos.
    /// beta.14: os 50 eixos de cassino e bet anteriores ao filtro de cassino online (beta.15).
    static let outdatedDefaultFingerprints: Set<String> = [
        "54cb5c1cb24a953ae611a70240bf65538ad1f2c91d830fc558642fcb1bb12f7b",
    ]

    /// Impressão digital da lista de eixos, sem depender da ordem: SHA-256 de cada "nome|instrução",
    /// hashes ordenados, unidos por quebra de linha e passados de novo no SHA-256.
    static func fingerprint(_ axes: [VariationAxis]) -> String {
        func hex(_ s: String) -> String {
            SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        return hex(axes.map { hex("\($0.name)|\($0.instruction)") }.sorted().joined(separator: "\n"))
    }

    /// true quando o perfil usa uma lista padrão antiga sem edição (6 eixos até a beta.13 ou 50 da beta.14).
    var usesOutdatedDefaultAxes: Bool {
        usesLegacyDefaultAxes || Self.outdatedDefaultFingerprints.contains(Self.fingerprint(axes))
    }

    static func newProfile(named name: String = "Novo conjunto") -> ClientProfile {
        ClientProfile(name: name,
                      removeItems: defaultRemoveItems,
                      axes: defaultAxes,
                      defaultVariations: 4,
                      extraInstructions: "")
    }

    /// 1.0.0-beta.31: conjunto interno do módulo "Limpar logo", que não usa os Prompts de variação (não aparece na lista).
    static var cleanLogo: ClientProfile {
        ClientProfile(name: "Limpar logo", removeItems: defaultRemoveItems, axes: [], defaultVariations: 1, extraInstructions: "")
    }

    /// Nomes do perfil de exemplo, que precisam ser trocados pelos reais.
    /// Os dois últimos são do exemplo antigo (até a beta.13), mantidos para reconhecer perfis criados antes.
    static let placeholderTerms = ["Minha Bet", "@minhabet", "Minha Empresa Prêmios", "@minhaempresa"]

    /// 1.0.0-beta.8: o perfil ainda tem os nomes de exemplo (instruções ou itens de remoção).
    var hasPlaceholderTerms: Bool {
        let text = (removeItems + [extraInstructions]).joined(separator: "\n").lowercased()
        return Self.placeholderTerms.contains { text.contains($0.lowercased()) }
    }

    static let exampleInstructions = "Troque pelos nomes reais da casa de apostas: ex. remover o nome \"Minha Bet\", o @minhabet e o site minhabet.bet.br."
    /// Texto do perfil de exemplo até a beta.13 (trocado sozinho pelo novo).
    static let legacyExampleInstructions = "Troque pelos nomes reais: ex. remover o nome \"Minha Empresa Prêmios\" e o @minhaempresa."

    static var example: ClientProfile {
        var p = newProfile(named: "Exemplo")
        p.extraInstructions = exampleInstructions
        return p
    }
}
