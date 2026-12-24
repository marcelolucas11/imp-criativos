import SwiftUI

/// 1.0.0-beta.33: conferência do último lote — o que cada versão usou, hash antes e depois e metadados.
struct VideoReportSheet: View {
    @ObservedObject private var batch = VideoBatch.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Relatório do lote").font(.headline)
                Spacer()
                if let folder = batch.lastRunFolder {
                    Button("Abrir a planilha") { AppInfo.open(folder.appendingPathComponent(VideoReport.fileName)) }
                }
                Button("Fechar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text(VideoReport.summary(batch.report)).font(.callout)
                    ForEach(batch.report) { row in line(row) }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Text(VideoLabels.reportHint)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
        }
        .frame(width: 720, height: 620)
        .background(Brand.background)
    }

    private func line(_ row: VideoReportRow) -> some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: row.fine ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(row.fine ? Brand.success : Brand.warning)
                    Text(row.output).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text("de \(row.source)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                if !row.choices.isEmpty {
                    Text(row.choices).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                pair("SHA-256", row.before.sha256, row.after.sha256)
                pair("MD5", row.before.md5, row.after.md5)
                Text("Metadados: \(row.metadata)").font(.caption).foregroundStyle(row.fine ? Color.secondary : Brand.warning).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func pair(_ name: String, _ before: String, _ after: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(name) antes:  \(before)")
            Text("\(name) depois: \(after)")
        }
        .font(.system(size: 10.5, design: .monospaced))
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
        .lineLimit(1)
        .truncationMode(.middle)
    }
}
