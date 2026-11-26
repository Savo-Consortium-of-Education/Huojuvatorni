extends Node
## Autoload "Game": pelin yhteinen tila.
##
## - kohtausvaihdot häivytyksellä (päävalikko <-> peli)
## - nykyinen taso ja parhaat ajat (tallennetaan user://-kansioon)
## - näppäinasetukset (rekisteröidään InputMapiin käynnistyksessä)
## - ääniefektit (syntetisoidaan taustasäikeessä, ks. sfx.gd)

const Levels := preload("res://scripts/levels.gd")
const Sfx := preload("res://scripts/sfx.gd")

const MENU_SCENE := "res://scenes/main_menu.tscn"
const GAME_SCENE := "res://scenes/game.tscn"
const SAVE_PATH := "user://huojuvatorni.cfg"

var current_level := 0
var best_times := {}
## Testiajot voivat ohittaa tallennuksen komentoriviltä: -- nosave
var save_enabled := true

var _fade: ColorRect
var _changing_scene := false
var _sounds := {}
var _ui_player: AudioStreamPlayer
var _fx_players: Array[AudioStreamPlayer] = []
var _impact_players: Array[AudioStreamPlayer] = []
var _impact_next := 0
var _impact_times: Array[int] = []
var _sound_task := -1
var _quitting := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	save_enabled = not OS.get_cmdline_user_args().has("nosave")
	_register_input()
	_load_save()
	_create_fade()
	_create_audio()
	_sound_task = WorkerThreadPool.add_task(_generate_sounds, false, "Huojuvatorni: syntetisoidaan äänet")
	# Ikkunan sulkeminen kulkee quit_game()-funktion kautta, jotta äänet ehditään siivota.
	get_tree().auto_accept_quit = false


func _exit_tree() -> void:
	# Odotetaan äänisäie loppuun, ettei se yritä palata jo vapautettuun olioon.
	_finish_sound_task()
	_stop_all_sounds()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()


## Lopettaa pelin hallitusti. Jos jokin ääni soi vielä lopetushetkellä, Godot varoittaa
## "ObjectDB instances were leaked at exit". Siksi uudet äänet estetään heti (_quitting),
## soivat pysäytetään ja äänipalvelimelle annetaan hetki aikaa vapauttaa ne.
## Ajastimet eivät välitä tauosta eivätkä time_scalesta.
func quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	await _wait_real_ms(150)  # viimeinen ääni (esim. napsautus) saa soida loppuun
	_stop_all_sounds()
	await _wait_real_ms(150)  # äänipalvelin vapauttaa pysäytetyt toistot
	get_tree().quit()


## Odottaa todellista aikaa (ei pelin aikaa), koska äänipalvelin toimii reaaliajassa.
func _wait_real_ms(ms: int) -> void:
	var end := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _stop_all_sounds() -> void:
	for child in get_children():
		if child is AudioStreamPlayer:
			child.stop()


func _input(event: InputEvent) -> void:
	# Kohtausvaihdon aikana ei käsitellä näppäimiä eikä hiiren nappeja (esim. Esc purkaisi tauon).
	if _changing_scene and (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton):
		get_viewport().set_input_as_handled()


func is_changing_scene() -> bool:
	return _changing_scene


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_fullscreen"):
		var mode := DisplayServer.window_get_mode()
		if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		get_viewport().set_input_as_handled()


# --- Kohtausvaihdot -----------------------------------------------------------

func start_level(index: int) -> void:
	current_level = clampi(index, 0, Levels.count() - 1)
	change_scene(GAME_SCENE)


func restart_level() -> void:
	change_scene(GAME_SCENE)


func go_to_menu() -> void:
	change_scene(MENU_SCENE)


func has_next_level() -> bool:
	return current_level + 1 < Levels.count()


func change_scene(path: String) -> void:
	if _changing_scene:
		return
	_changing_scene = true
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	get_viewport().gui_release_focus()
	var fade_out := create_tween()
	fade_out.tween_property(_fade, "color:a", 1.0, 0.35)
	await fade_out.finished
	get_tree().paused = false
	Engine.time_scale = 1.0
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	get_tree().change_scene_to_file(path)
	await get_tree().process_frame
	await get_tree().process_frame
	var fade_in := create_tween()
	fade_in.tween_property(_fade, "color:a", 0.0, 0.5)
	await fade_in.finished
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_changing_scene = false


# --- Tallennus ------------------------------------------------------------------

