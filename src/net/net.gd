extends Node
## Red: servidor autoritativo sobre ENet con la API multijugador de Godot.
## Los clientes mandan órdenes; el servidor simula y manda el estado.

signal status_changed(text: String)
signal player_joined(peer_id: int, player_name: String)
signal player_left(peer_id: int)
signal snapshot_received(snapshot: Dictionary)
signal tick_received(tick_count: int, state: Dictionary, pawn_changes: Array, animals: Array)
signal world_changes_received(changes: Array)
signal pawn_status_received(status: Array)
signal command_received(peer_id: int, cmd: Dictionary)
signal command_rejected(reason: String)

const DEFAULT_PORT := 24680
const MAX_PLAYERS := 4
const PROTOCOL_VERSION := 6

var players: Dictionary = {}  # peer_id -> nombre
var local_name: String = "Jugador"


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func host(port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		Log.error("net", "No se pudo abrir el servidor en el puerto %d (error %d)" % [port, err])
		return err
	multiplayer.multiplayer_peer = peer
	Log.info("net", "Servidor escuchando en el puerto %d (máx. %d jugadores)" % [port, MAX_PLAYERS])
	status_changed.emit("Servidor en puerto %d" % port)
	return OK


func join(address: String, port: int = DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		Log.error("net", "No se pudo conectar a %s:%d (error %d)" % [address, port, err])
		return err
	multiplayer.multiplayer_peer = peer
	Log.info("net", "Conectando a %s:%d..." % [address, port])
	status_changed.emit("Conectando a %s:%d..." % [address, port])
	return OK


func is_online() -> bool:
	return multiplayer.multiplayer_peer != null \
		and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer


func is_server() -> bool:
	return is_online() and multiplayer.is_server()


# --- Del servidor a los clientes ---

func send_snapshot(peer_id: int, snapshot: Dictionary) -> void:
	_receive_snapshot.rpc_id(peer_id, snapshot)


func broadcast_tick(tick_count: int, state: Dictionary, pawn_changes: Array, animals: Array) -> void:
	for peer_id in players:
		_receive_tick.rpc_id(peer_id, tick_count, state, pawn_changes, animals)


func broadcast_pawn_status(status: Array) -> void:
	for peer_id in players:
		_receive_pawn_status.rpc_id(peer_id, status)


func broadcast_world_changes(changes: Array) -> void:
	for peer_id in players:
		_receive_world_changes.rpc_id(peer_id, changes)


func reject_command(peer_id: int, reason: String) -> void:
	if peer_id == 1:
		command_rejected.emit(reason)
	else:
		_command_rejected.rpc_id(peer_id, reason)


@rpc("authority", "call_remote", "reliable")
func _receive_snapshot(snapshot: Dictionary) -> void:
	Log.info("net", "Foto de la partida recibida (tick %d)" % snapshot.get("tick", 0))
	snapshot_received.emit(snapshot)


@rpc("authority", "call_remote", "unreliable_ordered")
func _receive_tick(tick_count: int, state: Dictionary, pawn_changes: Array, animals: Array) -> void:
	tick_received.emit(tick_count, state, pawn_changes, animals)


@rpc("authority", "call_remote", "reliable")
func _receive_pawn_status(status: Array) -> void:
	pawn_status_received.emit(status)


@rpc("authority", "call_remote", "reliable")
func _receive_world_changes(changes: Array) -> void:
	world_changes_received.emit(changes)


@rpc("authority", "call_remote", "reliable")
func _command_rejected(reason: String) -> void:
	Log.warn("net", "El servidor rechazó la orden: " + reason)
	command_rejected.emit(reason)


# --- Del cliente al servidor ---

## Manda una orden al servidor. En el anfitrión se procesa directo.
func send_command(cmd: Dictionary) -> void:
	if is_server():
		command_received.emit(1, cmd)
	elif is_online():
		_submit_command.rpc_id(1, cmd)


@rpc("any_peer", "call_remote", "reliable")
func _submit_command(cmd: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if not players.has(sender):
		return
	command_received.emit(sender, cmd)


@rpc("any_peer", "call_remote", "reliable")
func _hello(player_name: String, protocol: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if protocol != PROTOCOL_VERSION:
		Log.warn("net", "Peer %d con protocolo %d (esperado %d): desconectado" % [sender, protocol, PROTOCOL_VERSION])
		multiplayer.multiplayer_peer.disconnect_peer(sender)
		return
	players[sender] = player_name
	Log.info("net", "Se unió '%s' (peer %d). Jugadores: %d" % [player_name, sender, players.size()])
	player_joined.emit(sender, player_name)


# --- Eventos de conexión ---

func _on_peer_connected(peer_id: int) -> void:
	Log.debug("net", "Peer conectado: %d" % peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	if players.erase(peer_id):
		Log.info("net", "Se fue el peer %d. Jugadores: %d" % [peer_id, players.size()])
		player_left.emit(peer_id)


func _on_connected_to_server() -> void:
	Log.info("net", "Conectado al servidor como peer %d" % multiplayer.get_unique_id())
	status_changed.emit("Conectado")
	_hello.rpc_id(1, local_name, PROTOCOL_VERSION)


func _on_connection_failed() -> void:
	Log.error("net", "Falló la conexión al servidor")
	multiplayer.multiplayer_peer = null
	status_changed.emit("Falló la conexión")


func _on_server_disconnected() -> void:
	Log.warn("net", "Se cortó la conexión con el servidor")
	multiplayer.multiplayer_peer = null
	status_changed.emit("Desconectado del servidor")
