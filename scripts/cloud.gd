extends Node
## Autoload "Cloud": player accounts and cloud saves through Supabase's REST API.
##   await Cloud.sign_up(username, password)   -> {ok, error}
##   await Cloud.sign_in(username, password)   -> {ok, error}
##   await Cloud.restore_session()             -> bool (auto sign-in from last time)
##   await Cloud.pull_save()                   -> Dictionary ({} if none)
##   Cloud.push_save(data)                     (fire and forget)
##   Cloud.sign_out()
## The password is only ever sent to Supabase over HTTPS; the game keeps just the
## refresh token (in user://session.json) so it can sign back in next launch.

signal signed_in(username: String)
signal signed_out

const SESSION_PATH := "user://session.json"
const USERNAME_RE := "^[a-z0-9_]{3,20}$"

var username := ""
var user_id := ""
var _access_token := ""
var _refresh_token := ""
var _expires_at := 0.0
var _push_pending := {}
var _pushing := false


func enabled() -> bool:
	return CloudConfig.SUPABASE_URL != "" and CloudConfig.SUPABASE_PUBLISHABLE_KEY != ""


func signed_in_now() -> bool:
	return user_id != ""


static func normalize(name: String) -> String:
	return name.strip_edges().to_lower()


func validate(name: String, password: String) -> String:
	var re := RegEx.create_from_string(USERNAME_RE)
	if re.search(normalize(name)) == null:
		return "Username: 3-20 letters, numbers or _"
	if password.length() < 6:
		return "Password: at least 6 characters"
	return ""


# ------------------------------------------------------------------- auth

func sign_up(name: String, password: String) -> Dictionary:
	var problem := validate(name, password)
	if problem != "":
		return {"ok": false, "error": problem}
	var n := normalize(name)
	var r := await _request(HTTPClient.METHOD_POST, "/auth/v1/signup",
		{"email": _email(n), "password": password, "data": {"username": n}})
	if not r["ok"]:
		return {"ok": false, "error": _friendly(r, "Could not create the account")}
	if not (r["data"] is Dictionary and r["data"].has("access_token")):
		return {"ok": false, "error": "Account made, but Supabase wants email confirmation. Turn off 'Confirm email' in Supabase."}
	_take_session(r["data"], n)
	return {"ok": true, "error": ""}


func sign_in(name: String, password: String) -> Dictionary:
	if name.strip_edges() == "" or password == "":
		return {"ok": false, "error": "Enter a username and password"}
	var n := normalize(name)
	var r := await _request(HTTPClient.METHOD_POST, "/auth/v1/token?grant_type=password",
		{"email": _email(n), "password": password})
	if not r["ok"]:
		return {"ok": false, "error": _friendly(r, "Wrong username or password")}
	_take_session(r["data"], n)
	return {"ok": true, "error": ""}


func restore_session() -> bool:
	if not enabled() or not FileAccess.file_exists(SESSION_PATH):
		return false
	var data = JSON.parse_string(FileAccess.open(SESSION_PATH, FileAccess.READ).get_as_text())
	if not (data is Dictionary) or not data.has("refresh_token"):
		return false
	_refresh_token = data["refresh_token"]
	return await _refresh(data.get("username", ""))


func sign_out() -> void:
	if signed_in_now():
		_request(HTTPClient.METHOD_POST, "/auth/v1/logout", {}, true)
	username = ""
	user_id = ""
	_access_token = ""
	_refresh_token = ""
	if FileAccess.file_exists(SESSION_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SESSION_PATH))
	signed_out.emit()


func _refresh(name_hint := "") -> bool:
	var r := await _request(HTTPClient.METHOD_POST, "/auth/v1/token?grant_type=refresh_token", {"refresh_token": _refresh_token})
	if not r["ok"]:
		return false
	_take_session(r["data"], name_hint)
	return true


