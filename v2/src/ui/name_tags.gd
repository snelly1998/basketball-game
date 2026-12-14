class_name NameTags
extends Control
## Online: the name of each friend over the player they control, in their
## team colour. Your own player already has the ring under his feet.

var cam: Camera3D
var rig: RigView
var alpha := 1.0
var tags: Array = []          # [[player index, name, team], ...]
var _font: Font
const COLS := [Color(0.45, 0.7, 1.0), Color(1.0, 0.45, 0.4)]


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _process(_dt: float) -> void:
	queue_redraw()


func _draw() -> void:
	if cam == null or rig == null or not is_instance_valid(rig) or tags.is_empty():
		return
	var u := get_viewport_rect().size.y / 900.0
	var sz := int(15 * u)
	for t in tags:
		var hp := rig.joint(int(t[0]), Body.HEAD, alpha) + Vector3.UP * 0.42
		if cam.is_position_behind(hp):
			continue
		var sp := cam.unproject_position(hp)
		var w := 260.0 * u
		var p := sp - Vector2(w * 0.5, 0)
		draw_string_outline(_font, p, str(t[1]), HORIZONTAL_ALIGNMENT_CENTER, w, sz, maxi(sz / 6, 2), Color(0, 0, 0, 0.8))
		draw_string(_font, p, str(t[1]), HORIZONTAL_ALIGNMENT_CENTER, w, sz, COLS[clampi(int(t[2]), 0, 1)])
