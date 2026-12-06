# Simworld

Simulador de colonia 2D, multiplayer cooperativo en la misma colonia, hecho en Godot 4.7.

Documento de diseño: https://claude.ai/artifact/5h5CcEmonQyaj6Wv1PEDF5

## Estructura

| Carpeta | Qué hay |
| --- | --- |
| `src/sim` | Simulación pura: reloj de tick fijo (20 ticks/s a x1), sistemas, aleatoriedad por semilla. Sin nodos visuales. |
| `src/sim/world` | Mapa de tiles y su generación por semilla. |
| `src/client` | Lo que ve cada jugador: copia del estado, mapa, colonos y cámara. |
| `src/data` | Carga de definiciones (`Defs`). |
| `src/net` | Red (`Net`): servidor autoritativo sobre ENet. |
| `src/core` | Utilidades (`Log`). |
| `data/defs` | Definiciones en JSON: rasgos, materiales, etc. Cada entrada tiene un `id` único. |
| `tests` | Pruebas sin pantalla. |

## Cómo correr

Reemplazá `godot` por la ruta a tu ejecutable de Godot 4.7 (en Windows, `Godot_v4.7.2-stable_win64_console.exe` muestra los logs en la consola).

```bash
# Pruebas
godot --headless --path . -s res://tests/run_tests.gd

# Servidor dedicado (puerto 24680 por defecto)
godot --headless --path . -- --server --seed=42

# Cliente que se conecta
godot --path . -- --connect=127.0.0.1 --name=Eze

# Anfitrión (servidor + pantalla)
godot --path . -- --host
```

## Controles

WASD o flechas: mover cámara · Rueda: zoom · Botón del medio: arrastrar · Clic izquierdo: elegir colono · Clic derecho: mandarlo a esa celda.

Barra de herramientas (abajo): Talar, Minar, Recolectar, Cancelar, Almacén, Quitar almacén, Pared (marca el borde del área), Puerta, Cama, Fogata. Se arrastra con clic izquierdo; Esc o clic derecho vuelve a Seleccionar. "Trabajos" abre la grilla de prioridades (1 = primero, — = no lo hace). "Rastrero (prueba)" suelta un depredador en el borde del mapa.

Abajo a la izquierda aparecen los últimos sucesos y las alertas fijas (quién se desangra, quién está caído, quién murió). La ficha del colono tiene una sección Salud con cada herida, su tratamiento e infección, la sangre perdida, el dolor y las capacidades.

## Salud y combate

- Cada herida (corte, contusión, fractura) cae en una parte del cuerpo. Los cortes sangran; perder mucha sangre o tener mucho dolor deja al colono caído, y si pierde toda la sangre o se destruye la cabeza o el torso, muere.
- Curar (trabajo "Curar") venda la herida: la calidad depende de la habilidad de medicina, si el paciente está en su cama y si se cura a sí mismo. Un compañero caído o desangrándose es urgente: quien puede curar deja lo que hace.
- Las heridas abiertas se pueden infectar: la infección compite con las defensas del cuerpo, y una herida tratada se defiende mejor. Las heridas graves dejan cicatriz.
- Los colonos que pueden pelear (no cobardes, sin "combate" deshabilitado) salen a enfrentar a un depredador que caza cerca. El rastrero huye malherido o muere y deja carne.

## Pruebas automáticas

- `--quit-after-ticks=N` (servidor) y `--quit-after-seconds=N` (cualquiera) cierran solos.
- `--test-move` (cliente): manda a un colono a una celda cercana y cierra con código 0 cuando llega, o 2 si no llegó a tiempo.
- `--test-work` (cliente o anfitrión): marca 3 árboles para talar, un almacén de 3x3 y 2 paredes; cierra con 0 cuando las paredes están construidas.
- `--speed=1..3` (servidor o anfitrión): velocidad inicial.
- `--screenshot=ruta.png` y `--screenshot-after=N`: guarda una captura (por defecto a los 3 segundos).
- `--show-work`: abre la grilla de prioridades al arrancar.
- `--start-hour=H`: hora del día al empezar (por defecto 6).
- `--test-predator` (cliente): suelta un rastrero y cierra con 0 cuando ya no está (muerto o huido), informando heridas y sucesos.
- `--predator-at=N` (servidor o anfitrión): suelta un rastrero en el tick N.
- `--select-wounded`: antes de la captura elige al colono más herido y le centra la cámara.
- `--demo` (anfitrión o servidor): arma una colonia de ejemplo con recolección, tala, almacén, fogata y camas.

Los logs quedan en la consola y en `user://logs/godot.log`
(en Windows: `%APPDATA%\Godot\app_userdata\Simworld\logs`).
