import Foundation
import Observation

@MainActor
@Observable final class RemoteModel {
    private let client = SmartCastClient()
    private let store = PairingStore()
    private var pairing: TVPairing?
    private var challenge: PairingChallenge?
    private var commandQueue: Task<Void, Never>?
    private var demoVolume = 20
    private var demoMuted = false
    private var demoChannel = 1

    private(set) var demo = false
    private(set) var power: Bool?
    private(set) var offline = false
    private(set) var needsRepair = false
    private(set) var inputs: [TVInput] = []
    private(set) var currentInput: String?
    private(set) var busy = false
    private(set) var waitingForPIN = false
    var address = ""
    var pin = ""
    var problem: String?
    var notice: String?

    init() {
        do {
            pairing = try store.load()
            address = pairing?.address ?? ""
        } catch { problem = error.localizedDescription }
    }

    var usable: Bool { demo || pairing != nil && !needsRepair }

    var status: String {
        if demo { return power == false ? "Demo · TV off" : "Demo mode" }
        if needsRepair { return "Pair again" }
        if pairing == nil { return "Set up your TV" }
        if offline { return "TV unreachable" }
        return power == false ? "Standby" : "Connected"
    }

    var statusIsOnline: Bool { usable && !offline }

    func refresh() async {
        guard !demo, let pairing else { return }
        do {
            let mode = try await client.power(pairing)
            guard self.pairing == pairing, !demo else { return }
            power = mode
            offline = false
            needsRepair = false
        } catch {
            guard !Task.isCancelled, self.pairing == pairing, !demo else { return }
            offline = true
            needsRepair = (error as? SmartCastError) == .unauthorized || (error as? SmartCastError) == .certificateChanged
        }
    }

    func requestPIN() async {
        guard !busy else { return }
        address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SmartCastClient.isPrivateAddress(address) else {
            problem = SmartCastError.invalidAddress.localizedDescription
            return
        }
        busy = true
        waitingForPIN = false
        challenge = nil
        problem = nil
        let deviceID = pairing?.address == address ? pairing?.deviceID ?? UUID().uuidString : UUID().uuidString
        defer { busy = false }
        do {
            challenge = try await client.startPairing(address: address, deviceID: deviceID)
            pin = ""
            waitingForPIN = true
        } catch { problem = error.localizedDescription }
    }

    func pair() async -> Bool {
        guard !busy, let challenge else { return false }
        busy = true
        problem = nil
        defer { busy = false }
        do {
            let next = try await client.finishPairing(challenge, pin: pin)
            try store.save(next)
            pairing = next
            demo = false
            needsRepair = false
            offline = false
            self.challenge = nil
            waitingForPIN = false
            power = true
            notice = "TV paired"
            return true
        } catch {
            problem = error.localizedDescription
            if (error as? SmartCastError) == .expired { waitingForPIN = false }
            return false
        }
    }

    func showConnection() {
        address = pairing?.address ?? address
        pin = ""
        challenge = nil
        waitingForPIN = false
        problem = nil
    }

    func send(_ key: RemoteKey) {
        if demo { simulate(key); return }
        guard let pairing, usable else { return }
        let previous = commandQueue
        commandQueue = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, !demo, !needsRepair, pairing == self.pairing else { return }
            do {
                try await client.send(key, pairing: pairing)
                if key == .power || offline { await refresh() }
            } catch {
                guard !Task.isCancelled, pairing == self.pairing, !demo else { return }
                notice = error.localizedDescription
                await refresh()
            }
        }
    }

    func loadInputs() async {
        if demo {
            inputs = [.init(id: "SMARTCAST", name: "SmartCast"), .init(id: "HDMI-1", name: "HDMI 1"),
                      .init(id: "HDMI-2", name: "HDMI 2"), .init(id: "HDMI-3", name: "HDMI 3")]
            return
        }
        guard let pairing else { return }
        inputs = []
        currentInput = nil
        problem = nil
        busy = true
        defer { busy = false }
        do {
            let sources = try await client.inputs(pairing)
            inputs = sources.items
            currentInput = sources.selected
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    func choose(_ input: TVInput) async -> Bool {
        if demo {
            currentInput = input.id
            notice = input.name
            return true
        }
        guard !busy, let pairing else { return false }
        busy = true
        defer { busy = false }
        do {
            try await client.select(input, pairing: pairing)
            currentInput = input.id
            notice = input.name
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    func useDemo(_ enabled: Bool) {
        demo = enabled
        power = enabled ? true : nil
        offline = false
        needsRepair = false
        currentInput = enabled ? "HDMI-1" : nil
        problem = nil
        notice = nil
    }

    private func simulate(_ key: RemoteKey) {
        switch key {
        case .power:
            power = power == false
            notice = power == true ? "TV on" : "TV off"
        case .home:
            currentInput = "SMARTCAST"
            notice = key.title
        case .inputCycle:
            let ids = ["SMARTCAST", "HDMI-1", "HDMI-2", "HDMI-3"]
            let index = ids.firstIndex(of: currentInput ?? "") ?? 0
            currentInput = ids[(index + 1) % ids.count]
            notice = currentInput
        case .volumeUp, .volumeDown:
            demoVolume = min(100, max(0, demoVolume + (key == .volumeUp ? 1 : -1)))
            notice = "Volume \(demoVolume)"
        case .mute:
            demoMuted.toggle()
            notice = demoMuted ? "Muted" : "Unmuted"
        case .channelUp, .channelDown, .lastChannel:
            demoChannel = key == .lastChannel ? 1 : max(1, demoChannel + (key == .channelUp ? 1 : -1))
            notice = "Channel \(demoChannel)"
        default:
            notice = key.title
        }
    }
}

extension RemoteKey {
    var title: String {
        switch self {
        case .power: "Power"
        case .up: "Up"
        case .right: "Right"
        case .down: "Down"
        case .left: "Left"
        case .ok: "OK"
        case .back: "Back"
        case .home: "Home"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        case .inputCycle: "Cycle input on TV"
        case .rewind: "Rewind"
        case .play: "Play"
        case .pause: "Pause"
        case .forward: "Forward"
        case .channelUp: "Channel up"
        case .channelDown: "Channel down"
        case .lastChannel: "Last channel"
        case .captions: "Captions"
        case .menu: "Menu"
        case .info: "Info"
        case .exit: "Exit"
        }
    }

    var symbol: String {
        switch self {
        case .power: "power"
        case .up, .channelUp: "chevron.up"
        case .right, .inputCycle: "chevron.right"
        case .down, .channelDown: "chevron.down"
        case .left: "chevron.left"
        case .ok: "checkmark"
        case .back, .lastChannel: "arrow.uturn.backward"
        case .home: "house"
        case .volumeUp: "plus"
        case .volumeDown: "minus"
        case .mute: "speaker.slash"
        case .rewind: "backward"
        case .play: "play"
        case .pause: "pause"
        case .forward: "forward"
        case .captions: "captions.bubble"
        case .menu: "line.3.horizontal"
        case .info: "info.circle"
        case .exit: "rectangle.portrait.and.arrow.right"
        }
    }
}
