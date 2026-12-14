import Foundation

extension EngineStatus {
    var summary: String {
        switch self {
        case .notConfigured: "Not set up"
        case .stopped: "Stopped"
        case .starting: "Starting…"
        case .notPaired: "Needs pairing"
        case .ready: "Ready"
        case .expired: "Build expired: download a newer Soloist"
        case .failed(let message): message
        }
    }
}
