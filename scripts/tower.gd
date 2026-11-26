extends Node3D
## Torni.
##
## - Rakentaa palikat tason asetuksista (levels.gd).
## - Toistaa rakennusanimaation, jonka ajan fysiikka on jäässä.
## - Pelin aikana valvoo tornia: huojunta-arvo HUDille ja kaatumisen tunnistus.
##
## Pelattavuuden ydin: osa palikoista on hieman ohuempia (THIN_AMOUNT). Ohut palikka
## ei kanna yläpuolista kerrosta, joten se liukuu helposti ulos. Täysikokoiset
## palikat ovat kuorman alla ja kitka pitää ne tiukasti paikallaan.

signal intro_finished
signal block_taken(block: RigidBody3D, total: int)
signal collapsed

const BlockScene := preload("res://scenes/block.tscn")
const Block := preload("res://scripts/block.gd")

const LAYER_GAP := 0.0005      # pieni rako kerrosten välillä, ettei mikään ole alussa sisäkkäin
const SIDE_GAP := 0.006        # rako vierekkäisten palikoiden välillä
const THIN_AMOUNT := 0.013     # kuinka paljon "löysä" palikka on ohuempi
const DROP_HEIGHT := 3.0       # rakennusanimaation pudotuskorkeus

## Päävalikon koristetorni pysyy jäässä eikä sitä valvota.
@export var decorative := false

var config := {}
var blocks: Array[Block] = []
var layer_count := 0
var per_layer := 3
var block_size := Vector3(1.5, 0.3, 0.5)
var taken_count := 0
var monitoring := false
var has_collapsed := false
## 0..1, kuinka paljon torni huojuu (HUDin mittari).
var wobble := 0.0

var _top_baseline := Vector3.ZERO


func build(cfg: Dictionary, seed_value: int = 0) -> void:
	_clear()
	config = cfg
	layer_count = cfg.get("layers", 18)
	per_layer = cfg.get("blocks_per_layer", 3)
	block_size = cfg.get("block_size", Vector3(1.5, 0.3, 0.5))
	var locked_layers: int = cfg.get("locked_top_layers", 1)
	var rng := RandomNumberGenerator.new()
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()

	var length := block_size.x
	var height := block_size.y
	var width := block_size.z

	# Arvotaan ensin kaikkien kerrosten palikoiden korkeudet. Varmistetaan, että löysiä
	# (ohuita) palikoita on vähintään tavoite + 2, ettei satunnainen torni ole mahdoton.
	var all_heights: Array = []
	for layer in layer_count:
		all_heights.append(_layer_heights(rng, layer, height))
	var playable_layers := layer_count - locked_layers
	var min_loose: int = mini(int(cfg.get("goal", 10)) + 2, playable_layers)
	var guard := 0
	while _count_thin(all_heights, playable_layers, height) < min_loose and guard < 200:
		guard += 1
		var heights_in_layer: Array[float] = all_heights[rng.randi_range(0, playable_layers - 1)]
		if heights_in_layer.min() < height - 0.001:
			continue  # kerroksessa on jo löysä palikka
		var middle := int(per_layer * 0.5)
		heights_in_layer[middle] = height - THIN_AMOUNT  # keskimmäinen löysäksi
		if not _supports_center(heights_in_layer, height):
			heights_in_layer[middle] = height  # tuenta jäisi yksipuoliseksi -> perutaan

	var y := 0.0
	for layer in layer_count:
		var yaw := 0.0 if layer % 2 == 0 else PI * 0.5
		var base_basis := Basis(Vector3.UP, yaw)
		var heights: Array[float] = all_heights[layer]
		for i in per_layer:
			var h: float = heights[i]
			var block: Block = BlockScene.instantiate()
			var side_offset := (i - (per_layer - 1) * 0.5) * (width + SIDE_GAP)
			var pos := base_basis.z * side_offset + base_basis.x * rng.randf_range(-0.02, 0.02)
			pos.y = y + h * 0.5
			block.transform = Transform3D(Basis(Vector3.UP, yaw + rng.randf_range(-0.003, 0.003)), pos)
			block.setup(Vector3(length, h, width), layer, i, rng.randf_range(0.0, 50.0), _random_tint(rng))
			block.is_thin = h < height - 0.001
			block.locked = layer >= layer_count - locked_layers
			block.freeze = true
			block.impact.connect(_on_block_impact)
			block.landed.connect(_on_block_landed)
			add_child(block)
			blocks.append(block)
		y += height + LAYER_GAP


## Tornin korkeus metreinä.
func get_tower_height() -> float:
	return layer_count * (block_size.y + LAYER_GAP)


## Rakennusanimaatio. Lähettää intro_finished-signaalin, kun kaikki palikat ovat paikallaan.
func play_intro() -> void:
	var last := 0.0
	for block in blocks:
		var delay: float = block.layer * 0.075 + block.slot * 0.03
		block.play_drop_in(delay, DROP_HEIGHT)
		last = maxf(last, delay)
	# Tween on sidottu torniin: jos kohtaus vaihtuu kesken animaation, mitään ei jää roikkumaan.
	var tw := create_tween()
	tw.tween_interval(last + 0.6)
	tw.tween_callback(intro_finished.emit)


## Vapauttaa fysiikan rakennusanimaation jälkeen.
func activate() -> void:
	if decorative:
		return
	for block in blocks:
		block.freeze = false
		block.sleeping = false


## Tallentaa asettuneen tornin asennot ja aloittaa valvonnan.
func capture_baseline() -> void:
	for block in blocks:
		block.start_position = block.global_position
	_top_baseline = _top_center()
	monitoring = true


func stop_monitoring() -> void:
	monitoring = false


