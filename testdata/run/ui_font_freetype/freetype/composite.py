import sys
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib.tables._g_l_y_f import GlyphComponent, flagOverlapSimple, OVERLAP_COMPOUND, SCALED_COMPONENT_OFFSET, UNSCALED_COMPONENT_OFFSET, USE_MY_METRICS

def outline(draw):
    pen = TTGlyphPen(None)
    draw(pen)
    return pen.glyph()

def crossed(pen):
    pen.moveTo((100, 0)); pen.lineTo((500, 0)); pen.lineTo((500, 600)); pen.lineTo((100, 600)); pen.closePath()
    pen.moveTo((300, 200)); pen.lineTo((800, 200)); pen.lineTo((800, 400)); pen.lineTo((300, 400)); pen.closePath()

def bowl(pen):
    pen.moveTo((100, 300)); pen.qCurveTo((100, 700), (500, 700), (500, 300)); pen.qCurveTo((500, -100), (100, -100), (100, 300)); pen.closePath()
    pen.moveTo((250, 300)); pen.qCurveTo((250, 500), (650, 500), (650, 300)); pen.qCurveTo((650, 100), (250, 100), (250, 300)); pen.closePath()

def component(name, x, y, transform=((1, 0), (0, 1)), flags=0):
    c = GlyphComponent()
    c.glyphName = name
    c.x, c.y = x, y
    c.transform = [list(row) for row in transform]
    c.flags = flags
    return c

def composite(parts):
    g = outline(lambda pen: None)
    g.numberOfContours = -1
    g.components = parts
    return g

def main():
    names = [".notdef", "crossed", "bowl", "scaled", "unscaled", "matrix", "xy", "matched", "compound", "metrics", "nested", "far"]
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(names)
    fb.setupCharacterMap({0x41 + i: n for i, n in enumerate(names[1:])})
    crossed_glyph = outline(crossed)
    crossed_glyph.flags[0] |= flagOverlapSimple
    bowl_glyph = outline(bowl)
    bowl_glyph.flags[0] |= flagOverlapSimple
    matched = component("crossed", 0, 0)
    matched.firstPt, matched.secondPt = 2, 0
    del matched.x, matched.y
    glyphs = {
        ".notdef": outline(lambda pen: None),
        "crossed": crossed_glyph,
        "bowl": bowl_glyph,
        "scaled": composite([component("crossed", 130, 70, ((0.5, 0), (0, 0.5)), SCALED_COMPONENT_OFFSET)]),
        "unscaled": composite([component("crossed", 130, 70, ((0.5, 0), (0, 0.5)), UNSCALED_COMPONENT_OFFSET)]),
        "matrix": composite([component("bowl", 90, -40, ((0.8, 0.3), (-0.25, 0.9)), SCALED_COMPONENT_OFFSET)]),
        "xy": composite([component("crossed", 50, 25, ((0.75, 0), (0, 1.25)), SCALED_COMPONENT_OFFSET)]),
        "matched": composite([component("crossed", 0, 0), matched]),
        "compound": composite([component("crossed", 0, 0, flags=OVERLAP_COMPOUND), component("crossed", 200, 150)]),
        "metrics": composite([component("bowl", 40, 0, flags=USE_MY_METRICS), component("crossed", 300, 100)]),
        "far": composite([component("bowl", 29000, -21000, ((0.8, 0.3), (-0.25, 0.9)), SCALED_COMPONENT_OFFSET)]),
        "nested": composite([component("scaled", 20, 10), component("matrix", 400, 0, ((0.5, 0), (0, 0.5)), SCALED_COMPONENT_OFFSET)]),
    }
    fb.setupGlyf(glyphs)
    glyf = fb.font["glyf"]
    metrics = {n: (1000, glyf[n].xMin if hasattr(glyf[n], "xMin") else 0) for n in names}
    metrics["bowl"] = (1000, 60)
    metrics["metrics"] = (900, 75)
    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=800, descent=-200)
    fb.setupNameTable({"familyName": "Composite", "styleName": "Regular"})
    fb.setupOS2()
    fb.setupPost()
    fb.font.recalcBBoxes = False
    fb.save(sys.argv[1])

main()
