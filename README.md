# Simworld

Simulador de colonia 2D, multiplayer cooperativo en la misma colonia, hecho en Godot 4.7.

Documento de diseño: https://claude.ai/artifact/5h5CcEmonQyaj6Wv1PEDF5

## Estructura

| Carpeta | Qué hay |
| --- | --- |
| `src/sim` | Simulación pura: reloj de tick fijo (20 ticks/s a x1), sistemas, aleatoriedad por semilla. Sin nodos visuales. |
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

Para pruebas automáticas: `--quit-after-ticks=N` (servidor) y `--quit-after-seconds=N` (cualquiera) cierran solos.

Los logs quedan en la consola y en `user://logs/godot.log`
(en Windows: `%APPDATA%\Godot\app_userdata\Simworld\logs`).
