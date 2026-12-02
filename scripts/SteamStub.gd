extends Node

# 联机兼容层。
# 用 Godot 内置 ENet 取代 Steam 的 P2P 与大堂，对上层（LobbyManager、PacketManager 等）
# 提供与 GodotSteam 同名的接口与信号。
# 连接方式支持局域网与直连（P2P 需主机端口可达）。

const DEFAULT_PORT := 11919
const MAX_CLIENTS := 7
const BROADCAST_PORT := 11920
const SIGNAL_MAGIC := "IGLSIG1:"
const CONNECT_TIMEOUT_SEC := 8.0

const P2P_SEND_UNRELIABLE := 0
const P2P_SEND_UNRELIABLE_NO_DELAY := 1
const P2P_SEND_RELIABLE := 2
const P2P_SEND_WITH_BUFFER := 3
const P2P_SEND_RELIABLE_WITH_BUFFER := 4

const LOBBY_TYPE_PUBLIC := 1
const LOBBY_TYPE_FRIENDS_ONLY := 2
const LOBBY_TYPE_PRIVATE := 3
const LOBBY_TYPE_INVISIBLE := 4

const CHAT_ROOM_ENTER_RESPONSE_SUCCESS := 1
const CHAT_ROOM_ENTER_RESPONSE_DOESNT_EXIST := 2
const CHAT_ROOM_ENTER_RESPONSE_NOT_ALLOWED := 3
const CHAT_ROOM_ENTER_RESPONSE_FULL := 4
const CHAT_ROOM_ENTER_RESPONSE_ERROR := 5
const CHAT_ROOM_ENTER_RESPONSE_BANNED := 6
const CHAT_ROOM_ENTER_RESPONSE_LIMITED := 7
const CHAT_ROOM_ENTER_RESPONSE_CLAN_DISABLED := 8
const CHAT_ROOM_ENTER_RESPONSE_COMMUNITY_BAN := 9
const CHAT_ROOM_ENTER_RESPONSE_MEMBER_BLOCKED_YOU := 10
const CHAT_ROOM_ENTER_RESPONSE_YOU_BLOCKED_MEMBER := 11

const CHAT_MEMBER_STATE_CHANGE_ENTERED := 1
const CHAT_MEMBER_STATE_CHANGE_LEFT := 2
const CHAT_MEMBER_STATE_CHANGE_DISCONNECTED := 3
const CHAT_MEMBER_STATE_CHANGE_KICKED := 4
const CHAT_MEMBER_STATE_CHANGE_BANNED := 5

const LOBBY_DISTANCE_FILTER_CLOSE := 1
const LOBBY_DISTANCE_FILTER_DEFAULT := 2
const LOBBY_DISTANCE_FILTER_FAR := 3
const LOBBY_DISTANCE_FILTER_WORLDWIDE := 4

const LEADERBOARD_DATA_REQUEST_GLOBAL := 1
const LEADERBOARD_DATA_REQUEST_GLOBAL_AROUND_USER := 2
const LEADERBOARD_DATA_REQUEST_FRIENDS := 3

signal leaderboard_find_result(handle: int, found: bool)
signal leaderboard_score_uploaded(success: int, score: int)
signal leaderboard_scores_downloaded(message: String, scores: Array)
signal lobby_match_list(lobbies: Array)

signal lobby_created(connect: int, lobby_id: int)
signal lobby_joined(lobby_id: int, permissions: int, locked: bool, response: int)
signal lobby_chat_update(lobby_id: int, change_id: int, making_change_id: int, chat_state: int)
signal join_requested(lobby_id: int, friend_id: int)
signal persona_state_change(steam_id: int, flag: int)
signal p2p_session_request(remote_id: int)
signal p2p_session_connect_fail(steam_id: int, session_error: int)

var HOST_ID := 0
var STEAM_ID := 0
var LOBBY_ID := 0
var LOBBY_MEMBERS : Array = []
var USER_ID_LIST_TO_IGNORE : Array = []
var ONLINE := false
var LOBBY_INVITE_ARG := false
var lobby_player_limit := 4
var is_lobby_friends_only := true
var PACKET_READ_LIMIT := 32
var lobby_is_locked := false

