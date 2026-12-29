<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" alt="IMP Criativos">
</p>

<h1 align="center">IMP Criativos</h1>

<p align="center">App para Mac e Windows que remove a marca de criativos de <b>cassino online e bet (apostas esportivas)</b> e gera variações em lote com IA (Gemini ou GPT).</p>

<p align="center">
  <a href="https://github.com/marcelolucas11/imp-criativos/releases/download/mac/IMP-Criativos.dmg">
    <img src="Resources/botao-baixar-mac.svg" width="340" alt="Baixar para Mac — IMP Criativos, versão mais nova">
  </a>
  <a href="https://github.com/marcelolucas11/imp-criativos/releases/download/windows/IMP-Criativos-Setup.exe">
    <img src="Resources/botao-baixar-windows.svg" width="340" alt="Baixar para Windows — IMP Criativos, versão mais nova">
  </a>
</p>

---

## Para quem é

O IMP Criativos é feito **somente para criativos de cassino online e apostas esportivas (bet)** de operadores autorizados no Brasil.
Cassino aqui é sempre **online** (jogos de celular, com personagens e símbolos em 3D), nunca cassino físico.
Todos os prompts das IAs partem desse contexto (`Sources/IMPCriativos/Models/Niche.swift`): o mesmo jogo ou esporte e o mesmo
personagem 3D são mantidos, nenhuma odd, multiplicador, valor, bônus ou promessa de ganho é inventado, e os avisos
**18+** e de **jogo responsável** seguem a opção em Configurações → Geral → *Avisos do criativo* (de fábrica, o app remove; ligada, mantém).
Não é um app de uso geral nem para rifas ou sorteios.

## O que faz

1. **Recebe os criativos** arrastados ou anexados (arquivos ou uma pasta; JPG, PNG, WebP e HEIC).
2. **Limpa** cada criativo: remove logo, nome da empresa, @, site, telefone, CNPJ — a lista é editável em cada conjunto de **Prompts de variação** (botão dentro de Novo lote).
   - **Limpar logo** (menu lateral): módulo só de limpeza. Arraste ou anexe as imagens; o app remove o logo e os dados da empresa (e o que mais você pedir), confere e baixa os limpos (`limpar-logo_criativo_limpo.jpg`), no tamanho original ou nos verticais do Meta. Não cria variações.
   - **Limpeza desligada:** no Novo lote, desligue "Limpar logo e nome antes das variações" quando as imagens já vierem limpas; elas vão direto para as variações. Nenhuma IA é usada antes delas (nem planejamento, nem análise), então nada é gasto com limpeza. A única cobrança além das imagens é a checagem do texto, que se desliga em Opções avançadas → "Conferir o texto de cada variação".
3. **Confere** a limpeza e transcreve o texto do criativo.
4. **Gera N variações** de cada um, cada uma num **eixo de variação** diferente, mantendo o texto exato. O app já vem com **50 eixos de cassino e bet** ([lista](docs/EIXOS-DE-VARIACAO.md)), usados em rodízio pelos criativos do lote: cada variação sai com cara de peça nova, sem fugir do jogo ou esporte do original.
   - **Teste de eixos:** coloque uma imagem e o app gera uma variação para cada eixo marcado no conjunto (até os 50), com o número e o nome do eixo em cada arquivo, para comparar os estilos.
   - **Rápido e seguro:** as variações saem em paralelo e o app aumenta sozinho os pedidos ao mesmo tempo enquanto a IA responde bem; ao primeiro sinal de risco, volta para a velocidade original.
   - **Instruções por lote (opcional):** no Novo lote, escreva em texto livre o que quer (ex.: "tirar todo nome Aviator, adicionar o nome Y, ângulos bem variados"). O app separa em *remover*, *alterar texto* e *direção das variações*, mostra para você conferir e aplica cada parte na etapa certa.
