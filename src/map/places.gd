extends RefCounted
## Places to travel to from the pause menu's Travel tab: [name, latitude, longitude].
## Each is a spot in a town centre on a street. The map around it downloads the first time
## you go there (free, and saved for next time).

const PLACES := [
	["Christchurch, Cathedral Square", -43.5309, 172.6365],
	["Christchurch, Riccarton", -43.5300, 172.5950],
	["Akaroa", -43.8040, 172.9680],
	["Kaikoura", -42.4000, 173.6800],
	["Arthur's Pass village", -42.9400, 171.5640],
	["Lake Tekapo", -44.0046, 170.4770],
	["Queenstown", -45.0312, 168.6626],
	["Dunedin, the Octagon", -45.8742, 170.5036],
	["Invercargill", -46.4132, 168.3538],
	["Nelson", -41.2706, 173.2840],
	["Wellington, Lambton Quay", -41.2840, 174.7760],
	["Napier, Marine Parade", -39.4928, 176.9120],
	["Rotorua", -38.1368, 176.2497],
	["Hamilton", -37.7870, 175.2793],
	["Auckland, Queen Street", -36.8485, 174.7633],
]
