extends RefCounted
## Seasons and weather for Canterbury, New Zealand: which season it is, when the sun
## rises and sets, and what weather comes next. The odds are rough, made for the game,
## and not a climate record or a forecast.
##
## A "year day" counts days from 1 December, the first day of summer.

const YEAR := 365.0
const SEASONS := ["Summer", "Autumn", "Winter", "Spring"]
## Calendar days that pass in one game day, so a season lasts about three game days.
const DAYS_PER_GAME_DAY := 30.0

const CLEAR := 0
const PARTLY := 1
const OVERCAST := 2
const SHOWERS := 3
const RAIN := 4
const FOG := 5
const NAMES := ["Clear", "Partly cloudy", "Overcast", "Showers", "Rain", "Fog"]

## For each kind of weather: how much of the sky is cloud, how much it dims the
## light, how hard it rains, how thick the fog is and how strong the wind is.
const CLOUDS := [0.22, 0.52, 0.95, 0.76, 1.0, 0.80]
const DIMMING := [0.0, 0.18, 0.75, 0.55, 1.0, 0.70]
const RAINFALL := [0.0, 0.0, 0.0, 0.45, 1.0, 0.0]
const FOGGINESS := [0.0, 0.0, 0.0, 0.0, 0.0, 1.0]
const WIND := [0.25, 0.45, 0.40, 0.80, 0.65, 0.05]

## Odds of each kind, by season (summer, autumn, winter, spring).
const ODDS := [
	[40, 30, 12, 10, 6, 2],
	[28, 28, 20, 10, 8, 6],
	[20, 20, 22, 13, 15, 10],
	[24, 30, 18, 17, 9, 2],
]
## Clock times of sunrise and sunset in the middle of each season.
const SUNRISE := [6.0, 7.3, 7.9, 6.6]
const SUNSET := [21.0, 18.7, 17.2, 19.6]
## How high the midday sun climbs.
const SUN_HEIGHT := [0.95, 0.70, 0.46, 0.74]


static func year_day_of(month: int, day: int) -> float:
	var before := [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334]
	var from_january: int = before[clampi(month, 1, 12) - 1] + day - 1
	return fposmod(float(from_january - 334), YEAR)


static func season_index(year_day: float) -> int:
	return clampi(floori(fposmod(year_day, YEAR) / (YEAR / 4.0)), 0, 3)


## The year day in the middle of a season.
static func middle_of(season: int) -> float:
	return (float(season) + 0.5) * YEAR / 4.0


## How much each season shows (summer, autumn, winter, spring). Adds up to 1, and
## one season fades into the next.
static func weights(year_day: float) -> Array[float]:
	var place := fposmod(year_day / (YEAR / 4.0) - 0.5, 4.0)
	var first := floori(place) % 4
	# Each season holds for a while and then changes over.
	var change := smoothstep(0.25, 0.75, place - floorf(place))
	var result: Array[float] = [0.0, 0.0, 0.0, 0.0]
	result[first] = 1.0 - change
	result[(first + 1) % 4] += change
	return result


## A value from a table of four, mixed by the time of year.
static func seasonal(table: Array, year_day: float) -> float:
	var share := weights(year_day)
	var total := 0.0
	for i in 4:
		total += float(table[i]) * share[i]
	return total


## The weather that follows "previous". "roll" is a random number from 0 to 1.
## Fog only forms from the small hours to mid-morning.
static func next_weather(season: int, hour: float, previous: int, roll: float) -> int:
	var odds: Array[float] = []
	var total := 0.0
	for kind in NAMES.size():
		var chance := float(ODDS[season][kind])
		if kind == previous or (kind == FOG and (hour < 3.0 or hour > 9.0)):
			chance = 0.0
		odds.append(chance)
		total += chance
	var left := clampf(roll, 0.0, 0.9999) * total
	for kind in NAMES.size():
		left -= odds[kind]
		if left < 0.0:
			return kind
	return CLEAR
