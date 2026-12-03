extends RefCounted
## Which mapped places get a sign, and what that sign looks like. Boards use one
## plain colour for each kind of place and show the name written in OpenStreetMap.
## They carry no company logos, colours or lettering styles.

## Amenity values that get a board, and the kind of place each is.
const AMENITY := {
	"fast_food": "food", "restaurant": "food", "cafe": "food", "pub": "food", "bar": "food",
	"food_court": "food", "ice_cream": "food",
	"fuel": "fuel", "charging_station": "fuel",
	"bank": "service", "pharmacy": "service", "post_office": "service", "library": "service",
	"cinema": "service", "car_wash": "service", "doctors": "service", "dentist": "service",
	"veterinary": "service", "theatre": "service", "hospital": "service",
}
const TOURISM := {"hotel": "lodging", "motel": "lodging", "hostel": "lodging",
	"museum": "lodging", "attraction": "lodging", "gallery": "lodging"}
## sRGB colours of the boards by kind. Text on every board is white.
const COLOURS := {
	"food": Color8(178, 52, 40), "fuel": Color8(24, 88, 160), "shop": Color8(30, 118, 84),
	"service": Color8(96, 72, 138), "lodging": Color8(146, 100, 44),
}
const MAX_NAME := 30


## "" if the tags describe nothing worth a sign, else "food", "fuel", "shop",
## "service" or "lodging". Needs a name, because the name is what the board says.
static func category_of(tags: Dictionary) -> String:
	if str(tags.get("name", "")).strip_edges() == "":
		return ""
	var amenity := str(tags.get("amenity", ""))
	if AMENITY.has(amenity):
		return AMENITY[amenity]
	var shop := str(tags.get("shop", ""))
	if shop != "" and shop not in ["no", "vacant", "yes_vacant"]:
		return "shop"
	var tourism := str(tags.get("tourism", ""))
	if TOURISM.has(tourism):
		return TOURISM[tourism]
	return ""


static func text_of(tags: Dictionary) -> String:
	var text := str(tags.get("name", "")).strip_edges()
	if text.length() > MAX_NAME:
		text = text.substr(0, MAX_NAME - 1).strip_edges() + "."
	return text


## True for kinds that also get a tall pole board beside the road.
static func wants_pole(category: String) -> bool:
	return category == "fuel" or category == "food"
