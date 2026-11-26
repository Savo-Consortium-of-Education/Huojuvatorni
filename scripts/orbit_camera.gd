extends Camera3D
## Tornia kiertävä kamera.
##
## Ohjaus: oikea hiiri (tai vasen tyhjän päällä) = kääntele, rulla = zoomaa,
## keskihiiri = korkeus, WASD/nuolet = kääntele ja nosta/laske, Q/E = zoomaa.

@export var focus_height := 2.6
@export var distance := 9.5
@export var yaw_degrees := 35.0
@export var pitch_degrees := -16.0
@export var min_distance := 3.5
@export var max_distance := 17.0
@export var min_pitch_degrees := -75.0
@export var max_pitch_degrees := 8.0
@export var max_focus_height := 6.0
## Automaattinen kierto (astetta/s), käytetään päävalikossa.
@export var auto_rotate_speed := 0.0
@export var input_enabled := true
@export var mouse_sensitivity := 1.0

## Grabber asettaa tämän, kun vasen hiiri painetaan tyhjän kohdan päällä.
var left_drag_orbit := false

var _yaw := 0.0
var _pitch := 0.0
var _distance := 0.0
var _height := 0.0
var _target_yaw := 0.0
var _target_pitch := 0.0
var _target_distance := 0.0
var _target_height := 0.0
var _smoothing := 10.0
var _orbit_drag := false
var _height_drag := false
var _shake := 0.0


func _ready() -> void:
	_target_yaw = deg_to_rad(yaw_degrees)
	_target_pitch = deg_to_rad(pitch_degrees)
	_target_distance = distance
	_target_height = focus_height
	_yaw = _target_yaw
	_pitch = _target_pitch
	_distance = _target_distance
	_height = _target_height
	_apply(0.0)


## Rakennusanimaation aikainen kameralento: aloitetaan kaukaa ja liu'utaan paikalleen.
func play_intro_sweep() -> void:
	_yaw = _target_yaw - 1.4
	_pitch = deg_to_rad(-38.0)
	_distance = _target_distance + 7.0
	_height = _target_height + 1.5
	_smoothing = 1.6
	# Tween on sidottu kameraan: jos kohtaus vaihtuu kesken, odotus vain päättyy hiljaa.
	var tw := create_tween()
	tw.tween_interval(2.2)
	tw.tween_callback(func() -> void: _smoothing = 10.0)


func set_focus_limits(tower_height: float) -> void:
	max_focus_height = tower_height + 0.5
	_target_height = clampf(tower_height * 0.48, 0.3, max_focus_height)


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func _notification(what: int) -> void:
	# Fokus katosi kesken raahauksen -> lopetetaan, ettei kamera jää pyörimään.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_orbit_drag = false
		_height_drag = false
		left_drag_orbit = false


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		_orbit_drag = false
		_height_drag = false
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				_orbit_drag = event.pressed
			MOUSE_BUTTON_MIDDLE:
				_height_drag = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_target_distance = clampf(_target_distance * 0.9, min_distance, max_distance)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_target_distance = clampf(_target_distance * 1.1, min_distance, max_distance)
	elif event is InputEventMouseMotion:
		_refresh_drag_flags()
		if _orbit_drag or left_drag_orbit:
			_target_yaw -= event.relative.x * 0.006 * mouse_sensitivity
			_target_pitch = clampf(_target_pitch - event.relative.y * 0.005 * mouse_sensitivity,
				deg_to_rad(min_pitch_degrees), deg_to_rad(max_pitch_degrees))
		elif _height_drag:
			_target_height = clampf(_target_height + event.relative.y * 0.012, 0.3, max_focus_height)


## Napin vapautus voi jäädä saamatta (GUI nappasi sen, nappi päästettiin tauon aikana),
## joten raahaus lopetetaan, jos nappi ei oikeasti ole enää pohjassa.
func _refresh_drag_flags() -> void:
	if _orbit_drag and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_orbit_drag = false
	if _height_drag and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		_height_drag = false
	if left_drag_orbit and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		left_drag_orbit = false


func _process(delta: float) -> void:
	_refresh_drag_flags()
	if input_enabled:
		_target_yaw += Input.get_axis("cam_left", "cam_right") * 1.6 * delta
		_target_height = clampf(_target_height + Input.get_axis("cam_down", "cam_up") * 2.5 * delta,
			0.3, max_focus_height)
		var zoom := Input.get_axis("cam_zoom_in", "cam_zoom_out")
		if zoom != 0.0:
			_target_distance = clampf(_target_distance * (1.0 + zoom * 1.2 * delta), min_distance, max_distance)
	_target_yaw += deg_to_rad(auto_rotate_speed) * delta
	_apply(delta)


func _apply(delta: float) -> void:
	var t := 1.0 if delta <= 0.0 else 1.0 - exp(-delta * _smoothing)
	_yaw = lerpf(_yaw, _target_yaw, t)
	_pitch = lerpf(_pitch, _target_pitch, t)
	_distance = lerpf(_distance, _target_distance, t)
	_height = lerpf(_height, _target_height, t)
	var focus := Vector3(0.0, _height, 0.0)
	var offset := Vector3(0.0, 0.0, _distance).rotated(Vector3.RIGHT, _pitch).rotated(Vector3.UP, _yaw)
	var pos := focus + offset
	pos.y = maxf(pos.y, 0.35)  # ei pöydän läpi
	if _shake > 0.0:
		pos += Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake * 0.15
		_shake = maxf(0.0, _shake - delta * 1.5)
	global_position = pos
	look_at(focus, Vector3.UP)
