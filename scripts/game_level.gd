extends Node3D
## Pelitason ohjaus (tilakone):
##   INTRO      - torni rakentuu animaationa, kamera lentää paikalleen
##   SETTLING   - fysiikka käynnistyy ja torni asettuu, kunnes se on levossa
##   PLAYING    - pelaaja vetää palikoita
##   VERIFYING  - tavoite täynnä: tornin pitää pysyä pystyssä 3 sekuntia
##   WON / LOST - voitto- tai häviöikkuna
##
## Viiveet tehdään tähän solmuun sidotuilla tweeneillä (ei SceneTree-ajastimilla),
## jotta mikään odotus ei herää enää kohtauksen vaihduttua.

const Levels := preload("res://scripts/levels.gd")

enum State { INTRO, SETTLING, PLAYING, VERIFYING, WON, LOST }

const VERIFY_DURATION := 3.0
const SETTLE_MIN := 0.8        # asettumisen vähimmäisaika (s)
const SETTLE_MAX := 3.0        # enimmäisaika, jonka jälkeen peli alkaa joka tapauksessa
const SETTLE_CALM_TIME := 0.3  # kuinka kauan tornin pitää olla levossa
const SETTLE_CALM_SPEED := 0.03
const WIN_CALM_SPEED := 0.12     # voitto vasta, kun mikään palikka ei liiku tätä nopeammin
const WIN_CALM_MAX_WAIT := 8.0   # turvaraja, jos torni ei millään asetu (eikä kaadu)

@onready var tower: Node3D = $Tower
@onready var camera: Camera3D = $Camera
@onready var grabber: Node = $Grabber
@onready var hud: CanvasLayer = $HUD

var state := State.INTRO
var level_index := 0
var level := {}
var elapsed := 0.0

var _settle_time := 0.0
var _calm_time := 0.0
var _verify_left := 0.0
var _last_countdown := -1
var _calm_wait := 0.0
var _tight_warning_cooldown := 0.0
var _tight_time := 0.0


func _ready() -> void:
	level_index = Game.current_level
	level = Levels.get_level(level_index)
	grabber.setup(camera, tower)
	grabber.enabled = false
	grabber.locked_block_clicked.connect(_on_locked_block_clicked)
	tower.intro_finished.connect(_on_intro_finished)
	tower.block_taken.connect(_on_block_taken)
	tower.collapsed.connect(_on_tower_collapsed)
	hud.pause_requested.connect(_set_paused.bind(true))
	hud.resume_requested.connect(_set_paused.bind(false))
	hud.restart_requested.connect(Game.restart_level)
	hud.menu_requested.connect(Game.go_to_menu)
	hud.next_requested.connect(_on_next_requested)
	hud.setup_level(level_index, level)

	tower.build(level, int(level.get("seed", 0)))
	camera.set_focus_limits(tower.get_tower_height())

	state = State.INTRO
	hud.show_intro()
	camera.play_intro_sweep()
	tower.play_intro()


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _on_intro_finished() -> void:
	state = State.SETTLING
	_settle_time = 0.0
	_calm_time = 0.0
	tower.activate()


func _physics_process(delta: float) -> void:
	if state != State.SETTLING:
		return
	# Odotetaan, että torni on oikeasti levossa ennen kuin pelaaja pääsee koskemaan.
	_settle_time += delta
	_calm_time = _calm_time + delta if tower.get_max_speed() < SETTLE_CALM_SPEED else 0.0
	if _settle_time >= SETTLE_MAX or (_settle_time >= SETTLE_MIN and _calm_time >= SETTLE_CALM_TIME):
		_start_playing()


func _start_playing() -> void:
	tower.capture_baseline()
	hud.hide_intro()
	hud.show_center("ALOITA!", Color(1, 0.9, 0.6), 0.55)
	Game.play_sfx("start", -4.0)
	state = State.PLAYING
	grabber.enabled = true


