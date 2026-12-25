extends Button
@export var icon_name: String = "aim"

func _ready() -> void:
    text = ""
    icon = null
    expand_icon = false
    add_theme_color_override("font_color", Color(0.94, 0.96, 0.91))
    queue_redraw()

func _draw() -> void:
    var c := Color(0.94, 0.96, 0.91, 0.98)
    var dim := minf(size.x, size.y)
    var k := dim / 64.0
    var p := size * 0.5
    var w := 2.8 * k
    var r := 14.0 * k
    match icon_name:
        "menu":
            for y in [-10.0, 0.0, 10.0]:
                draw_line(p + Vector2(-14, y) * k, p + Vector2(14, y) * k, c, w, true)
        "loadout":
            draw_circle(p, 9.0 * k, c, false, w, true)
            draw_circle(p, 3.0 * k, c, true)
            for a in range(8):
                var v := Vector2.RIGHT.rotated(TAU * float(a) / 8.0)
                draw_line(p + v * 12.0 * k, p + v * 19.0 * k, c, w, true)
        "garage", "vehicle":
            draw_line(p + Vector2(-20, 7) * k, p + Vector2(-16, -5) * k, c, w, true)
            draw_line(p + Vector2(-16, -5) * k, p + Vector2(13, -5) * k, c, w, true)
            draw_line(p + Vector2(13, -5) * k, p + Vector2(20, 7) * k, c, w, true)
            draw_line(p + Vector2(-20, 7) * k, p + Vector2(20, 7) * k, c, w, true)
            draw_circle(p + Vector2(-12, 11) * k, 4.0 * k, c, false, w, true)
            draw_circle(p + Vector2(12, 11) * k, 4.0 * k, c, false, w, true)
            if icon_name == "vehicle":
                draw_line(p + Vector2(-9, -11) * k, p + Vector2(9, -11) * k, c, w, true)
                draw_line(p + Vector2(0, -11) * k, p + Vector2(0, -20) * k, c, w, true)
        "camera", "view":
            if icon_name == "camera":
                draw_rect(Rect2(p + Vector2(-19, -12) * k, Vector2(38, 25) * k), c, false, w)
                draw_circle(p, 7.0 * k, c, false, w, true)
                draw_line(p + Vector2(-10, -13) * k, p + Vector2(-4, -19) * k, c, w, true)
            else:
                draw_arc(p, 18.0 * k, PI, TAU, 24, c, w, true)
                draw_arc(p, 18.0 * k, 0.0, PI, 24, c, w, true)
                draw_circle(p, 5.5 * k, c, false, w, true)
        "squad":
            draw_circle(p + Vector2(-7, -8) * k, 6.0 * k, c, false, w, true)
            draw_circle(p + Vector2(9, -6) * k, 5.0 * k, c, false, w, true)
            draw_arc(p + Vector2(-7, 13) * k, 13.0 * k, PI, TAU, 20, c, w, true)
            draw_arc(p + Vector2(9, 13) * k, 11.0 * k, PI, TAU, 20, c, w, true)
        "fire":
            draw_circle(p, 17.0 * k, c, false, w, true)
            draw_line(p + Vector2(-7, 0) * k, p + Vector2(7, 0) * k, c, w, true)
            draw_line(p + Vector2(0, -7) * k, p + Vector2(0, 7) * k, c, w, true)
        "reload":
            draw_arc(p, 17.0 * k, -2.5, 1.0, 24, c, w, true)
            draw_colored_polygon(PackedVector2Array([p + Vector2(15, -17) * k, p + Vector2(22, -15) * k, p + Vector2(17, -8) * k]), c)
            draw_colored_polygon(PackedVector2Array([p + Vector2(-15, 17) * k, p + Vector2(-22, 15) * k, p + Vector2(-17, 8) * k]), c)
        "switch":
            draw_line(p + Vector2(-18, -8) * k, p + Vector2(16, -8) * k, c, w, true)
            draw_line(p + Vector2(8, -15) * k, p + Vector2(16, -8) * k, c, w, true)
            draw_line(p + Vector2(8, -1) * k, p + Vector2(16, -8) * k, c, w, true)
            draw_line(p + Vector2(18, 8) * k, p + Vector2(-16, 8) * k, c, w, true)
            draw_line(p + Vector2(-8, 1) * k, p + Vector2(-16, 8) * k, c, w, true)
            draw_line(p + Vector2(-8, 15) * k, p + Vector2(-16, 8) * k, c, w, true)
        "exit":
            draw_line(p + Vector2(-18, 0) * k, p + Vector2(15, 0) * k, c, w, true)
            draw_line(p + Vector2(7, -9) * k, p + Vector2(16, 0) * k, c, w, true)
            draw_line(p + Vector2(7, 9) * k, p + Vector2(16, 0) * k, c, w, true)
            draw_rect(Rect2(p + Vector2(-19, -17) * k, Vector2(12, 34) * k), c, false, w)
        "pause":
            draw_rect(Rect2(p + Vector2(-12, -17) * k, Vector2(7, 34) * k), c, true)
            draw_rect(Rect2(p + Vector2(5, -17) * k, Vector2(7, 34) * k), c, true)
        "sprint":
            draw_circle(p + Vector2(5, -15) * k, 5.0 * k, c, false, w, true)
            draw_line(p + Vector2(2, -9) * k, p + Vector2(-7, 2) * k, c, w, true)
            draw_line(p + Vector2(-2, -4) * k, p + Vector2(12, 1) * k, c, w, true)
            draw_line(p + Vector2(-7, 2) * k, p + Vector2(-17, 14) * k, c, w, true)
            draw_line(p + Vector2(-7, 2) * k, p + Vector2(8, 17) * k, c, w, true)
        "crouch":
            draw_circle(p + Vector2(-2, -14) * k, 5.0 * k, c, false, w, true)
            draw_line(p + Vector2(-2, -8) * k, p + Vector2(7, 4) * k, c, w, true)
            draw_line(p + Vector2(2, -2) * k, p + Vector2(-13, 3) * k, c, w, true)
            draw_line(p + Vector2(7, 4) * k, p + Vector2(18, 5) * k, c, w, true)
            draw_line(p + Vector2(7, 4) * k, p + Vector2(0, 17) * k, c, w, true)
        "jump":
            draw_line(p + Vector2(0, 18) * k, p + Vector2(0, -14) * k, c, w, true)
            draw_line(p + Vector2(-11, -3) * k, p + Vector2(0, -14) * k, c, w, true)
            draw_line(p + Vector2(11, -3) * k, p + Vector2(0, -14) * k, c, w, true)
            draw_line(p + Vector2(-14, 19) * k, p + Vector2(14, 19) * k, c, w, true)
        "aim":
            draw_circle(p, 15.0 * k, c, false, w, true)
            draw_circle(p, 4.0 * k, c, false, w, true)
            draw_line(p + Vector2(-23, 0) * k, p + Vector2(-12, 0) * k, c, w, true)
            draw_line(p + Vector2(12, 0) * k, p + Vector2(23, 0) * k, c, w, true)
            draw_line(p + Vector2(0, -23) * k, p + Vector2(0, -12) * k, c, w, true)
            draw_line(p + Vector2(0, 12) * k, p + Vector2(0, 23) * k, c, w, true)
        _:
            draw_circle(p, r, c, false, w, true)
