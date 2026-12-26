import Foundation
import NeosDomain

/// What "Copy Diagnostics" gives: the app, where the connection stands, then the recorded events.
@MainActor
struct DiagnosticsReport {
    let state: AppState
    let isLocalNetworkDenied: Bool
    var environment = Self.environment

    var text: String {
        var lines = [
            environment,
            "Connection: \(state.connectionState.rawValue)",
            "Speakers found: \(state.discoveredDevices.count)",
        ]
        let models = Set(state.players.map(\.model).filter { !$0.isEmpty }).sorted()
        if !models.isEmpty { lines.append("Models: \(models.joined(separator: ", "))") }
        if isLocalNetworkDenied { lines.append("Local network access: denied") }
        if let error = state.discoveryError { lines.append("Last scan: \(error)") }
        lines.append("")

        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        let events = state.diagnostics.map { event in
            "[\(formatter.string(from: event.date))] [\(event.source)] \(event.message)"
        }
        return (lines + (events.isEmpty ? ["No diagnostic events"] : events)).joined(separator: "\n")
    }

    static var environment: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Neos \(version) (\(build)) on \(DeviceIdiom.name), \(ProcessInfo.processInfo.operatingSystemVersionString)"
    }
}