## Nopeimman (ei vedettävän) palikan nopeus, m/s.
func get_max_speed() -> float:
	var max_speed := 0.0
	for block in blocks:
		if not block.held and not block.removed and not block.sleeping:
			max_speed = maxf(max_speed, block.linear_velocity.length())
	return max_speed


## Onko pelaajan vetämä palikka kokonaan tornin ulkopuolella?
## Raja = puolikas palikan pituutta + ristikkäisten kerrosten puolikas leveys + pieni vara.
func is_pulled_out(block: Block) -> bool:
	var rel := block.global_position - global_position
	var footprint_half := (per_layer * block_size.z + (per_layer - 1) * SIDE_GAP) * 0.5
	return absf(rel.dot(block.hold_axis)) > block_size.x * 0.5 + footprint_half + 0.02


## Palikka on otettu tornista: lasketaan ja animoidaan pois.
func take_block(block: Block) -> void:
	if block.removed:
		return
	taken_count += 1
	# Poistetaan listasta heti: palikka vapauttaa itsensä animaation lopuksi.
	blocks.erase(block)
	block.animate_removal()
	block_taken.emit(block, taken_count)


func _physics_process(delta: float) -> void:
	if not monitoring or has_collapsed:
		return
	var max_speed := 0.0
	var fell_out: Array[Block] = []
	for block in blocks:
		if block.removed or block.held:
			continue
		var pos := block.global_position
		var drop := block.start_position.y - pos.y
		if drop > block_size.y * 0.7:
			# Pelaajan liikuttama palikka, joka putosi tornin ulkopuolelle, lasketaan otetuksi.
			if block.touched and _horizontal_distance(pos) > block_size.x * 0.55:
				fell_out.append(block)
				continue
			_collapse()
			return
		if not block.sleeping:
			max_speed = maxf(max_speed, block.linear_velocity.length())
	for block in fell_out:
		take_block(block)
	# Mittari kuvaa ensisijaisesti liikettä. Pysyvä kallistuma nostaa sitä vain vähän.
	var lean := _top_center() - _top_baseline
	lean.y = 0.0
	var lean_part := clampf((lean.length() - 0.04) / 0.5, 0.0, 1.0) * 0.6
	var target := clampf(maxf(lean_part, max_speed / 0.6), 0.0, 1.0)
	var rate := 12.0 if target > wobble else 2.0
	wobble = lerpf(wobble, target, 1.0 - exp(-delta * rate))


func _collapse() -> void:
	has_collapsed = true
	monitoring = false
	collapsed.emit()


func _horizontal_distance(pos: Vector3) -> float:
	var rel := pos - global_position
	return Vector2(rel.x, rel.z).length()


func _top_center() -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for block in blocks:
		if block.layer == layer_count - 1 and not block.removed:
			sum += block.global_position
			n += 1
	return sum / n if n > 0 else Vector3.ZERO


## Arpoo kerroksen palikoiden korkeudet: osa palikoista on ohuempia (löysiä).
func _layer_heights(rng: RandomNumberGenerator, layer: int, full: float) -> Array[float]:
	var heights: Array[float] = []
	heights.resize(per_layer)
	heights.fill(full)
	if layer == layer_count - 1:
		return heights
	var thin := full - THIN_AMOUNT
	var r := rng.randf()
	if per_layer == 3:
		# Huom: kuviota "molemmat reunat ohuita" ei käytetä - silloin yläpuolinen
		# kerros keinuu pelkän keskipalikan varassa ja koko torni kallistuu heti alussa.
		if r < 0.25:
			pass  # kaikki tiukkoja
		elif r < 0.6:
			heights[1] = thin  # keskimmäinen löysä
		else:
			heights[0 if rng.randf() < 0.5 else 2] = thin  # toinen reunoista löysä
	else:
		# Yleinen tapaus muille tornimuodoille: ohennetaan muutama palikka, mutta kantavien
		# (täysikokoisten) palikoiden pitää ulottua keskilinjan molemmin puolin, muuten
		# yläpuolinen kerros kallistuu heti alussa. Kelvoton arvonta yritetään uudelleen.
		for attempt in 10:
			var candidate: Array[float] = []
			candidate.resize(per_layer)
			candidate.fill(full)
			var count := rng.randi_range(0, maxi(0, per_layer - 2))
			for k in count:
				candidate[rng.randi_range(0, per_layer - 1)] = thin
			if _supports_center(candidate, full):
				heights = candidate
				break
	return heights


## Ulottuvatko kerroksen täysikokoiset (kantavat) palikat keskilinjan molemmin puolin?
func _supports_center(heights: Array[float], full: float) -> bool:
	var center := (per_layer - 1) * 0.5
	var first_full := heights.find(full)
	var last_full := heights.rfind(full)
	return first_full != -1 and first_full <= center and last_full >= center


## Montako ohutta palikkaa on kerroksissa 0..layers-1.
func _count_thin(all_heights: Array, layers: int, full: float) -> int:
	var count := 0
	for layer in layers:
		for h: float in all_heights[layer]:
			if h < full - 0.001:
				count += 1
	return count


func _random_tint(rng: RandomNumberGenerator) -> Color:
	var v := rng.randf_range(0.9, 1.08)
	return Color(v * rng.randf_range(0.98, 1.03), v, v * rng.randf_range(0.93, 1.02))


func _clear() -> void:
	for block in blocks:
		if is_instance_valid(block):
			block.queue_free()
	blocks.clear()
	taken_count = 0
	monitoring = false
	has_collapsed = false
	wobble = 0.0


func _on_block_impact(_block: RigidBody3D, speed: float) -> void:
	Game.play_impact(speed)


func _on_block_landed(block: Block) -> void:
	Game.play_impact(0.45, 0.85 + block.layer * 0.025)