5. **Confere o texto** de cada variação e marca divergências.
6. **Fila de revisão**: aprovar, refazer (com observação) ou descartar.
7. **Baixa os aprovados** nos tamanhos verticais padrão do Meta Ads: 1080×1350 (feed 4:5) ou 1080×1920 (stories e reels 9:16).

Exemplo: 50 criativos × 4 variações = **50 limpos + 200 variações**.

### Camuflador — sem IA

Aba própria no menu lateral (também no Início, na barra de menus e em ⇧⌘O; no Windows, na bandeja e em Ctrl+Shift+O). Roda **100% no computador**: sem internet, sem chave de API e sem custo.

- Arraste até **100 imagens** (JPG, PNG, WebP, HEIC) ou uma pasta; miniaturas com status, remover item ou limpar tudo.
- **Formato de saída:** 9:16 (1080×1920), 4:5 (1080×1350), 1:1 (1080×1080) ou Original (a largura e a altura de cada imagem, até 4096 px no lado maior).
- **Enquadramento** em 9:16, 4:5 e 1:1: Preencher (corta o excesso), Fundo desfocado (imagem inteira + cópia desfocada no resto) ou Cor sólida (preto, cor dominante ou cor escolhida).
- **Limpar hash e metadados** (ligado de fábrica): cada imagem é redesenhada do zero; EXIF, IPTC, XMP, GPS, comentários e perfis antigos não passam, e o arquivo sai só com perfil sRGB. Uma troca invisível de pixels (8 blocos de 16 px, ±2 níveis) dá a cada arquivo um hash (MD5/SHA) novo, mesmo com as variações desligadas. Desligado, os metadados do original passam para a saída (com a orientação acertada) e nenhum pixel é trocado.
- **Variações sorteadas por imagem**, em seis níveis: Desligado, Leve, Moderado, Normal, Agressivo e Personalizado. Os ajustes:
  - micro-recorte e rotação (Moderado: 0,5–1,5% e ±0,8°; Agressivo: até 5% e ±2°) e micro-perspectiva, só com a chave **Zoom** ligada (desligada de fábrica);
  - brilho, contraste e saturação, e temperatura de cor;
  - micro-ruído e **riscos diagonais pixel a pixel** (uma linha escurece, a seguinte clareia, a outra mantém o tom original);
  - deslocamento de 1px ou 2px no canal R ou B e granulação de filme;
  - vinheta e Unsharp Mask leve ou suavização;
  - espelhar (desligado de fábrica; só para imagens sem texto).
- **Texturas, linhas e bordas** (opcional, desligado de fábrica; presets Sutil, Equilibrado, Intenso e Personalizado, cada efeito com slider de 0 a 100%): linhas diagonais sempre irregulares, em três estilos: **Tom** (mantém a cor, só muda o brilho do pixel, borda suave, ângulo de 30° a 75° e riscos irregulares), **Gravura** (faixa escura com realce claro, pixel exato a 45°, hard-light/overlay) ou **Listras suaves** (claras e escuras, neutras); direção \\, /, X ou aleatória, fase e desenho sorteados por imagem, serrilhado só nas bordas de alto contraste, aberração cromática RGB (1 a 6px) e ofuscação com bloom.
- **Versões por imagem (1 a 10):** cada versão sai com um sorteio diferente (`story_001_v2_a8f3k.jpg`).
- **Gravação:** JPEG pela libjpeg-turbo com qualidade 88–93, baseline ou progressivo e subamostragem 4:2:0 ou 4:4:4 sorteados; ou PNG. Nomes `story_001_a8f3k.jpg` (ou só sequenciais).
- **Antes / Depois** da imagem selecionada com as configurações atuais (é exatamente o arquivo que vai sair) e "Novo sorteio".
- **Inspecionar Antes / Depois:** janela grande com cortina arrastável ou lado a lado, zoom 100% / 200% / 400% com arrastar e "Re-randomizar Preview", para conferir o serrilhado, as linhas e o deslocamento RGB direto nas letras antes de processar o lote.
- **Fila** com 4 imagens por vez (2 no formato Original), barra "X de Y", status por arquivo e Cancelar. Salva numa pasta `stories_data_hora` (com `_4x5`, `_1x1` ou `_original` no fim, conforme o formato) dentro da pasta escolhida e oferece **Baixar Tudo (.ZIP)**.

