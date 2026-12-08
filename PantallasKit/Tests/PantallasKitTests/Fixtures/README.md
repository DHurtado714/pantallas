# Fixtures

- `rx-*.txt`, `tx-*.txt`: Telnet transcripts (`cat /etc/version`, `lmparam dump`, `astparam dump`) recorded from real
  devices, with IP and MAC addresses replaced by example ones. Carriage returns removed.
- `node_query_dump.txt`: **SYNTHETIC**. Written from the format described in docs/protocolo.md (blocks separated by
  dashes / ">" lines with KEY=value). The real format may differ.
- The UDP discovery packet is built in `DiscoveryPacketTests` from the documented layout: **SYNTHETIC** too.
