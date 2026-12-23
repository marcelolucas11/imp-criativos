import SwiftUI
import AVKit

/// 1.0.0-beta.32: monta uma versão leve do vídeo selecionado e toca, com capa, final e som.
struct VideoPreviewSheet: View {
    @ObservedObject private var batch = VideoBatch.shared
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Prévia do vídeo").font(.headline)
                Spacer()
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            Divider()
            ZStack {
                Color.black
                if let player {
                    PlayerView(player: player)
                } else if let error = batch.clipError {
                    ErrorLabel(text: error).padding(24)
                } else {
                    VStack(spacing: 14) {
                        Text("Montando a prévia… \(Int(batch.clipProgress * 100))%").monospacedDigit()
                        ProgressView(value: batch.clipProgress).frame(width: 260)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            Text("Versão leve, em metade do tamanho. O arquivo final sai com a qualidade escolhida em Saída.")
                .font(.caption).foregroundStyle(.secondary)
                .padding(12)
        }
        .frame(width: 640, height: 780)
        .background(Brand.background)
        .onAppear { batch.makeClip() }
        .onChange(of: batch.clipURL) { _, url in
            guard let url else { return }
            let p = AVPlayer(url: url)
            player = p
            p.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
            batch.dropClip()
        }
    }
}

/// O player do macOS, com os controles de sempre.
private struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.player = player
        v.controlsStyle = .inline
        v.videoGravity = .resizeAspect
        return v
    }

    func updateNSView(_ v: AVPlayerView, context: Context) {
        if v.player !== player { v.player = player }
    }
}
