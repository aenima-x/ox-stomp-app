# OX Stomp para Mac

App nativa para controlar un UA OX Stomp por USB-C. No es un producto de Universal Audio.

    ./build.sh                       # crea "dist/OX Stomp.app" (basta con las Command Line Tools)
    swift run oxcheck                # comprobaciones sin pedal
    swift run oxcheck --live         # prueba con el pedal: cambia y restaura
    OX_SELFTEST=1 OX_SNAPSHOT=/tmp "dist/OX Stomp.app/Contents/MacOS/OxStomp"

- `Sources/OxKit`: protocolo (COBS + CRC7, Protobuf, rutas JSON) y puerto serie.
- `Sources/OxStomp`: interfaz SwiftUI. No usa `@State`: esa macro solo viene con Xcode.
- Gráficos: perillas y curvas se dibujan por código. Las cajas y los micros son modelos 3D propios (`art/scene.metal`),
  renderizados a `art/images`; no hay material de UA. Para rehacerlos (unos minutos de GPU):
  `swiftc -O "$PWD/art/render.swift" -o /tmp/render && /tmp/render art/images 350`
  La curva del EQ es una aproximación calculada con los valores mostrados, no una medición.
- `OX_DEMO=research/nodes.json` abre la app con datos grabados, sin tocar el pedal. El volcado no está en el repo porque lleva
  el identificador del pedal; se genera con `cd research && python3 crawl.py .`
- `research`: cliente Python y volcados con los que se descifró el protocolo.

`WritePolicy` (OxClient.swift) limita lo que se puede escribir. Firmware, registro, reinicio, carpetas e
importación de presets están bloqueados. Los presets de fábrica no se pueden reemplazar, renombrar ni borrar.

Presets (órdenes POST en 4718, `/presets/devices/ox-stomp/…`):
- `save_as` `{session_uid, name, path}` (`path` = `user_root`; si el nombre existe, el pedal añade `_1`).
- `save` `{session_uid, preset_uid}`, `rename` `{uid, name}`, `delete` `{uid}`.
- El bypass silencia las salidas y ese silencio se graba con el preset: por eso la app quita el bypass un
  instante al guardar.
- Perilla RIG: `/panel/emperor_state/rig_uid_1`…`6` (id del preset). Si es la posición en uso, el pedal lo carga al
  momento. Rigs A a D: `rig_A_index`…`rig_D_index` (posición 0 a 5), se aplica en la siguiente pisada. El pedal no
  valida estos valores; lo hace `WritePolicy.allowsValue`.
- El pedal avisa de los cambios a todos los clientes menos al que escribe. Un cliente que se va sin despedirse
  (gateway 5) sigue suscrito.
- `backup/` (solo local): ajustes de los tres presets de usuario que había antes de añadir el guardado.

Si el pedal responde `device.database_error` (fallo pasajero), la app reintenta. Los rechazos quedan en
`~/Library/Logs/OX Stomp.log`, con la orden y el error.

El puerto se abre en exclusiva: cierra UA Connect si va a usar el pedal, y viceversa.