var _peer : ENetMultiplayerPeer
var _is_host := false
var _joined := false
var _client_state := "idle"
var _connect_started_at := 0
var _packet_queue : Array = []
var _peer_to_id : Dictionary = {}
var _id_to_peer : Dictionary = {}
var _name_by_id : Dictionary = {}
var _next_member_id := 2
var _broadcast_udp : PacketPeerUDP
var _broadcast_timer := 0.0
var _profile : ConfigFile
var _lan_rooms : Dictionary = {}
var _lan_listener : PacketPeerUDP

func _ready() -> void:
	ONLINE = true
	_load_profile()

func _ensure_lan_listener() -> void:
	if _lan_listener != null:
		return
	_lan_listener = PacketPeerUDP.new()
	_lan_listener.set_broadcast_enabled(true)
	var bind_err := _lan_listener.bind(BROADCAST_PORT)
	if bind_err != OK:
		print("net: lan listener bind failed: ", bind_err)
		_lan_listener = null

# ---------------------------------------------------------------- 玩家资料

func _load_profile() -> void:
	_profile = ConfigFile.new()
	_profile.load("user://mp_profile.cfg")

func get_player_name() -> String:
	return str(_profile.get_value("player", "name", ""))

func set_player_name(new_name: String) -> void:
	var clean := new_name.strip_edges()
	if clean == "":
		return
	_profile.set_value("player", "name", clean)
	_profile.save("user://mp_profile.cfg")
	if LOBBY_ID > 0 and STEAM_ID > 0:
		_name_by_id[STEAM_ID] = clean
		for this_member in LOBBY_MEMBERS:
			if this_member["steam_id"] == STEAM_ID:
				this_member["steam_name"] = clean
		_sync_members()

func has_player_name() -> bool:
	return get_player_name() != ""

func get_persona_name() -> String:
	var n := get_player_name()
	return n if n != "" else "Player"

func getPersonaName() -> String:
	return get_persona_name()

func getSteamID() -> int:
	return STEAM_ID

func getFriendPersonaName(steam_id: int) -> String:
	if _name_by_id.has(steam_id):
		return str(_name_by_id[steam_id])
	for this_member in LOBBY_MEMBERS:
		if int(this_member["steam_id"]) == steam_id:
			return str(this_member["steam_name"])
	if steam_id == STEAM_ID:
		return get_player_name()
	return "Player"

# ---------------------------------------------------------------- 联网启停

func _make_address() -> String:
	var ips := IP.get_local_addresses()
	var lan_ip := ""
	for ip in ips:
		if ip.begins_with("192.168.") or ip.begins_with("10.") or (ip.begins_with("172.") and ip.split(".").size() == 4):
			if ip != "172.17.0.1":
				lan_ip = ip
				break
	if lan_ip == "":
		lan_ip = "127.0.0.1"
	return "%s:%d" % [lan_ip, DEFAULT_PORT]

func get_lobby_address() -> String:
	return _make_address()

func get_lobby_code() -> String:
	return str(LOBBY_ID)

func createLobby(_lobby_type: int = LOBBY_TYPE_FRIENDS_ONLY, limit: int = 4) -> void:
	leaveLobby()
	lobby_player_limit = limit
	_is_host = true
	_joined = true
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_server(DEFAULT_PORT, MAX_CLIENTS)
	if err != OK:
		print("net: failed to create server: ", err)
		_is_host = false
		_joined = false
		emit_signal("lobby_created", 0, 0)
		return
	LOBBY_ID = randi_range(100000, 999999)
	STEAM_ID = 1
	HOST_ID = 1
	LOBBY_MEMBERS = [{"steam_id": 1, "steam_name": get_player_name()}]
	_name_by_id = {1: get_player_name()}
	_start_broadcast()
	print("net: lobby created, code=", LOBBY_ID, " address=", _make_address())
	emit_signal("lobby_created", 1, LOBBY_ID)

func joinLobby(lobby_id: int) -> void:
	if _lan_rooms.has(lobby_id):
		connect_to_address(str(_lan_rooms[lobby_id]["address"]))
	else:
		print("net: lobby code ", lobby_id, " not found locally; cross-network joining needs an ip:port address copied from the host")
		emit_signal("lobby_joined", 0, 0, false, CHAT_ROOM_ENTER_RESPONSE_DOESNT_EXIST)

var _pending_address := ""
var _candidates: Array = []
var _candidate_index := 0

func get_lobby_addresses() -> Array:
	var result: Array = []
	for ip in IP.get_local_addresses():
		if ip.count(".") != 3:
			continue
		if ip.begins_with("127.") or ip.begins_with("169.254.") or ip.begins_with("0."):
			continue
		var entry := "%s:%d" % [ip, DEFAULT_PORT]
		if not result.has(entry):
			result.append(entry)
	if result.is_empty():
		result.append("127.0.0.1:%d" % DEFAULT_PORT)
	return result

func connect_to_address(address: String) -> void:
	var list: Array = []
	for piece in address.replace(",", "\n").split("\n"):
		var candidate := piece.strip_edges()
		if candidate != "" and not list.has(candidate):
			list.append(candidate)
	if list.is_empty():
		emit_signal("lobby_joined", 0, 0, false, CHAT_ROOM_ENTER_RESPONSE_DOESNT_EXIST)
		return
	_candidates = list
	_candidate_index = 0
	_connect_next_candidate()

func _connect_next_candidate() -> void:
	if _candidate_index >= _candidates.size():
		_candidates = []
		emit_signal("lobby_joined", 0, 0, false, CHAT_ROOM_ENTER_RESPONSE_DOESNT_EXIST)
		return
	var address: String = _candidates[_candidate_index]
	_candidate_index += 1
	leaveLobby()
	var host := address
	var port := DEFAULT_PORT
	if address.contains(":"):
		var parts := address.split(":")
		host = parts[0]
		port = int(parts[1])
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(host, port)
	if err != OK:
		print("net: failed to create client: ", err, " -> ", address)
		_peer = null
		_connect_next_candidate()
		return
	_is_host = false
	_client_state = "connecting"
	_connect_started_at = Time.get_ticks_msec()
	print("net: connecting to ", host, ":", port)

func _fail_candidate(reason: String) -> void:
	print("net: candidate failed: ", reason, " (", _candidate_index, "/", _candidates.size(), ")")
	if _peer != null:
		_peer.close()
		_peer = null
	_client_state = "idle"
	if _candidate_index < _candidates.size():
		_connect_next_candidate()
	else:
		_candidates = []
		emit_signal("lobby_joined", 0, 0, false, CHAT_ROOM_ENTER_RESPONSE_DOESNT_EXIST)

func leaveLobby(_lobby_id: int = 0) -> void:
	_stop_broadcast()
	if _peer != null:
		_peer.close()
		_peer = null
	_is_host = false
	_joined = false
	_client_state = "idle"
	_peer_to_id.clear()
	_id_to_peer.clear()
	_name_by_id.clear()
	_packet_queue.clear()
	LOBBY_ID = 0
	STEAM_ID = 0
	HOST_ID = 0
	LOBBY_MEMBERS.clear()
	USER_ID_LIST_TO_IGNORE.clear()

func is_connected_to_lobby() -> bool:
	return _joined and LOBBY_ID > 0

# ---------------------------------------------------------------- LAN 广播

func _start_broadcast() -> void:
	_broadcast_udp = PacketPeerUDP.new()
	_broadcast_timer = 0.0

func _stop_broadcast() -> void:
	if _broadcast_udp != null:
		_broadcast_udp.close()
		_broadcast_udp = null

func _broadcast_presence() -> void:
	if _broadcast_udp == null:
		return
	var payload := JSON.stringify({
		"code": LOBBY_ID,
		"name": get_player_name(),
		"address": _make_address(),
		"players": LOBBY_MEMBERS.size(),
		"limit": lobby_player_limit,
	})
	_broadcast_udp.set_dest_address("255.255.255.255", BROADCAST_PORT)
	_broadcast_udp.put_packet(payload.to_utf8_buffer())
	# 本机回环副本：部分系统不会把广播回送到本机其他套接字，这里补一份便于同机测试与演示
	_broadcast_udp.set_dest_address("127.0.0.1", BROADCAST_PORT)
	_broadcast_udp.put_packet(payload.to_utf8_buffer())

func poll_lan_rooms() -> Array:
	_prune_lan_rooms()
	return _lan_rooms.values()

func _prune_lan_rooms() -> void:
	var now := Time.get_ticks_msec()
	for code in _lan_rooms.keys():
		if now - int(_lan_rooms[code]["seen"]) > 6000:
			_lan_rooms.erase(code)

func _poll_lan_listener() -> void:
	if _lan_listener == null:
		return
	while _lan_listener.get_available_packet_count() > 0:
		var pkt := _lan_listener.get_packet()
		var parsed = JSON.parse_string(pkt.get_string_from_utf8())
		if parsed is Dictionary and parsed.has("code"):
			_lan_rooms[int(parsed["code"])] = {
				"code": int(parsed["code"]),
				"name": str(parsed.get("name", "")),
				"address": str(parsed.get("address", "")),
				"players": int(parsed.get("players", 0)),
				"limit": int(parsed.get("limit", 4)),
				"seen": Time.get_ticks_msec(),
			}

# ---------------------------------------------------------------- 每帧

func _process(delta: float) -> void:
	_poll_lan_listener()
	if _peer == null:
		return
	_peer.poll()
	_drain_packets()
	if _is_host and _broadcast_udp != null:
		_broadcast_timer += delta
		if _broadcast_timer >= 1.5:
			_broadcast_timer = 0.0
			_broadcast_presence()
	if not _is_host and _client_state == "connecting":
		if (Time.get_ticks_msec() - _connect_started_at) / 1000.0 > CONNECT_TIMEOUT_SEC:
			_fail_candidate("timeout")
		elif _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_client_state = "handshake"
			_send_signal(1, {"t": "hello", "name": get_player_name()})
		elif _peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			_fail_candidate("refused")
	if not _is_host and _client_state == "handshake" and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_fail_candidate("handshake lost")

func _drain_packets() -> void:
	var guard := 0
	while guard < 64 and _peer.get_available_packet_count() > 0:
		guard += 1
		var pid := _peer.get_packet_peer()
		var bytes := _peer.get_packet()
		if _is_host:
			_on_host_packet(pid, bytes)
		else:
			_on_client_packet(bytes)

func _on_host_packet(pid: int, bytes: PackedByteArray) -> void:
	var sender_id := int(_peer_to_id.get(pid, 0))
	if _is_packet_signal(bytes):
		_handle_host_signal(pid, _parse_signal(bytes))
		return
	if sender_id == 0:
		return
	_packet_queue.append({"steam_id_remote": sender_id, "data": bytes})

func _on_client_packet(bytes: PackedByteArray) -> void:
	if _is_packet_signal(bytes):
		_handle_client_signal(_parse_signal(bytes))
		return
	_packet_queue.append({"steam_id_remote": 1, "data": bytes})

func _is_packet_signal(bytes: PackedByteArray) -> bool:
	if bytes.size() < SIGNAL_MAGIC.length():
		return false
	return bytes.slice(0, SIGNAL_MAGIC.length()).get_string_from_utf8() == SIGNAL_MAGIC

func _parse_signal(bytes: PackedByteArray) -> Dictionary:
	var text := bytes.slice(SIGNAL_MAGIC.length()).get_string_from_utf8()
	var parsed = JSON.parse_string(text)
	return parsed if parsed is Dictionary else {}

func _send_signal(target_peer: int, data: Dictionary) -> void:
	if _peer == null:
		return
	var bytes := (SIGNAL_MAGIC + JSON.stringify(data)).to_utf8_buffer()
	_peer.set_target_peer(target_peer)
	_peer.put_packet(bytes)

func _handle_host_signal(pid: int, data: Dictionary) -> void:
	match str(data.get("t", "")):
		"hello":
			_accept_client(pid, str(data.get("name", "Player")))
		"bye":
			_remove_client(pid)

