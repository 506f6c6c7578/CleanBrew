import NucleusCore
import SwiftUI

struct DiagnosticReportSheet: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var text: String?
    @State private var isExporting = false
    let review: Review

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Diagnostic à partager").font(.headline)
                Text("Voici le contenu exact du fichier. Il ne contient aucun nom d'application, de fichier, de disque ou de certificat, et rien n'est envoyé.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            Divider()
            ScrollView {
                Text(text ?? "")
                    .font(.technical)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .loading(text == nil ? Activity(title: "Préparation du diagnostic...") : nil)
            Divider()
            HStack(spacing: 10) {
                CopyButton(title: "Copier le contenu", text: text ?? "").disabled(text == nil)
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Exporter...") { isExporting = true }.prominent().keyboardShortcut(.defaultAction).disabled(text == nil)
            }
            .padding(16)
        }
        .frame(width: 620, height: 560)
        .task { text = await makeText() }
        .fileExporter(
            isPresented: $isExporting,
            document: text.map { ExportedDocument(data: Data($0.utf8)) },
            contentType: .plainText,
            defaultFilename: "Nucleus-Diagnostic"
        ) { result in
            if case let .failure(error) = result { state.report(error, title: "Export impossible") }
        }
    }

    private func makeText() async -> String {
        DiagnosticReport(
            version: UpdateController.currentVersion,
            hasFullDiskAccess: state.hasFullDiskAccess,
            review: review,
            records: await state.log.records()
        ).text
    }
}
