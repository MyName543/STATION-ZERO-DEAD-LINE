extends SceneTree


func _init() -> void:
	for p in ProjectSettings.get_property_list():
		var n := str(p.get("name", ""))
		if n.begins_with("gui/theme") or n.contains("font"):
			print("%s = %s" % [n, str(ProjectSettings.get_setting(n))])
	quit()
