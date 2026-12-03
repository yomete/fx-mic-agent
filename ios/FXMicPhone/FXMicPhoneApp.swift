import SwiftUI
import UIKit

@main
struct FXMicPhoneApp: App {
    @State private var controller = PhoneController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(controller: controller)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { controller.disarm("Stopped: FXMic left the foreground") }
                    if phase == .active { controller.refreshRoute() }
                }
        }
    }
}

struct ContentView: View {
    @Bindable var controller: PhoneController

    var body: some View {
        NavigationStack {
            List {
                armSection
                transcriptSection
                inputSection
                gestureSection
                speechSection
            }
            .navigationTitle("FXMic")
        }
    }

    private var phaseColor: Color {
        switch controller.phase {
        case .idle: .secondary
        case .starting, .finishing: .orange
        case .armed: .green
        case .listening: .red
        }
    }

    private var armSection: some View {
        Section {
            HStack {
                Circle().fill(phaseColor).frame(width: 12, height: 12)
                Text(controller.phase.rawValue).font(.title2.bold())
                Spacer()
                Button(controller.phase == .idle ? "Arm" : "Disarm") { controller.toggle() }
                    .buttonStyle(.borderedProminent)
                    .tint(controller.phase == .idle ? .accentColor : .gray)
                    .disabled(controller.phase == .starting)
            }
            if !controller.message.isEmpty {
                Text(controller.message).font(.footnote).foregroundStyle(.secondary)
            }
            if controller.phase != .idle {
                Text("Squeeze to talk, release to finish, shake while squeezing to cancel. Keep FXMic open.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var transcriptSection: some View {
        Section("Transcript") {
            if controller.phase == .listening {
                Text(controller.liveText.isEmpty ? "Listening…" : controller.liveText)
                    .foregroundStyle(.secondary)
            }
            if controller.transcript.isEmpty {
                Text("Your last message appears here.").foregroundStyle(.secondary)
            } else {
                Text(controller.transcript).textSelection(.enabled)
                HStack {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = controller.transcript }
                    Spacer()
                    ShareLink(item: controller.transcript)
                }
                .buttonStyle(.borderless)
            }
            if !controller.transcriptNote.isEmpty {
                Text(controller.transcriptNote).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var inputSection: some View {
        Section("Input") {
            Picker("Input", selection: Binding(get: { controller.selectedInputID }, set: { controller.selectInput($0) })) {
                Text("Automatic (first external)").tag(String?.none)
                ForEach(controller.inputs) { port in
                    Text("\(port.name) (\(port.type))").tag(Optional(port.id))
                }
            }
            LabeledContent("Active", value: controller.routeName)
            LabeledContent("Type", value: controller.routeType)
            LabeledContent("Format", value: controller.sampleRate > 0 ? "\(Int(controller.sampleRate)) Hz, \(controller.channels) ch" : "–")
            if controller.routeIsBuiltIn {
                Label("This is the iPhone's own microphone. Connect the EP-2350's adapter: the markers only arrive through it.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.footnote)
            }
            if controller.phase != .idle {
                VStack(alignment: .leading) {
                    ProgressView(value: Double(max(0, min(1, (controller.levelDb + 80) / 80))))
                    Text(String(format: "Level %.0f dBFS", controller.levelDb)).font(.caption.monospacedDigit())
                }
            }
        }
    }

    private var gestureSection: some View {
        Section {
            HStack {
                counter("Squeeze", "press")
                counter("Release", "release")
                counter("Shake", "cancel")
                counter("Play", "tap")
            }
            ForEach(controller.gestures) { entry in
                HStack {
                    Text(entry.label).bold()
                    Spacer()
                    Text(entry.detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Text(entry.time, format: .dateTime.hour().minute().second()).font(.caption.monospacedDigit())
                }
            }
        } header: {
            HStack {
                Text("Detected markers")
                Spacer()
                Button("Clear") { controller.clearGestures() }.font(.caption)
            }
        }
    }

    private func counter(_ title: String, _ key: String) -> some View {
        VStack {
            Text("\(controller.counts[key, default: 0])").font(.title3.monospacedDigit().bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var speechSection: some View {
        Section("Speech") {
            Picker("Language", selection: $controller.localeID) {
                ForEach(controller.locales, id: \.self) { Text($0).tag($0) }
            }
            .disabled(controller.phase != .idle || controller.locales.isEmpty)
            Text(controller.modelStatus).font(.footnote).foregroundStyle(.secondary)
        }
    }
}