### Editor de vídeo — sem IA

Aba própria no menu lateral (também no Início, na barra de menus e em ⇧⌘E; no Windows, na bandeja e em Ctrl+Shift+E). Roda **100% no computador**.

- Arraste até **50 vídeos** (MP4, MOV, M4V, WebM, MKV, AVI) ou uma pasta; miniaturas com duração, progresso e status.
- **Capa no primeiro frame:** até 10 imagens, com 1 quadro, 0,5 s, 1 s ou 2 s. Cada vídeo pode sair em uma versão por capa (`video_001_capa2.mp4`).
- **Textos na tela:** Título, Chamada e CTA, com seis fontes, cor, degradê, contorno, sombra, faixa, inclinação, altura, tempo de entrada e saída e entrada animada (Deslizar ou Salto).
- **Versões em lote:** capas × aberturas × ritmos × textos × trilhas, até 50 por vídeo, com o total antes de processar (`video_001_capa1_abertura2_titulo2.mp4`).
- **Sorteio de combinações:** quando há combinações demais, o app escolhe algumas para cada vídeo; a mesma seed repete o lote.
- **Vídeo no final:** vídeo ou imagem, com corte seco, dissolver ou pelo preto.
- **Formato:** 9:16, 4:5, 1:1, 16:9 ou original; Preencher, Fundo desfocado ou Cor sólida.
- **Acabamento com botões de intensidade:** Voz e som (menos chiado, voz mais clara, trilha mais baixa na fala), Visual de filme (cor, vinheta, textura e grão) e textura nas letras.
- **Corte, velocidade e duração máxima; brilho, contraste, saturação, tons médios, nitidez, zoom e espelhar; logo ou selo; trilha e volume nivelado.**
- **Limpar hash e metadados** (ligado de fábrica), ou **Só limpar**, que copia imagem e som sem recodificar.
- **Antes / Depois** com a área segura da Meta (14% em cima, 35% embaixo, 6% nos lados) e **Assistir prévia** dentro do app.
- **Presets:** todas as opções guardadas com um nome (por exemplo, um por cliente).
- **Saída:** MP4 com H.264 e AAC, pasta `videos_data_hora` e **Baixar Tudo (.ZIP)**.
- **Relatório do lote:** o que cada versão usou, SHA-256 e MD5 antes e depois e metadados conferidos pelo `ffprobe` (também em `relatorio.csv`).

A limpeza tira os dados do arquivo; não muda o que aparece no vídeo nem as regras da Meta.

## Instalar

### Mac

1. Clique em **Baixar para Mac** acima (ou baixe o `.dmg` de qualquer versão em [Releases](../../releases)).
2. Arraste o **IMP Criativos** para **Aplicativos**.
3. Na primeira vez: **clique direito no app → Abrir → Abrir**.
   (Ou Ajustes do Sistema → Privacidade e Segurança → "Abrir Mesmo Assim".)
4. Em **Configurações → IA e chaves**, cole sua chave do Gemini e/ou da OpenAI.

Requisitos: macOS 14 (Sonoma) ou superior, Mac com Apple Silicon (M1 em diante).

### Windows

1. Clique em **Baixar para Windows** acima (ou baixe o `IMP-Criativos-Setup-<versão>-windows-x64.exe` de qualquer versão em [Releases](../../releases)).
2. Abra o instalador. Ele instala só para o seu usuário, sem pedir administrador.
3. Se aparecer **"O Windows protegeu o computador"**, clique em **Mais informações → Executar assim mesmo** (o app não é assinado).
4. Em **Configurações → IA e chaves**, cole sua chave do Gemini e/ou da OpenAI.

