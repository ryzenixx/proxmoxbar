import Foundation
import Synchronization
import Testing

@testable import ProxmoxBar

final class StubProxmoxAPI: ProxmoxAPI, Sendable {
    struct PerformedAction: Hashable, Sendable {
        let action: GuestAction
        let node: String
        let host: String?
    }

    private struct State {
        var cluster: Result<ClusterState, any Error> = .success(ClusterState(resources: []))
        var actionError: (any Error)?
        var versionErrors: [any Error] = []
        var delay: Duration = .zero
        var clusterCalls = 0
        var performed: [PerformedAction] = []
    }

    private let state = Mutex(State())

    var clusterCalls: Int { state.withLock { $0.clusterCalls } }
    var performed: [PerformedAction] { state.withLock { $0.performed } }

    func returns(_ cluster: ClusterState) {
        state.withLock { $0.cluster = .success(cluster) }
    }

    func fails(with error: any Error) {
        state.withLock { $0.cluster = .failure(error) }
    }

    func failsActions(with error: any Error) {
        state.withLock { $0.actionError = error }
    }

    func failsNextVersion(with error: any Error) {
        state.withLock { $0.versionErrors.append(error) }
    }

    func delaysAnswers(by delay: Duration) {
        state.withLock { $0.delay = delay }
    }

    func version(of server: ProxmoxServer) async throws -> ServerVersion {
        await waitForAnswer()
        let error = state.withLock { state in
            state.versionErrors.isEmpty ? nil : state.versionErrors.removeFirst()
        }
        if let error { throw error }
        return ServerVersion(version: "8.4.1", release: "8.4", repositoryID: "pve-no-subscription")
    }

    func clusterState(of server: ProxmoxServer) async throws -> ClusterState {
        state.withLock { $0.clusterCalls += 1 }
        await waitForAnswer()
        return try state.withLock { $0.cluster }.get()
    }

    func perform(
        _ action: GuestAction,
        on guest: ProxmoxGuest,
        of server: ProxmoxServer
    ) async throws -> TaskCompletion {
        let error = state.withLock { state in
            state.performed.append(
                PerformedAction(
                    action: action, node: guest.node, host: server.credentials.baseURL.host()
                )
            )
            return state.actionError
        }
        if let error { throw error }
        return .succeeded
    }

    // Deliberately deaf to cancellation, like an answer already on its way.
    private func waitForAnswer() async {
        let delay = state.withLock { $0.delay }
        guard delay > .zero else { return }
        await Task { try? await Task.sleep(for: delay) }.value
    }
}

extension ClusterState {
    static func guest(_ status: String, node: String = "pve") throws -> ClusterState {
        let json = """
            [{"id":"qemu/100","type":"qemu","vmid":100,"node":"\(node)","status":"\(status)"}]
            """
        return ClusterState(
            resources: try JSONDecoder().decode([ClusterResource].self, from: Data(json.utf8))
        )
    }
}

@MainActor
func makeServerStore(hosts: [String]) throws -> ServerStore {
    let store = ServerStore(
        defaults: try #require(UserDefaults(suiteName: "ProxmoxBarTests.\(UUID().uuidString)")),
        secrets: InMemorySecretStore()
    )
    for host in hosts {
        try store.add(
            ServerConfiguration(
                name: host, address: "https://\(host):8006", tokenIdentifier: "monitor@pve!bar"
            ),
            secret: "secret-\(host)"
        )
    }
    return store
}
