import Foundation
import Security
import Testing

@testable import ProxmoxBar

@Suite("Server trust")
struct ServerTrustEvaluatorTests {
    private func trust(_ encoded: String, validAt date: String? = "2027-06-01T00:00:00Z") throws
        -> SecTrust
    {
        let data = try #require(Data(base64Encoded: encoded, options: .ignoreUnknownCharacters))
        let certificate = try #require(SecCertificateCreateWithData(nil, data as CFData))
        var trust: SecTrust?
        let policy = SecPolicyCreateSSL(true, "127.0.0.1" as CFString)
        #expect(SecTrustCreateWithCertificates(certificate, policy, &trust) == errSecSuccess)
        let created = try #require(trust)
        if let date {
            SecTrustSetVerifyDate(created, try Date(date, strategy: .iso8601) as CFDate)
        }
        return created
    }

    @Test("A certificate from the cluster's own authority waits for approval")
    func unknownAuthorityNeedsApproval() throws {
        let decision = ServerTrustEvaluator().evaluate(try trust(Fixtures.node))
        guard case .needsApproval(let certificate, let problems) = decision else {
            Issue.record("Expected an approval request, got \(decision)")
            return
        }
        #expect(certificate.fingerprint == Fixtures.nodeFingerprint)
        #expect(problems == [.untrustedIssuer])
    }

    @Test("A certificate for another address says so")
    func reportsHostnameMismatch() throws {
        let decision = ServerTrustEvaluator().evaluate(try trust(Fixtures.otherHost))
        guard case .needsApproval(_, let problems) = decision else {
            Issue.record("Expected an approval request, got \(decision)")
            return
        }
        #expect(problems == [.untrustedIssuer, .hostnameMismatch])
    }

    @Test("The approved certificate is accepted")
    func acceptsPinnedCertificate() throws {
        let evaluator = ServerTrustEvaluator(pinnedFingerprint: Fixtures.nodeFingerprint)
        #expect(evaluator.evaluate(try trust(Fixtures.node)) == .trusted)
    }

    @Test("Any other certificate is refused once one is pinned")
    func refusesReplacedCertificate() throws {
        let evaluator = ServerTrustEvaluator(pinnedFingerprint: Fixtures.nodeFingerprint)
        let decision = evaluator.evaluate(try trust(Fixtures.otherHost))
        guard case .rejected(.certificateMismatch(let expected, _)) = decision else {
            Issue.record("Expected a mismatch, got \(decision)")
            return
        }
        #expect(expected == Fixtures.nodeFingerprint)
    }

    @Test("An expired certificate is refused even when it is pinned")
    func refusesExpiredCertificate() throws {
        let evaluator = ServerTrustEvaluator(pinnedFingerprint: Fixtures.expiredFingerprint)
        let decision = evaluator.evaluate(try trust(Fixtures.expired, validAt: nil))
        guard case .rejected(.transport(let reason)) = decision else {
            Issue.record("Expected a refusal, got \(decision)")
            return
        }
        #expect(reason.contains("Expired"))
    }
}

// Throwaway certificates generated for these tests, laid out like the ones Proxmox VE issues.
private enum Fixtures {
    static let nodeFingerprint =
        "61:9E:29:36:B2:A7:25:0E:72:D6:E4:EC:7F:D4:5B:E4:"
        + "BF:E9:E7:5A:B0:1A:40:4F:66:8A:58:05:3E:AA:00:0A"
    static let expiredFingerprint =
        "FC:AF:4B:34:AD:85:B6:68:1A:2C:40:47:3F:FF:86:D4:"
        + "4D:92:9F:94:89:F4:56:40:A0:6C:AF:8C:D3:F4:5D:DC"

