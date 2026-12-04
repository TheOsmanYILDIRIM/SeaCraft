extends GutTest

func test_v65_dock_layout_keeps_controls_inside_safe_area() -> void:
	var cases := [Vector2(1280,720), Vector2(1600,720), Vector2(1280,960),
		Vector2(1920,720), Vector2(1280,1920), Vector2(1280,2272), Vector2(1280,2770)]
	for viewport in cases:
		var safe := Rect2(Vector2(18, 12), viewport - Vector2(36, 24))
		var touch := 176.0 if viewport.y > 1280.0 else 88.0
		var layout := V65CombatDock.layout_rects(safe, touch)
		var controls := ["ammo", "harpoon", "fire", "round", "ember"]
		for key in controls:
			var rect: Rect2 = layout[key]
			assert_true(safe.encloses(rect), "%s %s" % [viewport, key])
			assert_gte(rect.size.x, touch)
			assert_gte(rect.size.y, touch)
		for i in controls.size():
			for j in range(i + 1, controls.size()):
				var a: Rect2 = layout[controls[i]]
				var b: Rect2 = layout[controls[j]]
				assert_false(a.intersects(b), "%s: %s intersects %s" % [viewport, controls[i], controls[j]])
		var frame: Rect2 = layout["frame"]
		var strip: Rect2 = layout["strip"]
		assert_true(frame.intersects(strip), "selector underlay must extend behind the frame")


func test_v65_original_assets_are_imported() -> void:
	for asset in [V65CombatDock.FRAME, V65CombatDock.DECK, V65CombatDock.ATTACK_RIM,
		V65CombatDock.SMALL_RIM, V65CombatDock.ROUND_ICON, V65CombatDock.EMBER_ICON,
		V65CombatDock.HARPOON_ICON, V65CombatDock.CANNON_ICON]:
		assert_not_null(asset)
		assert_gt(asset.get_width(), 0)
	assert_eq(V65CombatDock.FRAME.get_size(), Vector2(1400, 467))
	assert_eq(V65CombatDock.DECK.get_size(), Vector2(1400, 467))
