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

## Build para Windows

Hace falta tener instaladas las plantillas de exportación de Godot 4.7.2 (en `%APPDATA%\Godot\export_templates\4.7.2.stable`). Después:

```
godot --headless --path . --export-release "Windows Desktop" build/windows/Simworld.exe
```

Queda `Simworld.exe` (con todo adentro) y `Simworld.console.exe`, que abre además una consola con el log. Para jugar con amigos, abrí el puerto 24680 UDP en el router de quien crea la partida (o usen una VPN tipo Tailscale/ZeroTier).

## Controles

WASD o flechas: mover cámara · Rueda: zoom · Botón del medio: arrastrar · Clic izquierdo: elegir colono · Clic derecho: mandarlo a esa celda.

Interfaz: arriba, una barra fina con el día y su ciclo, los recursos guardados, el próximo objetivo (clic: todos), Encarnar, la velocidad y Guardar. Abajo, los retratos de los colonos, las categorías Órdenes (Talar, Minar, Juntar, Cancelar), Zonas (Almacén, Quitar) y Construir (Pared, Piedra, Puerta, Cama, Fogata, Mesa), que abren su fila de herramientas, y las ventanas Trabajos, Investigar, Relaciones y Registro. Al elegir un colono aparece su ficha abajo a la izquierda, en tres columnas. Se arrastra con clic izquierdo; Esc o clic derecho vuelve a Elegir. El rastrero de prueba se suelta desde el ícono de la barra de arriba.

Atajos: O Órdenes, Z Zonas, B Construir, T Trabajos, I Investigar, R Relaciones, L Registro, E Encarnar, Espacio pausa, 1-3 velocidad, F5 guardado rápido. Esc cierra lo último que se abrió (herramienta, fila de herramientas, ventana grande y por último la ficha). Las ventanas grandes de abajo (Trabajos, Investigar, Relaciones y Registro) tienen la misma cabecera con su atajo y ✕, y se abre una por vez.

## Relaciones y registro

Cada colono tiene una opinión de cada otro, de -100 a 100 (Enemistad, Rivales, Conocidos, Amistad, Gran amistad). Arranca según la afinidad de sus personalidades y se mueve con lo que pasa entre ellos: cuando están cerca y despiertos charlan, se hacen chistes (que al reservado o al impaciente le pueden caer mal), se halagan, se consuelan si uno está con el ánimo bajo, se confían secretos si son amigos, debaten, discuten o se insultan. El tipo de interacción sale de la personalidad (el sociable bromea, el empático consuela, el impaciente discute, el frío insulta), del ánimo y de cómo se llevan. Cada una deja un ++, +, - o -- en cada uno (se ve flotando sobre sus cabezas) y la afinidad lo amplía o lo suaviza; el rencoroso tarda el doble en olvidar. Curar a alguien y pelear juntos contra un depredador también suman, y la muerte de un amigo duele. Tener un gran amigo o convivir con un enemigo pesa en el ánimo. La ventana Relaciones (R) muestra la tabla de opiniones y, para cada pareja, qué opina cada uno, por qué congenian o chocan y sus últimas interacciones. La ficha del colono resume con quién se lleva mejor.

Con quien quiere mucho, un colono coquetea (le pueden decir que no); con atracción y cariño de los dos lados se ponen de novios, se dan cariño seguido y les sube el ánimo, cortan si se empiezan a llevar mal y sufren mucho si el otro muere. Entre dos que se odian, una discusión puede terminar a las piñas: golpes leves para los dos y mal ánimo.

Los sucesos grandes (ola de frío, cápsula, recién llegado, plaga, depredador, una muerte, un noviazgo, una pelea) aparecen además como una carta ilustrada arriba al centro, que no pausa y se cierra con Entendido o Esc.

El Registro (L) anota todo lo que hace cada colono (trabajos, comidas, sueño, charlas, ánimo, heridas) y lo que ven del mundo: animales que entran en su vista, amanecer y anochecer, sucesos. Se filtra por colono y por tipo.

