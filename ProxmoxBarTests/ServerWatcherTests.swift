import Testing

@testable import ProxmoxBar

@MainActor
private final class RecordingNotifier: StatusChangeNotifier {
    var isEnabled = true
    private(set) var posted: [StatusEvent] = []

    func post(_ event: StatusEvent) {
        posted.append(event)
    }
}

@Suite("Server watcher")
@MainActor
struct ServerWatcherTests {
    private let api = StubProxmoxAPI()
    private let notifier = RecordingNotifier()

    private func readTwice(
        beforeSecondRead: (ServerWatcher, ServerConfiguration) -> Void = { _, _ in }
    ) async throws {
        let store = try makeServerStore(hosts: ["alpha"])
        let server = try #require(store.servers.first)
        let watcher = ServerWatcher(store: store, api: api, notifier: notifier)

        api.returns(try .guest("running"))
        await watcher.refresh(server)
        #expect(notifier.posted.isEmpty)

        beforeSecondRead(watcher, server)
        api.returns(try .guest("stopped"))
        await watcher.refresh(server)
    }

    @Test("The first read is a silent baseline, the next change speaks")
    func announcesChanges() async throws {
        try await readTwice()
        #expect(notifier.posted.count == 1)
        #expect(notifier.posted.first?.body.contains("stopped") == true)
    }

    @Test("A guest the user just acted on stays quiet")
    func staysQuietAboutUserActions() async throws {
        try await readTwice { watcher, server in
            watcher.recordUserAction(server: server.id, guestID: "qemu/100")
        }
        #expect(notifier.posted.isEmpty)
    }

    @Test("Nothing is announced while notifications are switched off")
    func staysSilentWhenDisabled() async throws {
        notifier.isEnabled = false
        try await readTwice()
        #expect(notifier.posted.isEmpty)
    }
}