func _process(delta: float) -> void:
	hud.set_wobble(tower.wobble)
	if state == State.PLAYING or state == State.VERIFYING:
		elapsed += delta
		hud.set_time(elapsed)
	if state == State.PLAYING:
		_update_tight_warning(delta)
	elif state == State.VERIFYING:
		_verify_left -= delta
		var n := ceili(_verify_left)
		if n != _last_countdown and n > 0:
			_last_countdown = n
			hud.show_center(str(n), Color(1, 0.9, 0.6), 0.5)
			Game.play_sfx("tick")
		if _verify_left <= 0.0:
			# Voitto vasta, kun torni on levossa. Kaatumisen tunnistus on päällä koko odotuksen ajan,
			# joten kaatumassa oleva torni johtaa häviöön eikä voittoon.
			var calm: bool = tower.get_max_speed() < WIN_CALM_SPEED and tower.wobble < 0.35
			if calm or _calm_wait >= WIN_CALM_MAX_WAIT:
				_win()
			else:
				if _calm_wait == 0.0:
					hud.show_toast("Torni huojuu vielä – odotetaan…", Color(1, 0.8, 0.45), 1.6)
				_calm_wait += delta


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and (state == State.PLAYING or state == State.VERIFYING):
		_set_paused(true)
		get_viewport().set_input_as_handled()


func _set_paused(paused: bool) -> void:
	# Taukoa ei voi pitää rakennusanimaation tai lopputuloksen aikana.
	if paused and state != State.PLAYING and state != State.VERIFYING:
		return
	if paused:
		grabber.release()
	get_tree().paused = paused
	hud.set_paused(paused)


## Varoitus, kun pelaaja vetää tiukassa olevaa palikkaa.
func _update_tight_warning(delta: float) -> void:
	_tight_warning_cooldown -= delta
	# Palikka on tiukassa, jos hiiri on karannut sen edelle eikä se silti liiku.
	var block: RigidBody3D = grabber.grabbed
	var stuck: bool = block != null and grabber.get_resistance() > 0.8 \
		and absf(block.linear_velocity.dot(block.hold_axis)) < 0.08
	_tight_time = _tight_time + delta if stuck else 0.0
	if _tight_time > 0.5 and _tight_warning_cooldown <= 0.0:
		_tight_warning_cooldown = 4.0
		hud.show_toast("Palikka on tiukassa – torni liikkuu mukana!", Color(1, 0.7, 0.4), 1.4)


func _on_block_taken(block: RigidBody3D, total: int) -> void:
	var goal: int = level.get("goal", 10)
	hud.set_goal(total)
	if not camera.is_position_behind(block.global_position):
		hud.show_plus_one(camera.unproject_position(block.global_position))
	Game.play_sfx("pop", -2.0, 1.0 + 0.03 * total)
	if total >= goal and state == State.PLAYING:
		state = State.VERIFYING
		grabber.enabled = false
		_verify_left = VERIFY_DURATION
		_last_countdown = -1
		_calm_wait = 0.0
		hud.show_toast("Tavoite täynnä! Pysyykö torni pystyssä?", Color(1, 0.85, 0.45), 2.6)


func _on_locked_block_clicked(_block: RigidBody3D) -> void:
	hud.show_toast("Ylimmän kerroksen palikoihin ei saa koskea!", Color(1, 0.5, 0.4), 1.6)


func _on_tower_collapsed() -> void:
	if state == State.WON or state == State.LOST:
		return
	state = State.LOST
	grabber.enabled = false
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	hud.show_center("TORNI KAATUI!", Color(1, 0.42, 0.3), 1.6)
	Game.play_sfx("lose", -2.0)
	camera.shake(0.35)
	# Hidastus dramatiikan vuoksi. Tween ei välitä time_scalesta, joten viive on oikeaa aikaa.
	Engine.time_scale = 0.4
	var tw := create_tween().set_ignore_time_scale(true)
	tw.tween_interval(1.3)
	tw.tween_callback(func() -> void: Engine.time_scale = 1.0)
	tw.tween_interval(0.9)
	tw.tween_callback(func() -> void: hud.show_lose(tower.taken_count))


func _win() -> void:
	state = State.WON
	tower.stop_monitoring()
	var is_record: bool = Game.record_result(level_index, elapsed)
	Game.play_sfx("win", -1.0)
	hud.show_center("TASO LÄPÄISTY!", Color(1, 0.85, 0.4), 1.4)
	var tw := create_tween()
	tw.tween_interval(1.2)
	tw.tween_callback(func() -> void:
		hud.show_win(elapsed, Game.get_best_time(level_index), is_record, tower.taken_count, Game.has_next_level()))


func _on_next_requested() -> void:
	if Game.has_next_level():
		Game.start_level(level_index + 1)
