import Foundation
import Testing

@testable import ProxmoxBar

@MainActor
private final class SilentNotifier: StatusChangeNotifier {
    let isEnabled = false
    func post(_ event: StatusEvent) {}
}

@Suite("Dashboard")
@MainActor
struct DashboardModelTests {
    private let api = StubProxmoxAPI()

    private func makeModel(_ store: ServerStore) -> DashboardModel {
        let watcher = ServerWatcher(store: store, api: api, notifier: SilentNotifier())
        return DashboardModel(store: store, api: api, watcher: watcher)
    }

    private func displayedGuest(
        _ model: DashboardModel
    ) async throws -> (ProxmoxGuest, DashboardModel.Source) {
        await model.loadSelection()
        let snapshot = try #require(model.visibleSnapshot)
        return (try #require(snapshot.state.guests.first), snapshot.source)
    }

    @Test("An action goes to the server on screen, not to the first one")
    func actionTargetsDisplayedServer() async throws {
        let store = try makeServerStore(hosts: ["alpha", "beta"])
        let model = makeModel(store)
        api.returns(try .guest("running"))
        model.select(store.servers[1].id)
        let (guest, source) = try await displayedGuest(model)

        await model.perform(.reboot, on: guest, from: source)

        #expect(api.performed.map(\.host) == ["beta"])
    }

    @Test("An action aimed at a server no longer on screen is dropped")
    func ignoresStaleSource() async throws {
        let store = try makeServerStore(hosts: ["alpha", "beta"])
        let model = makeModel(store)
        api.returns(try .guest("running"))
        let (guest, source) = try await displayedGuest(model)
        model.select(store.servers[1].id)
        await model.loadSelection()

        await model.perform(.stop, on: guest, from: source)

        #expect(api.performed.isEmpty)
    }

    @Test("Switching servers while an action is being checked sends nothing")
    func switchingDuringCheckSendsNothing() async throws {
        let store = try makeServerStore(hosts: ["alpha", "beta"])
        let model = makeModel(store)
        api.returns(try .guest("running"))
        let (guest, source) = try await displayedGuest(model)
        api.delaysAnswers(by: .milliseconds(200))
        let calls = api.clusterCalls

        let action = Task { await model.perform(.stop, on: guest, from: source) }
        while api.clusterCalls == calls { await Task.yield() }
        model.select(store.servers[1].id)
        await action.value

        #expect(api.performed.isEmpty)
    }

    @Test("A guest that migrated is reached on its new node")
    func followsMigratedGuest() async throws {
        let model = makeModel(try makeServerStore(hosts: ["alpha"]))
        api.returns(try .guest("running", node: "old"))
        let (guest, source) = try await displayedGuest(model)
        api.returns(try .guest("running", node: "new"))

        await model.perform(.reboot, on: guest, from: source)

        #expect(api.performed.map(\.node) == ["new"])
    }

    @Test("A guest that is gone or already stopped is left alone, with an explanation")
    func refusesOutdatedAction() async throws {
        let model = makeModel(try makeServerStore(hosts: ["alpha"]))
        for current in [ClusterState(resources: []), try .guest("stopped")] {
            api.returns(try .guest("running"))
            await model.refresh()
            let (guest, source) = try await displayedGuest(model)
            api.returns(current)

            await model.perform(.stop, on: guest, from: source)

            #expect(model.actionNotices[guest.id] != nil)
        }
        #expect(api.performed.isEmpty)
    }

    @Test("A shutdown is finished only once the cluster reports the guest stopped")
    func waitsForConfirmedState() async throws {
        let model = makeModel(try makeServerStore(hosts: ["alpha"]))
        api.returns(try .guest("running"))
        let (guest, source) = try await displayedGuest(model)

        let action = Task { await model.perform(.shutdown, on: guest, from: source) }
        while model.actionProgress(for: guest, from: source) != .confirmingState {
            try await Task.sleep(for: .milliseconds(5))
        }
        try await Task.sleep(for: .milliseconds(50))
        api.returns(try .guest("stopped"))
        await model.refresh()
        await action.value

        #expect(model.actionNotices.isEmpty)
        #expect(model.actionProgress(for: guest, from: source) == nil)
        #expect(model.visibleSnapshot?.state.guests.first?.status == .stopped)
    }

    @Test("A failed action is reported on its machine and can be dismissed")
    func reportsFailedAction() async throws {
        let model = makeModel(try makeServerStore(hosts: ["alpha"]))
        api.returns(try .guest("running"))
        api.failsActions(with: ProxmoxError.forbidden)
        let (guest, source) = try await displayedGuest(model)

        await model.perform(.stop, on: guest, from: source)
        #expect(
            model.actionNotices[guest.id]
                == .failed(ProxmoxError.forbidden.localizedDescription)
        )

        model.dismissNotice(for: guest, from: source)
        #expect(model.actionNotices.isEmpty)
    }

    @Test("A failed refresh explains itself and clears once the server answers")
    func recoversFromFailure() async throws {
        let model = makeModel(try makeServerStore(hosts: ["alpha"]))
        api.fails(with: ProxmoxError.unauthorized)
        await model.refresh()
        #expect(model.failureMessage == "The API token was rejected.")
        #expect(model.visibleSnapshot == nil)

        api.returns(try .guest("running"))
        await model.refresh()
        #expect(model.failureMessage == nil)
        #expect(model.visibleSnapshot != nil)
    }

    @Test("Removing the selected server falls back to the first one")
    func fallsBackWhenSelectionDisappears() throws {
        let store = try makeServerStore(hosts: ["alpha", "beta"])
        let model = makeModel(store)
        model.select(store.servers[1].id)
        #expect(model.selected?.name == "beta")

        try store.remove(store.servers[1].id)
        model.selectionDidChange()
        #expect(model.selected?.name == "alpha")
    }

    @Test("The demo reacts to actions without contacting any server")
    func demoStaysOffline() async throws {
        let model = makeModel(try makeServerStore(hosts: ["alpha"]))
        model.enterDemo()
        let snapshot = try #require(model.visibleSnapshot)
        let guest = try #require(snapshot.state.guests.first { $0.status == .running })

        await model.perform(.stop, on: guest, from: snapshot.source)

        let settled = model.visibleSnapshot?.state.guests.first { $0.id == guest.id }
        #expect(settled?.status == .stopped)
        #expect(api.clusterCalls == 0)
        #expect(api.performed.isEmpty)
    }
}