    static let node = """
        MIIDrDCCApSgAwIBAgIUfFleCwVaPyc6Mo5hPX+RcF+0EvYwDQYJKoZIhvcNAQELBQAwVjEkMCIGA1UEAwwbUHJv
        eG1veCBWaXJ0dWFsIEVudmlyb25tZW50MQ0wCwYDVQQLDAR0ZXN0MR8wHQYDVQQKDBZQVkUgQ2x1c3RlciBNYW5h
        Z2VyIENBMB4XDTI2MTIyNzE0MDkxOFoXDTI4MTEyNjE0MDkxOFowVTEZMBcGA1UECwwQUFZFIENsdXN0ZXIgTm9k
        ZTEkMCIGA1UECgwbUHJveG1veCBWaXJ0dWFsIEVudmlyb25tZW50MRIwEAYDVQQDDAlnb29kLnRlc3QwggEiMA0G
        CSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQDfFoCEEQNRN+vPj806k6uaWopMZiW4KEr9EZG50s+rNVZ1+3oNMqyr
        oawvfPzU0Gcze7XUsr1Uogj2yKXy+C5Y2XYnmL0XtWyxd9nRePERIM+9RxumAUJHExnU9LfpaUE+zRVDB+IS+Wuc
        ro+L+0RUYFM0nQU3l0WNp5WvVA3fUxLF5voIk5G65yjpx4x4JXSHGdc7jvjbm5ToJNwBRHGGoPkR8BoezqFTROfw
        OkQUnrAVq11H4qpSVYXOds6FNxA8a6aCj6VrYYW1X0xAd1x6MJa8rKfk5dLC9CgyWzq1cNKGNSZfacuZSP68e59z
        70QY7+ssGRpoAqEcVeqaUjlXAgMBAAGjczBxMAkGA1UdEwQCMAAwEwYDVR0lBAwwCgYIKwYBBQUHAwEwDwYDVR0R
        BAgwBocEfwAAATAdBgNVHQ4EFgQU82eQz10VtdjSJKcFSBHe8DBtMzwwHwYDVR0jBBgwFoAUBruRskQcV0E8FD/0
        2zNj9PVI7uIwDQYJKoZIhvcNAQELBQADggEBABMls/8nAcsiaLkPqT0UhAfT3rbL5RehPjcD1F9eikRcfKAgUti/
        CCYEKCZKQl5z2klrJSIfNX2MIe0+fTjNqrBM1lGOF9kpOA/Uuo7kcVvuXJSsM0zRsc0Ed9z88kz8ypK/lJ4+NQ6A
        cHQlRizdRoqa4aK/e/u3tAPpXbPOj3oWyOmVNshHvljKtg45Fh1Nv5z/irzih+vWNI+Kewl3WNKPqqmHFB9XYfZy
        3i/2nRn3ygroc938Qky5NkqZnbKJD85J/R5iAskRy1I8AiuNwJoXprceJSoMf05Mlv/wJltzzBkNWTvC8rj9Iby1
        2k+Lbt+oChudgdMSKkEdzKa0WQA=
        """
    static let otherHost = """
        MIIDtDCCApygAwIBAgIUfFleCwVaPyc6Mo5hPX+RcF+0EvgwDQYJKoZIhvcNAQELBQAwVjEkMCIGA1UEAwwbUHJv
        eG1veCBWaXJ0dWFsIEVudmlyb25tZW50MQ0wCwYDVQQLDAR0ZXN0MR8wHQYDVQQKDBZQVkUgQ2x1c3RlciBNYW5h
        Z2VyIENBMB4XDTI2MTIyNzE0MDkxOFoXDTI4MTEyNjE0MDkxOFowWjEZMBcGA1UECwwQUFZFIENsdXN0ZXIgTm9k
        ZTEkMCIGA1UECgwbUHJveG1veCBWaXJ0dWFsIEVudmlyb25tZW50MRcwFQYDVQQDDA53cm9uZ2hvc3QudGVzdDCC
        ASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAMOuzeW0jySyiLrSZU6m1R9/u8PycSZiXr4xvJZH17XPI9tm
        MpeIQTDSjCjIjyRBtOQ7akw12JIFq9X0fz7G9Fs0mo03WrB/QTFNHMOo+0NxW8abD67ml7FY3ktR8pfq+WAyftoq
        NJ8CQBjV/zbHWD04wx7r800hFy++bIPjsscsT8prTVoElOgLFLa4lfQdsvarctZbqUlwaXxs9FBKDBP6aAup47g8
        QryQJEjzykPv72zJQmyENrOMZi9l18amafdYf1bZGYSM2mV09H5c8OppoeCJN622im9MMCBtJDcJHxJK49jiy3B/
        d7ZNgCvnXpba6K8aQ5nTxkRCZYYB9FECAwEAAaN2MHQwCQYDVR0TBAIwADATBgNVHSUEDDAKBggrBgEFBQcDATAS
        BgNVHREECzAJggdwdmUubGFuMB0GA1UdDgQWBBTt0c2SgCG+2fsPkUPRbv3vo15HyzAfBgNVHSMEGDAWgBQGu5Gy
        RBxXQTwUP/TbM2P09Uju4jANBgkqhkiG9w0BAQsFAAOCAQEATfVcNU1EHNhWowUFOf0QjVDmVNYK5QIBRSmGuwq7
        /k9+9bDmwrjT8xMjNTt/O1WNj3t4+NBs0BjmsJlEpRx0+qihqmV5HYCTA06qy45+vR51nRhXQ4RQsv4qcEN36k+B
        5x8F0IsQCeSmNAI7ZGYVVj1YellEOFwNfh6+jZivzw77zLz1UE7RNKLdnIwMefk4dztB+oycwMWCLlqpf+PSqfAj
        Dfi21kuTjQCD27hKLYxgJPDtX18Mht0QwZwCONdPMav8SaARAU9APe12htzl2OYtBvJ0+ID9CSPeZs0QhyMuFLr7
        l/nnUs53NaX/0JFYonDlaEfOWPTJZFAG8satDQ==
        """
    static let expired = """
        MIIDrzCCApegAwIBAgIUfFleCwVaPyc6Mo5hPX+RcF+0EvkwDQYJKoZIhvcNAQELBQAwVjEkMCIGA1UEAwwbUHJv
        eG1veCBWaXJ0dWFsIEVudmlyb25tZW50MQ0wCwYDVQQLDAR0ZXN0MR8wHQYDVQQKDBZQVkUgQ2x1c3RlciBNYW5h
        Z2VyIENBMB4XDTI0MDEwMTAwMDAwMFoXDTI1MDEwMTAwMDAwMFowWDEZMBcGA1UECwwQUFZFIENsdXN0ZXIgTm9k
        ZTEkMCIGA1UECgwbUHJveG1veCBWaXJ0dWFsIEVudmlyb25tZW50MRUwEwYDVQQDDAxleHBpcmVkLnRlc3QwggEi
        MA0GCSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQChVXmLaLW2Jj52mUht73bAM6e96uvP8M/c7lXPfFf2fIok6Pqz
        WHQx9LPZb2M6RgCI/4S/ey4asK/HdJhns/x9rBheddq9jhSMOXMVidlXk0T1j+soZPrqFlVWL6g5UHlfDXI2n6J6
        9ri2BpZjDHf3jlqaMrOaT6lCWdQL+rjCOwmM5ZUTRJj6PAXYHdJDrRGtGI6gW1WI3uW96XCDUOhT2XFNPbiesPz7
        l3B7dzm1mPmXMQBA+bck/rNKlecFvZMkYTDr7srEFOCvLFRnw+xC1ELYUn6rMnhaCU7c/Q/lA1iedSzAG/LEO5eC
        PmBx2fZgSBIvO7PfWTzvOj174PapAgMBAAGjczBxMAkGA1UdEwQCMAAwEwYDVR0lBAwwCgYIKwYBBQUHAwEwDwYD
        VR0RBAgwBocEfwAAATAdBgNVHQ4EFgQUoCMK0rWEdEL3tJTnxWI9GTL0EH4wHwYDVR0jBBgwFoAUBruRskQcV0E8
        FD/02zNj9PVI7uIwDQYJKoZIhvcNAQELBQADggEBAFLDcfpC7KvegQu69xcWxOYl3tU3HuyrNqCJJuaM+zFwvYrH
        rfWRrUodRcktXBlzHfjKl2Y4/u95MqWzMSciAv/GOT4/yaR8SkdYxDp4+vvbCN32bjbbnXlwGPN3VBO19Rxok1yM
        GVSx3G44D9l6A7wwEsgU8XGCxSu0sCNrRUVAzgX5jdunZl+HO1sqB3H86YwUPlc8XXjR+29ZPN6/bm+usnmlHi9R
        E14MIKBf3AZ8/PWmqFcQgVg3Qxz2gbRROW/wud9xk6wSiwUWS+KW+8vnaq0ynNl8s4xiP+BFRY0aR+iy7RCiNn6f
        CkLmGLqOznVbC0eJC/kImN4jodpHjMw=
        """
}
