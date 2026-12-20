import Foundation
import Security

enum RemoteKey: String, CaseIterable, Identifiable {
    case power, up, right, down, left, ok, back, home
    case volumeUp, volumeDown, mute, inputCycle
    case rewind, play, pause, forward
    case channelUp, channelDown, lastChannel, captions, menu, info, exit

    var id: Self { self }

    var code: (set: Int, button: Int) {
        switch self {
        case .power: (11, 2)
        case .up: (3, 8)
        case .right: (3, 7)
        case .down: (3, 0)
        case .left: (3, 1)
        case .ok: (3, 2)
        case .back: (4, 0)
        case .home: (4, 3)
        case .volumeUp: (5, 1)
        case .volumeDown: (5, 0)
        case .mute: (5, 4)
        case .inputCycle: (7, 1)
        case .rewind: (2, 1)
        case .play: (2, 3)
        case .pause: (2, 2)
        case .forward: (2, 0)
        case .channelUp: (8, 1)
        case .channelDown: (8, 0)
        case .lastChannel: (8, 2)
        case .captions: (4, 4)
        case .menu: (4, 8)
        case .info: (4, 6)
        case .exit: (9, 0)
        }
    }
}

struct TVInput: Identifiable, Equatable {
    let id: String
    let name: String
}

struct TVPairing: Codable, Equatable {
    let address: String
    let deviceID: String
    let port: Int
    let certificate: Data
    let token: String
}

struct PairingChallenge {
    let address: String
    let deviceID: String
    let port: Int
    let certificate: Data
    let type: Int
    let token: Int
    let expires: Date
}

enum SmartCastError: LocalizedError, Equatable {
    case invalidAddress, unavailable, certificateChanged, invalidPIN, expired, unauthorized
    case rejected, unsupportedInput, storage

    var errorDescription: String? {
        switch self {
        case .invalidAddress: "Enter your TV’s private IPv4 address, such as 192.168.1.50."
        case .unavailable: "TV unavailable. Check the IP, turn on the TV, and allow Local Network access for this app in Settings."
        case .certificateChanged: "The TV’s certificate changed. Confirm the TV address, then pair again."
        case .invalidPIN: "Enter the four digits shown on your TV."
        case .expired: "The pairing code expired. Request a new code."
        case .unauthorized: "The TV needs to be paired again."
        case .rejected: "The TV rejected the request. Check the PIN or try again."
        case .unsupportedInput: "This TV doesn’t support direct input selection. Use Cycle input on TV."
        case .storage: "The pairing couldn’t be saved to the iPhone Keychain."
        }
    }
}

struct SmartCastClient {
    private static let ports = [7345, 9000]
    private let inputPath = "/menu_native/dynamic/tv_settings/devices/current_input"

    static func isPrivateAddress(_ address: String) -> Bool {
        let pieces = address.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 4 else { return false }
        let numbers = pieces.compactMap { piece -> Int? in
            guard let number = Int(piece), (0...255).contains(number), String(number) == piece else { return nil }
            return number
        }
        guard numbers.count == 4 else { return false }
        return numbers[0] == 10
            || (numbers[0] == 172 && (16...31).contains(numbers[1]))
            || (numbers[0] == 192 && numbers[1] == 168)
    }

