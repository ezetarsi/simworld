# Estilo visual "Frontera Ocre"

Pixel art de 32 px por celda, luz desde arriba a la izquierda y contorno de color
oscuro (`#241c1c`) en vez de negro puro.

## Paleta

| Uso | Colores |
| --- | --- |
| Tinta y contornos | `#241c1c`, `#3b2f2f` |
| Madera | `#7a5230`, `#a0703c`, `#c89a5a`, `#e6c98f` |
| Hojas y pasto | `#2f5a33` a `#a3bb6c` (oliva, no verde chillón) |
| Flora alienígena | turquesa `#2f6166` a `#86c9ae` |
| Piedra (paredes y piso rocoso) | pizarra `#34333a` a `#9a948f` |
| Agua | `#1d3550` a `#9cc6d6` |
| Acentos | ocre `#f0c05a`, óxido `#b5532e`, crema `#f2e6c9` |

## Interfaz

- Paneles de cuero oscuro (`#1f1a17`) con marco de latón (`#c9a05a`).
- Texto crema `#efe3c8`, títulos dorados `#f0c05a`, letra Bahnschrift.
- Íconos pixel art a 16 px en el mundo y al doble (32 px) en la interfaz.
- El tema se arma por código en `src/client/ui_theme.gd` y se instala en el tema
  por defecto del motor (`UITheme.install`), porque los `CanvasLayer` cortan la
  herencia de temas de Godot.

## Cómo se genera el arte

Todo el arte del juego sale de `tools/gen_art.py` (Python + Pillow):

```
python tools/gen_art.py
```

Escribe en `assets/art/`: terreno, flora, construcciones, fuego, partículas,
íconos, el rastrero, las piezas de la interfaz y las capas de los colonos
(`chars/`). Los colonos se arman por capas (cuerpo, cara, ropa, pelo, barba,
sombrero, mochila) teñidas en el juego; ver `src/client/pawn_look.gd`.

`assets/art/menu_bg.png` (fondo del menú) y los sonidos de `assets/audio/` se
generaron con Higgsfield.

Las ilustraciones de las cartas de sucesos (`assets/art/events/`) también salen
de Higgsfield (modelo gpt_image_2_6, 16:9, reducidas a 960x537). Todas usan el
mismo comienzo de prompt para que combinen con el menú:

> Detailed pixel art illustration, 16-bit painterly style, warm ochre and rust
> frontier palette with olive grass, slate rocks and teal alien trees, dark ink
> outlines, light from top-left. Scene: ... No text, no UI.

Para una carta nueva: generar con ese prompt, guardar en `assets/art/events/` y
sumarla a `EventLetter.LETTERS`.

## Sonido

- `assets/audio/sfx/`: efectos (`chop`, `mine`, `hammer`, `harvest`, `hit`, `growl`,
  `tree_fall`, `event`, `alert`, `ui_click`, `ui_open`) y loops (`*_loop`: fuego,
  viento, noche).
- `assets/audio/music/`: `day`, `night` y `threat`, con fundido entre ellas.
- Si falta un archivo, el juego sigue sin ese sonido.
