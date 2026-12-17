import Foundation
import SwiftData
import Testing
@testable import NeverMiss

@MainActor
struct CalendarStoreTests {
    private let support = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private var legacyURL: URL { support.appending(path: "default.store") }

    private func legacyContainer(for schema: Schema) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let configuration = ModelConfiguration(schema: schema, url: legacyURL, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    @Test func copiesCompatibleLegacyCacheOnlyOnce() throws {
        defer { try? FileManager.default.removeItem(at: support) }
        let legacy = try legacyContainer(for: Schema([CalendarEvent.self, SyncMetadata.self]))
        let metadata = SyncMetadata(calendarId: "work", calendarSource: .google)
        metadata.syncToken = "original"
        legacy.mainContext.insert(metadata)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        legacy.mainContext.insert(CalendarEvent(
            id: "g_meeting", title: "Planning", startDate: start, endDate: start.addingTimeInterval(3600),
            calendarId: "work", calendarName: "Work", calendarSource: .google
        ))
        try legacy.mainContext.save()

        let container = try CalendarStore.makeContainer(in: support)
        let expectedURL = support.appending(path: "codes.maker.NeverMiss/Calendar.store")
        #expect(FileManager.default.fileExists(atPath: expectedURL.path))
        let events = try container.mainContext.fetch(FetchDescriptor<CalendarEvent>())
        #expect(events.map(\.id) == ["g_meeting"])
        #expect(events.first?.title == "Planning")
        #expect(events.first?.startDate == start)
        let tokens = FetchDescriptor<SyncMetadata>()
        let imported = try #require(container.mainContext.fetch(tokens).first)
        #expect(imported.syncToken == "original")
        imported.syncToken = "updated"
        try container.mainContext.save()

        let reopened = try CalendarStore.makeContainer(in: support)
        #expect(try reopened.mainContext.fetch(tokens).first?.syncToken == "updated")
        let reader = ModelContext(legacy)
        #expect(try reader.fetch(tokens).first?.syncToken == "original")
    }

    @Test func leavesIncompatibleLegacyStoreUntouched() throws {
        defer { try? FileManager.default.removeItem(at: support) }
        // A partial match would be eligible for lightweight migration if opened for writing.
        let legacy = try legacyContainer(for: Schema([SyncMetadata.self]))
        legacy.mainContext.insert(SyncMetadata(calendarId: "unrelated", calendarSource: .google))
        try legacy.mainContext.save()
        let original = try Data(contentsOf: legacyURL)

        let container = try CalendarStore.makeContainer(in: support)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<SyncMetadata>()) == 0)
        #expect(try Data(contentsOf: legacyURL) == original)
        let reader = ModelContext(legacy)
        let preserved = try reader.fetch(FetchDescriptor<SyncMetadata>())
        #expect(preserved.map(\.calendarId) == ["unrelated"])
    }

    @Test func dedicatedContextCommitsOrRollsBackEachWrite() throws {
        defer { try? FileManager.default.removeItem(at: support) }
        let container = try CalendarStore.makeContainer(in: support)
        let store = CalendarStore(container: container)
        #expect(store.context !== container.mainContext)
        #expect(!store.context.autosaveEnabled)

        let metadata = SyncMetadata(calendarId: "work", calendarSource: .google)
        metadata.syncToken = "saved"
        try store.write { $0.insert(metadata) }
        #expect(!store.context.hasChanges)
        let tokens = FetchDescriptor<SyncMetadata>()
        #expect(try container.mainContext.fetch(tokens).first?.syncToken == "saved")

        enum WriteError: Error { case aborted }
        #expect(throws: WriteError.aborted) {
            try store.write { context in
                metadata.syncToken = "unsaved"
                context.insert(SyncMetadata(calendarId: "partial", calendarSource: .google))
                throw WriteError.aborted
            }
        }
        #expect(!store.context.hasChanges)
        #expect(try store.context.fetch(tokens).map(\.syncToken) == ["saved"])
    }
}