    func startPairing(address: String, deviceID: String) async throws -> PairingChallenge {
        var lastError: Error = SmartCastError.unavailable
        for port in Self.ports {
            try Task.checkCancellation()
            do {
                let result = try await request(address: address, port: port, path: "/pairing/start",
                                               body: ["DEVICE_ID": deviceID, "DEVICE_NAME": "Remote for Vizio TV"])
                let item = result.json.object("item")
                guard let type = item.integer("challenge_type"), let token = item.integer("pairing_req_token") else {
                    throw SmartCastError.unavailable
                }
                return PairingChallenge(address: address, deviceID: deviceID, port: port,
                                        certificate: result.certificate, type: type, token: token,
                                        expires: Date().addingTimeInterval(120))
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    func finishPairing(_ challenge: PairingChallenge, pin: String) async throws -> TVPairing {
        guard pin.utf8.count == 4, pin.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw SmartCastError.invalidPIN
        }
        guard challenge.expires > Date() else { throw SmartCastError.expired }
        let result = try await request(
            address: challenge.address, port: challenge.port, path: "/pairing/pair",
            body: ["DEVICE_ID": challenge.deviceID, "CHALLENGE_TYPE": challenge.type,
                   "PAIRING_REQ_TOKEN": challenge.token, "RESPONSE_VALUE": pin],
            certificate: challenge.certificate
        )
        guard let token = result.json.object("item").value("auth_token") as? String,
              (1...256).contains(token.utf8.count), token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw SmartCastError.unavailable
        }
        return TVPairing(address: challenge.address, deviceID: challenge.deviceID, port: challenge.port,
                         certificate: challenge.certificate, token: token)
    }

    func power(_ pairing: TVPairing) async throws -> Bool? {
        let response = try await authorized(pairing, "/state/device/power_mode")
        guard let value = response.items.first?.integer("value") else { return nil }
        return value != 0
    }

    func send(_ key: RemoteKey, pairing: TVPairing) async throws {
        let code = key.code
        let event: [String: Any] = ["CODESET": code.set, "CODE": code.button, "ACTION": "KEYPRESS"]
        _ = try await authorized(pairing, "/key_command/", body: ["KEYLIST": key == .inputCycle ? [event, event] : [event]])
    }

    func inputs(_ pairing: TVPairing) async throws -> (items: [TVInput], selected: String?) {
        let list = try await authorized(pairing, "/menu_native/dynamic/tv_settings/devices/name_input")
        let current = try await authorized(pairing, inputPath)
        var seen = Set<String>()
        let items = list.items.compactMap { item -> TVInput? in
            let cname = item.value("cname") as? String
            guard cname?.lowercased() != "current_input",
                  let id = (item.value("name") as? String) ?? cname, !id.isEmpty,
                  seen.insert(id.lowercased()).inserted else { return nil }
            let name = item.object("value").value("name") as? String ?? item.value("value") as? String
            return TVInput(id: id, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? id)
        }
        return (items, current.items.first?.value("value") as? String)
    }

    func select(_ input: TVInput, pairing: TVPairing) async throws {
        let current = try await authorized(pairing, inputPath)
        guard let hash = current.items.first?.integer("hashval") else { throw SmartCastError.unsupportedInput }
        _ = try await authorized(pairing, inputPath, body: ["REQUEST": "MODIFY", "HASHVAL": hash, "VALUE": input.id])
    }

    private func authorized(_ pairing: TVPairing, _ path: String, body: [String: Any]? = nil) async throws -> [String: Any] {
        try await request(address: pairing.address, port: pairing.port, path: path,
                          body: body, certificate: pairing.certificate, token: pairing.token).json
    }

    private func request(address: String, port: Int, path: String, body: [String: Any]? = nil,
                         certificate: Data? = nil, token: String? = nil) async throws -> (json: [String: Any], certificate: Data) {
        guard Self.isPrivateAddress(address), Self.ports.contains(port),
              let url = URL(string: "https://\(address):\(port)\(path)") else { throw SmartCastError.invalidAddress }

        let delegate = LocalTVTrust(address: address, port: port, expectedCertificate: certificate)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 4
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        if let body {
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        if let token { request.setValue(token, forHTTPHeaderField: "AUTH") }

        let (data, response): (Data, URLResponse)
        do { (data, response) = try await session.data(for: request) }
        catch {
            try Task.checkCancellation()
            if delegate.certificateMismatch { throw SmartCastError.certificateChanged }
            throw SmartCastError.unavailable
        }

        guard let response = response as? HTTPURLResponse, let peer = delegate.certificate else {
            throw SmartCastError.unavailable
        }
        if [401, 403].contains(response.statusCode) { throw SmartCastError.unauthorized }
        guard (200...299).contains(response.statusCode), data.count <= 262_144,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw SmartCastError.unavailable
        }
        let status = (json.object("status").value("result") as? String)?.lowercased() ?? ""
        if status.contains("auth") || status.contains("denied") { throw SmartCastError.unauthorized }
        guard status == "success" else { throw SmartCastError.rejected }
        return (json, peer)
    }
}

private extension Dictionary where Key == String, Value == Any {
    func value(_ name: String) -> Any? {
        keys.first { $0.caseInsensitiveCompare(name) == .orderedSame }.flatMap { self[$0] }
    }

    func object(_ name: String) -> Self { value(name) as? Self ?? [:] }
    var items: [Self] { value("items") as? [Self] ?? [] }

    func integer(_ name: String) -> Int? {
        if let number = value(name) as? NSNumber { return Int(number.stringValue) }
        if let string = value(name) as? String { return Int(string) }
        return nil
    }
}

// The TV ships a self-signed certificate. The initial PIN exchange trusts only
// the selected LAN endpoint and remembers its certificate for all future commands.
private final class LocalTVTrust: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let address: String
    private let port: Int
    private let expectedCertificate: Data?
    private let lock = NSLock()
    private var peer: Data?
    private var mismatch = false

    init(address: String, port: Int, expectedCertificate: Data?) {
        self.address = address
        self.port = port
        self.expectedCertificate = expectedCertificate
    }

    var certificate: Data? { lock.withLock { peer } }
    var certificateMismatch: Bool { lock.withLock { mismatch } }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              space.host == address, space.port == port, let trust = space.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let observed = SecCertificateCopyData(leaf) as Data
        if let expectedCertificate, observed != expectedCertificate {
            lock.withLock { mismatch = true }
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        lock.withLock { peer = observed }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
