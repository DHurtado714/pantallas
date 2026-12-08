# Protocolo ASPEED AST1520 ("4K over IP")

Fuente de verdad: capturas de Wireshark de la app del fabricante y equipos reales (firmware **A7.1.0 Build 3104**, chip `ast1520-c-v1`). Este documento describe lo que la app implementa; el código está en `PantallasKit/Sources/PantallasKit/Protocol` y `Services`.

## Red y equipos
- Cada TV tiene un receptor (RX) y cada fuente de video un transmisor (TX), todos en la misma red.
- Hostnames: `ast3-gateway0003` (TX; los 4 dígitos son el canal) y `ast3-client<MAC>` (RX).
- El switch necesita jumbo frames (sin eso pasa el control pero no el video). El video viaja por multicast (IGMP snooping).

## Descubrimiento (solo dentro de la red local, no cruza VPN)
1. Enviar por UDP **8 bytes en cero** a `225.1.0.0:3333`.
2. Cada equipo responde por UDP al puerto **3334** de quien preguntó, con **296 bytes**:

| Offset | Largo | Contenido |
|---|---|---|
| 0 | 4 | uint32 little-endian: tipo (1 = TX, 2 = RX) |
| 8 | 32 | C-string: estado (p. ej. `s_srv_on`) |
| 40 | 64 | C-string: hostname |

Las respuestas son unicast: un listener UDP en el 3334 las recibe; no hace falta unirse al grupo multicast. La implementación acepta paquetes de 72 bytes o más.

## Control: Telnet en TCP 24
- Responder la negociación Telnet (IAC = 255): a `DO` (253) y `DONT` (254) contestar `WONT` (252); a `WILL` (251) y `WONT` (252) contestar `DONT` (254). La secuencia puede llegar partida entre dos lecturas TCP; `IAC IAC` es el byte 255 literal; las subnegociaciones (`IAC SB ... IAC SE`) se descartan.
- Esperar el texto `login:` y enviar `root\r\n` (sin contraseña). Después enviar cada comando con `\r\n` y al final `exit\r\n`. El prompt es `/ # `.
- Leer hasta que el equipo cierre la conexión o hasta **8 s**.
- Una conexión por operación, **máximo 4 simultáneas**.
- La salida trae `\r\n`. Ojo: en Swift `"\r\n"` es **un solo** `Character`, así que los parsers trabajan por líneas (`split(whereSeparator: \.isNewline)`), no con regex que dependan de `\r?\n`.

## Comandos

### Lectura
| Para qué | Comando | Notas |
|---|---|---|
| Listar toda la red de video | `node_query --dump` | Bloques separados por líneas de guiones o de `>`; líneas `CLAVE=valor`. Por nodo: `MY_IP`, `IS_HOST` (`y` = TX, `n` = RX), `MY_MAC`, `STATE`, `HOSTNAME`, `CH_SELECT_V`. **A veces un equipo no lista a todos**: se pregunta a varios y se unen. |
| Canal de un RX | `lmparam g CH_SELECT_V` | Devuelve 4 dígitos (`0003`). |
| Canal de un TX | `HOSTNAME_ID` de `lmparam dump` | |
| Firmware | `cat /etc/version` | Buscar `A7.1.0 Build 3104`. |
| Info | `lmparam dump` | `IS_HOST`, `HOSTNAME_ID`, `MY_MAC`, `IP_MODE`, `IPADDR`, `NETMASK`, `GATEWAYIP`, `ETH_LINK_STATE`, `ETH_LINK_MODE`, `MULTICAST_ON`, `JUMBO_MTU`. |
| Respaldo | `cat /etc/version`, `lmparam dump`, `astparam dump` | |

**Trampa conocida:** en un RX, `lmparam dump` trae `CH_SELECT`, que **puede no coincidir** con el canal real (se ha visto que vale `0000` y el real es `0003`). El canal siempre sale de `lmparam g CH_SELECT_V`. Un TX tiene `HOSTNAMEBYDIPSWITCH=y`.

### Escritura (una sola función auditada: `CommandService.write`)
| Para qué | Comandos |
|---|---|
| Cambiar de canal (RX: qué fuente muestra; TX: su número de canal), igual que la app del fabricante | `astparam s reset_ch_on_boot n`, `astparam save`, `e e_reconnect::XXXX`. Confirmar con `lmparam g CH_SELECT_V` |
| Reiniciar | `reboot` (a veces una TV queda en negro tras un cambio de red; otro `reboot` lo resuelve) |
| Configurar red (solo vista técnica) | `astparam s ipaddr X`, `astparam s netmask X`, `astparam s gatewayip X`, `astparam s ip_mode static`, `astparam save`, luego `reboot` |

El cambio de canal manda los tres comandos y la lectura posterior **en la misma conexión** y devuelve `confirmado` o `no coincide (pedido, actual)`.

## Reglas de seguridad
- **Nunca** enviar factory reset, upgrade de firmware ni ningún comando fuera de las tablas de arriba (`lmparam s ...` tampoco). `DeviceCommand` solo permite construir los comandos de la lista y `AllowList` revisa el texto final antes de enviarlo.
- Los comandos que escriben pasan por una sola función, piden confirmación donde corresponde (**Reiniciar fuente** y **Configurar red**, también en la API) y quedan en el log local de auditoría.
- Los tests nunca tocan la red.
- Riesgo conocido de estos equipos: aceptan Telnet como `root` sin contraseña. Ponlos en una VLAN propia y permite el puerto 24 solo desde las computadoras de control. Nunca los expongas a internet.

## Pendiente de confirmar
- Que el puerto 24 sea alcanzable por VPN (depende del router).
- Que el canal cambiado persista tras un reinicio, en RX y TX.
- Formato real de `node_query --dump` y del paquete de descubrimiento: las fixtures actuales son sintéticas.
