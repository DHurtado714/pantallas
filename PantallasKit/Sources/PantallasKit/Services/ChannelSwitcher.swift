import Foundation

/// What the UI shows on a screen card while or after an operation.
public enum ScreenOperationState: Sendable, Equatable {
    case idle, changing, changed, noResponse, failed, rebooting
}

public struct ChannelSwitchRequest: Sendable, Equatable {
    public var host: IPv4Address
    public var previous: Channel?
    public init(host: IPv4Address, previous: Channel?) { self.host = host; self.previous = previous }
}

/// What a batch changed, so it can be undone.
public struct SwitchBatch: Sendable, Equatable {
    public var target: Channel
    public var requests: [ChannelSwitchRequest]
}

/// Runs the same operation on several screens, reporting per-screen progress.
/// Concurrency is bounded by the `CommandService` connection limiter (4).
public actor ChannelSwitcher {
    private let commands: CommandService

    public init(commands: CommandService) { self.commands = commands }

    public func switchChannel(
        _ requests: [ChannelSwitchRequest], to target: Channel,
        onUpdate: @escaping @Sendable (IPv4Address, ScreenOperationState) -> Void
    ) async -> (batch: SwitchBatch, states: [IPv4Address: ScreenOperationState]) {
        let states = await run(requests.map { ($0.host, target) }, onUpdate: onUpdate)
        return (SwitchBatch(target: target, requests: requests), states)
    }

    /// Puts every screen of the batch back on its previous channel (screens with unknown previous channel are skipped).
    public func revert(
        _ batch: SwitchBatch, onUpdate: @escaping @Sendable (IPv4Address, ScreenOperationState) -> Void
    ) async -> [IPv4Address: ScreenOperationState] {
        await run(batch.requests.compactMap { r in r.previous.map { (r.host, $0) } }, onUpdate: onUpdate)
    }

    /// Reboots screens. Successful hosts stay `.rebooting` (the caller clears it after the device is back).
    public func reboot(
        hosts: [IPv4Address], onUpdate: @escaping @Sendable (IPv4Address, ScreenOperationState) -> Void
    ) async -> [IPv4Address: ScreenOperationState] {
        let commands = self.commands
        return await withTaskGroup(of: (IPv4Address, ScreenOperationState).self) { group in
            for host in hosts {
                group.addTask {
                    onUpdate(host, .rebooting)
                    do {
                        try await commands.rebootScreen(host: host)
                        return (host, .rebooting)
                    } catch {
                        let state = Self.state(for: error)
                        onUpdate(host, state)
                        return (host, state)
                    }
                }
            }
            var result: [IPv4Address: ScreenOperationState] = [:]
            for await (host, state) in group { result[host] = state }
            return result
        }
    }

    private func run(
        _ items: [(IPv4Address, Channel)], onUpdate: @escaping @Sendable (IPv4Address, ScreenOperationState) -> Void
    ) async -> [IPv4Address: ScreenOperationState] {
        let commands = self.commands
        return await withTaskGroup(of: (IPv4Address, ScreenOperationState).self) { group in
            for (host, channel) in items {
                group.addTask {
                    onUpdate(host, .changing)
                    let state: ScreenOperationState
                    do {
                        switch try await commands.changeChannel(host: host, to: channel) {
                        case .confirmed: state = .changed
                        case .mismatch: state = .failed
                        }
                    } catch {
                        state = Self.state(for: error)
                    }
                    onUpdate(host, state)
                    return (host, state)
                }
            }
            var result: [IPv4Address: ScreenOperationState] = [:]
            for await (host, state) in group { result[host] = state }
            return result
        }
    }

    private static func state(for error: Error) -> ScreenOperationState {
        switch error as? PantallasError {
        case .noLoginPrompt, .connectionFailed: .noResponse
        default: .failed
        }
    }
}
