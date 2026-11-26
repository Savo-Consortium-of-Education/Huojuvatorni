extends RigidBody3D
## Yksittäinen puupalikka.
##
## - Ulkoasu: proseduraalinen puushaderi ja korostus, kun hiiri on päällä.
## - Kun pelaaja vetää palikkaa, _integrate_forces toimii "kätenä": se työntää
##   palikkaa sen pituusakselin suuntaisesti RAJOITETULLA voimalla, kannattelee
##   palikan painon ja pitää sen suorassa. Jos palikan päällä on kuormaa, kitka
##   estää liikkeen ja torni alkaa huojua - aivan kuten oikeassa pelissä.

signal impact(block: RigidBody3D, speed: float)
signal landed(block: RigidBody3D)

const WOOD_SHADER := preload("res://shaders/wood.gdshader")

enum Highlight { NONE, HOVER, GRAB, LOCKED }

# "Käden" säätöarvot. Testattu Jolt-fysiikalla 120 Hz:n päivitystaajuudella.
const PULL_MAX_SPEED := 1.6        # m/s, palikan suurin liikenopeus vedettäessä
const PULL_SPEED_GAIN := 10.0      # 1/s, kuinka nopeasti palikka seuraa hiirtä
const PULL_RESPONSE := 0.06        # s, voiman vasteaika
const PULL_MAX_FORCE_G := 12.0     # suurin vetovoima palikan painon monikertoina

var size := Vector3(1.5, 0.3, 0.5)
var layer := 0
var slot := 0
## Ohuempi palikka ei kanna yläpuolista kerrosta -> se on "löysä".
var is_thin := false
## Lukittuun palikkaan (ylin kerros) ei saa koskea.
var locked := false
var removed := false
## Pelaaja on koskenut tähän palikkaan.
var touched := false
## Palikan sijainti, kun torni oli asettunut. Käytetään kaatumisen tunnistukseen.
var start_position := Vector3.ZERO

var held := false
var hold_axis := Vector3.RIGHT
var hold_origin := Vector3.ZERO
var hold_height := 0.0
var hold_up := Vector3.UP
## Tavoitesiirtymä pituusakselilla (metreinä) suhteessa tarttumiskohtaan.
var hold_target := 0.0

var _material: ShaderMaterial
var _highlight_tween: Tween
var _highlight_value := 0.0
var _prev_velocity := Vector3.ZERO
var _last_impact_msec := 0

@onready var mesh_instance: MeshInstance3D = $Mesh


## Kutsutaan ennen kuin palikka lisätään puuhun.
func setup(p_size: Vector3, p_layer: int, p_slot: int, wood_seed: float, tint: Color) -> void:
	size = p_size
	layer = p_layer
	slot = p_slot
	_material = ShaderMaterial.new()
	_material.shader = WOOD_SHADER
	_material.set_shader_parameter("half_size", size * 0.5)
	_material.set_shader_parameter("wood_seed", wood_seed)
	_material.set_shader_parameter("tint", tint)
	var box := BoxMesh.new()
	box.size = size
	box.material = _material
	var shape := BoxShape3D.new()
	shape.size = size
	$Mesh.mesh = box
	$Collision.shape = shape


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _physics_process(_delta: float) -> void:
	_prev_velocity = linear_velocity


func get_prev_velocity() -> Vector3:
	return _prev_velocity


# --- Korostus -------------------------------------------------------------------

func set_highlight(mode: Highlight) -> void:
	if _material == null:
		return
	var target := 0.0
	match mode:
		Highlight.HOVER:
			target = 0.7
			_material.set_shader_parameter("highlight_color", Color(1.0, 0.78, 0.32))
		Highlight.GRAB:
			target = 1.0
			_material.set_shader_parameter("highlight_color", Color(1.0, 0.9, 0.55))
		Highlight.LOCKED:
			target = 0.8
			_material.set_shader_parameter("highlight_color", Color(1.0, 0.2, 0.12))
	if _highlight_tween:
		_highlight_tween.kill()
	_highlight_tween = create_tween()
	_highlight_tween.tween_method(_set_highlight_value, _highlight_value, target, 0.12)


