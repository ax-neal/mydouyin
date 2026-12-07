import Foundation

/// A frame of `WS /api/v1/events`, parsed into one case per event type (mirrors Events.kt).
public enum CoreEvent: Sendable {
    case remoteSearch(query: String, mode: String)
    case remoteOpen(source: Mode, id: String, url: String)
    case sourceAdded(kind: String, name: String)
    case proxyUpdated(proxyUrl: String)
    case remoteKey(key: String)
    case handoff(card: MediaCard, positionSec: Int, episode: Int)
    case companionChanged(paired: Bool, online: Bool, peerName: String)
    case authUpdated(mode: Mode, signedIn: Bool, account: String)
    case toast(message: String, level: ToastLevel)
    case unknown(String)

    public static func parse(_ text: String) -> CoreEvent {
        guard let data = text.data(using: .utf8),
              let frame = try? CoreJson.decoder.decode(EventFrame.self, from: data) else {
            return .unknown("malformed")
        }
        let p = frame.payload
        func field(_ key: String) -> String {
            p[key]?.stringValue ?? ""
        }
        switch frame.type {
        case "remote.search":
            return .remoteSearch(query: field("query"), mode: field("mode").isEmpty ? "all" : field("mode"))
        case "remote.open":
            let source = Mode(rawValue: field("source")) ?? .tvbox
            return .remoteOpen(source: source, id: field("id"), url: field("url"))
        case "remote.source_added":
            return .sourceAdded(kind: field("kind"), name: field("name"))
        case "remote.proxy_updated":
            return .proxyUpdated(proxyUrl: field("proxyUrl"))
        case "remote.key":
            return .remoteKey(key: field("key"))
        case "toast":
            return .toast(message: field("message"), level: ToastLevel(rawValue: field("level")) ?? .info)
        case "auth.updated":
            let mode = Mode(rawValue: field("mode")) ?? .tvbox
            let signed = (p["signedIn"]?.boolValue ?? false)
            return .authUpdated(mode: mode, signedIn: signed, account: field("account"))
        case "companion.status":
            return .companionChanged(
                paired: p["paired"]?.boolValue ?? false,
                online: p["online"]?.boolValue ?? false,
                peerName: field("peerName"),
            )
        case "companion.handoff":
            if let cardData = p["card"]?.rawData,
               let card = try? CoreJson.decoder.decode(MediaCard.self, from: cardData) {
                return .handoff(
                    card: card,
                    positionSec: p["positionSec"]?.intValue ?? 0,
                    episode: p["episode"]?.intValue ?? 0,
                )
            }
            return .unknown(frame.type)
        default:
            return .unknown(frame.type)
        }
    }
}

public enum ToastLevel: String, Codable, Sendable {
    case info, warn, error
}

private struct EventFrame: Decodable {
    let type: String
    let payload: [String: AnyCodable]
}

private extension AnyCodable {
    var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }
    var boolValue: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }
    var intValue: Int? {
        if case .int(let v) = self { return v }
        if case .double(let v) = self { return Int(v) }
        return nil
    }
    var rawData: Data? {
        try? CoreJson.encoder.encode(self)
    }
}
