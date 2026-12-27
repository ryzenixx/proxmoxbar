import Foundation
import Testing

@testable import ProxmoxBar

@Suite("Server form")
@MainActor
struct ServerFormModelTests {
    private let api = StubProxmoxAPI()
    private let certificate = ServerCertificate(
        fingerprint: "65:D3:EB", subject: "pve", issuer: nil, notBefore: nil, expiry: nil
    )

    private func makeAddingForm(_ store: ServerStore) -> ServerFormModel {
        let form = ServerFormModel(mode: .adding, api: api, store: store)
        form.address = "https://pve.test:8006"
        form.tokenIdentifier = "monitor@pve!bar"
        form.secret = "a-secret"
        return form
    }

    private func connect(_ form: ServerFormModel) async throws {
        form.connect()
        try await settle(form)
    }

    private func settle(_ form: ServerFormModel) async throws {
        while form.phase == .checking {
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test("A server that refuses the token is not saved")
    func doesNotSaveUnverifiedServer() async throws {
        let store = try makeServerStore(hosts: [])
        let form = makeAddingForm(store)
        api.failsNextVersion(with: ProxmoxError.unauthorized)

        try await connect(form)

        #expect(form.failureMessage == "The API token was rejected.")
        #expect(store.servers.isEmpty)
    }

    @Test("An unknown certificate is saved only after the user approves that very one")
    func savesAfterApproval() async throws {
        let store = try makeServerStore(hosts: [])
        let form = makeAddingForm(store)
        api.failsNextVersion(
            with: ProxmoxError.untrustedCertificate(certificate, problems: [.untrustedIssuer])
        )

        try await connect(form)
        guard case .awaitingTrust(let approval, _, _) = form.phase else {
            Issue.record("Expected an approval request, got \(form.phase)")
            return
        }
        form.trustPresentedCertificate(UUID())
        #expect(store.servers.isEmpty)

        form.trustPresentedCertificate(approval)
        try await settle(form)
        #expect(form.phase == .saved)
        #expect(store.servers.first?.pinnedFingerprint == "65:D3:EB")
    }

    @Test("Changing the address forgets the pinned certificate but keeps the token")
    func newAddressDropsThePin() async throws {
        let store = try makeServerStore(hosts: [])
        let original = ServerConfiguration(
            name: "Homelab", address: "https://old.test:8006", tokenIdentifier: "monitor@pve!bar",
            pinnedFingerprint: "65:D3:EB"
        )
        try store.add(original, secret: "kept")
        let form = ServerFormModel(mode: .editing(original), api: api, store: store)
        form.address = "https://new.test:8006"

        try await connect(form)

        let saved = try #require(store.servers.first)
        #expect(saved.address == "https://new.test:8006")
        #expect(saved.pinnedFingerprint == nil)
        #expect(try store.secret(for: original.id) == "kept")
    }

    @Test("Cancelling while the server is being checked saves nothing")
    func cancellingSavesNothing() async throws {
        let store = try makeServerStore(hosts: [])
        let form = makeAddingForm(store)
        api.delaysAnswers(by: .milliseconds(50))

        form.connect()
        try await Task.sleep(for: .milliseconds(10))
        form.cancelSubmission()
        try await Task.sleep(for: .milliseconds(250))

        #expect(form.phase == .editing)
        #expect(store.servers.isEmpty)
    }
}
