import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum AppSection: String, CaseIterable, Identifiable {
    case priceEvolution = "Evolução de Preços"
    case shrinkflation = "Shrinkflation"
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .priceEvolution: return "chart.line.uptrend.xyaxis"
        case .shrinkflation: return "shippingbox.and.arrow.backward"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var db: DatabaseManager
    @State private var selection: AppSection? = .priceEvolution
    @State private var importProgress: String = ""
    @State private var showImportSheet = false
    @State private var showErrorAlert = false

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.icon).tag(section)
            }
            .navigationTitle("Supermercado Litoral")
            .listStyle(.sidebar)

            Divider()
            VStack(alignment: .leading, spacing: 6) {
                if !db.meta.source.isEmpty {
                    Text(db.meta.source)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(db.meta.nPriceProducts) produtos · \(db.meta.nShrinkProducts) com redução de volume")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Button {
                    presentFolderPicker()
                } label: {
                    Label("Reimportar pasta de NF-e…", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.link)
                .font(.caption)
                .disabled(db.isImporting)
            }
            .padding(12)
        } detail: {
            switch selection {
            case .priceEvolution:
                PriceEvolutionView()
            case .shrinkflation:
                ShrinkflationView()
            case .none:
                Text("Selecione uma seção")
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showImportSheet) {
            VStack(spacing: 16) {
                ProgressView()
                Text(importProgress)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            .padding(32)
            .frame(width: 420)
        }
        .onChange(of: db.lastError) { _, newValue in
            showErrorAlert = newValue != nil
        }
        .alert("Erro", isPresented: $showErrorAlert, actions: {
            Button("OK") { db.lastError = nil }
        }, message: {
            Text(db.lastError ?? "")
        })
    }

    private func presentFolderPicker() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Selecionar pasta com XML de NF-e"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        showImportSheet = true
        importProgress = "Iniciando…"
        db.isImporting = true
        // Parse off-main; DatabaseManager serializes all sqlite access on its own queue.
        // Do not call fetch* until this completes.
        DispatchQueue.global(qos: .userInitiated).async {
            db.reimport(from: url) { message in
                DispatchQueue.main.async { importProgress = message }
            }
            DispatchQueue.main.async {
                db.isImporting = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    showImportSheet = false
                }
            }
        }
    }
}
