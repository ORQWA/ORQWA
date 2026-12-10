class_name WorldTables
extends RefCounted
## The ride world's tables (RideWorld keeps under gdlint's thousand lines): the sun and the
## palette per time of day, the weathers, and the textures baked for the ground and roads.

# i18n-begin: time-of-day and weather names are shown in the setup screen.
## Sun angles and palette colours per time of day; low sun gets more sky fill.
const TIMES: Dictionary[String, Dictionary] = {
	"Morning":
	{
		"elevation": 14.0,
		"azimuth": 110.0,
		"energy": 1.3,
		"ambient": 0.85,
		"sun": "light.morning_sun",
		"horizon": "sky.morning_horizon",
	},
	"Midday":
	{
		"elevation": 55.0,
		"azimuth": 190.0,
		"energy": 1.55,
		"ambient": 0.75,
		"sun": "light.sun",
		"horizon": "sky.horizon",
	},
	"Evening":
	{
		"elevation": 12.0,
		"azimuth": 265.0,
		"energy": 1.3,
		"ambient": 0.85,
		"sun": "light.evening_sun",
		"horizon": "sky.evening_horizon",
	},
}
const WEATHERS: Array[String] = ["Clear", "Cloudy", "Hazy", "Rain"]
# i18n-end

## Textures baked in Blender (art/textures, ADR 0020) for the ground and roads.
const TEXTURES: Dictionary[String, Texture2D] = {
	"grass_albedo": preload("res://assets/textures/grass_albedo.webp"),
	"grass_normal": preload("res://assets/textures/grass_normal.webp"),
	"dirt_albedo": preload("res://assets/textures/dirt_albedo.webp"),
	"dirt_normal": preload("res://assets/textures/dirt_normal.webp"),
	"gravel_albedo": preload("res://assets/textures/gravel_albedo.webp"),
	"gravel_normal": preload("res://assets/textures/gravel_normal.webp"),
	"rock_albedo": preload("res://assets/textures/rock_albedo.webp"),
	"rock_normal": preload("res://assets/textures/rock_normal.webp"),
	"canopy_albedo": preload("res://assets/textures/canopy_albedo.webp"),
	"canopy_normal": preload("res://assets/textures/canopy_normal.webp"),
	"asphalt_albedo": preload("res://assets/textures/asphalt_albedo.webp"),
	"asphalt_normal": preload("res://assets/textures/asphalt_normal.webp"),
	"asphalt_rough": preload("res://assets/textures/asphalt_rough.webp"),
}
