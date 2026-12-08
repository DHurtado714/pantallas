# CLAUDE.md — Pantallas

Native macOS app to control TVs over ASPEED AST1520 video-over-IP (RX = TV receiver, TX = video source). Public repository. Protocol source of truth: `docs/protocolo.md`. UI tokens: `DESIGN.md`.

## Stack (do not change without asking)
Swift 6 strict concurrency, SwiftUI, Observation, no third-party dependencies. macOS 26 minimum, native Liquid Glass. Network.framework for TCP/UDP. One JSON file (`config.json`, `AppConfig`) in Application Support/Pantallas. XcodeGen (`project.yml`); logic in the local package `PantallasKit`, tested with Swift Testing. Bundle id `com.naranjo.pantallas`, App Sandbox with network client + server.

## Build and test
```
xcodegen generate
xcodebuild -scheme Pantallas -destination 'platform=macOS' -derivedDataPath .build/dd build
(cd PantallasKit && swift test)
```
`Pantallas.xcodeproj` is generated and git-ignored.

## Rules
- **Public repo:** never commit real network data (IPs, MACs, names of places or people). Examples use 10.0.0.0/8 and MACs starting with 02. `config.json` is the user's own office: git-ignored, never overwrite or delete it.
- The UI never talks to the network directly: Views -> `AppModel` -> services in `PantallasKit`.
- Never send factory reset, firmware upgrade, or any command not listed in `docs/protocolo.md`. Writes go through the one audited function in `CommandService`.
- Tests never touch the network. Live tests only when the user asks.
- UI strings in Spanish; code and comments in English.
