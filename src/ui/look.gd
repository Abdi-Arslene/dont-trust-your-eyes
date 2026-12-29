class_name Look
extends RefCounted
## The colours and the font of the whole game. Kid style: bright, round, friendly.

const INK := Color("2b2d42")  # text and icons on light surfaces
const CARD := Color("ffffff")
const SHADOW := Color(0.16, 0.1, 0.36, 0.22)
const GOLD := Color("ffb703")
const PINK := Color("ff6b9d")
const SKY := [Color("8e7dff"), Color("4fc3f7")]  # menus: top, bottom
const FONT_PATH := "res://assets/fonts/Fredoka.ttf"

## One theme per act of the story; daily challenges and dreams pick one too.
## bg: background top/bottom. floor: two tones (checkerboard). wall: top face, front face.
## music: the track of Sfx.TRACKS ("house" when absent).
const THEMES := [
	{"name": "maison", "bg": [Color("ffe3c2"), Color("ffb4a2")], "floor": [Color("fff6e9"), Color("ffeedd")], "wall": [Color("a78bfa"), Color("7c5fd6")], "ink": INK},
	{"name": "jardin", "music": "garden", "bg": [Color("d9f99d"), Color("86efac")], "floor": [Color("f7fee7"), Color("ecfccb")], "wall": [Color("34c26e"), Color("15803d")], "ink": INK},
	{"name": "château", "music": "castle", "bg": [Color("c7d2fe"), Color("93c5fd")], "floor": [Color("f8fafc"), Color("e8edf5")], "wall": [Color("9aa8bd"), Color("64748b")], "ink": INK},
	{"name": "grenier", "music": "workshop", "bg": [Color("fde68a"), Color("fdba74")], "floor": [Color("fffbeb"), Color("fef3c7")], "wall": [Color("e08a3c"), Color("b45309")], "ink": INK},
	{"name": "forêt", "music": "garden", "bg": [Color("a7f3d0"), Color("5eead4")], "floor": [Color("f0fdfa"), Color("d5f8ee")], "wall": [Color("19907f"), Color("115e59")], "ink": INK},
	{"name": "nuit", "music": "night", "bg": [Color("312e81"), Color("1e1b4b")], "floor": [Color("4a479a"), Color("434090")], "wall": [Color("8b93f8"), Color("6366f1")], "ink": Color("f5f3ff")},
	{"name": "palais", "music": "castle", "bg": [Color("fbcfe8"), Color("c4b5fd")], "floor": [Color("fdf2f8"), Color("fbe6f1")], "wall": [Color("f05aa0"), Color("be185d")], "ink": INK},
	{"name": "glace", "music": "ice", "bg": [Color("e0f2fe"), Color("a5d8ff")], "floor": [Color("f8fcff"), Color("eef6fc")], "wall": [Color("74a9d8"), Color("4a7fb5")], "ink": INK},
	{"name": "atelier", "music": "workshop", "bg": [Color("fef3c7"), Color("fcd5a5")], "floor": [Color("fffaf0"), Color("fdf0dc")], "wall": [Color("a1887f"), Color("795548")], "ink": INK},
	{"name": "machines", "music": "workshop", "bg": [Color("ccfbf1"), Color("a7c7e7")], "floor": [Color("f5fbfa"), Color("e6f2f0")], "wall": [Color("5fa8a0"), Color("3d7a74")], "ink": INK},
	{"name": "fissures", "music": "night", "bg": [Color("e7e5e4"), Color("d6c7b0")], "floor": [Color("fafaf9"), Color("f1ede6")], "wall": [Color("a8a29e"), Color("78716c")], "ink": INK},
	{"name": "pièges", "music": "castle", "bg": [Color("e9d5ff"), Color("fda4af")], "floor": [Color("fdf4ff"), Color("f8e8f6")], "wall": [Color("a855f7"), Color("7e22ce")], "ink": INK},
	{"name": "bascule", "music": "garden", "bg": [Color("fef9c3"), Color("e9d5ff")], "floor": [Color("fffef5"), Color("faf6ff")], "wall": [Color("6d6875"), Color("4a4458")], "ink": INK},
	{"name": "mélange", "bg": [Color("cffafe"), Color("bbf7d0")], "floor": [Color("f7fffd"), Color("eafaf3")], "wall": [Color("0ea5a4"), Color("0f766e")], "ink": INK},
	{"name": "revanche", "music": "castle", "bg": [Color("fed7aa"), Color("f9a8d4")], "floor": [Color("fff7ed"), Color("ffeede")], "wall": [Color("f97362"), Color("c2410c")], "ink": INK},
	{"name": "ressorts", "music": "garden", "bg": [Color("ffe0ec"), Color("ffc2a8")], "floor": [Color("fff8fa"), Color("ffecf1")], "wall": [Color("ff7ba3"), Color("d6336c")], "ink": INK},
	{"name": "tapis", "music": "workshop", "bg": [Color("e2e8f0"), Color("fde68a")], "floor": [Color("fbfcfe"), Color("eef2f7")], "wall": [Color("64748b"), Color("3f4c5f")], "ink": INK},
	{"name": "gemmes", "music": "ice", "bg": [Color("cff6ff"), Color("d6ccff")], "floor": [Color("f8fdff"), Color("ebf8fc")], "wall": [Color("3aa6c9"), Color("1f6f8b")], "ink": INK},
	{"name": "miroirs", "music": "night", "bg": [Color("dbeafe"), Color("bfdbfe")], "floor": [Color("fbfdff"), Color("edf4ff")], "wall": [Color("5b8def"), Color("3763c4")], "ink": INK},
	{"name": "inventions", "music": "workshop", "bg": [Color("ffedd5"), Color("bbf7d0")], "floor": [Color("fffdf7"), Color("f6f5e6")], "wall": [Color("84a83a"), Color("5b7a1f")], "ink": INK},
	{"name": "donjon", "music": "castle", "bg": [Color("c9b8e8"), Color("8f9bd6")], "floor": [Color("f4f1fb"), Color("e6e0f3")], "wall": [Color("6b5b95"), Color("453a6b")], "ink": INK},
	{"name": "potions", "music": "garden", "bg": [Color("ecd3ff"), Color("c5f0d0")], "floor": [Color("fcf7ff"), Color("f3e9fb")], "wall": [Color("a24bd6"), Color("6f2aa0")], "ink": INK},
	{"name": "boudoir", "music": "house", "bg": [Color("ffe4ee"), Color("ffd0c2")], "floor": [Color("fffafb"), Color("fff0f3")], "wall": [Color("d9829b"), Color("a8506c")], "ink": INK},
	{"name": "poussière", "music": "night", "bg": [Color("e6dfd3"), Color("c8bfd6")], "floor": [Color("f8f5ef"), Color("ece6dc")], "wall": [Color("8d7f9c"), Color("62566f")], "ink": INK},
	{"name": "laboratoire", "music": "workshop", "bg": [Color("d3fbe9"), Color("c7e0ff")], "floor": [Color("f6fffb"), Color("e7f8f1")], "wall": [Color("2fa77d"), Color("1b7a58")], "ink": INK},
	{"name": "rencontres", "music": "garden", "bg": [Color("fff1b8"), Color("ffc9de")], "floor": [Color("fffdf2"), Color("fff6df")], "wall": [Color("f2a20c"), Color("b86e00")], "ink": INK},
	{"name": "chambres", "music": "house", "bg": [Color("ccd6ff"), Color("f3cfff")], "floor": [Color("f9f9ff"), Color("edeefc")], "wall": [Color("7a7ff0"), Color("4d4fc2")], "ink": INK},
	{"name": "final", "music": "castle", "bg": [Color("ffd9a0"), Color("ff9db0")], "floor": [Color("fffaf2"), Color("ffeeda")], "wall": [Color("d64545"), Color("962828")], "ink": INK},
]

static var _font: Font
static var _weights := {}  # weight -> FontVariation, made once


## Fredoka (rounded, easy to read), with the system font behind it for any missing glyph.
static func font(weight := 600) -> Font:
	if _weights.has(weight):
		return _weights[weight]
	if _font == null:
		var file: FontFile = load(FONT_PATH)
		file.fallbacks = [SystemFont.new()]
		_font = file
	var variation := FontVariation.new()
	variation.base_font = _font
	variation.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	_weights[weight] = variation
	return variation


## A rounded box, for cards and buttons.
static func box(color: Color, radius := 28, shadow := true, margin := 18) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(margin)
	style.anti_aliasing = true
	if shadow:
		style.shadow_color = SHADOW
		style.shadow_size = 0
		style.shadow_offset = Vector2(0, 7)
		style.expand_margin_bottom = 0
		style.border_width_bottom = 6
		style.border_color = color.darkened(0.18)
	return style


## A vertical gradient filling the screen, behind everything.
static func gradient_rect(top: Color, bottom: Color) -> TextureRect:
	var gradient := Gradient.new()
	gradient.set_color(0, top)
	gradient.set_color(1, bottom)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0.5, 0.0)
	texture.fill_to = Vector2(0.5, 1.0)
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect
