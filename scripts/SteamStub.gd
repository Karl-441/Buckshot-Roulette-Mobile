extends Node

# Steam 依赖已移除。
# 本文件替代 GodotSteam 扩展，作为全局单例 "Steam" 提供同名接口。
# 单人模式不需要联机；多人相关调用返回空值，不会阻塞游戏启动。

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

const LOBBY_TYPE_PUBLIC := 1
const LOBBY_TYPE_FRIENDS_ONLY := 2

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
const LOBBY_DISTANCE_FILTER_FAR := 2
const LOBBY_DISTANCE_FILTER_WORLDWIDE := 3

const LEADERBOARD_DATA_REQUEST_GLOBAL := 0
const LEADERBOARD_DATA_REQUEST_GLOBAL_AROUND_USER := 1
const LEADERBOARD_DATA_REQUEST_FRIENDS := 2

signal lobby_match_list(request, lobbies)
signal lobby_joined(lobby_id, chat_permissions, member_list)
signal lobby_created(lobby_id)
signal lobby_chat_update(chat_id, changed_user, making_change, member_state_change)
signal persona_state_change(event_type, user_id, persona_state)
signal leaderboard_scores_downloaded(message, leaderboard_id, score_array)
signal leaderboard_score_uploaded(message, success, leaderboard_id, score)
signal leaderboard_find_result(leaderboard_id)
signal join_requested(lobby_id)
signal avatar_loaded(steam_id, avatar)

func steamInit(_require_appid := false) -> Dictionary:
	return {"status": 0, "verbal": "Steam disabled in this build"}

func loggedOn() -> bool:
	return false

func getSteamID() -> int:
	return 0

func getPersonaName() -> String:
	return "Player"

func run_callbacks() -> void:
	pass

func createLobby(_type := 2, _max_members := 4) -> void:
	pass

func joinLobby(_lobby_id : int) -> void:
	pass

func leaveLobby(_lobby_id : int) -> void:
	pass

func requestLobbyList() -> void:
	pass

func addRequestLobbyListDistanceFilter(_filter := 3) -> void:
	pass

func addRequestLobbyListResultCountFilter(_count := 50) -> void:
	pass

func setLobbyData(_lobby_id : int, _key : String, _value : String) -> int:
	return 0

func getLobbyData(_lobby_id : int, _key : String) -> String:
	return ""

func setLobbyJoinable(_lobby_id : int, _joinable := true) -> int:
	return 0

func setLobbyType(_lobby_id : int, _type := 2) -> int:
	return 0

func setLobbyMemberLimit(_lobby_id : int, _max_members := 4) -> int:
	return 0

func getLobbyOwner(_lobby_id : int) -> int:
	return 0

func getNumLobbyMembers(_lobby_id : int) -> int:
	return 0

func getLobbyMemberByIndex(_lobby_id : int, _index : int) -> int:
	return 0

func getFriendPersonaName(_steam_id : int) -> String:
	return ""

func activateGameOverlayInviteDialog(_steam_id : int) -> void:
	pass

func isSteamRunningOnSteamDeck() -> bool:
	return false

func getPlayerAvatar(_size := 0, _steam_id := 0) -> Dictionary:
	return {}

func findLeaderboard(_name : String) -> int:
	return 0

func getLeaderboardEntryCount(_leaderboard_id : int) -> int:
	return 0

func setLeaderboardDetailsMax(_max := 10) -> int:
	return 0

func uploadLeaderboardScore(_leaderboard_id : int, _method := 0, _score := 0, _details := PackedInt32Array()) -> Dictionary:
	return {}

func downloadLeaderboardEntries(_leaderboard_id : int, _method := 0, _start := 0, _end := 0) -> void:
	pass

func storeStats() -> bool:
	return false

func setAchievement(_name : String) -> bool:
	return false

func clearAchievement(_name : String) -> bool:
	return false

func sendP2PPacket(_steam_id : int, _data : PackedByteArray, _send_type := 2, _channel := 0) -> bool:
	return false

func readP2PPacket(_channel := 0, _max_packet_size := 0) -> Dictionary:
	return {}

func getAvailableP2PPacketSize(_channel := 0) -> int:
	return 0

func acceptP2PSessionWithUser(_steam_id : int) -> bool:
	return false

func closeP2PSessionWithUser(_steam_id : int) -> bool:
	return false

func allowP2PPacketRelay(_allow := true) -> bool:
	return false
