extends RefCounted
## Splits the world into square map cells on the projected grid. A cell is the
## unit that is downloaded, saved, loaded and unloaded.

const SIZE := 1000.0  # Metres.
## Extra data kept around each cell, so junctions near its edges are complete.
const MARGIN := 100.0


static func cell_of(grid_x: float, grid_y: float) -> Vector2i:
	return Vector2i(floori(grid_x / SIZE), floori(grid_y / SIZE))


## Metres from a grid point to the nearest point of a cell (0 if inside it).
static func distance_to(cell: Vector2i, grid_x: float, grid_y: float) -> float:
	var dx := maxf(maxf(cell.x * SIZE - grid_x, grid_x - (cell.x + 1) * SIZE), 0.0)
	var dy := maxf(maxf(cell.y * SIZE - grid_y, grid_y - (cell.y + 1) * SIZE), 0.0)
	return sqrt(dx * dx + dy * dy)


## [south, west, north, east] in degrees, covering a cell and its margin.
static func geo_bounds(cell: Vector2i, frame) -> PackedFloat64Array:
	var south := INF
	var west := INF
	var north := -INF
	var east := -INF
	for step_x in 2:
		for step_y in 2:
			var grid_x: float = (cell.x + step_x) * SIZE + (step_x * 2 - 1) * MARGIN
			var grid_y: float = (cell.y + step_y) * SIZE + (step_y * 2 - 1) * MARGIN
			var geo: PackedFloat64Array = frame.from_grid(grid_x, grid_y)
			south = minf(south, geo[0])
			north = maxf(north, geo[0])
			west = minf(west, geo[1])
			east = maxf(east, geo[1])
	return PackedFloat64Array([south, west, north, east])


## The smallest bounds covering several cells and their margins.
static func geo_bounds_of(cells: Array, frame) -> PackedFloat64Array:
	var total := PackedFloat64Array([INF, INF, -INF, -INF])
	for cell in cells:
		var bounds := geo_bounds(cell, frame)
		total[0] = minf(total[0], bounds[0])
		total[1] = minf(total[1], bounds[1])
		total[2] = maxf(total[2], bounds[2])
		total[3] = maxf(total[3], bounds[3])
	return total


## True if the middle of a cell lies within [south, west, north, east].
static func center_inside(cell: Vector2i, bounds: PackedFloat64Array, frame) -> bool:
	var geo: PackedFloat64Array = frame.from_grid((cell.x + 0.5) * SIZE, (cell.y + 0.5) * SIZE)
	return geo[0] >= bounds[0] and geo[0] <= bounds[2] \
		and geo[1] >= bounds[1] and geo[1] <= bounds[3]
