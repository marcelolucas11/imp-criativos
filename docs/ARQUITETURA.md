# Arquitetura — IMP Criativos

## Visão geral

App nativo para macOS 14+ (Apple Silicon), em Swift/SwiftUI, sem dependências externas.
Feito **somente para criativos de cassino online e apostas esportivas (bet)** — ver [Nicho](#nicho-cassino-e-bet).
O projeto Xcode é gerado pelo [XcodeGen](https://github.com/yonaskolb/XcodeGen) a partir do `project.yml`.

```
Pasta de criativos
   ↓
[0] PLANEJAMENTO ── IA mais forte lê o pedido + o criativo: termos proibidos, texto final exato,
                    instrução de limpeza específica e regras das variações
   ↓
[1] LIMPEZA ─────── IA de imagem segue o plano
   ↓
[2] ANÁLISE ─────── IA de visão + leitura do próprio Mac (Vision) conferem os termos proibidos;
                    se sobrar algum, refaz a limpeza sozinha 1x. Texto travado = texto final do plano
   ↓
[3] VARIAÇÕES ───── N variações com o texto final travado, um eixo de cassino/bet por variação (em rodízio
                    entre os criativos); leitura do Mac confere cada uma e refaz sozinha 1x se aparecer termo proibido
   ↓
[4] CHECAGEM ────── IA confere se o texto saiu igual e se a marca não voltou
   ↓
[5] REVISÃO ─────── aprovar / refazer (com observação) / descartar
   ↓
[6] EXPORTAÇÃO ──── tamanho original ou fixo, JPG/PNG, nomenclatura cliente_criativo_vN
```

**Modos de entrada (beta.20):**
- **Limpar logo** (`SidebarItem.cleanOnly` → `NewJobView(cleanOnly: true)`; `Job.cleanOnly`): o lote roda só [0]–[2]
  (planejamento, limpeza, análise com refação automática) e para; `JobItem.variations` fica vazio. Exporta como
  `cliente_criativo_limpo`, no tamanho original (padrão) ou 4:5 / 9:16. Chaves exigidas: limpeza e análise.
- **Limpeza desligada** (`Job.skipCleaning`, chave no Novo lote; regra em `Job.usesSentImage`): [1] vira cópia da imagem
  enviada (`cleanSkipped`). Desde a beta.36, **nenhuma IA é chamada antes das variações**: [0] e [2] não rodam. No lugar
  da análise, só a leitura local (Vision / Windows.Media.Ocr), que avisa se a marca estiver escrita na imagem.
  - A variação recebe a ordem de copiar o texto da própria imagem (`Prompts.variation(textFromReference:)`), porque a
    leitura local pode ter erros. Alterações de texto e direção do lote continuam valendo.
  - Termo proibido numa variação só gera alerta; o app não refaz a imagem sozinho.
  - [4] continua com a sua chave ("Conferir o texto de cada variação") e compara com a leitura local (`fromOCR`).
  - "Refazer" na limpeza de uma imagem (`forceClean`) volta ao caminho completo, com planejamento e análise, só nela.
  - Chaves exigidas: variações e, com a checagem do texto ligada, análise.
  - `LimpezaDesligadaTests` roda lotes com uma IA de mentira e conta as chamadas.

## Editor de vídeo — beta.32

Aba independente dos lotes de IA (`SidebarItem.videoEditor` → `VideoEditorView`), no mesmo desenho do Camuflador. Só um resumo vai para o Histórico.

| Arquivo | Papel |
|---|---|
| `Pipeline/VideoOptions.swift` | Opções (salvas em `videoEditor.options`, leitura tolerante), textos da tela e `VideoInfo` (leitura do `ffprobe`) |
| `Pipeline/VideoPlan.swift` | Puro: opções + dados do vídeo → argumentos do FFmpeg. Linha do tempo em quadros (`Timeline`), filtros, quadro solto da prévia, Só limpar, avisos e nomes |
| `Pipeline/VideoTools.swift` | Acha e roda `ffmpeg`/`ffprobe` (`Contents/MacOS`), progresso (`-progress`), cancelar mata o processo, arquivo `.parcial` até dar certo, erros em português |
| `Pipeline/VideoBatch.swift` | Estado único (`VideoBatch.shared`): lista (máx. 50), leitura de dados e miniaturas (3 por vez), fila (2 por vez), prévia, ZIP |
| `Pipeline/VideoText.swift` (beta.33) | Textos na tela: `VideoTextLayer` (opções), quebra de linha e ajuste do tamanho (puros, na paridade) e o desenho em PNG transparente (CoreText; SkiaSharp no Windows) |
| `Pipeline/VideoFinish.swift` (beta.34) | Níveis de intensidade e os filtros de Voz e som e Visual de filme (fixos, sem sorteio); nomes das texturas em `Resources/Textures`, feitas por `scripts/texturas.py` |
| `Pipeline/VideoVersions.swift` (beta.35) | Combinações de cada vídeo (`VideoVersion`), aberturas e ritmos e o sorteio com seed (`VideoDraw`). Puro, na paridade |
| `Pipeline/VideoPresets.swift` (beta.33) | Regras dos presets (salvos em `videoEditor.presets`) e limpeza de arquivos que não existem mais |
| `Pipeline/VideoReport.swift` (beta.33) | SHA-256 e MD5 antes e depois, o que sobrou de metadados (`ffprobe`), o que cada versão usou (`applied`) e a planilha `relatorio.csv` |
| `Views/VideoEditorView.swift`, `Views/VideoTextSection.swift`, `Views/VideoVersionsSection.swift`, `Views/VideoReportSheet.swift`, `Views/VideoPreviewSheet.swift` | Tela, quadros de textos e presets, relatório e player da prévia (AVKit) |

**Como um vídeo é montado:** capa, principal e final passam, cada um, para o mesmo tamanho, FPS constante, `yuv420p` BT.709 e som 48 kHz estéreo, com a duração contada em quadros
(`trim=end_frame`, `atrim`). Só depois são emendados (`concat`, `xfade` ou `fade`). Depois da emenda, os quadros são renumerados com `settb` + `setpts=N`: um `fps` nesse ponto comia o último quadro.

- **Cor:** vídeo HD sem marcação é lido como BT.709 e os menores como BT.601. HDR (HLG/PQ) passa para SDR pelo `scale` do FFmpeg 8.
- **Limpeza:** `-map_metadata -1`, `-map_chapters -1`, `+bitexact` e `filter_units=remove_types=6` (tira as mensagens SEI, onde a x264 escreve as opções usadas).
- **Só limpar:** `-c copy`; MP4 quando os codecs cabem nele, senão WebM, MOV ou MKV.
- **Imagens de apoio** (capa, logo, final em imagem) viram PNG com a rotação aplicada numa pasta temporária, apagada ao sair.

**Textos (beta.33):** o FFmpeg do app não tem `drawtext`. O app desenha cada texto num PNG no tamanho da saída e o `VideoPlan` põe por cima com `overlay` (com `enable` para o tempo e `fade` no canal alfa).
As fontes (OFL) ficam em `Resources/Fonts`: no Mac vão para `Contents/Resources`; no Windows, dentro de `IMPCriativos.Core.dll`. A altura das maiúsculas é a mesma em todas (`VideoFont.cap`).

**Acabamento (beta.34):** a voz passa por `afftdn` → `highpass`/`equalizer` → `acompressor`, só no som do vídeo principal. O `afftdn` atrasa 1200 amostras, que o `atrim` seguinte tira para a fala não sair do lugar. A trilha baixa com `sidechaincompress`, comandado pela voz.
O filme é `lutyuv` ou `eq` (cor) → `vignette` → textura com `overlay` → `noise` (semente fixa). Os quadros são sempre os mesmos; só a compressão da x264 varia um pouco quando chega ao teto de bitrate, antes do logo e dos textos. A textura das letras é desenhada pelo app, dentro do PNG do texto.

**Versões (beta.33 e beta.35):** `VideoOptions.versionsFor` faz o produto capas × aberturas × ritmos × títulos × chamadas × CTAs × trilhas (máx. 50 por vídeo) e `VideoNames.tail` dá o nome. Tudo na mesma passagem de codificação.
`VideoOptions.resolved(versão)` devolve as opções com o `trimStart` e o `speed` daquela versão; o `VideoPlan` não sabe que existem outras. Aberturas com menos de 0,5 s de diferença e ritmos com menos de 0,1× contam como o mesmo.

**Sorteio (beta.35):** só entra quando há mais combinações do que versões pedidas, e só escolhe **quais combinações montar**: nenhum valor de imagem ou som é sorteado.
A seed do vídeo na posição `i` é FNV-1a de 64 bits de `"seed:i"` (a partir de 1), no SplitMix64 do Camuflador (`SeededRandom`). Cada opção entra o mesmo número de vezes (ou uma a mais), então todas aparecem quando cabem. São até 40 tentativas, e fica a que junta mais pares diferentes de opções.

**Entrada dos textos (beta.35):** Deslizar e Salto são expressões de `x` e `y` no `overlay`, com o tempo contado do início do texto. Terminam em 0,5 s e 0,833 s, exatamente na posição escolhida. O quadro solto da prévia mostra o texto já parado.

**FFmpeg:** `scripts/build_ffmpeg.sh` compila as versões fixas (SHA-256 conferido) só com os componentes usados: `macos-arm64` no job do Mac, `win-x64` por compilação cruzada no job `ffmpeg-windows` (Ubuntu, mingw-w64)
e `linux-x64` para os testes. Tudo com cache. Licença: ver `docs/TERCEIROS.md`.

**Fora de propósito:** o editor não tem ruído sorteado, distorção de voz ou texto nem nada feito para escapar da análise da Meta.

**Testes:** `VideoTests` (Mac) e `VideoPlanTests`/`VideoRenderTests` (Windows e Linux) fabricam vídeos e conferem quadro a quadro; a paridade compara 452 saídas do `VideoPlan`, das regras e dos textos; as capturas do CI montam a prévia e processam um lote.

## Camuflador (até a beta.30, "Otimizador em Lote") — beta.21

Aba independente dos lotes de IA (`SidebarItem.storyOptimizer` → `StoryOptimizerView`). Não cria `Job`, não usa provedor de IA,
não entra na lista de lotes nem na estimativa de custo; o resumo de cada execução vai para o Histórico (categoria Exportação).

| Arquivo | Papel |
|---|---|
| `Pipeline/StoryOptimizerParams.swift` | Só Foundation (entra nos testes). `StoryOptions` (salvo em UserDefaults `storyOptimizer.options`), presets Leve/Moderado, `StoryAdjustments` com os limites do pedido, `StoryParams.sample(options, seed)` (SplitMix64: mesma semente → mesmos parâmetros), nomes `story_001_a8f3k`, cor dominante |
| `Pipeline/StoryOptimizer.swift` | Motor: Core Image (`CIContext` único, espaço de trabalho sRGB com gama) + libjpeg-turbo (`import CTurboJPEG`) |
| `Pipeline/StoryBatch.swift` | Estado único do app (`StoryBatch.shared`): lista (máx. 100), fila com `BoundedParallel` (4 por vez, Cancelar), preview, ZIP via `/usr/bin/ditto` |
| `Views/StoryOptimizerView.swift` | Tela: arrastar e soltar, miniaturas, controles, antes/depois, progresso |

Ordem por imagem: leitura com orientação EXIF aplicada (maior lado até 4096 px) → espelho → enquadramento (Lanczos; fundo
desfocado = cópia 1,08× com `CIGaussianBlur` σ36 e −6% de brilho) → micro-recorte/rotação (zoom mínimo para não sobrar canto
+ deslize dentro da folga do recorte) → `CIColorControls` → `CIUnsharpMask` ou blur 0,2px → deslocamento de canal (3 imagens de
um canal, uma andando 1px inteiro, juntas com `CIMaximumCompositing`) → granulação (`CIRandomGenerator` monocromático,
overlay/soft-light, `CIDissolveTransition` na opacidade) → ruído (`CILinearLightBlendMode` com camada 0,5 ± k: base ± N/255)
→ buffer RGBX novo → JPEG (`tj3Set` qualidade, `TJPARAM_SUBSAMP`, `TJPARAM_PROGRESSIVE`, `tj3SetICCProfile` sRGB) ou PNG
(ImageIO + `cleanPNG`, que deixa só blocos de imagem e cor).

**beta.22:** níveis `normal` e `aggressive` (`StoryAdjustments.normal/.aggressive`, com mínimos por etapa), e quatro etapas novas:
- micro-perspectiva: `CIPerspectiveTransformWithExtent` sobre a imagem ampliada em 1+2m, com bordas replicadas e 90% da folga;
- temperatura: `CITemperatureAndTint`, com `targetNeutral` = 6500 − K, de modo que K positivo deixa a imagem mais quente;
- riscos diagonais: ladrilho p×p em float com `CIAffineTile` e `samplingNearest`, linear light; `StoryParams.diagonalSign` dá −1/0/+1 com média zero;
- vinheta: `CIRadialGradient` de 0,5 a 0,5 + v/2, em linear light.

Também entrou `StoryOptions.versionsPerImage` (1–10). `StoryVersions.seed(seed, version:)` usa a versão 1 = semente da imagem, que é a do preview. Os sorteios novos ficam no fim da sequência, então Leve e Moderado dão o mesmo resultado da beta.21. `StoryAdjustments` tem leitura tolerante, para que os ajustes salvos antes continuem valendo.

**beta.23 — texturas, linhas e bordas e inspeção:**

| Arquivo | Papel |
|---|---|
| `Pipeline/StoryTextureEffects.swift` | Só Foundation (entra nos testes). Passadas sobre o buffer RGBX já desenhado: `applyEdgeJitter` (Sobel na luminância + dilatação de 2px → máscara; reamostragem nearest por degraus e jitter por linha/coluna só na máscara) e `applyLines` (LUT por modo de mistura, contadores módulo espaçamento, pixel exato) |
| `Pipeline/StoryOptimizerParams.swift` | `StoryTexture` (chaves e níveis 0–100%), `StoryTexturePreset` (Desligado/Sutil/Equilibrado/Intenso/Personalizado), `StoryOptions.texturePreset` e `customTexture` (leitura tolerante), campos novos em `StoryParams` e sorteios no fim de `sample` |
| `Pipeline/StoryOptimizer.swift` | `compose`: aberração RGB (`CIMaximumCompositing` com R em +d e B em −d) e ofuscação (`CIMotionBlur` + `CIBloom` + `CIDissolveTransition`) antes do micro-ruído; `applyTexture` roda depois do `rasterize` (serrilhado e, por último, linhas), no arquivo final e no preview |
| `Pipeline/StoryBatch.swift` | `inspecting`, `inspectOriginal` (só enquadrado) e `inspectPlain` (tudo menos texturas): só são desenhados enquanto a janela está aberta |
| `Views/StoryInspectorView.swift` | Janela de inspeção: `NSView` própria (cortina, lado a lado, zoom 100/200/400% sem suavização, pan por arrastar e rolar) dentro de `NSViewRepresentable` |

**beta.24 — linhas marcadas:** só `applyLines` e os parâmetros de linha mudaram. Cada camada é um período de `spacing` px com `thickness` px de **faixa escura** seguida de `StoryTexture.lineHighlightWidth` px de **realce claro** (um terço da escura, no mínimo 1px); o resto do período não é tocado. O estado do pixel vem de `k = (x − y + fase) mod s` para `\` e `(x + y + fase) mod s` para `/` (y de cima para baixo), então uma é o espelho exato da outra. `lineLUTs` devolve duas tabelas de 256 entradas, uma para a faixa escura e outra para o realce: no hard-light a tinta é preto/branco puro; no overlay depende da luminância do canal. A opacidade da escura vem de `StoryTexture.lineAlpha` (curva `0,85 · nível^0,7`) e a do realce é 60% dela. No X as duas diagonais passam em sequência, cada uma com `lineCrossBalance` (65%) da opacidade e fase própria (`linePhase`, `linePhase2`, sorteadas no fim de `sample`). Espessura 2–8px, espaçamento 4–18px, sempre `espessura ≤ espaçamento − 2`.

**beta.25 — linhas no tom:** `StoryParams.lineStyle` escolhe entre `.ink` (gravura da beta.24, padrão do motor) e `.tone`. `applyLines` desvia o Tom para `applyToneLines`, que passa uma ou duas camadas (`toneLayer`). Em cada pixel, `n` (perpendicular) e `u` (ao longo) andam por soma, sem trigonometria no laço. A linha mais próxima é `floor(n / espaçamento)`, deslocada até `irregularidade · (espaçamento − espessura − 2) / 2` px por um hash da linha. O perfil (`toneProfile`) é um miolo escuro com borda suave de 1 px e um brilho de metade da força colado de um lado. A força ao longo da linha (`toneStrength`) interpola trechos de 36 px com força sorteada (até 30% somem). O fator final `1 + amplitude · perfil · força · proteção(luma)` multiplica R, G e B igualmente (`toneScale`), limitado para não estourar o canal mais forte. A amplitude vem de `StoryTexture.toneAmplitude` (`0,35 · nível^0,8`), o ângulo é sorteado ±3° em volta do escolhido e `lineSeed` muda o desenho de imagem para imagem. Tudo determinístico pela semente.

**beta.28 — listras suaves:** terceiro estilo, `.stripe`, que imita a trama do criativo de referência ("GanhoCerto / Aviator"; medido: período de 1,13% da largura, ~12 px em 1080, a 55°, ±8% de brilho). `applyLines` desvia para `applyStripeLines`. A onda é senoidal (tabela `stripeWave` de 1024 passos por período), regular e sem irregularidade; `n` anda por soma, como no Tom (`\` n = x·sen − y·cos, `/` n = x·sen + y·cos). Em cada pixel soma o **mesmo valor** em R, G e B: `lineOpacity · onda · peso · 255`, com clamp. O peso sai da luminância da imagem antes das listras, suavizada por uma caixa de ~0,3 × espaçamento (`blurredLuma`): `stripeLightWeight` (faixa clara: `min(1, L/0,45) · max(0,4, min(1, (1−L)/0,20))`) e `stripeDarkWeight` (faixa escura: `min(1, (1−L)/0,30) · min(1, L/0,08)`), então preto e branco puros não mudam. No X as duas famílias somam no mesmo passo, cada uma com `lineCrossBalance`. A força vem de `StoryTexture.stripeAmplitude` (`0,16 · nível`, linear); o ângulo usa o mesmo sorteio ±3° do Tom, então nenhum sorteio novo entrou na sequência.

**beta.30 — irregularidade nos três estilos:** com `lineIrregularity > 0` (sempre, vindo da tela: `StoryTexture.irregularityRange` é 5–80%, e os níveis usam 10, 15, 20 e 30%), a Gravura desvia para `inkIrregularLayer` e as Listras para o laço com `StripeCursor`; os dois usam os trechos do Tom (`toneStrength`) e `lineSeed`. A irregularidade `r` é a fração dos trechos que some (`segmentStrength`; antes era 0,3·r), em lugares sorteados pela semente. Na Gravura, cada linha anda de 0 até a folga entre as linhas (`inkShift`) e a força escolhe uma das 33 tabelas de `inkLevelLUTs`. Nas Listras, a divisa entre duas listras anda até ±0,25·`wander(r)` períodos (`stripeEdge`); a onda vale zero nela, então a troca de largura e de força não cria degrau. Com 0% (só nos testes) os dois continuam no caminho regular de antes.

**beta.37 — formato de saída:** `StoryOptions.size` (`StorySize`: `story`, `feed`, `square`, `original`; chave `size`, ausente = `story`). `StoryOptimizer.outputSize` dá a largura e a altura de cada imagem, e todas as etapas usam esse quadro (`compose`, `rasterize(_:width:height:)`, `applyTexture`, JPEG e PNG). No `original` o quadro é a própria imagem lida (até 4096 px), então o enquadramento não roda e a transparência fica branca. O formato não entra no sorteio: a mesma semente dá os mesmos parâmetros em qualquer tamanho. As medidas das linhas são em pixels da saída; 9:16, 4:5 e 1:1 têm 1080 px de largura, então as linhas saem iguais nos três. No `original` a fila usa `concurrencyOriginal` (2). No Windows, os pixels andam com o tamanho em `StoryImage`.

O serrilhado roda antes das linhas de propósito: as linhas, sendo de alto contraste, seriam tratadas como borda. Os efeitos de pixel ficam na CPU porque precisam de *nearest* exato e de deslocamento por linha/coluna, que o Core Image não faz sem um kernel próprio.

Cada imagem recebe a semente ao entrar na lista: o preview e o arquivo final saem da mesma semente; "Novo sorteio" troca a semente.
Os sorteios são feitos sempre na mesma ordem e só depois zerados pelas etapas desligadas, então desligar uma etapa não muda as outras.

**libjpeg-turbo:** `scripts/build_libjpeg_turbo.sh` baixa a versão fixa (SHA-256 conferido), compila estática para arm64/macOS 14
e grava `Vendor/libjpeg-turbo/lib/libturbojpeg.a` + `Vendor/CTurboJPEG/turbojpeg.h` (fora do Git). `Vendor/CTurboJPEG/module.modulemap`
expõe o módulo; `SWIFT_INCLUDE_PATHS`/`LIBRARY_SEARCH_PATHS` no `project.yml`. `tj3Init` é macro em C: o código chama `tj3InitVersion`.
O CI e o release rodam o script antes do XcodeGen (com cache).

**Testes:** `StoryOptimizerParamsTests` (limites, presets, sementes, nomes) e `StoryOptimizerImageTests` (motor de verdade:
ruído dentro de ±N, canal andando 1px, cantos cheios após rotação, fundo desfocado, cor dominante, EXIF/GPS/XMP removidos,
JPEG progressivo/4:4:4 conforme o sorteio, PNG limpo, mesma semente = mesmo arquivo, os quatro formatos de saída com todas as
etapas ligadas e o Original com os mesmos pixels da entrada). As amostras vão para o artefato
`amostras-otimizador-stories` do CI.

## Nicho: cassino e bet

O app atende um único nicho: anúncios de **cassino online** e **apostas esportivas (bet)** de operadores autorizados no Brasil
(Lei 14.790/2023). Cassino é sempre online (jogos de celular: slots, crash, mines, roleta e cartas ao vivo, com personagens e
símbolos 3D); o contexto proíbe transformar o anúncio em cena de cassino físico. Isso está centralizado em `Models/Niche.swift`,
usado por todos os prompts:

| Texto em `Niche` | Onde entra | Para quê |
|---|---|---|
| `promptContext` | Planejamento, interpretação, limpeza, variações, análise, checagem | Toda IA sabe que é criativo de cassino/bet |
| `mainSubject` | Variações | "Assunto principal" = personagem/mascote 3D, jogo (tela, rolos, símbolos, gemas, grade, roleta, cartas, objeto voador), celular com o app, pessoa, atleta, bola, ou a própria oferta |
| `characterRules` | Variações (e uma linha na limpeza; o planejamento descreve o personagem em `variation_rules`) | Mesmo personagem 3D em todas as variações (desenho, cores, roupa, acessórios, acabamento 3D); só pose/expressão/ângulo mudam; nunca outro personagem nem visual mais infantil (Portaria Interministerial nº 73/2026) |
| `noticesRule` | Limpeza, planejamento, variações, tentativa neutra | Segue a chave **Configurações → Geral → Avisos do criativo** (`AppSettings.keepWarningNotices`, UserDefaults `keepWarningNotices`, **desligada de fábrica**). Desligada: remove 18+, "Jogue com responsabilidade" e advertências (fora do texto final, sem recriar). Ligada: mantém os que já estão no criativo; se o aviso tiver a marca, sai só a marca |
| `coherenceRules` | Variações | Mesmo jogo/esporte e oferta; proibido adicionar palavras, números, odds, multiplicadores, valores, bônus, dinheiro, pessoas, logos, selos ou promessa de ganho |

`Prompts.neutral` (nova tentativa em bloqueio) descreve o anúncio como de operador de cassino e apostas licenciado no Brasil, só para adultos.

### Eixos de variação

**Teste de eixos** (beta.19): no Novo lote, modo "Teste de eixos". Cada criativo passa por todos os eixos da lista do
cliente, na ordem, sem rodízio (`JobStore.createJob(axisTest:)`, `Job.axisTest`), com uma limpeza só. Cada variação
guarda o número do eixo no catálogo (`Variation.axisNumber`), mostrado na revisão ("27. Título 3D") e no nome exportado
(`cliente_criativo_v27_e27-titulo-3d.jpg`). O Novo lote mostra custo e tempo e pede confirmação acima de 60 variações.

- 50 eixos padrão em `Models/DefaultAxes.swift`, **gerado** por `scripts/eixos_variacao.py` junto com `docs/EIXOS-DE-VARIACAO.md` (para mudar, edite o script e rode `python3 scripts/eixos_variacao.py .`).
  Cada eixo é uma direção de arte completa que começa com *Complete redesign*; os de cenário se adaptam ao tema
  ("para cassino… / para bet esportiva…"). A ordem alterna famílias (layout, estilo, cenário, luz, tipografia, ângulo).
- `Prompts.variation` trata a referência (o limpo) como **briefing de conteúdo, não molde**, e pede peça nova; se o eixo não
  combinar com o tema da referência, a IA adapta o eixo ao tema.
- **Rodízio** (`JobStore.createJob`): com `ClientProfile.rotatesAxes` ligado (padrão; campo `axisRotation`, nil = ligado),
  a variação `i` do criativo `n` usa `axes[(n × variações + i) % axes.count]`; desligado, usa `axes[i % axes.count]`.
  A chave fica ao lado do título "Eixos de variação" na janela Prompts de variação.
- **Catálogo do app** (`AxisCatalog.builtIn`, gerado em `DefaultAxes.swift` com nome, família, o que muda, risco de texto e prompt):
  janela `AxisCatalogSheet` com busca, filtro por família e risco, "Ver mais" com o prompt e bolinha que põe/tira o eixo
  da lista do cliente (reconhecido pela instrução).
- **Meus eixos** (`CustomAxisStore`, arquivo `eixos-personalizados.json` em Application Support): biblioteca de eixos do usuário
  para todos os clientes, na janela `CustomAxesSheet` (bolinha, "Ver mais" com edição do nome, "o que muda" e prompt, apagar).
  Na primeira abertura recebe os eixos personalizados que já estavam nos clientes; ao salvar um cliente, eixos novos escritos
  na lista entram na biblioteca (os apagados da biblioteca não voltam sozinhos).
- **Migração** (`ClientStore.migrateLegacyDefaults`): perfis com uma lista padrão antiga sem edição (os 6 eixos até a beta.13, ou os 50 da beta.14, reconhecidos por impressão digital SHA-256 em `ClientProfile.outdatedDefaultFingerprints`) passam para a lista atual.
  Perfis personalizados ficam como estão; o botão "Usar os 50 eixos padrão" troca quando o usuário quiser.

## Pastas do código

| Pasta | Responsabilidade |
|---|---|
| `App/` | Ciclo de vida, Dock ↔ barra de menus, confirmação ao sair, modelo central (`AppModel`) |
| `Models/` | `Niche` (cassino e bet), `Job`, `JobItem`, `Variation`, `ClientProfile`, `DefaultAxes` (gerado), `AppSettings` |
| `Storage/` | Chaves de API (`chaves.json`), perfis de clientes (JSON), lotes (JSON + imagens), caminhos |
| `Providers/` | Interface `AIProvider` e implementações Gemini (Interactions API) e OpenAI |
| `Pipeline/` | `JobRunner` (fila e etapas), `Prompts`, `ImageTools`, `Exporter`, `CostEstimator`; Otimizador em Lote (`StoryOptimizer*`, `StoryBatch`) |
| `System/` | Itens de Início (`SMAppService`), notificações, seletores de pasta |
| `Updater/` | Busca nas GitHub Releases, SHA-256, verificação de assinatura, substituição do app |
| `Views/` | Telas SwiftUI |

## Dados

| Dado | Local | No GitHub? |
|---|---|---|
| Chaves de API | `~/Library/Application Support/IMP Criativos/chaves.json` (permissão 600, só o usuário lê) | Nunca |
| Preferências | UserDefaults | Nunca |
| Perfis de clientes | `~/Library/Application Support/IMP Criativos/clients/*.json` | Nunca |
| Lotes | `…/jobs/<id>/job.json` + `originais/`, `limpos/`, `variacoes/` | Nunca |
| Exportados | Pasta escolhida pelo usuário | Nunca |
| Otimizador em Lote | Opções em UserDefaults; arquivos em `<pasta escolhida>/stories_<data_hora>/` | Nunca |
| Histórico (logs) | `…/logs/AAAA-MM.jsonl` (um arquivo por mês, guarda 6 meses) | Nunca |

Cada passo do lote é salvo no `job.json` assim que termina. Se o app fechar no meio, o lote é retomado ao abrir;
etapas interrompidas voltam para "pendente".

## Provedores de IA

| Etapa | Gemini | OpenAI |
|---|---|---|
| Limpeza e variações | `gemini-nano-banana-2.1` via `POST /v1beta/interactions` | `gpt-image-2` via `POST /v1/images/edits` |
| Análise e checagens | `gemini-3.5-flash-lite` via Interactions | `gpt-5-mini` via `POST /v1/chat/completions` |

Desde a beta.11, cada etapa (limpeza, variações, análise/checagem, planejamento) tem **IA principal** e **reserva**, cada
uma escolhida como plataforma › modelo em Configurações → IA e chaves (`AppSettings.stageAI`, tipos em
`Models/AIModels.swift`). Desde a beta.12 o menu mostra uma lista fixa com todos os modelos compatíveis de cada
plataforma (`BuiltInModels`, agrupados em mais fortes / rápidos / atuais / anteriores), com ou sem chave, e não aceita
mais nome digitado. Modelos que a chave enxerga na API (`GET /v1beta/models` no Gemini, `GET /v1/models` na OpenAI,
filtrados por tipo em `ModelCatalog`) e que ainda não estão na lista fixa aparecem no fim, em "Novos". A IA escolhida no Novo lote vira a principal da etapa; "Refazer com…" põe a plataforma escolhida na frente
(`ProviderConfig.chain`). O tamanho de saída é sempre um formato vertical do Meta Ads
(1080×1350 em 4:5 ou 1080×1920 em 9:16), e a IA já gera nessa proporção: no Gemini, `aspect_ratio` 4:5 ou 9:16 com
`image_size` fixo em 2K e saída `image/jpeg` (o modelo não aceita PNG; o app converte para PNG ao salvar; se o modelo
recusar algum campo, repete sem eles); na OpenAI, `size` 1024x1536 (retrato, com
nova tentativa em `auto` se recusado). A exportação ajusta para o tamanho final (preenchendo e cortando o excesso pelo centro).

### Erros, tentativas e troca de IA

- **Classificação** (`AIErrorKind` em `HTTP.swift`): temporário (408/5xx), limite (429), conexão, bloqueio de conteúdo,
  chave, modelo inexistente (404), pedido recusado (400) e outros. Só os três primeiros são repetidos.
- **Tentativas** (`HTTP.send`): padrão 6, com espera ~2s, 5s, 10s, 20s, 40s (±30% aleatório, máx. 90s) e respeito ao
  `Retry-After`. Configurável em Configurações → Desempenho.
- **Fila por IA** (`ProviderGate`): limita pedidos simultâneos de imagem por provedor somando todos os lotes (padrão 2;
  análise 4). Quando a IA responde 429/5xx, a fila daquela IA pausa por alguns segundos para os outros pedidos não
  insistirem juntos.
- **Modo rápido com segurança** (beta.19, `SpeedPolicy` dentro de cada fila de imagem): a fila começa na velocidade
  original (`maxImageRequests`) e mede o tempo de cada imagem. Com 2 medidas de referência e 3 respostas boas seguidas,
  sobe 1 pedido, até o teto (`fastImageCeiling`, padrão 4). Volta na hora para a velocidade original em: 429/5xx, tempo
  esgotado, falha de conexão (`HTTP.send` → `reportTrouble`), Mac quente / pouca energia / menos de 2 GB livres
  (`SpeedMonitor.macRisk`, conferido a cada 30 s) e lote sem concluir etapa por 12 minutos (vigia em `JobRunner.watch`).
  Depois de um problema não sobe por 10 minutos (30 se forem 3 problemas em 15 minutos). Também desce 1 degrau quando
  mais pedidos não rendem pelo menos 10% mais imagens por minuto (tempo por imagem cresceu demais) e espera 5 minutos.
  Só muda quantos pedidos vão juntos; modelos, prompts, qualidade e checagens não mudam. Painel em Configurações →
  Velocidade e no topo do lote (`SpeedMonitor`). Regras cobertas por testes automáticos (`Tests/IMPCriativosLogicTests`).
- **Variações em paralelo** (beta.19, `BoundedParallel` + `JobRunner.generateVariation`): as variações de um criativo
  saem juntas até o limite atual da fila de imagem da IA das variações (relido a cada vaga). A checagem do texto roda
  como acompanhamento, sem ocupar vaga. Pausar não começa variações novas e devolve as em andamento para "pendente".
  Testado com uma IA de mentira: cada variação roda uma vez só, o limite é respeitado mesmo mudando no meio, e nada fica
  rodando depois de pausar.
- **Integridade** (beta.19): a resposta da IA só conta se o Mac conseguir abrir como imagem (`JobRunner.validImage`;
  senão é erro temporário e a reserva entra); depois de gravar, o arquivo é conferido (`verifySaved`); e antes de cada
  rodada do lote, etapa "pronta" cuja imagem sumiu do disco volta para a fila (`JobStore.repairMissingFiles`).
- **Troca automática** (`JobRunner.withFallback`): se a IA principal da etapa falhar (qualquer erro; bloqueio só se a
  opção estiver ligada) e a reserva escolhida tiver chave, a etapa é refeita nela (beta.11; antes era sempre "a outra"
  plataforma e só em erro temporário). O item guarda `providerUsed` e a tela mostra "feito com …".
- **Filtro de conteúdo** (beta.5): o Gemini recebe `safety_settings` com `off` em todas as categorias ajustáveis
  (`harassment`, `hate_speech`, `sexually_explicit`, `dangerous_content`, `jailbreak`); a OpenAI recebe
  `moderation=low`. Se o modelo recusar esses campos (400), repete sem eles. Quando a resposta vem bloqueada, o próprio
  provedor tenta uma vez de novo com `Prompts.neutral` (contexto de anúncio já publicado de empresa licenciada, só edição
  gráfica) antes de o erro chegar à troca automática de IA. As proteções fixas dos provedores não são ajustáveis.
  Desde a beta.8 o Gemini **não** faz a tentativa neutra quando o bloqueio é do filtro de saída de imagem
  (`image_safety`): a imagem já foi gerada e barrada, e nos testes a nova tentativa nunca passou.
- **Disjuntor por lote** (beta.8, `JobRunner.registerBlock`): depois de 2 imagens bloqueadas pela mesma IA num lote, as
  próximas limpezas e variações daquele lote vão direto para a outra IA (se houver chave e a troca em bloqueio estiver
  ligada). Escolha manual ("refazer com…") não passa pelo disjuntor. A contagem zera quando o lote é retomado.
- **Planejamento em sobrecarga** (beta.8, `JobRunner.makePlan`): com reserva disponível, o modelo de planejamento tem
  só 2 tentativas antes de trocar; depois de um 503/429 ele fica 5 minutos de lado (os próximos criativos começam pela
  reserva). Se as duas falharem, o último recurso é a IA principal da análise.
- **Limpeza pulada** (beta.8): o plano traz `needs_cleaning`. Quando é `false`, o original (com rotação aplicada) vira o
  "limpo" sem chamar a IA de imagem. A análise confere esse limpo; se achar marca ou termo proibido, o item ganha
  `forceClean` e a limpeza roda normalmente. "Refazer" na limpeza também força.
- **Tempo máximo por tentativa** (beta.9, `HTTP.withDeadline`): cada tentativa do `HTTP.send` tem prazo próprio,
  vindo de `RequestContext.timeout` (análise/checagem 90s, planejamento 240s, imagem 300s; sem contexto, imagem 300s e
  texto 240s). Passou do prazo, o pedido é cancelado e vira erro `.timeout` ("Tempo esgotado"), que é temporário. A espera
  pela vaga na fila da IA (`ProviderGate`) não conta no prazo. Pedido de texto acima de 45s é registrado no Histórico.
- **Análise e checagem em travamento** (beta.9, `withFallback(quickSwitch:)`): com a outra IA disponível e a troca
  automática ligada, a IA principal tem só 2 tentativas; na falha temporária, o modelo fica 5 minutos de lado
  (`analysisCooldown`) e as próximas análises/checagens começam pela outra, que tem até 3 tentativas.
- **Checagem em paralelo** (beta.9, `JobRunner.checkText`; desde a beta.19 via `BoundedParallel`): a checagem de cada
  variação corre junto com as próximas variações. O criativo só termina quando todas terminam, e cancelar o lote
  cancela as checagens em andamento.
- **Contexto da chamada** (`RequestContext`, task-local): leva lote, criativo e etapa até o `HTTP.send`, que avisa a tela
  ("Gemini ocupado (503) · tentativa 3/6", com contagem regressiva) e registra no histórico.

### Histórico

`ActivityLog` grava cada movimentação (lote criado/iniciado/pausado/concluído, etapas, tentativas, trocas de IA, revisão,
exportação, clientes, chaves, atualizações) em JSON Lines. A tela **Histórico** filtra por tipo, categoria, lote, período e
texto, e copia o registro ou um diagnóstico (versão, macOS, configuração sem chaves e registros) para colar numa conversa
de suporte.

## Segundo plano

- `Continuar em segundo plano` ligado: fechar a janela troca a política do app para `.accessory` (sai do Dock) e o
  `MenuBarExtra` mantém o ícone na barra de menus. Reabrir a janela volta para `.regular` (ícone e bolinha no Dock).
- Desligado: fechar a última janela encerra o app (com confirmação se houver lote rodando).
- `Abrir ao ligar o Mac`: `SMAppService.mainApp`.

## Atualização

1. `GET api.github.com/repos/marcelolucas11/imp-criativos/releases` (público, sem token).
2. Escolhe a maior versão SemVer acima da instalada (betas opcionais).
3. Baixa `IMP-Criativos-<v>.zip` e confere com `IMP-Criativos-<v>.zip.sha256`.
4. Descompacta com `ditto` e valida com `codesign --verify --deep --strict`.
   Se o app instalado tiver assinatura com certificado (não ad-hoc), exige o mesmo *designated requirement*.
5. Um script espera o app fechar, troca o bundle, remove a quarentena e reabre.

### Assinatura

A v1 beta é assinada *ad-hoc* (sem conta de desenvolvedor Apple). Consequências:
- Na primeira abertura é preciso "clique direito → Abrir".
- Por isso as chaves **não** ficam no Keychain (desde a 1.0.0-beta.10): com assinatura ad-hoc, cada versão tem outra
  identidade e o macOS pedia a senha das chaves de novo, às vezes sem parar.

Próximo passo planejado: certificado autoassinado da agência guardado como segredo do GitHub, para manter a mesma
identidade entre versões (com verificação de origem no atualizador).

## Publicação

- `ci.yml`: compila a libjpeg-turbo (com cache), o app e roda os testes a cada push em `main`/`dev`; mostra erros como anotações.
- `release.yml`: quando o arquivo `VERSION` muda na `main`, compila em Release, empacota `.dmg`, `.zip` e `.sha256`,
  cria a tag `v<VERSION>` e publica a Release (pré-lançamento quando a versão tem `-beta`).

## Versão Windows — beta.27

Mesmo app, em C# no .NET 10 com WPF, em `windows/`. O Mac não muda; as regras para manter as duas versões juntas estão no `CLAUDE.md`
e o mapa arquivo por arquivo em [WINDOWS-PLANO.md](WINDOWS-PLANO.md).

```
windows/IMPCriativos.Windows.sln
  src/IMPCriativos.Core/     net10.0, sem nada de Windows: modelos, prompts, provedores, pipeline, Otimizador (SkiaSharp +
                             libjpeg-turbo por P/Invoke), atualizador, histórico
  src/IMPCriativos.App/      net10.0-windows10.0.19041.0, WPF: telas, bandeja, OCR, HEIC, notificações, iniciar com o Windows
  tests/IMPCriativos.Tests/  xUnit, roda no Linux e no Windows (inclui a paridade com o Mac)
  installer/IMPCriativos.iss Inno Setup 6, por usuário
  build/publish.ps1          app self-contained (arquivo único + turbojpeg.dll) e instalador
  build/smoke.ps1            teste de fumaça (--smoke-test): abre cada tela, salva capturas e confere o Otimizador
```

| Mac | Windows |
|---|---|
| SwiftUI / AppKit | WPF (tema Fluent escuro, telas montadas em código) |
| Barra de menus | Ícone na bandeja (`NotifyIcon`) com o mesmo menu |
| UserDefaults | `preferencias.json` |
| `chaves.json` com permissão 600 | `chaves.json` cifrado com DPAPI (usuário atual) |
| Vision (OCR) | `Windows.Media.Ocr` atrás de `ILocalTextReader` (Português primeiro) |
| ImageIO / Core Image | SkiaSharp; HEIC pelo WIC |
| libjpeg-turbo estática | `turbojpeg.dll` da mesma versão e SHA-256 |
| SMAppService (abrir ao ligar) | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` com `--background` |
| UserNotifications | Toast do Windows; se falhar, balão da bandeja |
| `ditto` (ZIP) | `System.IO.Compression` |
| Atualizador troca o `.app` | Atualizador baixa `IMP-Criativos-Setup-<versão>-windows-x64.exe`, confere o `.sha256` e roda em silêncio |
| ⌘ | Ctrl |

**Dados no Windows:** `%LOCALAPPDATA%\IMP Criativos\` (`clients\`, `jobs\`, `logs\AAAA-MM.jsonl`, `preferencias.json`, `chaves.json`).
O programa fica em `%LOCALAPPDATA%\Programs\IMP Criativos\`.

**Paridade:** o job do Mac no CI compila `scripts/paridade/main.swift` com o código Swift e gera os prompts e os sorteios do
Otimizador para várias opções e sementes; o `ParidadeMacTests` exige o mesmo resultado em C#. Os eixos saem do mesmo script
(`scripts/eixos_variacao.py`). Os arquivos do Otimizador não são idênticos bit a bit aos do Mac (Core Image e Skia arredondam
diferente), mas os parâmetros sorteados são, e no Windows a mesma semente gera o mesmo arquivo.

**Publicação:** o job `windows` do `release.yml` roda depois do Mac (se falhar, o Mac já saiu), sobe o `.exe` e o `.exe.sha256`
na Release (nunca um `.zip`) e atualiza a tag fixa `windows`.

## Fora da v1

Vídeos · espanhol · Macs Intel · Windows ARM · envio direto para a Meta · texto aplicado por código com templates · qualquer nicho que não seja cassino ou bet.

## Interface — beta.31

- **Menu lateral:** Início; Criar (Novo lote, Limpar logo, Camuflador, Editor de vídeo); App (Histórico, Configurações); Lotes.
- **Peças comuns:** `Views/DesignKit.swift` no Mac e `UI/Kit.cs` no Windows (etapa numerada, linha com controle à direita, opções
  avançadas recolhidas, barra de ação fixa, área de arrastar). Cores em `Brand`.
- **Prompts de variação:** janela aberta em Novo lote (`PromptsSheet` / `PromptsWindow`). Por baixo continua sendo o `ClientProfile`, com os
  mesmos arquivos `.impcliente` e a mesma pasta `clients`, para os perfis antigos abrirem sem conversão.
- **Limpar logo** não usa esses conjuntos: roda com o `ClientProfile.cleanLogo` interno (lista padrão de remoção) mais as instruções do lote.
  As instruções salvas ficam nas preferências (`savedCleanInstructions`).
- **Arrastar e anexar:** `ImageIntake` (arquivos ou pastas, sem repetir). `Job.inputFolder` passa a ser a pasta da primeira imagem.
- **O que foi preenchido** em Novo lote e Limpar logo sobrevive à troca de aba (`NewJobDraft` no Mac; as duas telas são reaproveitadas no Windows).
- **Configurações** em abas (`SettingsTab`). A aba Como usar lê `HelpGuide`, com os mesmos textos nos dois sistemas (chave `guia` do fixture de paridade).
- **Conferência visual no CI:** o Mac abre todas as telas com `IMP_SHOTS=<pasta>` (`ScreenshotTour`, só em Debug) e o Windows com o teste de fumaça.
  As prévias saem no log (`CAPTURA-MAC-B64` e `CAPTURA-B64`).
