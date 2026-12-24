extends RefCounted
## How long the PC stood still during a frame, so that a freeze of the whole PC is
## not blamed on the game (kuhyx/utils gatelock `_freeze.py` does the same for Tk).
## Two parts, which never overlap: the time the main thread was ready to run and got
## no CPU (its `schedstat`; a CPU cap counts too), and the time in which every busy
## task waited for memory or for the disk (the kernel's pressure totals, PSI). A
## counter that cannot be read counts as 0: the frame is then the game's.

const SCHEDSTAT := "/proc/self/schedstat"
const CGROUP := "/proc/self/cgroup"
const CGROUPS := "/sys/fs/cgroup"
const SYSTEM := "/proc/pressure/%s"
const GROUP := "%s/%s.pressure"
## The counters are read this often, not every frame (a read costs about 18 us each).
const EVERY_USEC := 100_000

## Reads a file as text (tests replace it).
var read: Callable = _read_proc

var _files: Array[String] = []
var _last: Array[int] = []
var _last_at := -1


## Milliseconds the PC stood still since the last reading. Reads only when `needed`
## or when the last reading is old, so a stall just before a long frame (at most
## EVERY_USEC) can count with it.
func since_last(now: int, needed: bool) -> int:
	if not needed and _last_at >= 0 and now - _last_at < EVERY_USEC:
		return 0
	_last_at = now
	var before := _last
	_last = _totals()
	if before.is_empty():
		return 0
	# A page read back from swap counts as memory and as disk: the larger one, not both.
	var stuck := maxi(_last[1] - before[1], _last[2] - before[2])
	return (maxi(_last[0] - before[0], 0) + maxi(stuck, 0)) / 1000


## Microseconds so far: waiting for a CPU, for memory, for the disk.
func _totals() -> Array[int]:
	if _files.is_empty():
		_files = _pressure_files()
	var run: PackedStringArray = (read.call(SCHEDSTAT) as String).split(" ", false)
	var waited := run[1].to_int() / 1000 if run.size() > 1 else 0
	return [waited, _full(read.call(_files[0])), _full(read.call(_files[1]))]


## The game's own group when it is a service's, else the whole PC: a shared group
## (a terminal's) would count other programs' waits.
func _pressure_files() -> Array[String]:
	var group: String = (read.call(CGROUP) as String).strip_edges().get_slice("::", 1)
	if group.ends_with(".service"):
		var own := CGROUPS + group
		if read.call(GROUP % [own, "memory"]) != "":
			return [GROUP % [own, "memory"], GROUP % [own, "io"]]
	return [SYSTEM % "memory", SYSTEM % "io"]


static func _full(text: String) -> int:
	for line in text.split("\n", false):
		if line.begins_with("full "):
			return line.get_slice("total=", 1).to_int()
	return 0


## A /proc file has no size, so it is read by the line; empty when unreadable.
static func _read_proc(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	var out := ""
	while file != null:
		var line := file.get_line()
		if line == "":
			break
		out += line + "\n"
	return out