func _accept_client(pid: int, player_name: String) -> void:
	if LOBBY_MEMBERS.size() >= lobby_player_limit:
		_send_signal(pid, {"t": "full"})
		return
	var new_id := _next_member_id
	_next_member_id += 1
	_peer_to_id[pid] = new_id
	_id_to_peer[new_id] = pid
	_name_by_id[new_id] = player_name
	LOBBY_MEMBERS.append({"steam_id": new_id, "steam_name": player_name})
	_send_signal(pid, {
		"t": "welcome",
		"lobby_id": LOBBY_ID,
		"id": new_id,
		"host": 1,
		"members": LOBBY_MEMBERS.duplicate(),
	})
	_sync_members()
	emit_signal("lobby_chat_update", LOBBY_ID, new_id, new_id, CHAT_MEMBER_STATE_CHANGE_ENTERED)
	print("net: client ", new_id, " joined as ", player_name)

func _remove_client(pid: int) -> void:
	if not _peer_to_id.has(pid):
		return
	var removed_id := int(_peer_to_id[pid])
	_peer_to_id.erase(pid)
	_id_to_peer.erase(removed_id)
	_name_by_id.erase(removed_id)
	LOBBY_MEMBERS = LOBBY_MEMBERS.filter(func(m): return int(m["steam_id"]) != removed_id)
	_sync_members()
	emit_signal("lobby_chat_update", LOBBY_ID, removed_id, removed_id, CHAT_MEMBER_STATE_CHANGE_LEFT)
	print("net: client ", removed_id, " left")

func _sync_members() -> void:
	if not _is_host:
		return
	for cid in _id_to_peer.keys():
		_send_signal(int(_id_to_peer[cid]), {"t": "members", "members": LOBBY_MEMBERS.duplicate()})

func _handle_client_signal(data: Dictionary) -> void:
	match str(data.get("t", "")):
		"welcome":
			LOBBY_ID = int(data.get("lobby_id", 0))
			STEAM_ID = int(data.get("id", 0))
			HOST_ID = int(data.get("host", 1))
			LOBBY_MEMBERS = data.get("members", [])
			_name_by_id.clear()
			for m in LOBBY_MEMBERS:
				_name_by_id[int(m["steam_id"])] = str(m["steam_name"])
			_joined = true
			_client_state = "joined"
			print("net: joined lobby ", LOBBY_ID, " as id ", STEAM_ID)
			emit_signal("lobby_joined", LOBBY_ID, 0, lobby_is_locked, CHAT_ROOM_ENTER_RESPONSE_SUCCESS)
		"members":
			var old_members := LOBBY_MEMBERS.duplicate()
			LOBBY_MEMBERS = data.get("members", [])
			_name_by_id.clear()
			for m in LOBBY_MEMBERS:
				_name_by_id[int(m["steam_id"])] = str(m["steam_name"])
			var old_ids := []
			for m in old_members:
				old_ids.append(int(m["steam_id"]))
			for m in LOBBY_MEMBERS:
				if not (int(m["steam_id"]) in old_ids):
					emit_signal("lobby_chat_update", LOBBY_ID, int(m["steam_id"]), int(m["steam_id"]), CHAT_MEMBER_STATE_CHANGE_ENTERED)
			var new_ids := []
			for m in LOBBY_MEMBERS:
				new_ids.append(int(m["steam_id"]))
			for old_id in old_ids:
				if not (old_id in new_ids):
					emit_signal("lobby_chat_update", LOBBY_ID, old_id, old_id, CHAT_MEMBER_STATE_CHANGE_LEFT)
		"full":
			_peer.close()
			_peer = null
			_client_state = "idle"
			emit_signal("lobby_joined", 0, 0, false, CHAT_ROOM_ENTER_RESPONSE_FULL)

# ---------------------------------------------------------------- P2P 包

