extends Node
## Autoload "Save": progress, collection and settings on disk.

signal skin_unlocked(skin: Dictionary)

const PATH := "user://save.cfg"
const SKIPS := 2  # levels you may leave unfinished and still go on
const TUTORIAL := 8  # ...but the first ones teach the rules: they must be finished
const MAX_CREATIONS := 12
const SHEEP_END := "sheep_night"  # the last level of the dust sheep chapter

var path := PATH  # the tests write somewhere else: they never touch the real progress
var results := {}  # level id -> {"moves": fewest moves, "stars": best stars}
var secrets := {}  # level id -> true once finished under par (only fake walls allow it)
var walls_revealed := false
var daily := {}  # today's challenge: {"date", "level", "stars"} (generated once per day)
var last_daily := ""  # date of the last finished daily challenge
var streak := 0  # daily challenges finished on consecutive days, up to last_daily
var best_streak := 0
var best_dreams := 0  # most dreams crossed in one run
var best_survival := 0  # most levels crossed in one survival run
var falls := 0
var painted := 0  # times a painted door was believed
var pushes := 0  # crates pushed
var potions := 0  # times Pico shrank
var creations: Array = []  # levels made in the workshop: {"title", "par" (0: not checked), "won", "rooms"}
var skin := "classic"
var skins_seen := {}  # skin id -> true once announced
var sound := true
var music := true
var haptics := true
var calm := false  # fewer effects
var big_text := false  # Filou's lines in bigger letters

const _KEYS := {
	"progress": ["results", "secrets", "walls_revealed"],
	"modes": ["daily", "last_daily", "streak", "best_streak", "best_dreams", "best_survival"],
	"collection": ["falls", "painted", "pushes", "potions", "creations", "skin", "skins_seen"],
	"settings": ["sound", "music", "haptics", "calm", "big_text"],
}


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		for section in _KEYS:
			for key in _KEYS[section]:
				set(key, cfg.get_value(section, key, get(key)))
	skins_seen["classic"] = true  # the starting eye is never "new"


func is_done(id: String) -> bool:
	return results.has(id)


## A level opens when the ones before are done, give or take SKIPS: nobody stays stuck for good.
## The tutorials and the big reveal cannot be skipped: what follows needs them.
func is_unlocked(index: int) -> bool:
	var levels := Levels.all()
	var missing := 0
	for i in index:
		if is_done(levels[i].id):
			continue
		missing += 1
		if i < TUTORIAL or levels[i].get("reveals_walls", false) or missing > SKIPS:
			return is_done(levels[index].id)
	return true


## Can the player leave this level unfinished and play the next one?
func can_skip(index: int) -> bool:
	return index + 1 < Levels.all().size() and not is_done(Levels.all()[index].id) and is_unlocked(index + 1)


## The level behind "Continuer": the first unfinished one after the last finished one
## (a skipped level does not come back every time), else whatever is left.
func next_level() -> int:
	var levels := Levels.all()
	var last := -1
	for i in levels.size():
		if is_done(levels[i].id):
			last = i
	return last + 1 if last + 1 < levels.size() and is_unlocked(last + 1) else first_unfinished()


func first_unfinished() -> int:
	var levels := Levels.all()
	for i in levels.size():
		if not is_done(levels[i].id):
			return i
	return 0


func stars_of(id: String) -> int:
	return results.get(id, {}).get("stars", 0)


func total_stars() -> int:
	var total := 0
	for r in results.values():
		total += r.stars
	return total


func record(level: Dictionary, moves: int, stars: int) -> void:
	var previous: Dictionary = results.get(level.id, {})
	results[level.id] = {"moves": mini(moves, previous.get("moves", moves)), "stars": maxi(stars, previous.get("stars", 0))}
	if moves < level.par:
		secrets[level.id] = true
	_changed()


func reveal_walls() -> void:
	walls_revealed = true
	_changed()


# --- Daily challenge and dreams ---------------------------------------------

static func today() -> String:
	return Time.get_date_string_from_system()


static func day_before(date: String) -> String:
	return Time.get_date_string_from_unix_time(Time.get_unix_time_from_datetime_string(date) - 86400)


## Today's challenge if it was already generated, else {}.
func daily_level() -> Dictionary:
	return daily.level if daily.get("date", "") == today() else {}


func set_daily_level(level: Dictionary) -> void:
	daily = {"date": today(), "level": level, "stars": 0}
	_write()


func daily_done() -> bool:
	return last_daily == today()


## The streak still alive today (it breaks after a day without challenge).
func current_streak() -> int:
	return streak if last_daily == today() or last_daily == day_before(today()) else 0


func record_daily(stars: int) -> void:
	daily.stars = maxi(stars, daily.get("stars", 0))
	if last_daily != today():
		streak = current_streak() + 1
		last_daily = today()
		best_streak = maxi(best_streak, streak)
	_changed()


## Returns true for a new record.
func record_dreams(crossed: int) -> bool:
	if crossed <= best_dreams:
		return false
	best_dreams = crossed
	_changed()
	return true


## Returns true for a new record.
func record_survival(crossed: int) -> bool:
	if crossed <= best_survival:
		return false
	best_survival = crossed
	_changed()
	return true


# --- Collection --------------------------------------------------------------

## What the collection goals read (see Skins.ALL).
func stats() -> Dictionary:
	var levels := Levels.all()
	return {
		"stars": total_stars(),
		"all_stars": int(total_stars() >= levels.size() * 3),
		"story": int(is_done(levels[Levels.story_end()].id)),
		"revenge": int(is_done("final_trick")),  # the last level of Filou's revenge, not of the game
		"castle": int(is_done("treasure_room")),
		"finale": int(is_done(levels[-1].id)),
		"sheep": int(is_done(SHEEP_END)),
		"potions": potions,
		"creations": creations.filter(func(c): return c.get("won", false)).size(),
		"seen": skins_seen,
		"secrets": secrets.size(),
		"streak": best_streak,
		"dreams": best_dreams,
		"falls": falls,
		"painted": painted,
		"pushes": pushes,
	}


## Counts falls, painted doors believed, crates pushed.
func count(stat: String, amount := 1) -> void:
	set(stat, get(stat) + amount)
	_changed()


# --- The workshop --------------------------------------------------------------

## Adds (index -1) or replaces a level made by the player. Returns its index.
func store_creation(index: int, level: Dictionary) -> int:
	if index < 0:
		creations.append(level)
		index = creations.size() - 1
	else:
		creations[index] = level
	_changed()
	return index


func creation_won(index: int) -> void:
	creations[index].won = true
	_changed()


func delete_creation(index: int) -> void:
	creations.remove_at(index)
	_write()


func set_skin(id: String) -> void:
	skin = id
	_write()


## Announces (once) every eye whose goal is now reached.
func check_unlocks() -> void:
	var s := stats()
	for entry in Skins.ALL:
		if not skins_seen.has(entry.id) and Skins.is_unlocked(entry, s):
			skins_seen[entry.id] = true
			_write()
			skin_unlocked.emit(entry)


func set_setting(setting: String, value: bool) -> void:
	set(setting, value)
	_write()


func _changed() -> void:
	_write()
	check_unlocks()


func _write() -> void:
	var cfg := ConfigFile.new()
	for section in _KEYS:
		for key in _KEYS[section]:
			cfg.set_value(section, key, get(key))
	cfg.save(path)