Requisitos: Windows 10 (versão 2004 ou mais nova) ou Windows 11, 64 bits.

O tutorial também está dentro do app, em **Configurações → Como usar**.

Guia completo (inclui HEIC e a leitura de texto local no Windows): [docs/INSTALACAO.md](docs/INSTALACAO.md)

## Atualizar

Dentro do app, nas duas versões: **Configurações → Atualizações → Buscar atualização → Instalar e reiniciar**.
O app baixa a versão nova daqui do GitHub, confere a integridade (SHA-256) e se substitui. No Windows, o instalador
roda em silêncio, fecha o app, atualiza e abre de novo; os lotes, prompts e chaves continuam.

## Privacidade

- **Chaves de API**: arquivo `chaves.json` do app, legível só pela sua conta (no Mac, permissão só do usuário; no Windows, cifrado pelo DPAPI em `%LOCALAPPDATA%\IMP Criativos\chaves.json`). Nunca saem do computador (exceto para o próprio Google/OpenAI).
- **Prompts de variação, lotes e imagens**: no Mac, `~/Library/Application Support/IMP Criativos/`; no Windows, `%LOCALAPPDATA%\IMP Criativos\`; e as pastas que você escolher. Desinstalar no Windows não apaga essa pasta.
- **Este repositório** contém só código e prompts genéricos. Nenhum dado de cliente.

## Para desenvolvedores

Arquitetura: [docs/ARQUITETURA.md](docs/ARQUITETURA.md) · Histórico: [CHANGELOG.md](CHANGELOG.md)

```bash
brew install xcodegen cmake
scripts/build_libjpeg_turbo.sh   # libjpeg-turbo estática para o Camuflador (só na primeira vez)
scripts/build_ffmpeg.sh          # ffmpeg e ffprobe do Editor de vídeo (só na primeira vez; precisa do pkg-config)
xcodegen generate
open IMPCriativos.xcodeproj
```

Windows (.NET 10 SDK, PowerShell 7 e CMake; ou abra a solução no Visual Studio):

```powershell
pwsh scripts/build_libjpeg_turbo_windows.ps1   # turbojpeg.dll (mesma versão do Mac), só na primeira vez
scripts/build_ffmpeg.sh win-x64   # ffmpeg.exe e ffprobe.exe, no Linux ou WSL com mingw-w64, nasm e pkg-config
dotnet test windows/tests/IMPCriativos.Tests    # também roda no Linux
pwsh windows/build/publish.ps1                  # app self-contained + instalador (Inno Setup 6)
pwsh windows/build/smoke.ps1                    # teste de fumaça: abre cada tela e salva capturas
```

Toda mudança de função, prompt, texto ou tela vale para as duas versões no mesmo PR ([CLAUDE.md](CLAUDE.md), [docs/WINDOWS-PLANO.md](docs/WINDOWS-PLANO.md)).

Publicar versão: escreva a seção no `CHANGELOG.md`, troque o número no arquivo `VERSION` (ex.: `1.0.0-beta.2`) e envie para a `main`. O GitHub Actions compila as duas versões, cria a tag e publica a Release (Mac: `.dmg`, `.zip`, `.zip.sha256`; Windows: `.exe`, `.exe.sha256`).

### Créditos

O Camuflador usa a [libjpeg-turbo](https://libjpeg-turbo.org) (licenças BSD e IJG). *This software is based in part on the work of the Independent JPEG Group.*

O Editor de vídeo usa o [FFmpeg](https://ffmpeg.org) com a [x264](https://www.videolan.org/developers/x264.html), como programas separados e sob a licença GPL. Versões, fontes e receita em [docs/TERCEIROS.md](docs/TERCEIROS.md).

© 2026 Impera Services
