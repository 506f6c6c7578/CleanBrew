import AppKit
import NucleusCore
import Observation
import SwiftUI

@MainActor
@Observable
final class DiskMapModel {
    private(set) var trail: [DiskNode] = []
    private(set) var scan: DiskScan?
    private(set) var progress: WorkProgress?
    @ObservationIgnored private var task: Task<Void, Never>?

    var current: DiskNode? { trail.last }
    var isScanning: Bool { progress != nil }

    func scan(_ folder: URL, _ state: AppState) {
        measure(state) { progress in try await DiskScanner().scan(folder, progress: progress) }
    }

    func measureLockedFolders(_ state: AppState) {
        guard let scan else { return }
        measure(state, keepsTrail: true) { _ in try await DiskScanner().measureLockedFolders(of: scan) }
    }

    private func measure(_ state: AppState, keepsTrail: Bool = false, _ operation: @escaping @Sendable (WorkProgress) async throws -> DiskScan) {
        cancel()
        let progress = WorkProgress()
        self.progress = progress
        let work = BackgroundWork(page: .section(.diskMap), progress: progress)
        state.begin(work)
        task = Task {
            do {
                let scan = try await operation(progress)
                state.end(work, with: Task.isCancelled ? nil : work.scanResult())
                guard !Task.isCancelled else { return }
                self.scan = scan
                trail = trail(in: scan.root, following: keepsTrail ? trail : [])
                self.progress = nil
            } catch {
                state.end(work)
                guard !Task.isCancelled else { return }
                self.progress = nil
                state.report(error, title: "Analyse impossible")
            }
        }
    }

    private func trail(in root: DiskNode, following previous: [DiskNode]) -> [DiskNode] {
        previous.dropFirst().reduce(into: [root]) { trail, node in
            if let child = trail.last?.children.first(where: { $0.id == node.id }) { trail.append(child) }
        }
    }

    func cancel() {
        task?.cancel()
        progress = nil
    }

    func open(_ node: DiskNode) {
        if !node.children.isEmpty { trail.append(node) }
    }

    func goBack(to node: DiskNode) {
        if let index = trail.firstIndex(where: { $0.id == node.id }) { trail.removeSubrange((index + 1)...) }
    }

    func close() {
        cancel()
        trail = []
        scan = nil
    }
}

