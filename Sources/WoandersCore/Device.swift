import Foundation

public struct Device: Equatable, Sendable {
    public enum Transport: String, Sendable {
        case usb, wifi, unknown
    }

    public let id: String
    public let name: String
    public let model: String
    public let osVersion: String
    /// nil when no connection is known, for example when the iPhone is out of reach.
    public let transport: Transport?
    public let isPaired: Bool
    public let isDeveloperModeEnabled: Bool

    public init(id: String, name: String, model: String, osVersion: String, transport: Transport?,
                isPaired: Bool, isDeveloperModeEnabled: Bool) {
        self.id = id
        self.name = name
        self.model = model
        self.osVersion = osVersion
        self.transport = transport
        self.isPaired = isPaired
        self.isDeveloperModeEnabled = isDeveloperModeEnabled
    }
}

/// Decodes the `properties` dictionary of `devicectl list devices`. The older
/// `deviceProperties`, `hardwareProperties` and `connectionProperties` are deprecated by Apple.
struct DeviceListOutput: Decodable {
    struct Result: Decodable { let devices: [Entry] }

    struct Entry: Decodable {
        let identifier: String
        let properties: Properties
    }

    struct Properties: Decodable {
        struct Connection: Decodable {
            let pairingState: String?
            let transportType: String?
        }
        struct Hardware: Decodable {
            let fidelity: String?
            let marketingName: String?
            let productFamily: String?
        }
        struct Software: Decodable {
            struct Version: Decodable { let stringValue: String }
            let osVersionNumber: Version?
        }
        struct State: Decodable {
            /// Encoded as an object with a single key, "enabled" or "disabled".
            struct DeveloperMode: Decodable {
                let isEnabled: Bool
                private enum CodingKeys: String, CodingKey { case enabled }
                init(from decoder: Decoder) throws {
                    isEnabled = (try? decoder.container(keyedBy: CodingKeys.self).contains(.enabled)) ?? false
                }
            }
            let name: String?
            let developerModeStatus: DeveloperMode?
        }
        let connection: Connection?
        let hardware: Hardware?
        let software: Software?
        let state: State?
    }

    let result: Result

    /// Physical iPhones only: no simulators, no watches.
    static func iPhones(from data: Data) throws -> [Device] {
        try JSONDecoder().decode(Self.self, from: data).result.devices.compactMap { entry in
            let properties = entry.properties
            guard properties.hardware?.fidelity == "physical",
                  properties.hardware?.productFamily == "iPhone" else { return nil }
            let transport: Device.Transport? = switch properties.connection?.transportType {
            case "wired": .usb
            case "localNetwork": .wifi
            case nil: nil
            default: .unknown
            }
            return Device(
                id: entry.identifier,
                name: properties.state?.name ?? "iPhone",
                model: properties.hardware?.marketingName ?? "iPhone",
                osVersion: properties.software?.osVersionNumber?.stringValue ?? "?",
                transport: transport,
                isPaired: properties.connection?.pairingState == "paired",
                isDeveloperModeEnabled: properties.state?.developerModeStatus?.isEnabled ?? false
            )
        }
    }
}