func _take_session(d: Dictionary, name: String) -> void:
	_access_token = d.get("access_token", "")
	_refresh_token = d.get("refresh_token", "")
	_expires_at = Time.get_unix_time_from_system() + float(d.get("expires_in", 3600))
	var user: Dictionary = d.get("user", {})
	user_id = user.get("id", "")
	var meta: Dictionary = user.get("user_metadata", {})
	username = meta.get("username", name)
	if username == "":
		username = String(user.get("email", "")).get_slice("@", 0)
	FileAccess.open(SESSION_PATH, FileAccess.WRITE).store_string(JSON.stringify({"refresh_token": _refresh_token, "username": username}))
	signed_in.emit(username)


# ------------------------------------------------------------------ saves

## The player's cloud save, or {} if they have none yet / are offline.
func pull_save() -> Dictionary:
	if not signed_in_now():
		return {}
	var r := await _authed(HTTPClient.METHOD_GET, "/rest/v1/saves?select=data,updated_at&user_id=eq." + user_id, null)
	if r["ok"] and r["data"] is Array and not (r["data"] as Array).is_empty():
		var row: Dictionary = r["data"][0]
		var data = row.get("data", {})
		return data if data is Dictionary else {}
	return {}


## Upload in the background; if a push is already running, the newest data wins.
func push_save(data: Dictionary) -> void:
	if not signed_in_now():
		return
	_push_pending = data.duplicate(true)
	if _pushing:
		return
	_pushing = true
	while not _push_pending.is_empty():
		var body := {"user_id": user_id, "username": username, "data": _push_pending, "updated_at": Time.get_datetime_string_from_system(true) + "Z"}
		_push_pending = {}
		var r := await _authed(HTTPClient.METHOD_POST, "/rest/v1/saves", body, ["Prefer: resolution=merge-duplicates,return=minimal"])
		if not r["ok"]:
			push_warning("Cloud save failed: %s" % r["error"])
	_pushing = false


# ------------------------------------------------------------------- http

func _email(n: String) -> String:
	return "%s@%s" % [n, CloudConfig.EMAIL_DOMAIN]


func _authed(method: int, path: String, body, extra: Array = []) -> Dictionary:
	if Time.get_unix_time_from_system() > _expires_at - 60.0:
		await _refresh(username)
	var r := await _request(method, path, body, true, extra)
	if r["code"] == 401 and await _refresh(username):
		r = await _request(method, path, body, true, extra)
	return r


func _request(method: int, path: String, body, authed := false, extra: Array = []) -> Dictionary:
	if not enabled():
		return {"ok": false, "code": 0, "data": null, "error": "Cloud saves are not set up"}
	var http := HTTPRequest.new()
	http.timeout = 12.0
	add_child(http)
	var headers := PackedStringArray(["apikey: " + CloudConfig.SUPABASE_PUBLISHABLE_KEY, "Content-Type: application/json"])
	if authed and _access_token != "":
		headers.append("Authorization: Bearer " + _access_token)
	for h in extra:
		headers.append(h)
	var payload := "" if body == null else JSON.stringify(body)
	var err := http.request(CloudConfig.SUPABASE_URL.trim_suffix("/") + path, headers, method, payload)
	if err != OK:
		http.queue_free()
		return {"ok": false, "code": 0, "data": null, "error": "Could not reach the server"}
	var res: Array = await http.request_completed
	http.queue_free()
	var result: int = res[0]
	var code: int = res[1]
	var text := (res[3] as PackedByteArray).get_string_from_utf8()
	var data = JSON.parse_string(text) if text != "" else null
	var ok := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	var msg := ""
	if result != HTTPRequest.RESULT_SUCCESS:
		msg = "Could not reach the server"
	elif not ok and data is Dictionary:
		msg = str(data.get("msg", data.get("error_description", data.get("message", data.get("error", "HTTP %d" % code)))))
	return {"ok": ok, "code": code, "data": data, "error": msg}


func _friendly(r: Dictionary, fallback: String) -> String:
	var e: String = r["error"]
	if e == "Could not reach the server":
		return "Can't reach the save server. Check your internet, or play offline."
	if "already registered" in e or "already exists" in e:
		return "That username is taken."
	if "Invalid login credentials" in e:
		return "Wrong username or password."
	if "Email not confirmed" in e:
		return "Turn off 'Confirm email' in Supabase (see DEPLOY.md)."
	return fallback + (": " + e if e != "" else ".")
