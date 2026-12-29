import Foundation

/// 1.0.0-beta.31: tutorial da aba Configurações → Como usar.
/// Os textos são os mesmos de `HelpGuide.cs` (Windows); a paridade é conferida no CI (chave "guia").
/// `{cmd}` e `{cmdshift}` viram o atalho de cada sistema.
struct HelpTopic: Identifiable {
    enum Kind: String { case key, batch, prompts, clean, stories, video, review, help, update, keyboard }

    let kind: Kind
    let title: String
    let intro: String
    let steps: [String]
    let tip: String?

    var id: String { kind.rawValue }
}

enum HelpGuide {
    static let topics: [HelpTopic] = [
        HelpTopic(kind: .key, title: "Antes de começar",
                  intro: "Novo lote e Limpar logo usam IA e precisam de uma chave de API. O Camuflador e o Editor de vídeo rodam no computador e não precisam de chave.",
                  steps: [
                      "Abra Configurações → IA e chaves.",
                      "Crie a chave em aistudio.google.com (Gemini) ou platform.openai.com (OpenAI).",
                      "Clique em Colar e depois em Salvar.",
                      "Clique em Testar. Deve aparecer \"Chave funcionando\".",
                  ],
                  tip: "Com as duas chaves salvas, uma IA assume quando a outra falha."),
        HelpTopic(kind: .batch, title: "Novo lote: criar variações",
                  intro: "Limpa os criativos e cria versões diferentes de cada um.",
                  steps: [
                      "Arraste as imagens ou uma pasta para a área pontilhada, ou clique em Anexar.",
                      "Escolha o conjunto em Prompts de variação e quantas variações quer por criativo.",
                      "Se as imagens já estiverem limpas, desligue Limpar logo e nome antes das variações. Nada é gasto antes das variações.",
                      "Se quiser algo só para este lote, escreva em Instruções, clique em Interpretar e confira como o app entendeu.",
                      "Escolha o tamanho e o formato de saída.",
                      "Confira o custo estimado na barra de baixo e clique em Iniciar lote.",
                  ],
                  tip: "Teste com 1 ou 2 imagens antes de rodar um lote grande."),
        HelpTopic(kind: .prompts, title: "Prompts de variação",
                  intro: "Cada conjunto guarda o que remover, as ideias de variação (eixos) e as instruções fixas. O botão fica dentro de Novo lote.",
                  steps: [
                      "Em Novo lote, clique em Editar prompts.",
                      "Em O que remover, escreva os nomes exatos da marca, o @ e o site.",
                      "Em Eixos de variação, marque ideias no Catálogo do app ou crie as suas em Meus eixos. A ordem da lista é a ordem de uso.",
                      "Clique em Salvar e depois em Concluir.",
                  ],
                  tip: "Use Exportar para mandar um conjunto a outra pessoa e Importar para abrir um que você recebeu."),
        HelpTopic(kind: .clean, title: "Limpar logo",
                  intro: "Só tira o logo e os dados da empresa. Não cria variações.",
                  steps: [
                      "Arraste ou anexe as imagens.",
                      "Veja a lista do que sai sempre: logo, nome, @, site, telefone, CNPJ e marca d'água.",
                      "Para tirar mais alguma coisa, escreva em Algo mais para remover, clique em Interpretar e confira.",
                      "Clique em Iniciar limpeza.",
                  ],
                  tip: "Escrever o nome exato da marca ajuda a limpeza a acertar. Use em criativos seus ou que você tem autorização para editar."),
        HelpTopic(kind: .stories, title: "Camuflador",
                  intro: "Prepara até 100 imagens em 9:16, 4:5, 1:1 ou no tamanho original, com ajustes de cor, textura e linhas. Roda no computador, sem IA e sem custo.",
                  steps: [
                      "Arraste as imagens ou uma pasta.",
                      "Escolha o formato de saída: 9:16, 4:5, 1:1 ou Original, que mantém a largura e a altura de cada imagem.",
                      "Se escolheu 9:16, 4:5 ou 1:1, escolha o enquadramento: Preencher, Fundo desfocado ou Cor sólida.",
                      "Ajuste a intensidade das variações, as linhas diagonais e as texturas. Cada parte tem a sua chave.",
                      "Clique em Inspecionar Antes / Depois e dê zoom nos textos para ver se continuam legíveis.",
                      "Escolha a pasta de saída e clique em Processar lote.",
                  ],
                  tip: "O Camuflador não muda as regras da Meta: o anúncio continua passando pela análise e precisa seguir as políticas dela."),
        HelpTopic(kind: .video, title: "Editor de vídeo",
                  intro: "Edita até 50 vídeos de uma vez: capa no primeiro frame, textos na tela, vídeo no final, formato, corte, logo, som e limpeza. Roda no computador, sem IA e sem custo.",
                  steps: [
                      "Arraste os vídeos ou uma pasta. As opções valem para todos os vídeos da lista.",
                      "Escolha Editar, ou Só limpar para tirar os metadados sem recodificar.",
                      "Em Capa, ponha a imagem que vai no primeiro frame. Com mais de uma, cada vídeo sai em uma versão por capa.",
                      "Em Textos na tela, escreva o título, a chamada e o CTA. Escolha a fonte, o tamanho e a altura; em Estilo e tempo ficam as cores, o contorno, a faixa e quando o texto entra e sai.",
                      "Para testar opções, use Mais um texto para testar, mais capas ou mais trilhas e, em Corte e ritmo, Mais uma abertura e Mais um ritmo: o app grava uma versão para cada combinação, até 50 por vídeo, e mostra o total antes de processar.",
                      "Se passar de 50 combinações, ligue Sortear combinações, em Versões: o app escolhe algumas para cada vídeo. A mesma Seed repete o lote.",
                      "Em Final, ponha o vídeo ou a imagem que entra depois de cada criativo.",
                      "Ajuste formato, corte, imagem, logo e som. Cada parte tem a sua chave.",
                      "Em Acabamento, escolha Leve, Moderado ou Intenso para tratar a voz e dar o visual de filme de uma vez. Para acertar separado, use Voz e som e Visual de filme; em Personalizado cada efeito tem o seu controle.",
                      "Em Estilo e tempo, Textura nas letras desenha metal, papel ou brilho dentro do texto, e Entrada faz o texto deslizar ou saltar ao aparecer.",
                      "Em Presets, salve as opções com um nome, por exemplo o do cliente, para aplicar de novo com um clique.",
                      "Clique em Assistir prévia para ver o resultado, escolha a pasta de saída e clique em Processar lote.",
                      "No fim, Relatório mostra o que cada versão usou (capa, abertura, ritmo, textos, trilha, seed e ajustes), o hash antes e depois e se os metadados saíram. A planilha relatorio.csv fica na pasta do lote.",
                  ],
                  tip: "Limpar hash e metadados tira os dados do arquivo, mas não muda o que aparece no vídeo nem as regras da Meta. Para testar criativos, troque os textos, a capa, a abertura ou o final: é isso que conta como anúncio diferente."),
        HelpTopic(kind: .review, title: "Revisar e baixar",
                  intro: "Nada é exportado sem a sua aprovação.",
                  steps: [
                      "Abra o lote na lista Lotes, no menu da esquerda.",
                      "Em cada imagem, aprove, refaça ou descarte. Ao refazer, dá para escrever o que corrigir.",
                      "Para ir mais rápido, use Ações → Aprovar pendentes sem alerta.",
                      "Clique em Baixar aprovados e escolha a pasta.",
                  ],
                  tip: "Olhe com atenção as imagens com alerta: a checagem achou um texto ou uma marca fora do esperado."),
        HelpTopic(kind: .help, title: "Se algo der errado",
                  intro: "A cor do aviso diz o que fazer.",
                  steps: [
                      "Amarelo é temporário: a IA está ocupada ou sem conexão. Clique em Tentar falhas de novo.",
                      "Vermelho é definitivo: leia a mensagem e corrija a chave, o modelo ou a imagem.",
                      "Para pedir ajuda, abra Histórico e clique em Copiar diagnóstico.",
                  ],
                  tip: nil),
        HelpTopic(kind: .update, title: "Atualizar o app",
                  intro: "As versões novas saem no GitHub e são instaladas por aqui.",
                  steps: [
                      "Abra Configurações → Atualizações e clique em Buscar atualização.",
                      "Se houver versão nova, clique em Instalar e reiniciar.",
                  ],
                  tip: "Um lote em andamento é pausado e continua de onde parou."),
        HelpTopic(kind: .keyboard, title: "Atalhos do teclado",
                  intro: "Para chegar mais rápido em cada tela.",
                  steps: [
                      "{cmd}N abre Novo lote.",
                      "{cmdshift}L abre Limpar logo.",
                      "{cmdshift}O abre o Camuflador.",
                      "{cmdshift}E abre o Editor de vídeo.",
                      "{cmd}, abre Configurações.",
                  ],
                  tip: nil),
    ]

    /// Troca os marcadores de atalho pelos do Mac.
    static func localized(_ s: String) -> String {
        s.replacingOccurrences(of: "{cmdshift}", with: "⇧⌘").replacingOccurrences(of: "{cmd}", with: "⌘")
    }

    /// Texto corrido, sem trocar os marcadores (usado na paridade com o Windows).
    static var plainText: String {
        topics.map { t in
            ([t.title, t.intro] + t.steps + [t.tip ?? ""]).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}
