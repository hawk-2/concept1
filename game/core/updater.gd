extends CanvasLayer
## Keeps an exported copy current. On start it asks GitHub for the newest release of the repository named in
## the project setting application/config/update_repo ("owner/name"; empty turns updates off). A release is
## tagged with the build name (blaze-1) and carries two files: <tag>.exe and <tag>.pck.
## A newer one is downloaded beside the running game, started, and this copy quits. The new copy deletes the old.

signal busy_changed(busy: bool)

## Build files are named by the build alone: a word, a dash, a number.
static var _build_name := RegEx.create_from_string("^[a-z]+-[0-9]+$")

var busy := false # a download is running; the game is about to be replaced
var _http: HTTPRequest
var _label: Label
var _tag: String
var _folder: String
var _queue: Array = [] # [url, file name] still to fetch
var _total := 0
var _done := 0
var may_restart: Callable # asked before restarting: true only when the player is idle at the menu
var _waiting := false # the new build is whole and waits for an idle moment
var _poll := 0.0


static func wanted() -> bool:
	return (OS.has_feature("template") and OS.get_name() == "Windows" and DisplayServer.get_name() != "headless"
		and not repo().is_empty())


static func repo() -> String:
	return str(ProjectSettings.get_setting("application/config/update_repo", ""))


static func version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


## True when tag names a later build than ours: another word, or the same word with a higher number.
static func newer(tag: String, ours: String) -> bool:
	if tag.is_empty() or tag == ours:
		return false
	var a := tag.rsplit("-", true, 1)
	var b := ours.rsplit("-", true, 1)
	if a.size() == 2 and b.size() == 2 and a[0] == b[0] and a[1].is_valid_int() and b[1].is_valid_int():
		return a[1].to_int() > b[1].to_int()
	return true


func _ready() -> void:
	layer = 120
	_folder = OS.get_executable_path().get_base_dir()
	if _hand_over():
		return
	# The copy that started us may still be closing: clear up once it has gone.
	get_tree().create_timer(4.0).timeout.connect(_clean)
	_label = Label.new()
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.position.y = 18
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.timeout = 0.0
	add_child(_http)
	_http.request_completed.connect(_on_latest, CONNECT_ONE_SHOT)
	var headers := PackedStringArray(["Accept: application/vnd.github+json", "User-Agent: game-updater"])
	if _http.request("https://api.github.com/repos/%s/releases/latest" % repo(), headers) != OK:
		queue_free()


func _idle() -> bool:
	return not may_restart.is_valid() or bool(may_restart.call())


func _process(delta: float) -> void:
	if _waiting:
		_poll -= delta
		if _poll <= 0.0:
			_poll = 1.0
			if _idle():
				_restart()
		return
	if busy and _total > 0 and _done < _total:
		var got := _http.get_downloaded_bytes()
		var size := _http.get_body_size()
		var part := float(got) / float(size) if size > 0 else 0.0
		_label.text = "Updating to %s  %d%%" % [_tag, int((_done + part) / _total * 100.0)]


func _on_latest(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		queue_free() # offline, no release yet, or a private repository: play what we have
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not data is Dictionary:
		queue_free()
		return
	_tag = str(data.get("tag_name", ""))
	if not newer(_tag, version()):
		queue_free()
		return
	var wanted_files := [_tag + ".pck", _tag + ".exe"] # the exe last: it marks a whole copy
	for file: String in wanted_files:
		for asset: Variant in data.get("assets", []):
			if asset is Dictionary and str(asset.get("name", "")) == file:
				_queue.append([str(asset.get("browser_download_url", "")), file])
	if _queue.size() != wanted_files.size():
		queue_free()
		return
	_total = _queue.size()
	busy = true
	busy_changed.emit(true)
	_next()


func _next() -> void:
	if _queue.is_empty():
		_label.text = "Update %s ready. It starts when you are back at the menu" % _tag
		_waiting = true
		return
	var item: Array = _queue[0]
	_http.download_file = _folder.path_join(str(item[1]) + ".part")
	_http.request_completed.connect(_on_file, CONNECT_ONE_SHOT)
	if _http.request(str(item[0]), PackedStringArray(["User-Agent: game-updater"])) != OK:
		_give_up()


func _on_file(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	var item: Array = _queue[0]
	var part := _folder.path_join(str(item[1]) + ".part")
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		DirAccess.remove_absolute(part)
		_give_up()
		return
	_http.download_file = ""
	if DirAccess.rename_absolute(part, _folder.path_join(str(item[1]))) != OK:
		_give_up()
		return
	_queue.remove_at(0)
	_done += 1
	_next()


func _give_up() -> void:
	busy = false
	busy_changed.emit(false)
	_label.text = ""
	queue_free()


func _restart() -> void:
	var exe := _folder.path_join(_tag + ".exe")
	if not FileAccess.file_exists(exe) or OS.create_process(exe, PackedStringArray()) <= 0:
		_give_up()
		return
	_waiting = false
	get_tree().quit()


# Remove other builds and broken downloads left beside this one. Only a whole newer copy starts us, so anything
# that is not ours is old.
func _clean() -> void:
	var mine := OS.get_executable_path().get_file().get_basename()
	if _build_name.search(mine) == null:
		return
	for file: String in DirAccess.get_files_at(_folder):
		var base := file.get_basename()
		if file.ends_with(".part"):
			if _build_name.search(base.get_basename()) != null:
				DirAccess.remove_absolute(_folder.path_join(file))
		elif file.ends_with(".exe") and _build_name.search(base) != null and base != mine \
				and not newer(base, version()):
			# The program first: while it is still running it cannot be removed, and then its data stays too.
			if DirAccess.remove_absolute(_folder.path_join(file)) == OK:
				DirAccess.remove_absolute(_folder.path_join(base + ".pck"))


# An old copy opened from a stale shortcut: if a whole newer build sits beside it, start that instead.
func _hand_over() -> bool:
	var best := version()
	for file: String in DirAccess.get_files_at(_folder):
		var base := file.get_basename()
		if file.ends_with(".exe") and _build_name.search(base) != null and newer(base, best) \
				and base.rsplit("-", true, 1)[0] == best.rsplit("-", true, 1)[0] \
				and FileAccess.file_exists(_folder.path_join(base + ".pck")):
			best = base
	if best == version():
		return false
	if OS.create_process(_folder.path_join(best + ".exe"), PackedStringArray()) <= 0:
		return false
	get_tree().quit()
	return true
