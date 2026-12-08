import Foundation

/// Pure validation of a static network configuration typed by the user. No I/O.
public enum NetworkSettingsValidator {
    public enum Field: String, Sendable, Hashable { case ip, netmask, gateway }

    public struct Issue: Sendable, Hashable {
        public enum Severity: Sendable, Hashable { case error, warning }
        public var field: Field
        public var severity: Severity
        public var message: String
    }

    public struct Result: Sendable, Equatable {
        public var settings: NetworkSettings?
        public var issues: [Issue]

        public var errors: [Issue] { issues.filter { $0.severity == .error } }
        public var warnings: [Issue] { issues.filter { $0.severity == .warning } }
        /// True when `settings` can be applied (warnings do not block).
        public var isValid: Bool { settings != nil && errors.isEmpty }
        public func issues(for field: Field) -> [Issue] { issues.filter { $0.field == field } }
    }

    /// Mask with only leading one bits (255.255.240.0), not 0.0.0.0 and not 255.255.255.255.
    public static func isContiguousMask(_ mask: IPv4Address) -> Bool {
        let value = mask.rawValue
        guard value != 0, value != UInt32.max else { return false }
        let inverted = ~value
        return inverted & (inverted &+ 1) == 0
    }

    public static func validate(ip ipText: String, netmask maskText: String, gateway gatewayText: String,
                                office: Subnet? = nil, usualGateway: IPv4Address? = nil) -> Result {
        var issues: [Issue] = []
        func parse(_ text: String, _ field: Field, _ name: String) -> IPv4Address? {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                issues.append(Issue(field: field, severity: .error, message: "Escribe \(name)."))
                return nil
            }
            guard let value = IPv4Address(trimmed) else {
                issues.append(Issue(field: field, severity: .error, message: "Formato no válido (por ejemplo 10.0.0.10)."))
                return nil
            }
            return value
        }
        let ip = parse(ipText, .ip, "la dirección IP")
        let mask = parse(maskText, .netmask, "la máscara")
        let gateway = parse(gatewayText, .gateway, "el gateway")

        var maskOK = false
        if let mask {
            if isContiguousMask(mask) { maskOK = true } else {
                issues.append(Issue(field: .netmask, severity: .error, message: "La máscara no es válida (por ejemplo 255.255.240.0)."))
            }
        }
        if let ip, let mask, maskOK {
            let network = ip.rawValue & mask.rawValue
            let broadcast = network | ~mask.rawValue
            if ip.rawValue == network {
                issues.append(Issue(field: .ip, severity: .error, message: "Es la dirección de la red, no la de un equipo."))
            } else if ip.rawValue == broadcast {
                issues.append(Issue(field: .ip, severity: .error, message: "Es la dirección de difusión (broadcast), no la de un equipo."))
            }
            if let gateway {
                if gateway.rawValue & mask.rawValue != network {
                    issues.append(Issue(field: .gateway, severity: .error, message: "El gateway debe estar en la misma red que la IP."))
                } else if gateway == ip {
                    issues.append(Issue(field: .gateway, severity: .error, message: "El gateway no puede ser la misma IP del equipo."))
                } else if gateway.rawValue == network || gateway.rawValue == broadcast {
                    issues.append(Issue(field: .gateway, severity: .error, message: "El gateway no puede ser la dirección de red ni de difusión."))
                }
            }
        }
        // Warnings only when the field itself parsed and has no error.
        func hasError(_ field: Field) -> Bool { issues.contains { $0.field == field && $0.severity == .error } }
        if let ip, !hasError(.ip), let office, !office.contains(ip) {
            issues.append(Issue(field: .ip, severity: .warning, message: "Esta IP está fuera de la red de la oficina (\(office))."))
        }
        if let gateway, !hasError(.gateway), let usualGateway, gateway != usualGateway {
            issues.append(Issue(field: .gateway, severity: .warning, message: "El gateway habitual de la oficina es \(usualGateway)."))
        }
        var settings: NetworkSettings?
        if let ip, let mask, let gateway { settings = NetworkSettings(ip: ip, netmask: mask, gateway: gateway) }
        return Result(settings: settings, issues: issues)
    }
}