Abajo a la izquierda aparecen los últimos sucesos y las alertas fijas (quién se desangra, quién está caído, quién murió). La ficha del colono tiene una sección Salud con cada herida, su tratamiento e infección, la sangre perdida, el dolor y las capacidades.

## Modos de control

- **Supervisor** (por defecto): manejás la colonia con órdenes de área y prioridades, y podés mandar a cualquier colono que no esté encarnado.
- **Encarnado**: elegí un colono y apretá E (o "Encarnar"). La cámara lo sigue, WASD lo hace caminar y el clic derecho hace lo que corresponda en esa celda: talar, minar, recolectar, construir un plano, curar a un herido, comer o dormir en una cama; si no hay nada, camina. No toma trabajo solo, salvo comer o dormir si llega al límite. E de nuevo lo suelta.
- En cooperativo se mezclan: cada jugador puede encarnar a un colono distinto (anillo y nombre en su color) o supervisar. Un colono encarnado sólo obedece a su jugador. Si alguien se va, su colono vuelve a manejarse solo.
- La velocidad es compartida: cualquiera puede pausar (Espacio) o elegir x1, x2, x3 (teclas 1 a 3), y se avisa quién la cambió. En pausa se pueden seguir dando órdenes.

## Narrador, investigación y objetivos

- **Narrador**: desde el segundo día, cada 0,6 a 1,6 días pasa algo: rastreros (más con los días), un errante que pide quedarse, una ola de frío, una cápsula de suministros o una plaga de hongos en los arbustos. Después de dos amenazas seguidas viene un respiro. `--no-events` lo apaga.
- **Investigación**: construí una "Mesa invest.", elegí un proyecto en el panel "Investigación" y los colonos con el trabajo "Investigar" suman puntos (según su Intelecto). Proyectos: Herramientas de piedra (talar y minar +25%), Medicina herbal (tratamientos +15%) y Albañilería (habilita la pared de piedra).
- **Objetivos**: arriba a la izquierda, una guía de qué hacer (fogata, camas, comida, investigar, sobrevivir 7 días).

## Guardar y cargar

- Sólo el anfitrión (o el servidor) guarda. "Guardar" crea una partida nueva con fecha, F5 guarda rápido y cada día de juego se autoguarda.
- Las partidas quedan en `%APPDATA%\Godot\app_userdata\Simworld\saves` y aparecen en el menú principal para cargarlas. Servidor dedicado: `--load=ruta.sav`.
- Al cargar, cada colono vuelve a decidir qué hacer y nadie queda encarnado.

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
- `--kit`: arranca con comida y madera (como "Partida nueva" del menú).
- `--show-research`: abre el panel de investigación al arrancar.
- `--test-possess` (cliente o anfitrión): encarna a un colono, le hace talar un árbol y lo suelta; cierra con 0 si todo anduvo.
- `--possess-first` (anfitrión): arranca encarnando al primer colono.
- `--name=Nombre`: nombre del jugador (se ve en el colono que encarna).
- `--select-wounded`: antes de la captura elige al colono más herido y le centra la cámara.
- `--test-ui` (anfitrión): 120 clics en la barra de abajo (categorías, ventanas, colonos, Esc) verificando que ningún panel se salga de la pantalla.
- `--open-panel=relaciones|registro|trabajos|investigar`: abre esa ventana al arrancar.
- `--letter=frio|capsula|recien_llegado|plaga|rastrero|muerte|noviazgo|pelea`: muestra esa carta al arrancar.
- `--demo` (anfitrión o servidor): arma una colonia de ejemplo con recolección, tala, almacén, fogata y camas.

Los logs quedan en la consola y en `user://logs/godot.log`
(en Windows: `%APPDATA%\Godot\app_userdata\Simworld\logs`).

## Gráficos y sonido

Estilo "Frontera Ocre": ver [docs/estilo.md](docs/estilo.md). El arte se regenera con
`python tools/gen_art.py`. Rueda del mouse: zoom por niveles fijos (0,5x a 4x).

Para capturas: `--showcase` arma una base de muestra y `--zoom=N` fija el zoom inicial.
