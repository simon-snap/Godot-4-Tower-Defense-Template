extends Node

# Headless smoke tests for the tower defense template.
# Run with: godot --headless --path . res://tests/test_runner.tscn
# Exit code 0 means every check passed, 1 means at least one failed.

var failures := 0
var checks := 0

const GOLDEN_WAVES := {
	"map1": [30, 45, 68, 101, 152, 228, 342, 513, 769, 1153],
	"map2": [12, 14, 17, 21, 25, 30, 36, 43, 52, 62],
}

func _ready():
	_test_data_integrity()
	_test_wave_formula()
	_test_ray_duration_sync()
	_test_gold_api()
	_test_bullet_zero_target()
	_test_end_panels()
	if failures == 0:
		print("OK: all %d checks passed" % checks)
		get_tree().quit(0)
	else:
		printerr("FAILED: %d of %d checks failed" % [failures, checks])
		get_tree().quit(1)

func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + label)

func _test_data_integrity() -> void:
	for turret_id in Data.turrets:
		var turret: Dictionary = Data.turrets[turret_id]
		_check(ResourceLoader.exists(turret["scene"]), "turret %s: scene path missing" % turret_id)
		_check(ResourceLoader.exists(turret["sprite"]), "turret %s: sprite path missing" % turret_id)
		_check(int(turret["cost"]) > 0, "turret %s: cost must be positive" % turret_id)
		_check(int(turret["max_level"]) >= 1, "turret %s: max_level must be at least 1" % turret_id)
		for upgrade in turret["upgrades"]:
			_check(turret["stats"].has(upgrade), "turret %s: upgrade '%s' has no matching stat" % [turret_id, upgrade])
		for stat in turret["stats"]:
			_check(Data.stats.has(stat), "turret %s: stat '%s' has no display label" % [turret_id, stat])
		if turret.has("bullet"):
			_check(Data.bullets.has(turret["bullet"]), "turret %s: unknown bullet type '%s'" % [turret_id, turret["bullet"]])
	for enemy_id in Data.enemies:
		var enemy: Dictionary = Data.enemies[enemy_id]
		_check(ResourceLoader.exists(enemy["sprite"]), "enemy %s: sprite path missing" % enemy_id)
		_check(float(enemy["difficulty"]) > 0.0, "enemy %s: difficulty must be positive" % enemy_id)
		for stat in ["hp", "speed", "baseDamage", "goldYield"]:
			_check(enemy["stats"].has(stat), "enemy %s: stats missing '%s'" % [enemy_id, stat])
	for map_id in Data.maps:
		var map_data: Dictionary = Data.maps[map_id]
		_check(ResourceLoader.exists(map_data["scene"]), "map %s: scene path missing" % map_id)
		_check(ResourceLoader.exists(map_data["bg"]), "map %s: background path missing" % map_id)
		_check(float(map_data["baseHp"]) > 0.0, "map %s: baseHp must be positive" % map_id)
		_check(int(map_data["startingGold"]) >= 0, "map %s: startingGold must be non-negative" % map_id)
		var settings: Dictionary = map_data["spawner_settings"]
		_check(settings.has("difficulty"), "map %s: spawner_settings missing difficulty" % map_id)
		_check(settings.has("max_waves") and int(settings["max_waves"]) >= 1, "map %s: max_waves invalid" % map_id)
		_check(settings.has("wave_spawn_count") and int(settings["wave_spawn_count"]) > 0, "map %s: wave_spawn_count invalid" % map_id)
		var difficulty: Dictionary = settings["difficulty"]
		for key in ["initial", "increase", "multiplies"]:
			_check(difficulty.has(key), "map %s: difficulty missing '%s'" % [map_id, key])

func _test_wave_formula() -> void:
	for map_id in GOLDEN_WAVES:
		var spawner = load("res://Scenes/maps/EnemySpawner.gd").new()
		spawner.map_type = map_id
		var golden: Array = GOLDEN_WAVES[map_id]
		_check(int(spawner.max_waves) == golden.size(), "map %s: max_waves should be %d" % [map_id, golden.size()])
		var spawn_base: int = spawner.wave_spawn_count
		for wave in range(1, golden.size() + 1):
			spawner.current_wave = wave
			var difficulty: float = spawner.get_current_difficulty()
			var spawns: int = int(round(float(spawn_base) * difficulty))
			var expected: int = golden[wave - 1]
			_check(spawns == expected, "map %s wave %d: expected %d spawns, formula gives %d" % [map_id, wave, expected, spawns])
		spawner.free()

func _test_ray_duration_sync() -> void:
	var ray = load("res://Scenes/turrets/rayTurret/rayTurret.tscn").instantiate()
	ray.turret_type = "ray"
	var expected: float = Data.turrets["ray"]["stats"]["ray_duration"]
	_check(is_equal_approx(ray.ray_duration, expected), "ray: stat injection should set ray_duration to the Data value")
	var duration_timer: Timer = ray.get_node("RayDuration")
	_check(is_equal_approx(duration_timer.wait_time, expected), "ray: RayDuration timer should match ray_duration after injection")
	ray.upgrade_turret()
	_check(is_equal_approx(ray.ray_duration, expected * 1.5), "ray: upgrade should multiply ray_duration by 1.5")
	_check(is_equal_approx(duration_timer.wait_time, expected * 1.5), "ray: RayDuration timer should follow the upgraded stat")
	ray.free()

func _test_gold_api() -> void:
	var map = load("res://Scenes/maps/baseMap.gd").new()
	_check(map.gold == 100, "baseMap: default gold should be 100")
	_check(map.spend_gold(150) == false, "baseMap: overspending should fail")
	_check(map.gold == 100, "baseMap: gold unchanged after failed spend")
	_check(map.spend_gold(40) == true, "baseMap: affordable spend should succeed")
	_check(map.gold == 60, "baseMap: gold should be 60 after spending 40")
	map.earn_gold(15)
	_check(map.gold == 75, "baseMap: gold should be 75 after earning 15")
	map.free()

func _test_bullet_zero_target() -> void:
	var bullet = load("res://Scenes/turrets/projectileTurret/bullet/bulletBase.gd").new()
	bullet.target = Vector2(0, 0)
	bullet.position = Vector2(10, 0)
	bullet._process(0.1)
	_check(bullet.position.x < 10.0, "bullet: a target at the origin (falsy Vector2) must still be tracked")
	bullet.target = null
	var before: Vector2 = bullet.position
	bullet._process(0.1)
	_check(bullet.position == before, "bullet: a null target must not move the bullet")
	bullet.free()

func _test_end_panels() -> void:
	# Regression for defect 10: both end-panel scenes must share the
	# EndPanelBase behaviour instead of duplicating it per script.
	var panel_paths := [
		"res://Scenes/ui/gameOver/game_over_panel.tscn",
		"res://Scenes/ui/mapCompleted/mapCompleted.tscn",
	]
	for scene_path in panel_paths:
		var panel = load(scene_path).instantiate()
		_check(panel is EndPanelBase, "%s: panel script should extend EndPanelBase" % scene_path)
		_check(panel.get_node_or_null("CenterPanel") != null, "%s: CenterPanel node missing" % scene_path)
		panel.free()