## Tallentaa tason ajan. Palauttaa true, jos se oli uusi ennätys.
func record_result(level_index: int, time_sec: float) -> bool:
	var key := str(level_index)
	var is_record: bool = not best_times.has(key) or time_sec < float(best_times[key])
	if is_record:
		best_times[key] = time_sec
		_save()
	return is_record


## Palauttaa parhaan ajan sekunteina tai -1, jos tasoa ei ole läpäisty.
func get_best_time(level_index: int) -> float:
	return float(best_times.get(str(level_index), -1.0))


func format_time(seconds: float) -> String:
	var total := int(seconds)
	return "%d:%02d" % [total / 60, total % 60]


func _load_save() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	if cfg.has_section("best_times"):
		for key in cfg.get_section_keys("best_times"):
			best_times[key] = cfg.get_value("best_times", key)


func _save() -> void:
	if not save_enabled:
		return
	var cfg := ConfigFile.new()
	for key in best_times:
		cfg.set_value("best_times", key, best_times[key])
	cfg.save(SAVE_PATH)


# --- Äänet ----------------------------------------------------------------------

func play_ui(sound_name: String) -> void:
	var stream: AudioStream = _sounds.get(sound_name)
	if stream == null or _quitting:
		return
	_ui_player.stream = stream
	_ui_player.volume_db = -10.0 if sound_name == "hover" else -4.0
	_ui_player.play()


func play_sfx(sound_name: String, volume_db := 0.0, pitch := 1.0) -> void:
	var stream: AudioStream = _sounds.get(sound_name)
	if stream == null or _quitting:
		return
	var player: AudioStreamPlayer = _fx_players[0]
	for candidate in _fx_players:
		if not candidate.playing:
			player = candidate
			break
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.play()


## Puinen kopsahdus. strength = törmäysnopeus (m/s), pitch_hint muuttaa sävelkorkeutta.
func play_impact(strength: float, pitch_hint := 1.0) -> void:
	var stream: AudioStream = _sounds.get("knock")
	if stream == null or _quitting:
		return
	# Rajoitetaan samanaikaisia ääniä, ettei romahdus kuulosta pelkältä kohinalta.
	var now := Time.get_ticks_msec()
	while not _impact_times.is_empty() and now - _impact_times[0] > 120:
		_impact_times.pop_front()
	if _impact_times.size() >= 6:
		return
	_impact_times.append(now)
	var player := _impact_players[_impact_next]
	_impact_next = (_impact_next + 1) % _impact_players.size()
	var volume := clampf(strength / 2.5, 0.06, 1.0)
	player.stream = stream
	player.volume_db = linear_to_db(volume) - 3.0
	player.pitch_scale = clampf(pitch_hint * randf_range(0.88, 1.15), 0.5, 2.0)
	player.play()


func _create_audio() -> void:
	_ui_player = AudioStreamPlayer.new()
	_ui_player.max_polyphony = 4
	add_child(_ui_player)
	for i in 4:
		var fx := AudioStreamPlayer.new()
		add_child(fx)
		_fx_players.append(fx)
	for i in 10:
		var impact := AudioStreamPlayer.new()
		add_child(impact)
		_impact_players.append(impact)


func _generate_sounds() -> void:
	var sounds := Sfx.build_all()
	_on_sounds_ready.call_deferred(sounds)


func _on_sounds_ready(sounds: Dictionary) -> void:
	_finish_sound_task()
	_sounds = sounds


func _finish_sound_task() -> void:
	if _sound_task != -1:
		WorkerThreadPool.wait_for_task_completion(_sound_task)
		_sound_task = -1


# --- Häivytys ---------------------------------------------------------------------

func _create_fade() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.02, 0.015, 0.01, 0.0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_fade)


# --- Näppäimet --------------------------------------------------------------------

func _register_input() -> void:
	_add_key_action("cam_left", [KEY_A, KEY_LEFT])
	_add_key_action("cam_right", [KEY_D, KEY_RIGHT])
	_add_key_action("cam_up", [KEY_W, KEY_UP])
	_add_key_action("cam_down", [KEY_S, KEY_DOWN])
	_add_key_action("cam_zoom_in", [KEY_E, KEY_KP_ADD])
	_add_key_action("cam_zoom_out", [KEY_Q, KEY_KP_SUBTRACT])
	_add_key_action("pause", [KEY_ESCAPE, KEY_P])
	_add_key_action("toggle_help", [KEY_H])
	_add_key_action("toggle_fullscreen", [KEY_F11])


func _add_key_action(action: StringName, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action, event)
