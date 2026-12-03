class_name LogoSpinner
extends Control
## ORQWA's mark pedalling: its crank turns round the chainring while ORQWA prepares something
## that takes a while, such as importing a route or building a course's world. It keeps turning
## through the stretches where no count moves, so the wait does not look frozen. It only turns
## while it is on screen.

## Seconds for one turn of the crank: a steady 90 rpm.
const TURN_S: float = 60.0 / 90.0
## Pictures per turn, drawn once per size and shared by every spinner.
const FRAMES: int = 36
## The crank's angle in the mark as drawn, in degrees.
const REST_DEG: float = 30.0
## Room for the crank all the way round the chainring's centre (300, 400).
const VIEW: float = 720.0
## The mark (assets/brand/orqwa-logo-dark.svg), its crank at ANGLE degrees. In the file the
## pedal's hole lies at the crank's end as drawn; here it is placed along the crank, so that it
## turns with it. The crank's gap in the ring and the orca turns with it too.
const SVG: String = (
	'<svg xmlns="http://www.w3.org/2000/svg" viewBox="-60 40 720 720"><defs>'
	+ '<path id="tooth" d="M287 214 C290 207 293 199 295 195 Q300 191 305 195 C307 199 310 207'
	+ ' 313 214 Z"/>'
	+ '<g id="crank"><path transform="translate(300 400) rotate(ANGLE)" d="M33.8 -48.3 Q43.4 -40'
	+ " 53.4 -40 L300 -40 A40 40 0 0 1 300 40 L53.4 40 Q43.4 40 33.8 48.3 A59 59 0 1 1 33.8"
	+ ' -48.3 Z"/></g>'
	+ '<mask id="crank-gap" maskUnits="userSpaceOnUse" x="-60" y="40" width="720" height="720">'
	+ '<rect x="-60" y="40" width="720" height="720" fill="#fff"/>'
	+ '<use href="#crank" fill="#000" stroke="#000" stroke-width="18"/></mask>'
	+ '<mask id="orca-cut" maskUnits="userSpaceOnUse" x="-60" y="40" width="720" height="720">'
	+ '<rect x="-60" y="40" width="720" height="720" fill="#fff"/>'
	+ '<ellipse cx="548.1" cy="301.8" rx="54" ry="23" transform="rotate(30 548.1 301.8)"/>'
	+ '<use href="#crank" fill="#000" stroke="#000" stroke-width="18"/></mask>'
	+ '<mask id="crank-holes" maskUnits="userSpaceOnUse" x="-60" y="40" width="720" height="720">'
	+ '<rect x="-60" y="40" width="720" height="720" fill="#fff"/>'
	+ '<circle cx="300" cy="400" r="24" fill="#000"/>'
	+ '<circle transform="translate(300 400) rotate(ANGLE)" cx="300" cy="0" r="18" fill="#000"/>'
	+ "</mask></defs>"
	+ '<g fill="#F2F4F7" mask="url(#crank-gap)">'
	+ '<path d="M405.1 555.9 A188 188 0 1 1 286.9 212.5 L289.2 245.4 A155 155 0 1 0 386.7 528.5'
	+ ' Z"/>'
	+ "TEETH</g>"
	+ '<path fill="#2EB0FF" mask="url(#crank-gap)" d="M276.0 264.1 A138 138 0 1 0 335.7 533.3'
	+ ' A146 146 0 0 1 276.0 264.1 Z"/>'
	+ '<path fill="#F2F4F7" mask="url(#orca-cut)" d="M281.1 246.2 L269.4 206.1 C272.1 202.9'
	+ " 281.5 194.6 286.0 187.0 C290.4 179.3 294.7 168.7 296.2 160.2 C297.7 151.7 297.2 143.8"
	+ " 294.9 135.9 C292.6 128.1 288.3 119.1 282.1 113.0 C276.0 106.8 261.9 101.3 257.9 98.9"
	+ " C264.1 97.7 280.2 91.3 294.9 91.3 C309.6 91.3 328.9 93.4 345.9 98.9 C362.9 104.5 382.1"
	+ " 114.3 397.0 124.4 C411.8 134.5 425.4 150.4 435.2 159.5 C445.0 168.7 449.0 173.9 455.6"
	+ " 179.3 C462.2 184.7 466.5 188.2 474.8 192.1 C483.1 195.9 492.8 197.4 505.4 202.3 C517.9"
	+ " 207.2 535.2 213.1 550.0 221.4 C564.9 229.7 581.9 240.5 594.7 252.0 C607.4 263.5 618.1"
	+ " 277.5 626.6 290.3 C635.1 303.0 641.0 316.3 645.7 328.6 C650.4 340.8 653.6 354.6 654.7"
	+ " 363.6 C655.7 372.7 652.5 379.6 652.1 382.8 C650.2 382.2 645.9 382.0 640.6 379.6 C635.3"
	+ " 377.1 628.4 371.6 620.2 368.1 C612.0 364.6 602.1 360.9 591.5 358.5 C580.9 356.2 568.6"
	+ " 354.3 556.4 354.1 C544.2 353.9 529.6 355.0 518.1 357.3 C506.7 359.5 495.8 363.1 487.5"
	+ " 367.5 C479.2 371.8 473.5 376.9 468.4 383.4 C463.3 389.9 458.8 402.6 456.9 406.4 L454.9"
	+ ' 406.3 A155 155 0 0 0 281.1 246.2 Z"/>'
	+ '<use href="#crank" fill="#F2F4F7" mask="url(#crank-holes)"/></svg>'
)
## Drawn larger than shown, so the mark stays sharp when the interface is scaled up.
const OVERSAMPLE: float = 2.0

## The pictures of a turn by their size in pixels, drawn as they are first needed.
static var _frames: Dictionary[int, Array] = {}

var _turn: float = 0.0


func _init(diameter: float = 32.0) -> void:
	custom_minimum_size = Vector2(diameter, diameter)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	set_process(is_visible_in_tree())


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		set_process(is_visible_in_tree())


func _process(delta: float) -> void:
	var frame: int = _frame()
	_turn = fmod(_turn + delta / TURN_S, 1.0)
	if _frame() != frame:
		queue_redraw()


func _draw() -> void:
	var side: float = minf(size.x, size.y)
	var picture: Texture2D = frame_texture(roundi(side * OVERSAMPLE), _frame())
	draw_texture_rect(
		picture, Rect2((size - Vector2(side, side)) / 2.0, Vector2(side, side)), false
	)


## The mark with its crank turned `frame` of `FRAMES` steps on, `pixels` square.
static func frame_texture(pixels: int, frame: int) -> Texture2D:
	if not _frames.has(pixels):
		var empty: Array[Texture2D] = []
		empty.resize(FRAMES)
		_frames[pixels] = empty
	var pictures: Array = _frames[pixels]
	if pictures[frame] == null:
		pictures[frame] = _render(pixels, REST_DEG + 360.0 * frame / FRAMES)
	return pictures[frame]


## The mark's drawing with its crank at `degrees`.
static func svg(degrees: float) -> String:
	var teeth: String = ""
	for tooth: int in 17:
		teeth += '<use href="#tooth" transform="rotate(%d 300 400)"/>' % (156 + 12 * tooth)
	return SVG.replace("TEETH", teeth).replace("ANGLE", "%.2f" % degrees)


static func _render(pixels: int, degrees: float) -> Texture2D:
	var image: Image = Image.new()
	image.load_svg_from_string(svg(degrees), maxf(pixels, 1) / VIEW)
	return ImageTexture.create_from_image(image)


func _frame() -> int:
	return int(_turn * FRAMES) % FRAMES
