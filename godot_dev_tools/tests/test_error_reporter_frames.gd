extends GutTest
## A frame over 1 s: whose it is, the game's (`perf.slow` with the scene and the PC's
## share) or the full PC's (`pc.overload`); addons/app_errors/frame_pressure.gd.

const Reporter = preload("res://addons/app_errors/error_reporter.gd")
const TmpDir = preload("res://tests/tmp_dir.gd")

var _dir := TmpDir.path("app_errors_frames")
var _rep: Node


func before_each() -> void:
	_rep = Reporter.new()
	_rep.spool_dir = ProjectSettings.globalize_path(_dir)
	_rep.enabled = true  # tests run headless, where the reporter is off
	_rep.setup("car-rental-sim", "kuhyx/car-rental-sim", 12, "0.4.0")
	_rep.clock = func() -> float: return 1800000000.0
	add_child_autofree(_rep)


func after_each() -> void:
	TmpDir.remove_tree(_dir)


func _lines() -> Array:
	var path := _dir.path_join("car-rental-sim.jsonl")
	if not FileAccess.file_exists(path):
		return []
	var out := []
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		out.append(JSON.parse_string(line))
	return out


## One frame of `msec`, in which the counters rose by `stalled` milliseconds.
func _frame_of(msec: int, stalled: Dictionary) -> void:
	var ms := {"cpu": 0, "memory": 0, "io": 0}
	_rep.pressure = _rep.FramePressure.new()
	_rep.pressure.read = func(path: String) -> String:
		if path.ends_with("schedstat"):
			return "1 %d 1\n" % (ms.cpu * 1_000_000)
		if path.ends_with("cgroup"):
			return "0::/user.slice/a.scope\n"
		return "some total=9\nfull avg10=0 total=%d\n" % (ms[path.get_file()] * 1000)
	_rep._last_frame = -1
	_rep._check_frame(0)
	ms.merge(stalled, true)
	_rep._check_frame(msec * 1000)


func test_long_frame_is_a_stall() -> void:
	_frame_of(2500, {})
	var lines := _lines()
	assert_eq(lines.size(), 1)
	assert_eq(lines[0].kind, "perf.slow")
	assert_eq(lines[0].operation, "godot.frame")
	assert_eq(int(lines[0].durationMs), 2500)
	assert_eq(int(lines[0].pcStalledMs), 0)


func test_frame_the_pc_froze_is_an_overload() -> void:
	# 0.9 s without a CPU and 1 s waiting for memory (0.8 s of it also the disk).
	_frame_of(2500, {"cpu": 900, "memory": 1000, "io": 800})
	var lines := _lines()
	assert_eq(lines.size(), 1)
	assert_eq(lines[0].kind, "pc.overload")
	assert_string_contains(lines[0].error, "2500 ms, 1900 ms of it the PC stood still")


func test_frame_still_slow_without_the_pc_is_the_games() -> void:
	_frame_of(2500, {"io": 1400})
	assert_eq(_lines()[0].kind, "perf.slow")
	assert_eq(int(_lines()[0].pcStalledMs), 1400)


func test_unreadable_counters_blame_the_game() -> void:
	_rep.pressure.read = func(_path: String) -> String: return ""
	_rep._last_frame = 0
	_rep._check_frame(1_500_000)
	assert_eq(_lines()[0].kind, "perf.slow")


func test_a_service_reads_its_own_group() -> void:
	var asked: Array[String] = []
	_rep.pressure.read = func(path: String) -> String:
		asked.append(path)
		return "0::/a/run-1.service\n" if path.ends_with("cgroup") else "full avg10=0 total=5\n"
	assert_eq(_rep.pressure._totals(), [0, 5, 5] as Array[int])
	assert_has(asked, "/sys/fs/cgroup/a/run-1.service/memory.pressure")


func test_real_counters_are_readable() -> void:
	if not FileAccess.file_exists("/proc/self/schedstat"):
		pending("no schedstat here")
		return
	assert_gt(_rep.pressure._totals()[0], 0, "a test run has waited for a CPU at least once")


func test_pause_is_not_a_stall() -> void:
	assert_eq(_rep.process_mode, Node.PROCESS_MODE_ALWAYS)
