# Pantallas

App nativa de macOS (SwiftUI) para cambiar qué fuente ve cada TV en una red de video sobre IP con extensores ASPEED AST1520 ("4K over IP"): cada TV tiene un receptor (RX) y cada fuente de video un transmisor (TX).

**[Página de instalación](https://dhurtado714.github.io/pantallas/)** · [Releases](https://github.com/DHurtado714/pantallas/releases)

## Instalar
Necesitas macOS 26 o posterior.

```sh
brew tap dhurtado714/pantallas https://github.com/DHurtado714/pantallas
brew install --cask dhurtado714/pantallas/pantallas
```

o bien

```sh
curl -fsSL https://raw.githubusercontent.com/DHurtado714/pantallas/main/install.sh | sh
```

La app no está notarizada por Apple. Ambas opciones le quitan la marca de cuarentena; si la descargas a mano, permítela en Ajustes del Sistema › Privacidad y seguridad.

## Qué hace
Pantallas por piso (tarjetas, lista o plano), cambio de fuente en uno o varios TV con deshacer, escenas con atajos y barra de menú, configuración de red y respaldo de los equipos, y un modo demo (`-demo`).

## Configuración
Todo (ajustes, red, nombres, escenas y plano) se guarda en un solo archivo:

```
~/Library/Containers/com.naranjo.pantallas/Data/Library/Application Support/Pantallas/config.json
```

Se edita desde la app (Ajustes › Datos › Mostrar en Finder para verlo). Para prepararlo a mano, parte de [`config.example.json`](config.example.json) y copia tu versión con la app cerrada. Tu `config.json` contiene el mapa de tu red: git lo ignora, no lo subas.

## Seguridad
- Los extensores aceptan Telnet como `root` sin contraseña. Ponlos en una red separada y nunca los expongas a internet.
- La app solo envía los comandos de [`docs/protocolo.md`](docs/protocolo.md); las escrituras quedan en un log de auditoría local.
- Versión temprana: el transporte Telnet y la búsqueda por multicast aún no se han verificado contra equipos reales.

## Desarrollo
Xcode 26 y [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
xcodebuild -scheme Pantallas -destination 'platform=macOS' -derivedDataPath .build/dd build
(cd PantallasKit && swift test)   # sin red
tools/run-demo.sh                 # oficina simulada
```

Para publicar una versión: `git tag v0.2.0 && git push origin v0.2.0`. El workflow compila, crea el release y actualiza el cask.

## Licencia
[MIT](LICENSE). Sin relación con ASPEED Technology.