struct DiskMapView: View {
    @Environment(AppState.self) private var state
    @Environment(DiskMapModel.self) private var model
    @State private var isChoosingFolder = false

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "Chaque rectangle occupe une surface proportionnelle à sa taille. Cliquez sur un dossier pour y entrer. Rien n'est modifié.") {
                if model.isScanning {
                    Button("Interrompre", action: model.cancel)
                } else {
                    Menu("Analyser") { choices }.fixedSize()
                }
            }
            if let scan = model.scan, !model.isScanning { notice(for: scan) }
            content
        }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { model.scan(url, state) }
        }
        .onDisappear { if !model.isScanning { model.close() } }
    }

    @ViewBuilder
    private var choices: some View {
        Button("Dossier personnel") { model.scan(FileSystemLayout.system.home, state) }
        Button("Tout le disque") { model.scan(FileSystemLayout.system.root, state) }
        Button("Choisir un dossier...") { isChoosingFolder = true }
    }

    @ViewBuilder
    private func notice(for scan: DiskScan) -> some View {
        if scan.protectedCount > 0, !state.hasFullDiskAccess {
            SectionHeader(explanation: "\(scan.protectedCount) dossiers n'ont pas pu être lus.") {
                Button("Autoriser...") { state.isShowingAccessGuide = true }
            }
        }
        if scan.lockedCount > 0 {
            SectionHeader(explanation: "\(scan.lockedCount) dossiers sont réservés à l'administrateur. Leur taille n'est pas encore comptée.") {
                Button("Mesurer avec le mot de passe...") { model.measureLockedFolders(state) }
            }
        } else if scan.protectedCount > 0, state.hasFullDiskAccess {
            SectionHeader(explanation: "\(scan.protectedCount) dossiers sont réservés à macOS. Même un administrateur ne peut pas les lire.") { EmptyView() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let progress = model.progress {
            VStack(spacing: 14) {
                Text("Mesure des dossiers...").font(.headline)
                WorkProgressView(progress: progress).frame(width: 340)
                Text("Vous pouvez interrompre la mesure à tout moment.").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let current = model.current {
            VStack(spacing: 0) {
                DiskTrail(model: model)
                HStack(spacing: 0) {
                    Treemap(node: current, open: model.open).padding(12)
                    Divider()
                    DiskNodeList(node: current, open: model.open).frame(width: 270)
                }
            }
        } else {
            ContentUnavailableView {
                Label("Que voulez-vous analyser ?", systemImage: AppSection.diskMap.symbol)
            } description: {
                Text("La mesure dure de quelques secondes à une minute selon le nombre de fichiers.")
            } actions: {
                HStack { choices }.fixedSize()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct DiskTrail: View {
    let model: DiskMapModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.trail) { node in
                if node.id != model.trail.first?.id {
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                Button(node.displayName) { model.goBack(to: node) }
                    .buttonStyle(.plain)
                    .foregroundStyle(node.id == model.current?.id ? .primary : .secondary)
            }
            Spacer(minLength: 8)
            SizeText(size: model.current?.size)
        }
        .font(.callout)
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        Divider()
    }
}

private struct Treemap: View {
    let node: DiskNode
    let open: (DiskNode) -> Void

    var body: some View {
        GeometryReader { geometry in
            let children = node.children.filter(\.isMeasured)
            let rectangles = TreemapLayout.rectangles(for: children.map { Double($0.size) }, in: CGRect(origin: .zero, size: geometry.size))
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(children, rectangles)), id: \.0.id) { child, rectangle in
                    TreemapCell(node: child, total: node.size, size: rectangle.size, open: open)
                        .offset(x: rectangle.minX, y: rectangle.minY)
                }
            }
        }
    }
}

private struct TreemapCell: View {
    private static let gap: CGFloat = 2
    private static let labelSize = CGSize(width: 64, height: 34)

    @State private var isHovered = false
    let node: DiskNode
    let total: Int64
    let size: CGSize
    let open: (DiskNode) -> Void

    var body: some View {
        Button { open(node) } label: {
            RoundedRectangle(cornerRadius: min(4, size.width / 4, size.height / 4))
                .fill(node.fill(isHovered: isHovered))
                .overlay(alignment: .topLeading) { if showsLabel { label } }
        }
        .buttonStyle(.plain)
        .frame(width: max(0, size.width - Self.gap), height: max(0, size.height - Self.gap))
        .onHover { isHovered = $0 }
        .help([node.displayName, node.size.formatted(.byteCount(style: .file)), share].joined(separator: "\n"))
        .accessibilityLabel("\(node.displayName), \(node.size.formatted(.byteCount(style: .file)))")
        .contextMenu { DiskNodeMenu(node: node) }
    }

    private var showsLabel: Bool { size.width >= Self.labelSize.width && size.height >= Self.labelSize.height }

    private var share: String { (Double(node.size) / Double(max(1, total))).formatted(.percent.precision(.fractionLength(1))) }

    private var label: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(node.displayName).font(.caption.weight(.medium))
            Text(node.size.formatted(.byteCount(style: .file))).font(.caption2).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .padding(6)
    }
}

private struct DiskNodeList: View {
    let node: DiskNode
    let open: (DiskNode) -> Void

    var body: some View {
        List(node.children) { child in
            Button { open(child) } label: {
                HStack(spacing: 8) {
                    Image(systemName: child.symbol).foregroundStyle(.brandSoft).frame(width: 18).accessibilityHidden(true)
                    Text(child.displayName).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 6)
                    SizeText(size: child.isMeasured ? child.size : nil).font(.callout)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(child.displayName)
            .contextMenu { DiskNodeMenu(node: child) }
        }
        .listStyle(.inset)
    }
}

private struct DiskNodeMenu: View {
    let node: DiskNode

    var body: some View {
        if case .remainder = node.kind {
            EmptyView()
        } else {
            FinderButton(url: node.url)
        }
    }
}

private extension DiskNode {
    var symbol: String {
        switch kind {
        case .folder: "folder"
        case .file: "doc"
        case .locked: "lock"
        case .remainder: "ellipsis"
        }
    }

    func fill(isHovered: Bool) -> Color {
        let opacity = switch kind {
        case .folder: 0.34
        case .file: 0.18
        case .locked, .remainder: 0.08
        }
        return .brandSoft.opacity(isHovered ? opacity + 0.14 : opacity)
    }
}
