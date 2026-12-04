class_name V65CombatDock
extends Control
## Native presentation only. The Bootstrap's existing CombatFireButton signals
## continue to reach its authoritative combat/loot handlers.
const FRAME := preload("res://src/presentation/ui/v65_assets/v10frame.webp")
const DECK := preload("res://src/presentation/ui/v65_assets/v11deck.webp")
const ATTACK_RIM := preload("res://src/presentation/ui/v65_assets/02_saldiri_dugmesi.webp")
const SMALL_RIM := preload("res://src/presentation/ui/v65_assets/02_koyu_kucuk_dugme.webp")
const CANNON_ICON := preload("res://src/presentation/ui/v65_assets/03_top_atesi.webp")
const ROUND_ICON := preload("res://src/presentation/ui/v65_assets/134913_agir_gulle.webp")
const EMBER_ICON := preload("res://src/presentation/ui/v65_assets/25_ates_gullesi.webp")
const HARPOON_ICON := preload("res://src/presentation/ui/v65_assets/134913_zipkin.webp")
const EMBER_ID := "ammo.core_ember"

var ammo_button: CombatFireButton
var ammo_open := false
var _fire: CombatFireButton
var _harpoon: CombatFireButton
var _pickup: Button
var _core: Array[CombatFireButton]
var _underlay: Panel
var _frame: TextureRect
var _deck: TextureRect
var _ammo_icon: TextureRect
var _menu_panel: Panel
var _feedback: Dictionary = {}
var _modal_open := false
var _pickup_available := false
var _selected := ""

## Logical-pixel geometry; touch is supplied by the viewport adapter.
## The upper strip background extends behind the original frame, not across
## the buttons. The two hit boxes are above the attack circle, without overlap.
static func layout_rects(safe: Rect2, requested_touch: float = 88.0) -> Dictionary:
	var touch := minf(maxf(requested_touch, 44.0), minf(safe.size.x / 7.0, safe.size.y / 6.0))
	var margin := clampf(touch * 0.18, 8.0, 28.0)
	var width := minf(safe.size.x - margin * 2.0, maxf(touch * 5.8, minf(safe.size.x * 0.48, safe.size.y * 0.84)))
	var height := width * 467.0 / 1400.0
	var origin := safe.end - Vector2(width + margin, height + margin)
	var frame := Rect2(origin, Vector2(width, height))
	var join_y := frame.position.y + height * 0.18
	var gap := maxf(4.0, touch * 0.04)
	var strip_width := touch * 2.0 + gap * 3.0
	var strip_x := frame.end.x - width * 0.013 - strip_width
	var strip_y := join_y - touch - gap * 2.0
	var strip := Rect2(Vector2(strip_x, strip_y), Vector2(strip_width, touch + gap * 2.0 + height * 0.42))
	var ammo := Rect2(Vector2(strip_x + gap, strip_y + gap), Vector2.ONE * touch)
	var harpoon := Rect2(Vector2(ammo.end.x + gap, ammo.position.y), Vector2.ONE * touch)
	var fire_size := maxf(touch, minf(height * 0.64, touch * 1.42))
	var fire := Rect2(origin + Vector2(width * 0.843, height * 0.55) - Vector2.ONE * fire_size * 0.5, Vector2.ONE * fire_size)
	var menu_w := touch * 2.6
	var menu_x := maxf(safe.position.x + margin, strip_x - menu_w - gap)
	var menu_y := maxf(safe.position.y + margin, strip_y - touch - gap)
	var menu := Rect2(Vector2(menu_x, menu_y), Vector2(menu_w, touch * 2.0 + gap * 3.0))
	var round_choice := Rect2(menu.position + Vector2.ONE * gap, Vector2(menu_w - gap * 2.0, touch))
	var ember_choice := Rect2(round_choice.position + Vector2(0, touch + gap), round_choice.size)
	var pickup_w := touch * 1.5
	var pickup_x := frame.position.x - pickup_w - gap * 2.0
	var pickup_y := frame.end.y - touch
	if pickup_x < safe.position.x + margin:
		pickup_x = frame.position.x
		pickup_y = frame.position.y - touch - gap * 2.0
	var pickup := Rect2(Vector2(pickup_x, pickup_y), Vector2(pickup_w, touch))
	return {"frame": frame, "strip": strip, "ammo": ammo, "harpoon": harpoon,
		"fire": fire, "menu": menu, "round": round_choice, "ember": ember_choice, "pickup": pickup,
		"touch": touch, "margin": margin}


func configure(ui: CanvasLayer, fire: CombatFireButton, harpoon: CombatFireButton,
		pickup: Button, core: Array[CombatFireButton], reset_touch: Callable) -> void:
	name = "V65CombatDock"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fire = fire
	_harpoon = harpoon
	_pickup = pickup
	_core = core
	ui.add_child(self)
	ui.move_child(self, 0)
	_underlay = Panel.new()
	_underlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_underlay.add_theme_stylebox_override("panel", _panel_style(false))
	add_child(_underlay)
	_deck = _texture(self, DECK)
	_frame = _texture(self, FRAME)
	_menu_panel = Panel.new()
	_menu_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_panel.add_theme_stylebox_override("panel", _panel_style(true))
	add_child(_menu_panel)
	ammo_button = CombatFireButton.new()
	ammo_button.name = "V65AmmoSelector"
	ammo_button.text = "Mühimmat"
	ammo_button.focus_mode = Control.FOCUS_NONE
	ammo_button.mouse_filter = Control.MOUSE_FILTER_STOP
	ammo_button.touch_captured.connect(reset_touch)
	ammo_button.pressed.connect(_toggle_ammo_menu)
	ui.add_child(ammo_button)
	_fire.name = "V65CannonFire"
	_harpoon.name = "V65Harpoon"
	_skin_button(_fire, ATTACK_RIM, CANNON_ICON, "ATEŞ")
	_skin_button(_harpoon, SMALL_RIM, HARPOON_ICON, "ZIPKIN")
	_ammo_icon = _skin_button(ammo_button, SMALL_RIM, ROUND_ICON, "Mühimmat")
	for index in range(2):
		var choice := _core[index]
		choice.name = "V65RoundAmmo" if index == 0 else "V65EmberAmmo"
		choice.add_theme_font_size_override("font_size", 22)
		choice.icon = ROUND_ICON if index == 0 else EMBER_ICON
		choice.expand_icon = true
		choice.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		choice.pressed.connect(close_ammo_menu)
	_apply_visibility()


