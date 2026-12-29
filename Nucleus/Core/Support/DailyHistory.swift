import Foundation

package protocol DailySample: Codable, Sendable {
    var date: Date { get }
}

package actor DailyHistory<Sample: DailySample> {
    private let fileURL: URL
    private var store: EntryStore<Sample>

    init(fileURL: URL, maximumSamples: Int) {
        self.fileURL = fileURL
        store = EntryStore(fileURL: fileURL, maximumEntries: maximumSamples)
    }

    package func samples() -> [Sample] {
        store.entries().reversed()
    }

    package func removeAll() throws {
        if FileInspector.exists(fileURL.path) { try FileManager.default.removeItem(at: fileURL) }
    }

    func record(_ sample: Sample, calendar: Calendar) throws {
        if let latest = store.entries().first, calendar.isDate(latest.date, inSameDayAs: sample.date) { return }
        try store.insert(sample)
    }
}