func sendP2PPacket(target: int, data: PackedByteArray, _send_type: int = P2P_SEND_RELIABLE, _channel: int = 0) -> bool:
	if _peer == null:
		return false
	if _is_host:
		if target == 0:
			for cid in _id_to_peer.keys():
				_peer.set_target_peer(int(_id_to_peer[cid]))
				_peer.put_packet(data)
		elif _id_to_peer.has(target):
			_peer.set_target_peer(int(_id_to_peer[target]))
			_peer.put_packet(data)
	else:
		_peer.set_target_peer(1)
		_peer.put_packet(data)
	return true

func getAvailableP2PPacketSize(_channel: int = 0) -> int:
	return _packet_queue.size()

func readP2PPacket(_size: int = 0, _channel: int = 0) -> Dictionary:
	if _packet_queue.is_empty():
		return {}
	return _packet_queue.pop_front()

func acceptP2PSessionWithUser(_remote_id: int) -> bool:
	return true

func closeP2PSessionWithUser(_remote_id: int) -> bool:
	return true

func allowP2PPacketRelay(_allow: bool) -> bool:
	return true

# ---------------------------------------------------------------- 大堂查询接口

func getLobbyData(_lobby_id: int, key: String) -> String:
	if _lan_rooms.has(_lobby_id):
		var room: Dictionary = _lan_rooms[_lobby_id]
		match key:
			"member_count":
				return str(room["players"])
			"player_limit":
				return str(room["limit"])
			"name":
				return str(room["name"])
		return ""
	match key:
		"player_limit":
			return str(lobby_player_limit)
		"member_count":
			return str(LOBBY_MEMBERS.size())
	return ""

func setLobbyData(_lobby_id: int, _key: String, _value: String) -> bool:
	return true

func setLobbyJoinable(_lobby_id: int, joinable: bool) -> bool:
	lobby_is_locked = not joinable
	return true

func setLobbyType(_lobby_id: int, lobby_type: int) -> bool:
	is_lobby_friends_only = lobby_type == LOBBY_TYPE_FRIENDS_ONLY
	return true

func setLobbyMemberLimit(_lobby_id: int, limit: int) -> bool:
	lobby_player_limit = limit
	return true

func getNumLobbyMembers(_lobby_id: int) -> int:
	return LOBBY_MEMBERS.size()

func getLobbyMemberByIndex(_lobby_id: int, index: int) -> int:
	if index < 0 or index >= LOBBY_MEMBERS.size():
		return 0
	return int(LOBBY_MEMBERS[index]["steam_id"])

func getLobbyOwner(_lobby_id: int) -> int:
	return HOST_ID

func getLobbyMemberLimit(_lobby_id: int) -> int:
	return lobby_player_limit

# ---------------------------------------------------------------- 占位接口

func steamInit(_app_id: int, _embed_callbacks: bool = false) -> void:
	ONLINE = true

func run_callbacks() -> void:
	pass

func loggedOn() -> bool:
	return true

func isSteamRunningOnSteamDeck() -> bool:
	return false

func getPlayerAvatar(_steam_id: int, _size: int = 0) -> int:
	return 0

func setAchievement(_name: String) -> bool:
	return true

func clearAchievement(_name: String) -> bool:
	return true

func storeStats() -> bool:
	return true

func setLeaderboardDetailsMax(_max: int) -> int:
	return 0

func findLeaderboard(_name: String) -> int:
	return 0

func downloadLeaderboardEntries(_start: int = 0, _end: int = 0, _type: int = 0) -> bool:
	return false

func uploadLeaderboardScore(_handle: int = 0, _method: int = 0, _score: int = 0, _details: Array = [], _force: bool = false) -> bool:
	return false

func getLeaderboardEntryCount(_handle: int) -> int:
	return 0

func addRequestLobbyListDistanceFilter(_filter: int) -> void:
	pass

func addRequestLobbyListResultCountFilter(_count: int) -> void:
	pass

func requestLobbyList() -> void:
	_ensure_lan_listener()
	if _broadcast_udp != null:
		_broadcast_presence()
	await get_tree().create_timer(2.2).timeout
	_prune_lan_rooms()
	emit_signal("lobby_match_list", _lan_rooms.keys())

func activateGameOverlayInviteDialog(_lobby_id: int) -> void:
	pass
