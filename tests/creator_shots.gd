extends SceneTree
## Screenshots of the move and jumpshot creator, for checking the layout:
## godot --path . -s tests/creator_shots.gd -- --out=DIR   (needs a display)

const CreatorMenu = preload("res://scripts/creator/creator_menu.gd")
const Store = preload("res://scripts/creator/anim_store.gd")

var menu
var out := "user://"
var f := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	root.size = Vector2i(1600, 900)
	var layer := CanvasLayer.new()
	root.add_child(layer)
	menu = CreatorMenu.new()
	layer.add_child(menu)


func _snap(name: String) -> void:
	root.get_texture().get_image().save_png(out.path_join(name))
	print("saved ", name)


func _process(_d: float) -> bool:
	f += 1
	match f:
		10:
			_snap("creator_home.png")
			menu._open_move(Store.new_move("BETWEEN THE LEGS"))
			menu.sel = 5
		20:
			_snap("creator_move_ok.png")
			var m: Dictionary = menu.cur
			m["step"]["fwd"] = 0.06
			m["keys"][1]["sink"] = 0.24
			m["keys"][1]["lean"] = 34.0
			menu._dirty = true
			menu._hold_t = 5.0
		30:
			_snap("creator_move_bad.png")
			menu._open_shot(Store.new_shot())
			menu.sel = 2
			menu._paused = true
		40:
			_snap("creator_shot_ok.png")
			menu.cur["frames"]["set"]["flare"] = 55.0
			menu.cur["release_at"] = 1.5
			menu._dirty = true
		50:
			_snap("creator_shot_bad.png")
			return true
	return false
