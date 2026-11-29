extends GutTest

const CANNON := "weapon.play03_test"
const A := "entity.play03_attacker"
const B := "entity.play03_target"

func test_play03_staged_atlas_and_bounded_real_attacks() -> void:
	var sector := SectorRuntime.new()
	sector.bounds = Rect2(-1000, -1000, 2000, 2000)
	assert_true(sector.register_entity(A, Vector2.ZERO))
	assert_true(sector.register_entity(B, Vector2(0, 100)))
	var weapon := WeaponDefinition.new()
	weapon.stable_id = CANNON
	weapon.base_damage = 1.0
	weapon.reload_seconds = 1.0
	weapon.range_meters = 200.0
	weapon.accuracy = 1.0
	var combat := CombatAuthority.new(sector, SeedStreams.new(17), 1)
	assert_true(combat.register(A, "faction.a", 100.0, weapon))
	assert_true(combat.register(B, "faction.b", 1000.0))
	assert_true(combat.select(A, B))
	var presenter := CombatVfxPresenter.new()
	add_child_autofree(presenter)
	assert_true(presenter.bind(combat, Callable()))
	assert_true(presenter.ready_for_effects())
	for i in range(30):
		assert_true(combat.fire(A, 0.0, CombatAuthority.fire_intent(B))["accepted"])
		combat.advance_tick()
	assert_eq(presenter.active_count(), CombatVfxPresenter.MAX_SHOTS)
	var before := combat.snapshot_state()
	presenter._process(3.0)
	assert_eq(presenter.active_count(), 0)
	assert_eq(combat.snapshot_state(), before)
	assert_false(presenter.is_processing())
	print("PLAY03_VFX_BOUNDED_OK")


func test_play03_atlas_frame_rects_and_sector_clear() -> void:
	var path := CombatVfxPresenter.ROOT + "catalog.tres"
	var catalog := load(path) as CombatVfxCatalog
	assert_not_null(catalog)
	if catalog == null:
		return
	var manifest: Dictionary = JSON.parse_string(catalog.manifest_json)
	for name: String in manifest["atlases"]:
		var atlas: Dictionary = manifest["atlases"][name]
		var frames := int(atlas["frames"])
		var first := CombatVfxPresenter.frame_region(atlas, 0)
		var last := CombatVfxPresenter.frame_region(atlas, frames - 1)
		var texture := load(CombatVfxPresenter.ROOT + str(atlas["file"])) as Texture2D
		assert_eq(first.position, Vector2.ZERO)
		assert_eq(last.end, texture.get_size())
		assert_eq(atlas["anchors"].size(), frames)
	assert_true(manifest["gun_mounts"].has("SC-02"))
	print("PLAY03_VFX_ATLAS_OK")


func test_play03_authored_mount_resolves_from_actual_ship_atlas() -> void:
	var sector := SectorRuntime.new()
	sector.bounds = Rect2(-1000, -1000, 2000, 2000)
	assert_true(sector.register_entity(A, Vector2.ZERO))
	assert_true(sector.register_entity(B, Vector2(100, 0)))
	var weapon := WeaponDefinition.new()
	weapon.stable_id = CANNON
	weapon.base_damage = 1.0
	weapon.range_meters = 200.0
	var combat := CombatAuthority.new(sector, SeedStreams.new(17), 1)
	assert_true(combat.register(A, "faction.a", 100.0, weapon))
	assert_true(combat.register(B, "faction.b", 100.0))
	assert_true(combat.select(A, B))
	var sprite := Sprite2D.new()
	sprite.name = "SC-02"
	sprite.texture = load("res://src/presentation/ship/pilot_atlases/SC-02.png") as Texture2D
	sprite.hframes = 4
	sprite.vframes = 2
	sprite.frame = 0
	sprite.scale = Vector2.ONE * (104.0 / (float(sprite.texture.get_width()) / 4.0))
	add_child_autofree(sprite)
	var presenter := CombatVfxPresenter.new()
	add_child_autofree(presenter)
	assert_true(presenter.bind(combat, func(id: String) -> Sprite2D: return sprite if id == A else null))
	var mount := presenter._mount(sprite, Vector2(100, 0), Vector2.ZERO)
	assert_false(mount.is_empty())
	if not mount.is_empty():
		assert_true((mount["position"] as Vector2).x > 0.0)
		assert_true((mount["position"] as Vector2).length() < 52.0)
		assert_false(mount["rear"])
	assert_true(combat.fire(A, -PI / 2.0, CombatAuthority.fire_intent(B))["accepted"])
	assert_eq(presenter.active_count(), 1)
	assert_eq(presenter.active_mount_count(), 1)
	presenter.clear_effects()
	assert_eq(presenter.active_count(), 0)
	print("PLAY03_VFX_AUTHORED_MOUNT_OK")
