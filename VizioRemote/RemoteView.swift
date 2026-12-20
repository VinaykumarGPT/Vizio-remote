import SwiftUI

@MainActor
struct RemoteView: View {
    @Environment(\.scenePhase) private var phase
    @State private var model = RemoteModel()
    @State private var sheet: Panel?

    private let background = Color(red: 0.96, green: 0.95, blue: 0.93)
    private let surface = Color(red: 1, green: 0.997, blue: 0.979)
    private let ink = Color(red: 0.094, green: 0.11, blue: 0.16)
    private let blue = Color(red: 0.16, green: 0.29, blue: 0.84)
    private let paleBlue = Color(red: 0.91, green: 0.93, blue: 1)
    private let border = Color(red: 0.88, green: 0.875, blue: 0.84)

    private enum Panel: String, Identifiable {
        case connection = "TV connection", inputs = "TV inputs", more = "More controls"
        var id: Self { self }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                header
                device
                dial.padding(.vertical, 17)
                HStack(spacing: 9) {
                    tile("Back", icon: "arrow.uturn.backward") { send(.back) }
                    tile("Home", icon: "house", highlighted: true) { send(.home) }
                    tile("Inputs", icon: "rectangle.and.arrow.up.right") { openInputs() }
                }
                audio
                row("More controls", icon: "slider.horizontal.3") { sheet = .more }
            }
            .frame(maxWidth: 360)
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .background(background.ignoresSafeArea())
        .foregroundStyle(ink)
        .tint(blue)
        .sheet(item: $sheet) { panel in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 13) {
                        switch panel {
                        case .connection: connectionPanel
                        case .inputs: inputPanel
                        case .more: morePanel
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 460)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(background.ignoresSafeArea())
                .navigationTitle(panel.rawValue)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { sheet = nil }
                            .disabled(panel != .more && model.busy)
                    }
                }
            }
            .interactiveDismissDisabled(panel != .more && model.busy)
            .presentationDragIndicator(.visible)
        }
        .overlay(alignment: .bottom) {
            if let message = model.notice, sheet == nil {
                Text(message)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 10)
                    .background(ink, in: Capsule())
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .task(id: phase) {
            if phase == .active { await model.refresh() }
        }
        .task(id: model.notice) {
            guard model.notice != nil else { return }
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { model.notice = nil }
        }
    }

    private var header: some View {
        HStack {
            (Text("Remote") + Text(".").foregroundColor(blue))
                .font(.system(size: 46, weight: .bold))
                .tracking(-3)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { send(.power) } label: {
                Image(systemName: "power")
                    .font(.system(size: 22, weight: .medium))
                    .frame(width: 53, height: 53)
                    .foregroundStyle(Color(red: 0.68, green: 0.19, blue: 0.16))
                    .background(Color(red: 0.98, green: 0.91, blue: 0.89), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Power")
        }
        .padding(.bottom, 5)
    }

    private var device: some View {
        Button(action: openConnection) {
            HStack(spacing: 11) {
                Image(systemName: "tv")
                    .foregroundStyle(blue)
                    .frame(width: 42, height: 42)
                    .background(paleBlue, in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.demo ? "Living Room TV" : "Vizio TV").font(.subheadline.weight(.semibold))
                    HStack(spacing: 5) {
                        Circle().fill(model.statusIsOnline ? Color.green : Color.orange)
                            .frame(width: 7, height: 7).accessibilityHidden(true)
                        Text(model.status).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(11)
            .background(card)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("TV connection settings")
        .accessibilityValue(model.status)
    }

    private var dial: some View {
        GeometryReader { geometry in
            let radius = geometry.size.width / 2
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 0.32, green: 0.42, blue: 0.94), blue, Color(red: 0.12, green: 0.23, blue: 0.69)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: blue.opacity(0.25), radius: 10, y: 7)
                Circle().strokeBorder(.white.opacity(0.15), lineWidth: 6)
                Circle().strokeBorder(.white.opacity(0.23)).padding(12)
                Circle().strokeBorder(.white.opacity(0.22)).padding(radius * 0.51)
                direction(.up).offset(y: -radius * 0.66)
                direction(.left).offset(x: -radius * 0.66)
                direction(.right).offset(x: radius * 0.66)
                direction(.down).offset(y: radius * 0.66)
                Button { send(.ok) } label: {
                    Text("OK")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(blue)
                        .frame(width: radius * 0.64, height: radius * 0.64)
                        .background(surface, in: Circle())
                        .shadow(color: .black.opacity(0.16), radius: 5, y: 3)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(width: 250, height: 250)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Directional pad")
    }

    private func direction(_ key: RemoteKey) -> some View {
        Button { send(key) } label: {
            Image(systemName: key.symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key.title)
    }

    private var audio: some View {
        HStack(spacing: 9) {
            HStack {
                iconKey(.volumeDown)
                Spacer(minLength: 0)
                Text("Volume").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                iconKey(.volumeUp)
            }
            .background(card)
            iconKey(.mute)
                .background(card)
        }
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 17)
            .fill(surface)
            .overlay {
                RoundedRectangle(cornerRadius: 17).strokeBorder(border)
            }
    }

    private func iconKey(_ key: RemoteKey) -> some View {
        Button { send(key) } label: {
            Image(systemName: key.symbol)
                .font(.system(size: 20, weight: .medium))
                .frame(width: 55, height: 53)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key.title)
    }

    private func tile(_ label: String, icon: String, highlighted: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).accessibilityHidden(true)
                Text(label).font(.caption.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
            }
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 59)
            .foregroundStyle(highlighted ? blue : ink)
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .fill(highlighted ? paleBlue : surface)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(highlighted ? blue.opacity(0.13) : border)
                    }
            }
        }
        .buttonStyle(.plain)
    }

    private func row(_ label: String, icon: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 22).accessibilityHidden(true)
                Text(label).font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: selected ? "checkmark" : "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(selected ? blue : Color.gray)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 13)
            .frame(minHeight: 52)
            .background(card)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var connectionPanel: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 13) {
            Text("Connect your iPhone and TV to the same Wi-Fi network. Find the TV’s IP address under Network Information in its settings.")
                .font(.subheadline).foregroundStyle(.secondary)
            TextField("TV IP address", text: $model.address)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .disabled(model.busy || model.waitingForPIN)
                .accessibilityLabel("TV IP address")
            if model.waitingForPIN {
                Text("Enter the four digits shown on your TV.").font(.subheadline)
                TextField("Four-digit PIN", text: $model.pin)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("TV PIN")
                Button("Pair TV") { Task { if await model.pair() { sheet = nil } } }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(model.busy)
                Button("Request a new PIN") { Task { await model.requestPIN() } }.disabled(model.busy)
            } else {
                Button("Request PIN") { Task { await model.requestPIN() } }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(model.busy)
            }
            if model.busy { ProgressView().accessibilityLabel("Contacting TV") }
            issueText
            Divider()
            Button(model.demo ? "Exit demo" : "Try demo mode") {
                model.useDemo(!model.demo)
                sheet = nil
                Task { await model.refresh() }
            }
            .disabled(model.busy)
        }
    }

    private var inputPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.busy { ProgressView().accessibilityLabel("Loading TV inputs") }
            ForEach(model.inputs) { input in
                row(input.name, icon: "rectangle.and.arrow.up.right",
                    selected: model.currentInput?.lowercased() == input.id.lowercased()) {
                    Task { if await model.choose(input) { sheet = nil } }
                }
                .disabled(model.busy)
            }
            row("Cycle input on TV", icon: "arrow.clockwise") {
                model.send(.inputCycle)
                sheet = nil
            }
            .disabled(model.busy)
            issueText
        }
        .task { await model.loadInputs() }
    }

    @ViewBuilder private var issueText: some View {
        if let problem = model.problem {
            Text(problem).font(.footnote).foregroundStyle(Color(red: 0.65, green: 0.16, blue: 0.14))
        }
    }

    private var morePanel: some View {
        VStack(alignment: .leading, spacing: 15) {
            group("Playback", keys: [.rewind, .play, .pause, .forward])
            group("Channels", keys: [.channelDown, .lastChannel, .channelUp])
            group("TV controls", keys: [.captions, .menu, .info, .exit])
            if let notice = model.notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private func group(_ label: String, keys: [RemoteKey]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(keys) { key in
                    tile(key.title, icon: key.symbol) { send(key) }
                }
            }
        }
    }

    private func openConnection() {
        model.showConnection()
        sheet = .connection
    }

    private func openInputs() {
        if model.usable { sheet = .inputs }
        else { openConnection() }
    }

    private func send(_ key: RemoteKey) {
        if model.usable { model.send(key) }
        else { openConnection() }
    }
}
