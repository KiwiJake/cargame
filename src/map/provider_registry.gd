extends RefCounted
## The one place that knows which providers exist.

const PROVIDERS := {
	"osm_overpass": preload("res://src/map/osm_overpass_provider.gd"),
}


## Returns a configured provider Node, or null if the id is unknown.
static func create(config: Dictionary, budget) -> Node:
	var id := str(config.get("provider", ""))
	if not PROVIDERS.has(id):
		return null
	var provider = PROVIDERS[id].new()
	provider.region = config.get("region", {})
	provider.settings = config.get("providers", {}).get(id, {})
	provider.budget = budget
	return provider
