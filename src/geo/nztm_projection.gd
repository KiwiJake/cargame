extends RefCounted
## NZTM2000 (EPSG:2193) Transverse Mercator projection, Krueger series.
## GDScript floats are 64-bit, so keep coordinates as floats and only make a
## Vector3 after subtracting the world origin (Vector3 is 32-bit).
## OpenStreetMap uses WGS84; this treats it as NZGD2000 (close, not identical).

const A_AXIS := 6378137.0
const FLATTENING := 1.0 / 298.257222101
const SCALE := 0.9996
const CENTRAL_MERIDIAN := 173.0
const FALSE_EASTING := 1600000.0
const FALSE_NORTHING := 10000000.0

var _n: float
var _radius: float
var _alpha: Array[float]
var _beta: Array[float]
var _delta: Array[float]


func _init() -> void:
	_n = FLATTENING / (2.0 - FLATTENING)
	var n2 := _n * _n
	var n3 := n2 * _n
	_radius = A_AXIS / (1.0 + _n) * (1.0 + n2 / 4.0 + n2 * n2 / 64.0)
	_alpha = [_n / 2.0 - 2.0 * n2 / 3.0 + 5.0 * n3 / 16.0,
		13.0 * n2 / 48.0 - 3.0 * n3 / 5.0,
		61.0 * n3 / 240.0]
	_beta = [_n / 2.0 - 2.0 * n2 / 3.0 + 37.0 * n3 / 96.0,
		n2 / 48.0 + n3 / 15.0,
		17.0 * n3 / 480.0]
	_delta = [2.0 * _n - 2.0 * n2 / 3.0 - 2.0 * n3,
		7.0 * n2 / 3.0 - 8.0 * n3 / 5.0,
		56.0 * n3 / 15.0]


## Returns [easting, northing] in metres.
func forward(lat: float, lon: float) -> PackedFloat64Array:
	var phi := deg_to_rad(lat)
	var dlon := deg_to_rad(lon - CENTRAL_MERIDIAN)
	var c := 2.0 * sqrt(_n) / (1.0 + _n)
	var t := sinh(_atanh(sin(phi)) - c * _atanh(c * sin(phi)))
	var xi_p := atan(t / cos(dlon))
	var eta_p := _atanh(sin(dlon) / sqrt(1.0 + t * t))
	var xi := xi_p
	var eta := eta_p
	for i in 3:
		var k: float = 2.0 * (i + 1)
		xi += _alpha[i] * sin(k * xi_p) * cosh(k * eta_p)
		eta += _alpha[i] * cos(k * xi_p) * sinh(k * eta_p)
	return PackedFloat64Array([
		FALSE_EASTING + SCALE * _radius * eta,
		FALSE_NORTHING + SCALE * _radius * xi])


## Returns [latitude, longitude] in degrees.
func inverse(easting: float, northing: float) -> PackedFloat64Array:
	var xi := (northing - FALSE_NORTHING) / (SCALE * _radius)
	var eta := (easting - FALSE_EASTING) / (SCALE * _radius)
	var xi_p := xi
	var eta_p := eta
	for i in 3:
		var k: float = 2.0 * (i + 1)
		xi_p -= _beta[i] * sin(k * xi) * cosh(k * eta)
		eta_p -= _beta[i] * cos(k * xi) * sinh(k * eta)
	var chi := asin(sin(xi_p) / cosh(eta_p))
	var phi := chi
	for i in 3:
		phi += _delta[i] * sin(2.0 * (i + 1) * chi)
	var lon := CENTRAL_MERIDIAN + rad_to_deg(atan(sinh(eta_p) / cos(xi_p)))
	return PackedFloat64Array([rad_to_deg(phi), lon])


static func _atanh(x: float) -> float:
	return 0.5 * log((1.0 + x) / (1.0 - x))
