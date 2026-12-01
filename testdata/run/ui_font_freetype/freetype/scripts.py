import random
import sys
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

hani_blues = [20182, 20204, 20320, 20358, 20497, 21040, 21644, 22320, 23545, 23565, 23601, 24109, 25105, 26102, 26178, 26371, 26469, 28858, 33021, 33328, 35498, 35828, 36825, 36889, 40778, 20891, 21516, 24050, 24895, 26082, 26143, 26159, 26223, 27665, 29031, 29616, 29694, 29702, 29992, 32622, 35201, 36557, 37027, 37197, 37324, 38283, 38647, 38706, 38754, 39038, 20010, 20026, 20154, 20197, 20491, 22823, 26377, 20027, 20123, 22240, 23427, 24819, 24847, 29983, 30070, 30475, 30528, 32773, 33258, 33879, 35041, 36807, 36824, 36827, 36914, 36942, 36947, 36996]
hani_standard = [30000, 22231]
hangul = [0xAC00, 0xB098, 0xB2E4, 0xD55C]
deva = [2312, 2320, 2323, 2324, 2367, 2368, 2379, 2380, 2325, 2350, 2309, 2310, 2341, 2343, 2349, 2358, 2344, 2313, 2331, 2335, 2336, 2337, 2357]
deva_marks = [2369, 2371]
hebrew = [1489, 1491, 1492, 1495, 1498, 1499, 1501, 1505, 1496, 1510, 1511, 1503, 1507, 1509]
arabic = [1575, 1573, 1604, 1603, 1591, 1592, 1578, 1579, 1600, 1581]
arabic_marks = [1611]
limbu = [6400, 6401, 6402]


def rect(pen, x0, y0, x1, y1):
    pen.moveTo((x0, y0)); pen.lineTo((x0, y1)); pen.lineTo((x1, y1)); pen.lineTo((x1, y0)); pen.closePath()


def bowl(pen, x0, y0, x1, y1, inset):
    mx, my = (x0 + x1) // 2, (y0 + y1) // 2
    pen.moveTo((x0, my)); pen.qCurveTo((x0, y1), (mx, y1)); pen.qCurveTo((x1, y1), (x1, my)); pen.qCurveTo((x1, y0), (mx, y0)); pen.qCurveTo((x0, y0), (x0, my)); pen.closePath()
    a0, b0, a1, b1 = x0 + inset, y0 + inset, x1 - inset, y1 - inset
    pen.moveTo((a0, my)); pen.qCurveTo((a0, b0), (mx, b0)); pen.qCurveTo((a1, b0), (a1, my)); pen.qCurveTo((a1, b1), (mx, b1)); pen.qCurveTo((a0, b1), (a0, my)); pen.closePath()


def ideograph(pen, rng):
    for _ in range(rng.randint(2, 4)):
        y = rng.randint(-60, 760)
        rect(pen, rng.randint(60, 200), y, rng.randint(780, 940), y + rng.randint(50, 80))
    for _ in range(rng.randint(1, 3)):
        x = rng.randint(120, 820)
        rect(pen, x, rng.randint(-80, 120), x + rng.randint(55, 85), rng.randint(640, 840))
    if rng.random() < 0.4:
        pen.moveTo((100, -70)); pen.qCurveTo((420, 300), (520, 780)); pen.lineTo((600, 760)); pen.qCurveTo((500, 280), (170, -90)); pen.closePath()


def letter(pen, rng, headline):
    top = 520 + rng.randint(-20, 20)
    base = rng.randint(-15, 15)
    if headline:
        rect(pen, 40, top, 640, top + 70)
    stems = rng.randint(1, 2)
    for i in range(stems):
        x = 120 + i * 300 + rng.randint(-30, 30)
        rect(pen, x, base if rng.random() < 0.6 else -180, x + 80, top + (0 if headline else rng.choice([0, 200])))
    if rng.random() < 0.6:
        bowl(pen, 200, base - rng.randint(0, 12), 560, 360, 70)


def hebrew_letter(pen, rng, index):
    if index % 2 == 0:
        bump = rng.randint(70, 110)
        pen.moveTo((60, 480)); pen.lineTo((60, 560)); pen.lineTo((bump, 560)); pen.lineTo((bump, 610)); pen.lineTo((bump + 18, 610)); pen.lineTo((bump + 18, 560)); pen.lineTo((660, 560)); pen.lineTo((660, 480)); pen.closePath()
        rect(pen, 520, rng.randint(-10, 10), 600, 480)
    else:
        rect(pen, 140, rng.randint(-10, 10), 220, 500 + rng.randint(-8, 8))
        rect(pen, 420, -15, 500, 500 + rng.randint(-8, 8))


def mark(pen, rng):
    y = rng.choice([620, -220])
    rect(pen, 220, y, 420, y + 60)


def main():
    rng = random.Random(1)
    mapped = [("hani", c) for c in hani_blues + hani_standard + hangul]
    mapped += [("deva", c) for c in deva] + [("mark", c) for c in deva_marks]
    mapped += [("hebrew", c) for c in hebrew] + [("plain", c) for c in arabic + limbu] + [("mark", c) for c in arabic_marks]
    names = [".notdef", "unmapped"] + ["u%04X" % c for _, c in mapped]
    glyphs = {".notdef": TTGlyphPen(None).glyph()}
    pen = TTGlyphPen(None)
    ideograph(pen, rng)
    glyphs["unmapped"] = pen.glyph()
    for index, (kind, c) in enumerate(mapped):
        pen = TTGlyphPen(None)
        if kind == "hebrew":
            hebrew_letter(pen, rng, index)
        elif kind == "hani":
            ideograph(pen, rng)
        elif kind == "mark":
            mark(pen, rng)
        else:
            letter(pen, rng, kind == "deva")
        glyphs["u%04X" % c] = pen.glyph()
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(names)
    fb.setupCharacterMap({c: "u%04X" % c for _, c in mapped})
    fb.setupGlyf(glyphs)
    glyf = fb.font["glyf"]
    fb.setupHorizontalMetrics({n: (1000, getattr(glyf[n], "xMin", 0)) for n in names})
    fb.setupHorizontalHeader(ascent=880, descent=-120)
    fb.setupNameTable({"familyName": "Scripts", "styleName": "Regular"})
    fb.setupOS2()
    fb.setupPost()
    fb.save(sys.argv[1])


main()
