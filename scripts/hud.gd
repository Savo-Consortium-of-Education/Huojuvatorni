extends CanvasLayer
## Pelin HUD: taso, tavoite, aika, huojuntamittari, viestit sekä tauko-,
## voitto- ja häviöikkunat. Pelilogiikka on game_level.gd:ssä; HUD vain näyttää
## tiedot ja lähettää signaaleja nappien painalluksista.

signal pause_requested
signal resume_requested
signal restart_requested
signal menu_requested
signal next_requested

const COLOR_STABLE := Color(0.45, 0.86, 0.42)
const COLOR_WOBBLY := Color(1.0, 0.78, 0.25)
const COLOR_DANGER := Color(1.0, 0.3, 0.2)
const COLOR_ICON_EMPTY := Color(1, 1, 1, 0.14)
const COLOR_ICON_FULL := Color(1.0, 0.78, 0.38)

const LOSE_TIPS := [
	"Vinkki: kokeile palikkaa ensin varovasti. Jos torni liikkuu mukana, palikka on tiukassa – työnnä se takaisin.",
	"Vinkki: ohuemmat palikat eivät kanna yläpuolista kerrosta. Ne liukuvat ulos lähes itsestään.",
	"Vinkki: seuraa huojuntamittaria. Kun se nousee punaiselle, pysähdy ja anna tornin rauhoittua.",
	"Vinkki: keskimmäinen palikka on usein turvallisempi ottaa kuin reunimmainen.",
	"Vinkki: käännä kameraa – palikan voi myös työntää ulos tornin toiselta puolelta.",
]

@onready var level_label: Label = %LevelLabel
@onready var level_name: Label = %LevelName
@onready var time_value: Label = %TimeValue
@onready var pause_button: Button = %PauseButton
@onready var goal_count: Label = %GoalCount
@onready var goal_icons: HBoxContainer = %GoalIcons
@onready var wobble_bar: ProgressBar = %WobbleBar
@onready var wobble_state: Label = %WobbleState
@onready var danger_vignette: TextureRect = %DangerVignette
@onready var help_panel: PanelContainer = %HelpPanel
@onready var toast: Label = %Toast
@onready var center_message: Label = %CenterMessage
@onready var intro_card: Control = %IntroCard
@onready var pause_menu: Control = %PauseMenu
@onready var win_panel: Control = %WinPanel
@onready var lose_panel: Control = %LosePanel

var _wobble_fill: StyleBoxFlat
var _toast_tween: Tween
var _center_tween: Tween
var _goal := 10
var _shown_count := 0
var _time := 0.0
var _confetti: CPUParticles2D


func _ready() -> void:
	# Oma kopio täyttötyylistä, jotta mittarin väriä voi vaihtaa.
	_wobble_fill = wobble_bar.get_theme_stylebox("fill").duplicate()
	wobble_bar.add_theme_stylebox_override("fill", _wobble_fill)
	pause_button.pressed.connect(func() -> void: pause_requested.emit())
	%ResumeButton.pressed.connect(func() -> void: resume_requested.emit())
	%RestartButton.pressed.connect(func() -> void: restart_requested.emit())
	%PauseMenuButton.pressed.connect(func() -> void: menu_requested.emit())
	%NextButton.pressed.connect(func() -> void: next_requested.emit())
	%WinRetryButton.pressed.connect(func() -> void: restart_requested.emit())
	%WinMenuButton.pressed.connect(func() -> void: menu_requested.emit())
	%LoseRetryButton.pressed.connect(func() -> void: restart_requested.emit())
	%LoseMenuButton.pressed.connect(func() -> void: menu_requested.emit())
	for button: Button in [pause_button, %ResumeButton, %RestartButton, %PauseMenuButton, %NextButton,
			%WinRetryButton, %WinMenuButton, %LoseRetryButton, %LoseMenuButton]:
		button.pressed.connect(Game.play_ui.bind("click"))
		button.mouse_entered.connect(Game.play_ui.bind("hover"))
	_create_confetti()
	set_wobble(0.0)


