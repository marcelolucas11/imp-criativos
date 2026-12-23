# Programas e bibliotecas de terceiros

| Parte | Versão | Licença | Como entra no app |
|---|---|---|---|
| [FFmpeg](https://ffmpeg.org) (`ffmpeg`, `ffprobe`) | 8.1.2 | GPL v2 ou mais nova (por causa da x264) | programas separados, chamados por linha de comando pelo Editor de vídeo |
| [x264](https://code.videolan.org/videolan/x264) | commit `baee400f` | GPL v2 ou mais nova | dentro do `ffmpeg` |
| [libjpeg-turbo](https://libjpeg-turbo.org) | 3.2.1 | BSD e IJG | ligada ao app (Mac) ou como `turbojpeg.dll` (Windows) |
| [SkiaSharp](https://github.com/mono/SkiaSharp) | 3.119.0 | MIT | só no Windows |
| Fontes Anton, Bebas Neue, Poppins Bold, Lilita One, Caveat Brush e Pacifico | [Google Fonts](https://github.com/google/fonts), dezembro de 2026 | SIL OFL 1.1 | textos do Editor de vídeo |

## FFmpeg e x264

- **Código-fonte:** `https://ffmpeg.org/releases/ffmpeg-8.1.2.tar.gz` e `https://code.videolan.org/videolan/x264/-/archive/baee400fa9ced6f5481a728138fed6e867b0ff7f/x264-baee400fa9ced6f5481a728138fed6e867b0ff7f.tar.gz`, sem alterações. O SHA-256 de cada um é conferido na compilação.
- **Receita:** `scripts/build_ffmpeg.sh`, com todas as opções usadas.
- **Onde fica a licença no app:** `FFMPEG-LICENCA.txt`, em `Contents/Resources` no Mac e ao lado do `.exe` no Windows.
- **O que isso exige:** quem distribuir o app precisa manter a licença junto e o código-fonte destas versões disponível, com a receita. Se o repositório ficar privado, publique este arquivo e o script em outro lugar público (por exemplo, na página de download). O código do IMP Criativos não muda de licença por chamar esses programas.

## Fontes

As seis fontes ficam em `Resources/Fonts`, sem alterações. A licença, com os direitos de cada uma, é o `FONTES-LICENCA.txt`: vai em `Contents/Resources` no Mac e ao lado do `.exe` no Windows.