func _panel_style(closed: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.082, 0.137, 0.166, 1.0)
	style.border_color = Color(0.67, 0.51, 0.31, 1.0)
	style.set_border_width_all(2)
	if not closed:
		style.border_width_bottom = 0
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.corner_radius_bottom_left = 10 if closed else 0
	style.corner_radius_bottom_right = 10 if closed else 0
	return style


func _texture(parent: Control, source: Texture2D) -> TextureRect:
	var art := TextureRect.new()
	art.texture = source
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)
	return art


func _skin_button(button: CombatFireButton, rim: Texture2D, icon: Texture2D, caption: String) -> TextureRect:
	# Keep the native button and its existing text/feedback contract.
	button.tooltip_text = caption
	button.add_theme_font_size_override("font_size", 12)
	for style in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		button.add_theme_stylebox_override(style, StyleBoxEmpty.new())
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(color_name, Color.TRANSPARENT)
	var rim_art := _texture(button, rim)
	rim_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rim_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var icon_art := _texture(button, icon)
	icon_art.anchor_left = 0.18
	icon_art.anchor_top = 0.18
	icon_art.anchor_right = 0.82
	icon_art.anchor_bottom = 0.82
	icon_art.offset_left = 0
	icon_art.offset_top = 0
	icon_art.offset_right = 0
	icon_art.offset_bottom = 0
	icon_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(1.0, 0.89, 0.66))
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	button.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_feedback[button] = {"label": label, "default": caption, "rim": rim_art, "icon": icon_art}
	return icon_art


func _place(control: Control, rect: Rect2) -> void:
	control.position = rect.position
	control.size = rect.size


func layout(safe: Rect2, touch: float) -> void:
	var rects := layout_rects(safe, touch)
	var frame: Rect2 = rects["frame"]
	_place(_underlay, rects["strip"])
	_place(_deck, frame)
	_place(_frame, frame)
	_place(_menu_panel, rects["menu"])
	_place(ammo_button, rects["ammo"])
	_place(_harpoon, rects["harpoon"])
	_place(_fire, rects["fire"])
	_place(_pickup, rects["pickup"])
	_place(_core[0], rects["round"])
	_place(_core[1], rects["ember"])
	var margin: float = rects["margin"]
	var unit: float = rects["touch"]
	var available := frame.position.x - safe.position.x - margin * 2.0
	var wide := available >= unit * 3.5
	# Keep existing repair/board/action controls reachable without occupying
	# the art. These are not mock gameplay services.
	for index in range(2, _core.size()):
		var control := _core[index]
		var column := index - 2
		var utility_size := Vector2(unit * 1.7, unit)
		if wide:
			control.position = Vector2(safe.position.x + margin + float(column % 2) * (utility_size.x + 6.0),
				safe.end.y - margin - float(floori(float(column) / 2.0) + 1) * (unit + 6.0))
		else:
			control.position = Vector2(safe.position.x + margin + float(column) * (utility_size.x + 6.0),
				frame.position.y - unit * 3.0 - 12.0)
		control.size = utility_size
		control.add_theme_font_size_override("font_size", 20)


func set_selected_ammo(id: String) -> void:
	if id == _selected:
		return
	_selected = id
	_ammo_icon.texture = EMBER_ICON if id == EMBER_ID else ROUND_ICON


func close_ammo_menu() -> void:
	ammo_open = false
	_apply_visibility()


func _toggle_ammo_menu() -> void:
	if not _modal_open:
		ammo_open = not ammo_open
		_apply_visibility()


func refresh(selected_ammo: String, modal_open: bool, pickup_available: bool) -> void:
	set_selected_ammo(selected_ammo)
	if modal_open != _modal_open or pickup_available != _pickup_available:
		_modal_open = modal_open
		_pickup_available = pickup_available
		if modal_open:
			ammo_open = false
		_apply_visibility()
	for key in _feedback:
		var button: CombatFireButton = key
		var record: Dictionary = _feedback[key]
		var label: Label = record["label"]
		var next_text := "" if button.text == record["default"] else button.text
		if label.text != next_text:
			label.text = next_text
		var tint := Color(0.62, 0.62, 0.62, 0.58) if button.disabled else Color.WHITE
		var rim: TextureRect = record["rim"]
		var icon: TextureRect = record["icon"]
		rim.modulate = tint
		icon.modulate = tint
	ammo_button.disabled = _fire.disabled


func _apply_visibility() -> void:
	visible = not _modal_open
	_fire.visible = not _modal_open
	_harpoon.visible = not _modal_open
	ammo_button.visible = not _modal_open
	_pickup.visible = not _modal_open and _pickup_available
	_menu_panel.visible = not _modal_open and ammo_open
	for index in _core.size():
		_core[index].visible = not _modal_open and (index >= 2 or ammo_open)