func _process(delta: float) -> void:
	_time += delta
	# Vaara-vinjetti sykkii, kun torni huojuu paljon.
	var danger := clampf((wobble_bar.value - 0.55) / 0.45, 0.0, 1.0)
	if win_panel.visible or lose_panel.visible:
		danger = 0.0
	var pulse := danger * (0.65 + 0.35 * sin(_time * 9.0))
	danger_vignette.modulate.a = move_toward(danger_vignette.modulate.a, pulse, delta * 3.0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_help"):
		help_panel.visible = not help_panel.visible
	elif event.is_action_pressed("pause") and pause_menu.visible:
		resume_requested.emit()
		get_viewport().set_input_as_handled()


func setup_level(index: int, cfg: Dictionary) -> void:
	_goal = cfg.get("goal", 10)
	level_label.text = "TASO %d" % (index + 1)
	level_name.text = cfg.get("name", "")
	%IntroLevel.text = "TASO %d" % (index + 1)
	%IntroName.text = cfg.get("name", "")
	%IntroDesc.text = cfg.get("description", "")
	%IntroGoal.text = "Tavoite: poista %d palikkaa kaatamatta tornia" % _goal
	for child in goal_icons.get_children():
		child.queue_free()
	for i in _goal:
		var icon := ColorRect.new()
		icon.custom_minimum_size = Vector2(9, 22)
		icon.color = COLOR_ICON_EMPTY
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.pivot_offset_ratio = Vector2(0.5, 0.5)
		goal_icons.add_child(icon)
	set_goal(0)


func set_goal(count: int) -> void:
	goal_count.text = "%d / %d" % [count, _goal]
	var icons := goal_icons.get_children()
	for i in icons.size():
		var icon := icons[i] as ColorRect
		icon.color = COLOR_ICON_FULL if i < count else COLOR_ICON_EMPTY
		if i >= _shown_count and i < count:
			icon.scale = Vector2(1.8, 1.8)
			create_tween().tween_property(icon, "scale", Vector2.ONE, 0.35) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_shown_count = count
	if count > 0:
		goal_count.pivot_offset_ratio = Vector2(0.5, 0.5)
		goal_count.scale = Vector2(1.3, 1.3)
		create_tween().tween_property(goal_count, "scale", Vector2.ONE, 0.3) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func set_time(seconds: float) -> void:
	time_value.text = Game.format_time(seconds)


func set_wobble(value: float) -> void:
	wobble_bar.value = value
	var color: Color
	if value < 0.3:
		color = COLOR_STABLE.lerp(COLOR_WOBBLY, value / 0.3)
		wobble_state.text = "Vakaa"
	elif value < 0.65:
		color = COLOR_WOBBLY.lerp(COLOR_DANGER, (value - 0.3) / 0.35)
		wobble_state.text = "Huojuu"
	else:
		color = COLOR_DANGER
		wobble_state.text = "VAARA!"
	_wobble_fill.bg_color = color
	wobble_state.add_theme_color_override("font_color", color)


func show_toast(text: String, color := Color(1, 0.95, 0.85), duration := 2.2) -> void:
	toast.text = text
	toast.add_theme_color_override("font_color", color)
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(toast, "modulate:a", 1.0, 0.15)
	_toast_tween.tween_interval(duration)
	_toast_tween.tween_property(toast, "modulate:a", 0.0, 0.4)


## Iso viesti keskellä ruutua (esim. "ALOITA!", lähtölaskenta).
func show_center(text: String, color := Color(1, 0.9, 0.6), duration := 0.9) -> void:
	center_message.text = text
	center_message.add_theme_color_override("font_color", color)
	if _center_tween:
		_center_tween.kill()
	center_message.scale = Vector2(0.6, 0.6)
	center_message.modulate.a = 0.0
	_center_tween = create_tween()
	_center_tween.set_parallel(true)
	_center_tween.tween_property(center_message, "scale", Vector2.ONE, 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_center_tween.tween_property(center_message, "modulate:a", 1.0, 0.15)
	_center_tween.chain().tween_interval(duration)
	_center_tween.chain().tween_property(center_message, "modulate:a", 0.0, 0.3)


## Lentävä "+1" palikan kohdalla.
func show_plus_one(screen_pos: Vector2) -> void:
	var label := Label.new()
	label.text = "+1"
	label.theme_type_variation = &"ToastLabel"
	label.add_theme_font_size_override("font_size", 38)
	label.add_theme_color_override("font_color", COLOR_ICON_FULL)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Root.add_child(label)
	label.position = screen_pos - Vector2(24, 30)
	var tw := label.create_tween().set_parallel(true)
	tw.tween_property(label, "position:y", label.position.y - 90.0, 0.9) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(label, "modulate:a", 0.0, 0.9).set_delay(0.35)
	tw.chain().tween_callback(label.queue_free)


func show_intro() -> void:
	intro_card.visible = true
	intro_card.modulate.a = 0.0
	create_tween().tween_property(intro_card, "modulate:a", 1.0, 0.5)


func hide_intro() -> void:
	var tw := create_tween()
	tw.tween_property(intro_card, "modulate:a", 0.0, 0.4)
	tw.tween_callback(intro_card.hide)


func set_paused(paused: bool) -> void:
	pause_menu.visible = paused
	if paused:
		%ResumeButton.grab_focus()


func show_win(time_sec: float, best_sec: float, is_record: bool, taken: int, has_next: bool) -> void:
	%WinTime.text = Game.format_time(time_sec)
	%WinBest.text = Game.format_time(best_sec) if best_sec > 0.0 else "–"
	%WinBlocks.text = "%d / %d" % [taken, _goal]
	%RecordLabel.visible = is_record
	%NextButton.disabled = not has_next
	%NextNote.visible = not has_next
	_pop_panel(win_panel, win_panel.get_node("Center/Panel"))
	if has_next:
		%NextButton.grab_focus()
	else:
		%WinRetryButton.grab_focus()
	_confetti.position = Vector2($Root.size.x * 0.5, -20.0)
	_confetti.emission_rect_extents = Vector2($Root.size.x * 0.5, 10.0)
	_confetti.restart()


func show_lose(taken: int) -> void:
	%LoseInfo.text = "Poistit %d / %d palikkaa." % [taken, _goal]
	%LoseTip.text = LOSE_TIPS.pick_random()
	_pop_panel(lose_panel, lose_panel.get_node("Center/Panel"))
	%LoseRetryButton.grab_focus()


func _pop_panel(overlay: Control, panel: Control) -> void:
	overlay.visible = true
	overlay.modulate.a = 0.0
	panel.scale = Vector2(0.85, 0.85)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(overlay, "modulate:a", 1.0, 0.3)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _create_confetti() -> void:
	_confetti = CPUParticles2D.new()
	_confetti.emitting = false
	_confetti.one_shot = true
	_confetti.amount = 220
	_confetti.lifetime = 4.0
	_confetti.explosiveness = 0.85
	_confetti.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_confetti.direction = Vector2(0, 1)
	_confetti.spread = 35.0
	_confetti.gravity = Vector2(0, 260)
	_confetti.initial_velocity_min = 60.0
	_confetti.initial_velocity_max = 260.0
	_confetti.angular_velocity_min = -360.0
	_confetti.angular_velocity_max = 360.0
	_confetti.scale_amount_min = 5.0
	_confetti.scale_amount_max = 10.0
	var colors := Gradient.new()
	colors.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	colors.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8])
	colors.colors = PackedColorArray([
		Color(1.0, 0.78, 0.3), Color(1.0, 0.45, 0.35), Color(0.45, 0.85, 0.5),
		Color(0.45, 0.7, 1.0), Color(1.0, 0.95, 0.85),
	])
	_confetti.color_initial_ramp = colors
	$Root.add_child(_confetti)
