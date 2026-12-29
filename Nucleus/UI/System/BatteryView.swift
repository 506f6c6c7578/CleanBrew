import NucleusCore
import SwiftUI

struct BatteryView: View {
    @Environment(AppState.self) private var state
    @State private var status: BatteryStatus?
    @State private var samples: [BatterySample] = []
    @State private var blockers: [SleepBlocker] = []
    @State private var isLoading = true

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(explanation: "État de la batterie et programmes qui empêchent votre Mac ou son écran de se mettre en veille.") {
                Button("Actualiser", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(isLoading)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if let status {
                        BatteryTiles(status: status)
                        HealthHistory(samples: samples)
                    } else if !isLoading {
                        Label("Ce Mac n'a pas de batterie.", systemImage: "powerplug").foregroundStyle(.secondary)
                    }
                    SleepBlockers(blockers: blockers)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        await state.recordBattery()
        (status, blockers) = await Self.read()
        samples = await state.batteryHistory.samples()
    }

    private nonisolated static func read() async -> (BatteryStatus?, [SleepBlocker]) {
        (.current(), SleepInspector().blockers())
    }
}

private struct BatteryTiles: View {
    private static let healthyCapacity = 0.8

    let status: BatteryStatus

    var body: some View {
        TileGrid {
            StatTile(title: "Charge", value: status.chargeLabel, detail: chargeDetail, symbol: status.isCharging ? "bolt.fill" : "battery.75percent")
            StatTile(title: "Capacité restante", value: status.healthLabel, detail: status.capacityLabel, symbol: "heart", color: healthColor)
            StatTile(title: "Cycles", value: status.cycleCount.formatted(), detail: cyclesDetail, symbol: "arrow.triangle.2.circlepath")
            StatTile(title: "Puissance", value: status.powerLabel, detail: powerDetail, symbol: "powerplug")
            if let temperature = status.temperatureLabel {
                StatTile(title: "Température", value: temperature, symbol: "thermometer.medium")
            }
        }
    }

    private var healthColor: Color { status.health >= Self.healthyCapacity ? .safe : .caution }

    private var chargeDetail: String {
        if status.isCharging { return String(localized: "En charge") }
        return status.isPluggedIn ? String(localized: "Branchée, sans charger") : String(localized: "Sur batterie")
    }

    private var cyclesDetail: String? {
        status.ratedCycleCount.map { String(localized: "Prévue pour \($0.formatted()) cycles") }
    }

    private var powerDetail: String? {
        status.adapterPower.map { String(localized: "Adaptateur de \($0.formatted()) W") }
    }
}

private struct HealthHistory: View {
    let samples: [BatterySample]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Évolution de la capacité").font(.headline)
            if samples.count > 1 {
                HistoryChart(
                    points: samples.map { HistoryChart.Point(date: $0.date, value: $0.health) },
                    domain: lowerBound ... 1,
                    label: "Capacité restante",
                    axisFormat: { $0.formatted(.percent.precision(.fractionLength(0))) },
                    valueFormat: { $0.formatted(.percent.precision(.fractionLength(1))) }
                )
            } else {
                Text("Nucleus note la capacité une fois par jour, quand il est ouvert. La courbe apparaîtra dès le deuxième relevé.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var lowerBound: Double {
        let minimum = samples.map(\.health).min() ?? 0
        return max(0, (minimum * 10 - 0.5).rounded(.down) / 10)
    }
}

private struct SleepBlockers: View {
    @State private var showsMacOS = false
    let blockers: [SleepBlocker]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Mise en veille").font(.headline)
                Spacer()
                Toggle("Afficher macOS", isOn: $showsMacOS).toggleStyle(.switch).controlSize(.small).tint(.brand)
            }
            if visible.isEmpty {
                Label("Aucune application n'empêche la mise en veille.", systemImage: "checkmark.circle.fill").foregroundStyle(.safe)
            } else {
                VStack(spacing: 0) {
                    ForEach(visible) { blocker in
                        if blocker.id != visible.first?.id { Divider() }
                        row(for: blocker)
                    }
                }
                .card()
            }
        }
    }

    private var visible: [SleepBlocker] { blockers.filter { showsMacOS || !$0.isFromMacOS } }

    private func row(for blocker: SleepBlocker) -> some View {
        HStack(spacing: 10) {
            ProcessIcon(application: blocker.process.application)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(blocker.process.ownerName).fontWeight(.medium)
                    Badge(text: blocker.effect.label, color: blocker.isFromMacOS ? .secondary : .caution)
                }
                Text(blocker.reasons.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).help(blocker.reasons.joined(separator: "\n"))
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let since = blocker.since {
                Text("depuis \(since.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