func _set_highlight_value(value: float) -> void:
	_highlight_value = value
	_material.set_shader_parameter("highlight", value)


# --- Vetäminen ----------------------------------------------------------------------

func begin_hold(axis: Vector3) -> void:
	held = true
	touched = true
	hold_axis = axis
	hold_origin = global_position
	hold_height = global_position.y
	hold_up = global_transform.basis.y.normalized()
	hold_target = 0.0
	can_sleep = false
	sleeping = false


func end_hold() -> void:
	held = false
	can_sleep = true


## Kuinka paljon palikka on liikkunut pituusakselillaan tarttumisen jälkeen.
func get_pull_offset() -> float:
	return (global_position - hold_origin).dot(hold_axis)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not held:
		return
	var g := state.total_gravity.length()
	var m := mass
	var xf := state.transform
	var vel := state.linear_velocity

	# 1) Veto/työntö pituusakselilla: nopeusohjaus, jonka voima on rajattu.
	var current := (xf.origin - hold_origin).dot(hold_axis)
	var v_axis := vel.dot(hold_axis)
	var v_wanted := clampf((hold_target - current) * PULL_SPEED_GAIN, -PULL_MAX_SPEED, PULL_MAX_SPEED)
	var max_force := PULL_MAX_FORCE_G * m * g
	var f_axis := clampf((v_wanted - v_axis) * m / PULL_RESPONSE, -max_force, max_force)

	# 2) Käsi kannattelee palikan painon ja pitää sen alkuperäisellä korkeudella.
	var f_up := clampf(m * g + m * ((hold_height - xf.origin.y) * 40.0 - vel.y * 8.0), 0.0, 3.0 * m * g)

	# 3) Sivuttaisliikkeen vaimennus (sormet ohjaavat palikkaa suoraan).
	var side := Vector3.UP.cross(hold_axis).normalized()
	var f_side := clampf(-vel.dot(side) * m / 0.1, -2.0 * m * g, 2.0 * m * g)

	state.apply_central_force(hold_axis * f_axis + Vector3.UP * f_up + side * f_side)

	# 4) Pidetään palikka suorassa ja vaimennetaan kiertymistä.
	var w := state.angular_velocity
	var tilt := xf.basis.y.normalized().cross(hold_up)
	var torque := (tilt * 30.0 - Vector3(w.x, 0.0, w.z) * 6.0) * 0.2
	torque.y = -w.y * 0.8
	state.apply_torque(torque)


# --- Animaatiot ---------------------------------------------------------------------

## Rakennusanimaatio: palikka putoaa paikalleen (vain grafiikka liikkuu, fysiikka on jäässä).
func play_drop_in(delay: float, drop_height: float) -> void:
	mesh_instance.position = Vector3(0.0, drop_height, 0.0)
	mesh_instance.visible = false
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_callback(mesh_instance.show)
	tw.tween_property(mesh_instance, "position", Vector3.ZERO, 0.36) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: landed.emit(self))
	tw.tween_property(mesh_instance, "position", Vector3(0.0, 0.03, 0.0), 0.06) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mesh_instance, "position", Vector3.ZERO, 0.08) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## Palikka poistuu pelistä: nousee ylös ja kutistuu pois.
func animate_removal() -> void:
	removed = true
	held = false
	set_highlight(Highlight.NONE)
	collision_layer = 0
	collision_mask = 0
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	var outward := Vector3(global_position.x, 0.0, global_position.z)
	outward = outward.normalized() if outward.length() > 0.01 else Vector3.ZERO
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "global_position", global_position + Vector3.UP * 0.9 + outward * 0.5, 0.5) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(mesh_instance, "scale", Vector3.ONE * 0.01, 0.5) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(queue_free)


# --- Äänet ------------------------------------------------------------------------------

func _on_body_entered(other: Node) -> void:
	if removed:
		return
	var other_velocity := Vector3.ZERO
	if other.has_method("get_prev_velocity"):
		other_velocity = other.get_prev_velocity()
	var speed := (_prev_velocity - other_velocity).length()
	if speed < 0.35:
		return
	var now := Time.get_ticks_msec()
	if now - _last_impact_msec < 90:
		return
	_last_impact_msec = now
	impact.emit(self, speed)
