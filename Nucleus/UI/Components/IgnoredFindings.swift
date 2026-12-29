import NucleusCore
import SwiftUI

struct IgnoreButton: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let finding: ReviewFinding

    var body: some View {
        Button("Ignorer : \(finding.title)", systemImage: "eye.slash") {
            withAnimation(reducesMotion ? nil : .snappy) { settings.ignore(finding) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help("Ignorer ce constat. Il reviendra s'il s'aggrave ou concerne un nouvel élément.")
    }
}

struct IgnoredCount: View {
    let count: Int

    var body: some View {
        if count > 0 { Label("\(count) points ignorés", systemImage: "eye.slash").font(.callout).foregroundStyle(.secondary) }
    }
}

struct IgnoredFindings: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isExpanded = false
    let findings: [ReviewFinding]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(reducesMotion ? nil : .snappy) { isExpanded.toggle() } } label: {
                HStack(spacing: 8) {
                    DisclosureChevron(isExpanded: isExpanded)
                    Text("Points ignorés").font(.headline)
                    Badge(verbatim: findings.count.formatted(), color: .secondary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? Text("Déplié") : Text("Replié"))
            if isExpanded {
                VStack(spacing: 0) {
                    ForEach(findings) { finding in
                        if finding.id != findings.first?.id { Divider() }
                        CardRow(symbol: finding.subject.symbol, color: .secondary, title: finding.title, detail: finding.detail) {
                            Button("Ne plus ignorer") {
                                withAnimation(reducesMotion ? nil : .snappy) { settings.stopIgnoring(finding.subject) }
                            }
                            .controlSize(.small)
                            .accessibilityLabel("Ne plus ignorer : \(finding.title)")
                        }
                    }
                }
                .card()
            }
        }
    }
}
