# Design system

Source of truth: the code (`Pantallas/Theme.swift` for the app, the `<style>` block of `site/index.html` for the page).

## App (SwiftUI, macOS 26, native Liquid Glass)
| Token | Light | Dark | Use |
|---|---|---|---|
| `content` | #FFFFFF | #2B2B2B | content background |
| `separator` | primary 10% | primary 10% | hairlines |
| `control` / `control2` | primary 6% / 9% | same | control fills |
| `thumbDark` | #1C1C1E | #111113 | TV thumbnail, on |
| `thumbOff` | #E5E5EA | #3A3A3C | TV thumbnail, off |
| `source(1)` | #5856D6 | #5E5CE6 | first source |
| `source(2)` | #30B0C7 | #40C8E0 | second source |
| `source(3)` | #FF9F0A | #FFB340 | third source |

- Type: system text styles only (`title3`, `body`, `callout`, `caption`). IPs use monospaced digits.
- Glass: `glassEffect`, `GlassEffectContainer`, `.buttonStyle(.glass / .glassProminent)`. Never fake it with fills.
- Layout: sidebar, content (grid, table or floor plan), inspector; a floating bar for multiple selection.
- Settings: grouped `Form` with tabs General, Red, Datos. Each section has a header and, if needed, a footer.
- States: success green, warning orange, error red, always with an SF Symbol.

## Landing page
- Tokens as CSS variables: `--bg`, `--text`, `--text2`, `--card`, `--sep`, `--accent` (#5856D6 / #8785FF).
- One 720 px column, system font, pill buttons (999 px radius), cards with 12 px radius, no shadows.
- App icon: drawn by `tools/make-icon.swift` (violet tile, white screen with a play mark).
