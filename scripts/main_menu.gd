extends Node3D
## Päävalikko: taustalla hitaasti kiertyvä koristetorni, huojuva otsikko ja painikkeet.

const Levels := preload("res://scripts/levels.gd")

@onready var tower: Node3D = $Tower
@onready var title_top: Label = %TitleTop
@onready var title_bottom: Label = %TitleBottom
@onready var subtitle: Label = %Subtitle
@onready var buttons: VBoxContainer = %Buttons
@onready var play_button: Button = %PlayButton
@onready var howto_button: Button = %HowToButton
@onready var quit_button: Button = %QuitButton
@onready var best_label: Label = %BestLabel
@onready var howto_panel: Control = %HowToPanel
@onready var close_howto_button: Button = %CloseHowToButton

var _time := 0.0


func _ready() -> void:
	tower.build(Levels.get_level(0), 1126)
	tower.play_intro()

	play_button.pressed.connect(_on_play_pressed)
	howto_button.pressed.connect(_show_howto.bind(true))
	close_howto_button.pressed.connect(_show_howto.bind(false))
	quit_button.pressed.connect(_on_quit_pressed)
	for button: Button in [play_button, howto_button, quit_button, close_howto_button]:
		_add_button_juice(button)
	# Selainversiossa ei voi lopettaa peliä.
	quit_button.visible = not OS.has_feature("web")

	var best: float = Game.get_best_time(0)
	best_label.text = "Paras aika: %s" % Game.format_time(best) if best > 0.0 else ""

	_play_entrance()
	play_button.grab_focus.call_deferred()


func _process(delta: float) -> void:
	_time += delta
	# Otsikko huojuu kuin torni.
	title_top.rotation = sin(_time * 1.3) * 0.022
	title_bottom.rotation = sin(_time * 1.3 + 1.1) * 0.035


func _unhandled_input(event: InputEvent) -> void:
	if howto_panel.visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause")):
		_show_howto(false)
		get_viewport().set_input_as_handled()


func _on_play_pressed() -> void:
	Game.start_level(0)


func _on_quit_pressed() -> void:
	buttons.process_mode = Node.PROCESS_MODE_DISABLED
	Game.quit_game()


func _show_howto(open: bool) -> void:
	howto_panel.visible = open
	if open:
		var panel: Control = %HowToPanel.get_node("Center/Panel")
		panel.scale = Vector2(0.9, 0.9)
		howto_panel.modulate.a = 0.0
		var tw := create_tween().set_parallel(true)
		tw.tween_property(howto_panel, "modulate:a", 1.0, 0.25)
		tw.tween_property(panel, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		close_howto_button.grab_focus()
	else:
		howto_button.grab_focus()


func _add_button_juice(button: Button) -> void:
	button.pivot_offset_ratio = Vector2(0.5, 0.5)
	button.mouse_entered.connect(func() -> void:
		_tween_scale(button, 1.06)
		Game.play_ui("hover"))
	button.mouse_exited.connect(_tween_scale.bind(button, 1.0))
	button.focus_entered.connect(_tween_scale.bind(button, 1.04))
	button.focus_exited.connect(_tween_scale.bind(button, 1.0))
	button.pressed.connect(Game.play_ui.bind("click"))


func _tween_scale(control: Control, target: float) -> void:
	create_tween().tween_property(control, "scale", Vector2.ONE * target, 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Otsikko ja painikkeet liukuvat sisään porrastetusti.
func _play_entrance() -> void:
	var items: Array[Control] = [title_top, title_bottom, subtitle]
	for child in buttons.get_children():
		items.append(child as Control)
	var delay := 0.25
	for item in items:
		item.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_property(item, "modulate:a", 1.0, 0.45)
		delay += 0.09
