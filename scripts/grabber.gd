extends Node
## Hiiren käsittely: palikan osoittaminen, siihen tarttuminen ja vetäminen.
##
## Vasen hiiri palikan päällä tarttuu palikkaan. Hiiren liike muunnetaan
## palikan pituusakselin suuntaiseksi liikkeeksi: palikka seuraa kursoria
## näytöllä. Jos palikan akseli osoittaa suoraan kameraa kohti, hiiren
## pystyliike työntää (ylös) tai vetää (alas) palikkaa.

signal hover_changed(block: RigidBody3D)
signal grab_started(block: RigidBody3D)
signal grab_ended(block: RigidBody3D)
signal locked_block_clicked(block: RigidBody3D)

const Block := preload("res://scripts/block.gd")

## Kuinka paljon tavoite saa "karata" palikan edelle, kun palikka on tiukassa (m).
const MAX_LEAD := 0.35
const RAY_LENGTH := 200.0

var camera: Camera3D
var tower: Node3D
var enabled := false:
	set = set_enabled
var hovered: Block
var grabbed: Block
var mouse_sensitivity := 1.0

var _axis_screen := Vector2.RIGHT  # montako pikseliä näytöllä vastaa metriä akselilla


func setup(p_camera: Camera3D, p_tower: Node3D) -> void:
	camera = p_camera
	tower = p_tower


func set_enabled(value: bool) -> void:
	enabled = value
	if not enabled:
		release()
		_set_hovered(null)
		if camera:
			camera.left_drag_orbit = false


## Kuinka tiukassa vedettävä palikka on (0 = liikkuu vapaasti, 1 = jumissa).
func get_resistance() -> float:
	if grabbed == null or not is_instance_valid(grabbed):
		return 0.0
	return clampf(absf(grabbed.hold_target - grabbed.get_pull_offset()) / MAX_LEAD, 0.0, 1.0)


## Päästää irti vedettävästä palikasta.
func release() -> void:
	if grabbed == null:
		return
	var block := grabbed
	grabbed = null
	if is_instance_valid(block) and not block.removed:
		block.end_hold()
		# Jos hiiri on yhä palikan päällä, palautetaan hover-korostus.
		if block == hovered:
			block.set_highlight(Block.Highlight.LOCKED if block.locked else Block.Highlight.HOVER)
		else:
			block.set_highlight(Block.Highlight.NONE)
	_update_cursor()
	grab_ended.emit(block)


func _notification(what: int) -> void:
	# Jos ikkuna menettää fokuksen (Alt+Tab), hiiren vapautusta ei välttämättä tule koskaan:
	# päästetään irti, ettei palikka jää "käteen".
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		release()
		if camera:
			camera.left_drag_orbit = false


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if hovered and is_instance_valid(hovered) and not hovered.removed:
				if hovered.locked:
					locked_block_clicked.emit(hovered)
				else:
					_begin_grab(hovered)
			else:
				camera.left_drag_orbit = true
			get_viewport().set_input_as_handled()
		else:
			camera.left_drag_orbit = false
			if grabbed:
				release()
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and grabbed:
		# Suunta lasketaan joka kerta uudelleen: kamera voi liikkua kesken vedon.
		_axis_screen = _compute_axis_screen(grabbed.global_position, grabbed.hold_axis)
		var along: float = event.relative.dot(_axis_screen) / _axis_screen.length_squared()
		grabbed.hold_target += along * mouse_sensitivity
		_clamp_target()


func _physics_process(_delta: float) -> void:
	# Napin vapautus voi jäädä saamatta (GUI nappasi sen, nappi päästettiin tauon aikana...),
	# joten tarkistetaan napin todellinen tila.
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if grabbed:
			release()
		if camera and camera.left_drag_orbit:
			camera.left_drag_orbit = false
	if grabbed:
		if not is_instance_valid(grabbed) or grabbed.removed:
			grabbed = null
			_update_cursor()
			return
		_clamp_target()
		if tower.is_pulled_out(grabbed):
			var block := grabbed
			release()
			tower.take_block(block)
		return
	if not enabled or camera == null:
		_set_hovered(null)
		return
	_update_hover()


func _update_hover() -> void:
	var viewport := get_viewport()
	if viewport.gui_get_hovered_control() != null or camera.left_drag_orbit:
		_set_hovered(null)
		return
	_set_hovered(block_at(viewport.get_mouse_position()))


## Palikka annetun ruudun pisteen kohdalla, tai null.
func block_at(screen_pos: Vector2) -> Block:
	var from := camera.project_ray_origin(screen_pos)
	var to := from + camera.project_ray_normal(screen_pos) * RAY_LENGTH
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	var collider: Object = hit.get("collider")
	if collider is Block and not (collider as Block).removed:
		return collider as Block
	return null


func _set_hovered(block: Block) -> void:
	if block == hovered:
		return
	if hovered and is_instance_valid(hovered) and not hovered.removed and hovered != grabbed:
		hovered.set_highlight(Block.Highlight.NONE)
	hovered = block
	if hovered:
		hovered.set_highlight(Block.Highlight.LOCKED if hovered.locked else Block.Highlight.HOVER)
	_update_cursor()
	hover_changed.emit(hovered)


func _begin_grab(block: Block) -> void:
	var axis := block.global_transform.basis.x
	axis.y = 0.0
	axis = axis.normalized()
	block.begin_hold(axis)
	block.set_highlight(Block.Highlight.GRAB)
	grabbed = block
	_axis_screen = _compute_axis_screen(block.global_position, axis)
	_update_cursor()
	grab_started.emit(block)


## Laskee, mihin suuntaan ja kuinka monta pikseliä palikan akseli kulkee näytöllä.
func _compute_axis_screen(pos: Vector3, axis: Vector3) -> Vector2:
	var p0 := camera.unproject_position(pos)
	var p1 := camera.unproject_position(pos + axis)
	var screen_axis := p1 - p0
	# Pikseleitä per metri tällä etäisyydellä (kameran oikealle-suunta).
	var px_per_m := (camera.unproject_position(pos + camera.global_transform.basis.x) - p0).length()
	# Akselin syvyyskomponentti: hiiren ylös-liike = poispäin kamerasta.
	var away := axis.dot(-camera.global_transform.basis.z)
	screen_axis += Vector2(0.0, -away * px_per_m * 0.7)
	if screen_axis.length() < 20.0:
		screen_axis = Vector2(0.0, -px_per_m * 0.7)
	return screen_axis


func _clamp_target() -> void:
	var current: float = grabbed.get_pull_offset()
	grabbed.hold_target = clampf(grabbed.hold_target, current - MAX_LEAD, current + MAX_LEAD)


func _update_cursor() -> void:
	var shape := Input.CURSOR_ARROW
	if grabbed:
		shape = Input.CURSOR_DRAG
	elif hovered:
		shape = Input.CURSOR_FORBIDDEN if hovered.locked else Input.CURSOR_POINTING_HAND
	Input.set_default_cursor_shape(shape)
