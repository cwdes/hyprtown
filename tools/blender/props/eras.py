"""The council hall's studies (DECISIONS 195; scripts/nordic/interiors/council_hall.gd): what each member of the
owner's council would have had about it in its own time and place, researched piece by piece and built procedurally,
our own: no downloads. Each prop's front faces -Z (where you sit, a desk's reading side), its origin at the centre of
its footprint on the floor, or for a thing that lies on a desk at its own bottom.

The Athenian corner (Plato's and Aristotle's; Athens, the 4th century BC):
    kline            a couch for reclining: turned legs of the Greek kind (discs and bulbs), a frame, a mattress and a
                     bolster in undyed wool with a Tyrian-purple border, a raised fulcrum (headrest) at its right end.
                     Lie on it as at a symposium; the seat at 0.58 m
    trapeza          the low three-legged table pulled up to a kline, its legs ending in paws
    capsa            a round leather scroll box, its lid leaning against it, papyrus rolls standing in it
    krater           a bell krater, Attic black gloss with the figured band in the clay's red, on a marble stand
    kylix            a stemmed drinking cup, black gloss with a red band, two handles
    oil_lamp         a clay lamp with one nozzle, lit (Marker_Light)
    wax_tablet       a diptych of waxed boards with a bronze stylus
    specimen_table   Aristotle's: a plain table of specimens from the Lesbos years (a nautilus, scallops, a sea
                     urchin, a tortoise shell, a starfish, a cuttlebone), with a tablet of notes
    scroll_nidi      pigeonholes of scrolls, as a library kept them, their ends toward the room
Nietzsche's desk (Sils-Maria and Turin, the 1880s):
    writing_table    a plain pine writing table with one drawer
    cafe_chair       a bentwood café chair after Thonet's No. 14 (1859), a caned seat
    writing_ball     the Malling-Hansen writing ball of 1882: a brass hemisphere of keys on pistons over a curved
                     paper carriage, on a wooden base
    notebooks        a short stack of cloth notebooks
    kerosene_lamp    a brass lamp with a glass font and chimney, lit (Marker_Light)
    walking_stick    a walking stick with a crook, leaning
Grant's headquarters (City Point, 1864):
    campaign_desk    a folding field desk: a leather-topped box with pigeonholes on crossed legs
    camp_chair       a folding camp chair with a canvas seat and back
    camp_stool       a folding tripod stool with a leather seat
    field_chest      a wooden chest with iron straps and a hasp
    map_board        a map on a board on an easel: the James and the roads, red and blue pins along the lines
    tin_lantern      a pierced tin candle lantern, lit (Marker_Light)
    dispatch_case    a flat leather dispatch case with a brass buckle
    cigar_box        a cedar cigar box, open, cigars in it
    camp_screen      a three-leaf canvas screen in a wooden frame, the colour of a tent fly
    telegraph_key    a telegraph key on a wooden base
    coffee_pot       a tin coffee pot and cup
Rockefeller's office (Cleveland and 26 Broadway, the 1870s and 80s):
    rolltop_desk     an oak roll-top desk, its tambour up, pigeonholes and papers inside
    swivel_chair     a wooden swivel chair of the kind with a spindle back, on an iron column
    ledger           a large account book open on the desk (Ledger A: the room letters it)
    stock_ticker     a stock ticker under a glass dome on an iron stand, its tape spilling into a basket
    iron_safe        an iron safe with a brass dial and pinstripes
    barrister_bookcase  a stacked bookcase with glass fronts, full
    sample_barrel    a small oak sample barrel with iron hoops
    kerosene_can     a tin kerosene can with a spout and a wire handle
The lenses' studies (documented things from each dossier's room notes, never a likeness):
    chess_table      a chess table with a bare king-and-pawn endgame on it, the captured pieces along its edges,
                     Capablanca's Chess Fundamentals (1921) open beside the board
    slate            a slate in an oak frame with one chalked curve, a steep power law, and nothing else
    card_rack        a rack of nineteen numbered index cards, one turned face-down (the secret)
    skis             a pair of cross-country skis and poles leaning on the wall
    camp_table       a folding camp table: a rugged field laptop closed on it, a paper map with pins and red string
                     between them, a worn paperback with a blank cover
    wax_bench        a ski waxing bench with a ski clamped in it, an iron and a block of glide wax
    bee_frame        a honeybee frame in a glass-fronted case on the wall
    hard_case        a rugged equipment case on the floor
    home_computer    an early home computer of the 1980s: a beige keyboard unit, a monochrome monitor on its disk
                     drive with green text (unbranded)
    snowboard        a snowboard leaning against a wall
    shop_counter     a shop counter with a wooden cash drawer half open and a brown-paper parcel tied with string
    tool_board       a pegboard of hand tools, each outlined in chalk where it hangs
    trust_gauge      a small battery-shaped gauge on a desk, its bar at half charge
    plain_desk       a plain pine desk
The club the studies open off (a gentlemen's club's gallery of panelled nooks; the panelling itself is drawn by the
room, scripts/nordic/interiors/council_hall.gd):
    club_chair       a deep oxblood leather club chair, rolled arms, a loose cushion, short mahogany feet
    bankers_lamp     a banker's lamp, a cased green glass shade on brass, lit (Marker_Light)
    wall_sconce      a brass wall sconce with a small silk shade glowing warm (its origin at the backplate)
    club_screen      a tall four-leaf folding screen, black lacquer with a gilt line and oxblood leather panels
    low_bookcase     a low mahogany bookcase to the dado, two shelves of books, its top clear
    humidor          a mahogany cigar humidor with a hygrometer in its lid (Grant's)
    carafe           a carafe of water and its tumbler on a small tray (Rockefeller's: he neither drank nor smoked)
    bible            a black leather family Bible with gilt edges and a red ribbon (Rockefeller's)
"""
from __future__ import annotations

import math
import random

from mathutils import Matrix, Vector

from nordic_kit import Kit, v3
from shapes import at, books_row, cushion, lathe, loft, pillow, torus, tube

OAK = "nordic_oak"
WALNUT = "nordic_walnut"
PINE = "nordic_pine"
DARK_WOOD = "nordic_boat_wood"
LEATHER = "nordic_leather"
BRONZE = "nordic_bronze"
BRASS = "nordic_brass"
IRON = "nordic_iron"
TIN = "nordic_tin"
STEEL = "nordic_steel_black"
ALU = "nordic_aluminium"
GLASS = "nordic_glass"
MARBLE = "nordic_marble"
TERRACOTTA = "nordic_terracotta"
GLAZE = "nordic_black_glaze"
WOOL = "nordic_wool"
WOOL_DARK = "nordic_wool_dark"
LINEN = "nordic_linen"
PURPLE = "nordic_purple"
CANVAS = "nordic_canvas"
PAPER = "nordic_paper"
KRAFT = "nordic_kraft"
SOOT = "nordic_soot"
FLAME = "nordic_flame"
LANTERN = "nordic_lantern"
RUBBER = "nordic_rubber"
POWDER = "nordic_powder"
CERAMIC = "nordic_ceramic"
STONEWARE = "nordic_stoneware"
WHITEBOARD = "nordic_whiteboard"
BEIGE = "nordic_beige"
PHOSPHOR = "nordic_phosphor"
SCREEN = "nordic_screen"
RED = "nordic_red"
BLUE = "nordic_blue"
ROPE = "nordic_rope"
BOARD = "nordic_board"


# ---- helpers -------------------------------------------------------------------------------------------------------

def _tr(x, y, z, yaw=0.0):
    return at(x, y, z, yaw)


def square_leg(kit: Kit, p, x, z, h, w=0.04, material=OAK, y0=0.0):
    kit.box(p, (x - w / 2, y0, z - w / 2), (x + w / 2, h, z + w / 2), material, bevel=0.003, segments=1, wall_run="v")


def tapered_leg(kit: Kit, p, x, z, h, foot=0.018, top=0.03, material=OAK, sides=10, y0=0.0):
    lathe(kit, p, [(0.0, y0), (foot, y0), (top, h - 0.01), (top * 0.95, h), (0.0, h)], material, sides=sides,
          matrix=Matrix.Translation(v3(x, 0.0, z)))


def greek_leg(kit: Kit, p, x, z, h, material=WALNUT):
    """A turned leg of the Greek kind: a run of discs and bulbs, broad at the foot, narrowing to the frame."""
    profile = [(0.0, 0.0), (0.045, 0.0), (0.045, 0.02), (0.03, 0.03), (0.05, 0.06), (0.05, 0.08), (0.032, 0.1),
               (0.032, 0.16), (0.048, 0.19), (0.048, 0.21), (0.03, 0.24), (0.03, h - 0.1), (0.042, h - 0.07),
               (0.042, h - 0.05), (0.03, h - 0.03), (0.03, h), (0.0, h)]
    lathe(kit, p, profile, material, sides=14, matrix=Matrix.Translation(v3(x, 0.0, z)))


def paw_foot(kit: Kit, p, place: Matrix, material=WALNUT):
    lathe(kit, p, [(0.0, 0.0), (0.03, 0.0), (0.034, 0.018), (0.022, 0.04), (0.0, 0.05)], material, sides=10, matrix=place)


def knob(kit: Kit, p, x, y, z, r=0.012, material=BRASS, out="-z"):
    place = Matrix.Translation(v3(x, y, z))
    if out == "-z":
        place = place @ Matrix.Rotation(-math.pi / 2, 4, "X")
    lathe(kit, p, [(0.0, 0.0), (r * 0.6, 0.0), (r * 0.6, 0.008), (r, 0.014), (r, 0.02), (0.0, 0.024)], material, sides=10,
          matrix=place)


def flame_light(kit: Kit, p, x, y, z, size=1.0):
    lathe(kit, p, [(0.0, 0.0), (0.012 * size, 0.012 * size), (0.006 * size, 0.045 * size), (0.0, 0.07 * size)], FLAME,
          sides=8, matrix=Matrix.Translation(v3(x, y, z)))
    kit.marker("Marker_Light", (x, y + 0.08 * size, z))


def handle_arc(kit: Kit, p, a, b, bulge, radius, material, sides=6, up=(0.0, 1.0, 0.0)):
    """A handle: a curved tube from a to b bowing out by `bulge` along `up`."""
    a, b = Vector(a), Vector(b)
    up = Vector(up)
    pts = []
    for k in range(7):
        t = k / 6
        pts.append(a.lerp(b, t) + up * (bulge * math.sin(math.pi * t)))
    tube(kit, p, pts, radius, material, sides=sides)


def paper_sheet(kit: Kit, p, x, y, z, w=0.21, d=0.3, yaw=0.0, material=PAPER):
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, 0.002, d / 2), material, bevel=0.0, matrix=_tr(x, y, z, yaw))


# ---- the Athenian corner -------------------------------------------------------------------------------------------

def kline(kit: Kit):
    p = "Kline"
    w, d, h = 1.9, 0.85, 0.46
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            greek_leg(kit, p, sx * (w / 2 - 0.08), sz * (d / 2 - 0.08), h)
    for sz in (-1.0, 1.0):
        kit.beam(p, (-w / 2 + 0.02, h - 0.03, sz * (d / 2 - 0.08)), (w / 2 - 0.02, h - 0.03, sz * (d / 2 - 0.08)), 0.05,
                 0.07, WALNUT, bevel=0.004)
    for sx in (-1.0, 1.0):
        kit.beam(p, (sx * (w / 2 - 0.08), h - 0.03, -d / 2 + 0.08), (sx * (w / 2 - 0.08), h - 0.03, d / 2 - 0.08), 0.05,
                 0.07, WALNUT, bevel=0.004)
    # The webbing and the mattress, a purple band along its front edge, the bolster at the right end.
    kit.box(p, (-w / 2 + 0.06, h - 0.01, -d / 2 + 0.06), (w / 2 - 0.06, h + 0.005, d / 2 - 0.06), CANVAS, bevel=0.0)
    pillow(kit, p, (-w / 2 + 0.04, h, -d / 2 + 0.04), (w / 2 - 0.04, h + 0.11, d / 2 - 0.04), LINEN, 0.04,
           (0.0, 0.015, 0.0), cuts=5)
    kit.box(p, (-w / 2 + 0.04, h + 0.02, -d / 2 + 0.035), (w / 2 - 0.04, h + 0.09, -d / 2 + 0.06), PURPLE, bevel=0.004, segments=1)
    tube(kit, p, [(w / 2 - 0.16, h + 0.2, -d / 2 + 0.12), (w / 2 - 0.16, h + 0.2, d / 2 - 0.12)], 0.09, PURPLE, sides=12)
    # The fulcrum: a curved headboard rising at the right end, a walnut board with a bronze fitting.
    arc = [(w / 2 - 0.02, h), (w / 2 + 0.02, h + 0.1), (w / 2 + 0.07, h + 0.22), (w / 2 + 0.07, h + 0.3),
           (w / 2 + 0.03, h + 0.32), (w / 2 - 0.04, h + 0.24), (w / 2 - 0.06, h + 0.1), (w / 2 - 0.06, h)]
    kit.prism(p, arc, "z", -d / 2 + 0.06, d / 2 - 0.06, WALNUT, bevel=0.004)
    kit.box(p, (w / 2 + 0.04, h + 0.2, -d / 2 + 0.1), (w / 2 + 0.075, h + 0.29, d / 2 - 0.1), BRONZE, bevel=0.003, segments=1)
    kit.collide((-w / 2 - 0.02, 0.0, -d / 2 - 0.02), (w / 2 + 0.08, h + 0.3, d / 2 + 0.02))


def trapeza(kit: Kit):
    p = "Trapeza"
    h = 0.45
    lathe(kit, p, [(0.0, h - 0.025), (0.34, h - 0.025), (0.36, h - 0.012), (0.36, h), (0.0, h)], WALNUT, sides=28)
    for k in range(3):
        a = 2 * math.pi * k / 3 + math.pi / 6
        top = (math.cos(a) * 0.2, h - 0.025, math.sin(a) * 0.2)
        foot = (math.cos(a) * 0.3, 0.05, math.sin(a) * 0.3)
        knee = (math.cos(a) * 0.24, 0.25, math.sin(a) * 0.24)
        tube(kit, p, [top, knee, foot], 0.016, WALNUT, sides=8, radii=[0.02, 0.016, 0.014])
        paw_foot(kit, p, Matrix.Translation(v3(foot[0], 0.0, foot[2])))
    kit.collide((-0.36, 0.0, -0.36), (0.36, h, 0.36))


def _scroll_upright(kit: Kit, p, x, z, length, radius, lean=0.0, yaw=0.0):
    from indoor import scroll
    place = (Matrix.Translation(v3(x, length / 2, z)) @ Matrix.Rotation(yaw, 4, "Y") @ Matrix.Rotation(lean, 4, "X")
             @ Matrix.Rotation(math.pi / 2, 4, "Z"))
    scroll(kit, p, length, radius, place, knobs=True)


def capsa(kit: Kit):
    p = "Capsa"
    r, h = 0.15, 0.3
    lathe(kit, p, [(0.0, 0.0), (r, 0.0), (r, h), (r - 0.01, h), (r - 0.01, 0.015), (0.0, 0.015)], LEATHER, sides=24)
    torus(kit, p, (0.0, 0.03, 0.0), r, 0.006, BRASS, sides=6, segments=24)
    torus(kit, p, (0.0, h - 0.03, 0.0), r, 0.006, BRASS, sides=6, segments=24)
    rng = random.Random(3)
    for k in range(5):
        a = 2 * math.pi * k / 5
        _scroll_upright(kit, p, math.cos(a) * 0.075, math.sin(a) * 0.075, rng.uniform(0.3, 0.38), 0.026,
                        lean=rng.uniform(-0.05, 0.05), yaw=a)
    # The lid, leaning against the box.
    lathe(kit, p, [(0.0, 0.0), (r + 0.012, 0.0), (r + 0.012, 0.03), (0.0, 0.03)], LEATHER, sides=24,
          matrix=Matrix.Translation(v3(r + 0.06, 0.1, 0.04)) @ Matrix.Rotation(-1.25, 4, "Z"))
    kit.collide((-r, 0.0, -r), (r + 0.1, h + 0.1, r))


def krater(kit: Kit):
    from antiquities import _banded, _spline
    p = "Krater"
    # The marble stand: a square plinth and a short column.
    kit.box(p, (-0.22, 0.0, -0.22), (0.22, 0.05, 0.22), MARBLE, bevel=0.006, segments=1)
    lathe(kit, p, [(0.0, 0.05), (0.16, 0.05), (0.13, 0.08), (0.13, 0.5), (0.17, 0.53), (0.17, 0.56), (0.0, 0.56)], MARBLE, sides=20)
    base = 0.56
    body = _spline([(0.0, 0.0), (0.09, 0.0), (0.1, 0.03), (0.06, 0.06), (0.07, 0.1), (0.13, 0.16), (0.2, 0.3),
                    (0.215, 0.36), (0.245, 0.39)], per=5)
    profile = [(r, base + y) for r, y in body] + [(0.235, base + 0.395), (0.2, base + 0.37), (0.14, base + 0.15),
                                                   (0.0, base + 0.12)]
    _banded(kit, p, profile, [(base + 0.13, GLAZE), (base + 0.32, TERRACOTTA), (base + 0.5, GLAZE)], 28)
    for sx in (-1.0, 1.0):
        handle_arc(kit, p, (sx * 0.17, base + 0.2, -0.06), (sx * 0.17, base + 0.2, 0.06), 0.07, 0.013, GLAZE, up=(sx, 0.4, 0.0))
    kit.collide((-0.25, 0.0, -0.25), (0.25, base + 0.4, 0.25))


def kylix(kit: Kit):
    from antiquities import _banded
    p = "Kylix"
    profile = [(0.0, 0.0), (0.045, 0.0), (0.045, 0.006), (0.012, 0.012), (0.012, 0.045), (0.05, 0.062), (0.1, 0.075),
               (0.105, 0.078), (0.1, 0.08), (0.06, 0.068), (0.0, 0.058)]
    _banded(kit, p, profile, [(0.062, GLAZE), (0.078, TERRACOTTA), (1.0, GLAZE)], 20)
    for sx in (-1.0, 1.0):
        handle_arc(kit, p, (sx * 0.098, 0.07, -0.02), (sx * 0.098, 0.07, 0.02), 0.045, 0.006, GLAZE, up=(sx, 0.3, 0.0))


def oil_lamp(kit: Kit):
    p = "OilLamp"
    lathe(kit, p, [(0.0, 0.0), (0.035, 0.0), (0.045, 0.012), (0.045, 0.03), (0.03, 0.045), (0.012, 0.045), (0.0, 0.04)],
          TERRACOTTA, sides=16)
    tube(kit, p, [(0.03, 0.025, 0.0), (0.075, 0.03, 0.0)], 0.013, TERRACOTTA, sides=8, radii=[0.016, 0.011])
    handle_arc(kit, p, (-0.03, 0.03, 0.0), (-0.06, 0.012, 0.0), 0.025, 0.004, TERRACOTTA)
    flame_light(kit, p, 0.075, 0.034, 0.0, 0.55)


def wax_tablet(kit: Kit):
    p = "WaxTablet"
    for k, (x0, x1, lift) in enumerate(((-0.215, -0.01, 0.0), (0.01, 0.215, 0.0))):
        kit.box(p, (x0, 0.0, -0.075), (x1, 0.014, 0.075), WALNUT, bevel=0.002, segments=1)
        kit.box(p, (x0 + 0.014, 0.012, -0.061), (x1 - 0.014, 0.016, 0.061), SOOT, bevel=0.0)
    for z in (-0.045, 0.045):
        torus(kit, p, (0.0, 0.008, z), 0.012, 0.0025, BRONZE, sides=5, segments=10, axis="z")
    kit.post(p, (0.03, 0.02, 0.1), (0.17, 0.021, 0.07), 0.004, BRONZE, sides=6)


def specimen_table(kit: Kit):
    p = "Specimens"
    w, d, h = 1.4, 0.7, 0.75
    kit.box(p, (-w / 2, h - 0.03, -d / 2), (w / 2, h, d / 2), WALNUT, bevel=0.004, segments=1)
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            tapered_leg(kit, p, sx * (w / 2 - 0.07), sz * (d / 2 - 0.07), h - 0.03, 0.02, 0.028, WALNUT)
    for sx in (-1.0, 1.0):
        kit.beam(p, (sx * (w / 2 - 0.07), 0.15, -d / 2 + 0.07), (sx * (w / 2 - 0.07), 0.15, d / 2 - 0.07), 0.025, 0.04, WALNUT)
    kit.beam(p, (-w / 2 + 0.07, 0.15, 0.0), (w / 2 - 0.07, 0.15, 0.0), 0.025, 0.04, WALNUT)
    # The nautilus: a tapering tube wound in a spiral, lying on its side.
    pts, radii = [], []
    for k in range(36):
        t = k / 35
        a = t * 2 * math.pi * 1.9
        rr = 0.012 + 0.07 * t ** 1.6
        pts.append((rr * math.cos(a), h + 0.01 + 0.006 * (1 - t) + 0.028 * t, rr * math.sin(a)))
        radii.append(0.004 + 0.03 * t ** 1.4)
    tube(kit, p, pts, 0.02, CERAMIC, sides=10, radii=radii, matrix=_tr(-0.45, 0.0, 0.08, 0.4))
    # Scallops: shallow ridged fans, lying open.
    for (x, z, yaw, s) in ((-0.1, -0.2, 0.3, 1.0), (0.02, -0.14, 1.8, 0.8), (-0.2, 0.18, -0.6, 0.9)):
        lathe(kit, p, [(0.0, h + 0.004), (0.03 * s, h + 0.006), (0.05 * s, h + 0.016), (0.058 * s, h + 0.012), (0.06 * s, h + 0.004)],
              CERAMIC, sides=14, matrix=_tr(x, 0.0, z, yaw), smooth=True)
    # A sea urchin's test: a flattened sphere with a bare top, in stoneware.
    lathe(kit, p, [(0.0, h), (0.035, h), (0.045, h + 0.012), (0.04, h + 0.03), (0.02, h + 0.04), (0.0, h + 0.042)],
          STONEWARE, sides=14, matrix=_tr(0.22, 0.0, -0.18))
    # A tortoise shell: a dome with a flat rim.
    lathe(kit, p, [(0.0, h), (0.12, h), (0.12, h + 0.01), (0.1, h + 0.03), (0.07, h + 0.055), (0.0, h + 0.065)],
          LEATHER, sides=16, matrix=_tr(0.45, 0.0, 0.14, 0.5))
    for k in range(5):
        a = 2 * math.pi * k / 5
        tube(kit, p, [(0.0, h + 0.004, 0.0), (0.06 * math.cos(a), h + 0.004, 0.06 * math.sin(a))], 0.009, TERRACOTTA,
             sides=6, radii=[0.011, 0.004], matrix=_tr(0.2, 0.0, 0.2))
    lathe(kit, p, [(0.0, h), (0.03, h), (0.035, h + 0.006), (0.0, h + 0.012)], PAPER, sides=12, matrix=_tr(0.05, 0.0, 0.2))
    kit.box(p, (-0.045, h, -0.016), (0.045, h + 0.008, 0.016), PAPER, bevel=0.003, segments=1, matrix=_tr(-0.3, 0.0, -0.1, 0.9))
    # Notes: a wax tablet and a few scrolls at the end.
    kit.box(p, (-0.1, h, -0.07), (0.1, h + 0.012, 0.07), WALNUT, bevel=0.002, segments=1, matrix=_tr(0.5, 0.0, -0.18, -0.3))
    kit.box(p, (-0.085, h + 0.011, -0.055), (0.085, h + 0.014, 0.055), SOOT, bevel=0.0, matrix=_tr(0.5, 0.0, -0.18, -0.3))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def scroll_nidi(kit: Kit):
    from indoor import scroll
    p = "Nidi"
    w, h, d = 1.6, 1.7, 0.4
    cell = 0.38
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, 0.04, d / 2), OAK, bevel=0.004, segments=1)
    kit.box(p, (-w / 2, 0.04, 0.17), (w / 2, h, d / 2), OAK, bevel=0.0)
    for k in range(5):
        x = -w / 2 + 0.02 + (w - 0.04) * k / 4
        kit.box(p, (x - 0.012, 0.04, -d / 2 + 0.02), (x + 0.012, h, 0.17), OAK, bevel=0.002, segments=1)
    for j in range(5):
        y = 0.04 + (h - 0.04) * j / 4
        kit.box(p, (-w / 2, y - 0.01, -d / 2 + 0.02), (w / 2, y + 0.01, 0.17), OAK, bevel=0.002, segments=1)
    rng = random.Random(11)
    for i in range(4):
        for j in range(4):
            x0 = -w / 2 + 0.02 + (w - 0.04) * i / 4 + 0.012
            y0 = 0.04 + (h - 0.04) * j / 4 + 0.01
            n = rng.choice((1, 2, 2, 3))
            for k in range(n):
                r = rng.uniform(0.028, 0.04)
                x = x0 + 0.06 + 0.12 * k + rng.uniform(-0.01, 0.01)
                z = 0.17 - 0.03 - rng.uniform(0.0, 0.06) - 0.1
                place = Matrix.Translation(v3(x, y0 + r, z)) @ Matrix.Rotation(math.pi / 2, 4, "Y")
                scroll(kit, p, 0.24, r, place, knobs=False)
                lathe(kit, p, [(0.0, 0.0), (r * 0.5, 0.0), (r * 0.5, 0.01), (0.0, 0.012)], WALNUT, sides=8,
                      matrix=Matrix.Translation(v3(x, y0 + r, z - 0.12)) @ Matrix.Rotation(-math.pi / 2, 4, "X"))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


# ---- Nietzsche's desk ----------------------------------------------------------------------------------------------

def writing_table(kit: Kit):
    p = "WritingTable"
    w, d, h = 1.3, 0.7, 0.76
    kit.box(p, (-w / 2, h - 0.03, -d / 2), (w / 2, h, d / 2), PINE, bevel=0.004, segments=1)
    kit.box(p, (-w / 2 + 0.04, h - 0.14, -d / 2 + 0.04), (w / 2 - 0.04, h - 0.03, d / 2 - 0.04), PINE, bevel=0.0)
    kit.box(p, (-0.25, h - 0.125, -d / 2 + 0.03), (0.25, h - 0.045, -d / 2 + 0.045), PINE, bevel=0.003, segments=1)
    knob(kit, p, 0.0, h - 0.085, -d / 2 + 0.03, 0.01)
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            tapered_leg(kit, p, sx * (w / 2 - 0.06), sz * (d / 2 - 0.06), h - 0.14, 0.02, 0.03, PINE)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def cafe_chair(kit: Kit):
    """Thonet's No. 14: six pieces of steam-bent beech; here walnut-toned, the seat caned."""
    p = "CafeChair"
    seat = 0.46
    r = 0.2
    torus(kit, p, (0.0, seat - 0.012, 0.0), r, 0.014, WALNUT, sides=7, segments=24)
    lathe(kit, p, [(0.0, seat - 0.008), (r - 0.012, seat - 0.008), (r - 0.012, seat - 0.004), (0.0, seat - 0.004)], KRAFT, sides=24,
          smooth=False)
    for sx in (-1.0, 1.0):
        # Front legs: straight, a little splayed. Back legs: the one bent piece that rises on into the back hoop.
        tube(kit, p, [(sx * 0.15, seat - 0.015, -0.14), (sx * 0.17, 0.0, -0.18)], 0.013, WALNUT, sides=7)
        back = [(sx * 0.17, 0.0, 0.2), (sx * 0.15, seat - 0.015, 0.16), (sx * 0.14, seat + 0.2, 0.2),
                (sx * 0.11, seat + 0.38, 0.19), (sx * 0.04, seat + 0.47, 0.17), (0.0, seat + 0.48, 0.165)]
        tube(kit, p, back, 0.013, WALNUT, sides=7)
        inner = [(sx * 0.12, seat + 0.02, 0.15), (sx * 0.11, seat + 0.18, 0.17), (sx * 0.06, seat + 0.3, 0.155), (0.0, seat + 0.33, 0.15)]
        tube(kit, p, inner, 0.011, WALNUT, sides=7)
    torus(kit, p, (0.0, 0.22, 0.0), r - 0.02, 0.008, WALNUT, sides=6, segments=20)
    kit.collide((-0.22, 0.0, -0.22), (0.22, seat + 0.5, 0.22))


def writing_ball(kit: Kit):
    """The Malling-Hansen writing ball as Nietzsche's of 1882: 52 keys on pistons radiating from a brass hemisphere,
    over a curved carriage that carries the paper, on a wooden base."""
    p = "WritingBall"
    kit.box(p, (-0.16, 0.0, -0.13), (0.16, 0.03, 0.13), WALNUT, bevel=0.004, segments=1)
    centre = v3(0.0, 0.12, 0.0)
    lathe(kit, p, [(0.0, 0.03), (0.05, 0.03), (0.05, 0.06), (0.035, 0.07), (0.035, 0.1), (0.0, 0.1)], BRASS, sides=16)
    # The carriage: a curved brass cradle for the paper, before the ball.
    arc = [(0.14 * math.cos(a), 0.14 * math.sin(a)) for a in [math.radians(200 + 140 * k / 10) for k in range(11)]]
    outer = [(x, y) for x, y in arc] + [(x * 0.93, y * 0.93) for x, y in reversed(arc)]
    kit.prism(p, [(x, y + 0.12) for x, y in outer], "z", -0.1, 0.1, BRASS, bevel=0.0)
    kit.box(p, (-0.105, 0.0, -0.095), (0.105, 0.002, 0.095), PAPER, bevel=0.0,
            matrix=Matrix.Translation(centre + v3(0.0, -0.118, 0.0)))
    # The hemisphere of keys: pistons on a brass bowl, each a short pin with a round cap.
    lathe(kit, p, [(0.0, 0.0), (0.1, 0.0), (0.1, 0.004), (0.095, 0.03), (0.08, 0.06), (0.05, 0.09), (0.0, 0.1)], BRASS, sides=20,
          matrix=Matrix.Translation(centre))
    count = 0
    for ring, (elev, n) in enumerate(((0.28, 20), (0.6, 18), (0.95, 10), (1.3, 4))):
        for k in range(n):
            a = 2 * math.pi * k / n + ring * 0.3
            d = Vector((math.cos(elev) * math.cos(a), math.sin(elev), math.cos(elev) * math.sin(a)))
            base = centre + d * 0.1
            kit.post(p, base, base + d * 0.035, 0.0025, STEEL, sides=5, caps=False)
            lathe(kit, p, [(0.0, 0.0), (0.007, 0.0), (0.007, 0.004), (0.0, 0.006)], BRASS, sides=8,
                  matrix=Matrix.Translation(base + d * 0.035) @ Vector((0, 1, 0)).rotation_difference(d).to_matrix().to_4x4())
            count += 1
    kit.collide((-0.16, 0.0, -0.13), (0.16, 0.26, 0.13))


def notebooks(kit: Kit):
    p = "Notebooks"
    rng = random.Random(5)
    y = 0.0
    for k, material in enumerate((WOOL_DARK, LEATHER, WOOL_DARK)):
        yaw = rng.uniform(-0.2, 0.2)
        kit.box(p, (-0.085, 0.0, -0.11), (0.085, 0.022, 0.11), material, bevel=0.003, segments=1, matrix=_tr(0.0, y, 0.0, yaw))
        kit.box(p, (-0.08, 0.003, -0.1), (0.08, 0.019, 0.112), PAPER, bevel=0.0, matrix=_tr(0.0, y, 0.0, yaw))
        y += 0.024
    kit.post(p, (-0.07, y + 0.004, -0.09), (0.09, y + 0.004, 0.06), 0.004, SOOT, sides=6)


def kerosene_lamp(kit: Kit):
    p = "KeroseneLamp"
    lathe(kit, p, [(0.0, 0.0), (0.07, 0.0), (0.072, 0.012), (0.035, 0.03), (0.025, 0.06), (0.035, 0.09), (0.0, 0.09)], BRASS, sides=16)
    lathe(kit, p, [(0.0, 0.09), (0.045, 0.1), (0.062, 0.14), (0.055, 0.19), (0.03, 0.21), (0.0, 0.21)], GLASS, sides=16)
    lathe(kit, p, [(0.0, 0.21), (0.03, 0.21), (0.035, 0.225), (0.025, 0.245), (0.04, 0.26), (0.04, 0.27), (0.0, 0.27)], BRASS, sides=14)
    lathe(kit, p, [(0.03, 0.27), (0.034, 0.3), (0.03, 0.36), (0.02, 0.42), (0.018, 0.46)], GLASS, sides=14)
    handle_arc(kit, p, (0.04, 0.26, 0.0), (0.06, 0.06, 0.0), 0.03, 0.005, BRASS, up=(1.0, 0.0, 0.0))
    flame_light(kit, p, 0.0, 0.265, 0.0, 0.7)


def walking_stick(kit: Kit):
    p = "WalkingStick"
    lean = Matrix.Rotation(-0.2, 4, "Z")
    shaft = [(0.0, 0.0, 0.0), (0.0, 0.84, 0.0), (0.02, 0.9, 0.0), (0.05, 0.92, 0.0), (0.08, 0.9, 0.0), (0.095, 0.86, 0.0)]
    tube(kit, p, shaft, 0.011, WALNUT, sides=7, radii=[0.01, 0.012, 0.012, 0.012, 0.012, 0.011], matrix=lean)
    lathe(kit, p, [(0.0, 0.0), (0.012, 0.0), (0.012, 0.03), (0.0, 0.03)], BRASS, sides=8, matrix=lean)


# ---- Grant's headquarters ------------------------------------------------------------------------------------------

def campaign_desk(kit: Kit):
    p = "CampaignDesk"
    w, d = 1.2, 0.65
    top, box_h = 0.75, 0.3
    # Crossed legs each end, a stretcher between.
    for sx in (-1.0, 1.0):
        x = sx * (w / 2 - 0.1)
        kit.beam(p, (x, 0.02, -d / 2 + 0.03), (x, top - box_h, d / 2 - 0.03), 0.035, 0.05, WALNUT, bevel=0.003)
        kit.beam(p, (x, 0.02, d / 2 - 0.03), (x, top - box_h, -d / 2 + 0.03), 0.035, 0.05, WALNUT, bevel=0.003)
    kit.beam(p, (-w / 2 + 0.1, 0.24, 0.0), (w / 2 - 0.1, 0.24, 0.0), 0.03, 0.04, WALNUT, bevel=0.003)
    # The box: a campaign chest's body with brass corners and a leather writing top, pigeonholes at its back.
    kit.box(p, (-w / 2, top - box_h, -d / 2), (w / 2, top, d / 2), WALNUT, bevel=0.004, segments=1)
    kit.box(p, (-w / 2 + 0.04, top, -d / 2 + 0.04), (w / 2 - 0.04, top + 0.006, d / 2 - 0.26), LEATHER, bevel=0.002, segments=1)
    for sx in (-1.0, 1.0):
        for sy in (top - box_h, top - 0.035):
            for sz in (-1.0, 1.0):
                kit.box(p, (sx * w / 2 - 0.02, sy, sz * d / 2 - 0.02), (sx * w / 2 + 0.02, sy + 0.035, sz * d / 2 + 0.02), BRASS,
                        bevel=0.002, segments=1)
    kit.box(p, (-w / 2 + 0.03, top, d / 2 - 0.24), (w / 2 - 0.03, top + 0.2, d / 2 - 0.02), WALNUT, bevel=0.003, segments=1)
    for k in range(1, 5):
        x = -w / 2 + 0.03 + (w - 0.06) * k / 5
        kit.box(p, (x - 0.006, top, d / 2 - 0.23), (x + 0.006, top + 0.2, d / 2 - 0.03), WALNUT, bevel=0.0)
    for k in range(5):
        x = -w / 2 + 0.03 + (w - 0.06) * (k + 0.5) / 5
        paper_sheet(kit, p, x, top + 0.09, d / 2 - 0.13, 0.17, 0.004, 0.0)
        kit.box(p, (-0.085, 0.0, -0.002), (0.085, 0.12, 0.002), PAPER, bevel=0.0, matrix=_tr(x, top + 0.01, d / 2 - 0.12 + 0.02 * (k % 2)))
    paper_sheet(kit, p, -0.2, top + 0.007, -0.05, 0.21, 0.3, 0.15)
    kit.post(p, (-0.05, top + 0.012, -0.12), (0.12, top + 0.012, -0.02), 0.004, SOOT, sides=6)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, top + 0.2, d / 2))


def camp_chair(kit: Kit):
    p = "CampChair"
    seat = 0.42
    for sx in (-1.0, 1.0):
        x = sx * 0.22
        kit.beam(p, (x, 0.02, -0.26), (x, seat + 0.42, 0.22), 0.03, 0.035, WALNUT, bevel=0.003)
        kit.beam(p, (x, 0.02, 0.26), (x, seat + 0.02, -0.2), 0.03, 0.035, WALNUT, bevel=0.003)
    for z in (-0.22, 0.2):
        kit.beam(p, (-0.24, seat - 0.02, z), (0.24, seat - 0.02, z), 0.025, 0.03, WALNUT, bevel=0.002)
    kit.beam(p, (-0.24, 0.05, -0.24), (0.24, 0.05, -0.24), 0.025, 0.03, WALNUT, bevel=0.002)
    kit.beam(p, (-0.24, 0.05, 0.24), (0.24, 0.05, 0.24), 0.025, 0.03, WALNUT, bevel=0.002)
    pillow(kit, p, (-0.23, seat - 0.01, -0.23), (0.23, seat + 0.012, 0.21), CANVAS, 0.01, (0.0, -0.02, 0.0), cuts=3)
    kit.beam(p, (-0.22, seat + 0.36, 0.2), (0.22, seat + 0.36, 0.2), 0.004, 0.14, CANVAS, up=(0.0, 1.0, 0.0), bevel=0.0)
    kit.collide((-0.26, 0.0, -0.3), (0.26, seat + 0.45, 0.3))


def camp_stool(kit: Kit):
    p = "CampStool"
    seat = 0.45
    for k in range(3):
        a = 2 * math.pi * k / 3 + math.pi / 2
        foot = (math.cos(a) * 0.2, 0.0, math.sin(a) * 0.2)
        top = (math.cos(a + math.pi) * 0.09, seat - 0.02, math.sin(a + math.pi) * 0.09)
        kit.post(p, foot, top, 0.012, WALNUT, sides=7)
    pts = [(math.cos(2 * math.pi * k / 3 + math.pi / 2 + math.pi) * 0.16, math.sin(2 * math.pi * k / 3 + math.pi / 2 + math.pi) * 0.16)
           for k in range(3)]
    kit.prism(p, pts, "y", seat - 0.02, seat, LEATHER, bevel=0.004)
    kit.collide((-0.22, 0.0, -0.22), (0.22, seat, 0.22))


def field_chest(kit: Kit):
    p = "FieldChest"
    w, h, d = 0.9, 0.5, 0.5
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, h - 0.06, d / 2), DARK_WOOD, bevel=0.005, segments=1)
    kit.box(p, (-w / 2 - 0.01, h - 0.06, -d / 2 - 0.01), (w / 2 + 0.01, h, d / 2 + 0.01), DARK_WOOD, bevel=0.006, segments=1)
    for x in (-w / 2 + 0.12, w / 2 - 0.12):
        kit.box(p, (x - 0.02, -0.001, -d / 2 - 0.012), (x + 0.02, h + 0.004, d / 2 + 0.012), IRON, bevel=0.0)
    kit.box(p, (-0.04, h - 0.1, -d / 2 - 0.012), (0.04, h + 0.004, -d / 2 - 0.004), IRON, bevel=0.002, segments=1)
    torus(kit, p, (0.0, h - 0.12, -d / 2 - 0.012), 0.02, 0.004, IRON, sides=5, segments=12, axis="z")
    for sx in (-1.0, 1.0):
        handle_arc(kit, p, (sx * (w / 2 + 0.012), h - 0.3, -0.07), (sx * (w / 2 + 0.012), h - 0.3, 0.07), 0.03, 0.006, IRON,
                   up=(sx, 0.0, 0.0))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def map_board(kit: Kit):
    """The James below Richmond and the roads to Petersburg, as a field map: a kraft sheet on a board on an easel,
    a river in dark ink, roads lighter, pins red and blue along the lines."""
    p = "MapBoard"
    w, h = 1.1, 0.8
    lean = Matrix.Rotation(-0.2, 4, "X")
    board = Matrix.Translation(v3(0.0, 0.85, 0.0)) @ lean
    kit.box(p, (-w / 2, 0.0, -0.02), (w / 2, h, 0.0), DARK_WOOD, bevel=0.004, segments=1, matrix=board)
    kit.box(p, (-w / 2 + 0.05, 0.05, -0.022), (w / 2 - 0.05, h - 0.05, -0.02), KRAFT, bevel=0.0, matrix=board)
    river = [(-0.5, 0.6), (-0.35, 0.5), (-0.2, 0.52), (-0.05, 0.42), (0.08, 0.3), (0.25, 0.28), (0.4, 0.18), (0.5, 0.12)]
    tube(kit, p, [(x, y, -0.024) for x, y in river], 0.006, BLUE, sides=5, matrix=board)
    for road in (((-0.45, 0.15), (-0.2, 0.22), (0.05, 0.2), (0.3, 0.08)), ((-0.1, 0.1), (-0.05, 0.42)), ((0.25, 0.28), (0.35, 0.55))):
        tube(kit, p, [(x, y, -0.023) for x, y in road], 0.003, SOOT, sides=4, matrix=board)
    for x, y, material in ((-0.3, 0.5, RED), (-0.05, 0.43, RED), (0.1, 0.2, BLUE), (0.3, 0.1, BLUE), (0.25, 0.3, RED), (-0.2, 0.2, BLUE)):
        lathe(kit, p, [(0.0, 0.0), (0.004, 0.0), (0.004, 0.02), (0.012, 0.028), (0.012, 0.036), (0.0, 0.04)], material, sides=8,
              matrix=board @ Matrix.Translation(v3(x, y, -0.024)) @ Matrix.Rotation(-math.pi / 2, 4, "X"))
    # The easel: two legs leaning back, a third behind, a ledge the board rests on.
    for sx in (-1.0, 1.0):
        kit.post(p, (sx * 0.3, 0.0, 0.12), (sx * 0.1, 1.75, -0.12), 0.018, DARK_WOOD, sides=7)
    kit.post(p, (0.0, 0.0, 0.5), (0.0, 1.72, -0.1), 0.018, DARK_WOOD, sides=7)
    kit.beam(p, (-0.3, 0.84, -0.03), (0.3, 0.84, -0.03), 0.06, 0.03, DARK_WOOD)
    kit.collide((-0.32, 0.0, -0.2), (0.32, 1.75, 0.5))


def tin_lantern(kit: Kit):
    p = "TinLantern"
    lathe(kit, p, [(0.0, 0.0), (0.06, 0.0), (0.06, 0.012), (0.055, 0.012)], TIN, sides=14)
    lathe(kit, p, [(0.055, 0.012), (0.055, 0.2), (0.06, 0.2), (0.06, 0.21), (0.02, 0.27), (0.02, 0.29), (0.0, 0.29)], TIN, sides=14)
    lathe(kit, p, [(0.0, 0.012), (0.04, 0.012), (0.04, 0.19), (0.0, 0.19)], LANTERN, sides=10)
    torus(kit, p, (0.0, 0.3, 0.0), 0.025, 0.004, TIN, sides=5, segments=12, axis="z")
    kit.marker("Marker_Light", (0.0, 0.12, 0.0))


def dispatch_case(kit: Kit):
    p = "DispatchCase"
    cushion(kit, p, (-0.17, 0.0, -0.12), (0.17, 0.07, 0.12), LEATHER, 0.012)
    kit.box(p, (-0.16, 0.06, -0.13), (0.16, 0.078, 0.12), LEATHER, bevel=0.006, segments=1)
    kit.box(p, (-0.03, 0.03, -0.135), (0.03, 0.06, -0.125), BRASS, bevel=0.002, segments=1)


def cigar_box(kit: Kit):
    p = "CigarBox"
    w, h, d = 0.24, 0.06, 0.15
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, h, d / 2), PINE, bevel=0.003, segments=1)
    kit.box(p, (-w / 2 + 0.008, 0.008, -d / 2 + 0.008), (w / 2 - 0.008, h + 0.001, d / 2 - 0.008), SOOT, bevel=0.0)
    lid = Matrix.Translation(v3(0.0, h, d / 2)) @ Matrix.Rotation(1.9, 4, "X")
    kit.box(p, (-w / 2, 0.0, -d), (w / 2, 0.008, 0.0), PINE, bevel=0.002, segments=1, matrix=lid)
    for k in range(7):
        kit.post(p, (-w / 2 + 0.025 + 0.028 * k, 0.03, -d / 2 + 0.012), (-w / 2 + 0.025 + 0.028 * k, 0.03, d / 2 - 0.012), 0.009,
                 "nordic_oiled", sides=7)


def camp_screen(kit: Kit):
    p = "CampScreen"
    leaf_w, h = 1.0, 2.2
    for k, (cx, yaw) in enumerate(((-1.0, 0.35), (0.0, 0.0), (1.0, -0.35))):
        place = _tr(cx, 0.0, 0.0, yaw)
        for sx in (-1.0, 1.0):
            kit.box(p, (sx * leaf_w / 2 - 0.02, 0.0, -0.02), (sx * leaf_w / 2 + 0.02, h, 0.02), WALNUT, bevel=0.003, segments=1, matrix=place)
        for y in (0.08, h - 0.04):
            kit.box(p, (-leaf_w / 2, y - 0.02, -0.018), (leaf_w / 2, y + 0.02, 0.018), WALNUT, bevel=0.002, segments=1, matrix=place)
        kit.box(p, (-leaf_w / 2 + 0.02, 0.1, -0.004), (leaf_w / 2 - 0.02, h - 0.06, 0.004), CANVAS, bevel=0.0, matrix=place)
    kit.collide((-1.55, 0.0, -0.25), (1.55, h, 0.25))


def telegraph_key(kit: Kit):
    p = "TelegraphKey"
    kit.box(p, (-0.08, 0.0, -0.05), (0.08, 0.018, 0.05), WALNUT, bevel=0.003, segments=1)
    for x in (-0.02, 0.02):
        kit.box(p, (x - 0.005, 0.018, -0.005), (x + 0.005, 0.045, 0.005), BRASS, bevel=0.001, segments=1)
    kit.beam(p, (-0.06, 0.04, 0.0), (0.07, 0.038, 0.0), 0.012, 0.004, BRASS)
    lathe(kit, p, [(0.0, 0.0), (0.012, 0.0), (0.012, 0.01), (0.009, 0.016), (0.0, 0.018)], SOOT, sides=10,
          matrix=Matrix.Translation(v3(0.06, 0.04, 0.0)))
    kit.post(p, (-0.055, 0.018, 0.0), (-0.055, 0.034, 0.0), 0.004, BRASS, sides=6)


def coffee_pot(kit: Kit):
    p = "CoffeePot"
    lathe(kit, p, [(0.0, 0.0), (0.08, 0.0), (0.08, 0.02), (0.06, 0.2), (0.06, 0.22), (0.035, 0.235), (0.035, 0.25), (0.0, 0.26)], TIN, sides=14)
    tube(kit, p, [(0.05, 0.08, 0.0), (0.1, 0.17, 0.0), (0.12, 0.25, 0.0)], 0.012, TIN, sides=7, radii=[0.016, 0.011, 0.008])
    handle_arc(kit, p, (-0.058, 0.2, 0.0), (-0.07, 0.07, 0.0), 0.04, 0.006, SOOT, up=(-1.0, 0.0, 0.0))
    lathe(kit, p, [(0.0, 0.0), (0.04, 0.0), (0.042, 0.075), (0.0, 0.075)], TIN, sides=12, matrix=Matrix.Translation(v3(0.17, 0.0, 0.05)))
    handle_arc(kit, p, (0.21, 0.06, 0.05), (0.21, 0.02, 0.05), 0.02, 0.004, TIN, up=(1.0, 0.0, 0.0))


# ---- Rockefeller's office -------------------------------------------------------------------------------------------

def rolltop_desk(kit: Kit):
    p = "RolltopDesk"
    w, d, top = 1.4, 0.8, 0.78
    for sx in (-1.0, 1.0):
        x0, x1 = sorted((sx * (w / 2), sx * (w / 2 - 0.42)))
        kit.box(p, (x0, 0.0, -d / 2 + 0.05), (x1, top - 0.03, d / 2), OAK, bevel=0.004, segments=1)
        for k in range(3):
            y = 0.08 + k * 0.22
            kit.box(p, (x0 + 0.03, y, -d / 2 + 0.045), (x1 - 0.03, y + 0.17, -d / 2 + 0.05), OAK, bevel=0.003, segments=1)
            for kx in (x0 + 0.12, x1 - 0.12):
                knob(kit, p, kx, y + 0.085, -d / 2 + 0.045, 0.009)
    kit.box(p, (-w / 2 - 0.02, top - 0.03, -d / 2), (w / 2 + 0.02, top, d / 2), OAK, bevel=0.004, segments=1)
    kit.box(p, (-w / 2 + 0.42, 0.06, -d / 2 + 0.3), (w / 2 - 0.42, top - 0.03, d / 2 - 0.02), OAK, bevel=0.0)
    # The hood: side cheeks, a top, and the tambour rolled up inside the back (its slats showing at the top).
    for sx in (-1.0, 1.0):
        x0, x1 = sorted((sx * (w / 2 + 0.02), sx * (w / 2 - 0.0)))
        pts = [(d / 2 + 0.02, top), (d / 2 + 0.02, top + 0.56), (-d / 2 + 0.3, top + 0.56), (-d / 2 + 0.3, top + 0.48),
               (-d / 2 + 0.2, top + 0.32), (-d / 2 + 0.26, top + 0.1), (-d / 2 + 0.28, top)]
        kit.prism(p, [(z, y) for z, y in pts], "x", x0, x1, OAK, bevel=0.003)
    kit.box(p, (-w / 2 - 0.02, top + 0.52, -d / 2 + 0.3), (w / 2 + 0.02, top + 0.56, d / 2 + 0.02), OAK, bevel=0.004, segments=1)
    kit.box(p, (-w / 2, top, d / 2 - 0.03), (w / 2, top + 0.52, d / 2 + 0.02), OAK, bevel=0.0)
    for k in range(9):
        y = top + 0.5 - k * 0.022
        z = -d / 2 + 0.3 - 0.02 - 0.1 * (1 - math.cos(k * 0.17))
        kit.box(p, (-w / 2 + 0.01, y - 0.01, z - 0.008), (w / 2 - 0.01, y + 0.01, z + 0.008), OAK, bevel=0.002, segments=1)
    # The pigeonholes along the back inside the hood, papers in some, small drawers under.
    kit.box(p, (-w / 2 + 0.02, top, d / 2 - 0.22), (w / 2 - 0.02, top + 0.26, d / 2 - 0.03), OAK, bevel=0.0)
    for k in range(1, 7):
        x = -w / 2 + 0.02 + (w - 0.04) * k / 7
        kit.box(p, (x - 0.005, top, d / 2 - 0.23), (x + 0.005, top + 0.26, d / 2 - 0.03), OAK, bevel=0.0)
    kit.box(p, (-w / 2 + 0.02, top + 0.13, d / 2 - 0.23), (w / 2 - 0.02, top + 0.14, d / 2 - 0.03), OAK, bevel=0.0)
    rng = random.Random(17)
    for k in range(7):
        x = -w / 2 + 0.02 + (w - 0.04) * (k + 0.5) / 7
        for row in (0, 1):
            if rng.random() < 0.7:
                kit.box(p, (-0.075, 0.0, -0.002), (0.075, 0.1 + 0.02 * rng.random(), 0.002), PAPER, bevel=0.0,
                        matrix=_tr(x, top + 0.01 + row * 0.13, d / 2 - 0.17 + rng.uniform(-0.03, 0.03), rng.uniform(-0.15, 0.15)))
    kit.collide((-w / 2 - 0.02, 0.0, -d / 2), (w / 2 + 0.02, top + 0.56, d / 2 + 0.02))


def swivel_chair(kit: Kit):
    p = "SwivelChair"
    seat = 0.47
    for k in range(4):
        a = 2 * math.pi * k / 4 + math.pi / 4
        tube(kit, p, [(0.0, 0.15, 0.0), (math.cos(a) * 0.2, 0.06, math.sin(a) * 0.2), (math.cos(a) * 0.26, 0.0, math.sin(a) * 0.26)],
             0.012, IRON, sides=6, radii=[0.016, 0.012, 0.01])
    lathe(kit, p, [(0.0, 0.0), (0.03, 0.0), (0.03, 0.12), (0.045, 0.14), (0.045, 0.16), (0.02, 0.18), (0.02, seat - 0.05), (0.0, seat - 0.05)],
          IRON, sides=12)
    lathe(kit, p, [(0.0, seat - 0.05), (0.23, seat - 0.05), (0.245, seat - 0.03), (0.24, seat), (0.0, seat)], OAK, sides=24)
    # The spindle back: an arc of spindles under a bent top rail, arms sweeping forward to posts on the seat.
    for k in range(9):
        a = math.radians(-70 + 140 * k / 8)
        x, z = 0.2 * math.sin(a), 0.2 * math.cos(a)
        kit.post(p, (x, seat, z), (x * 1.08, seat + 0.36 if abs(a) < 0.9 else seat + 0.22, z * 1.08), 0.008, OAK, sides=6)
    rail = [(0.24 * math.sin(math.radians(-80 + 160 * k / 12)), seat + 0.22 + 0.14 * math.cos(math.radians(-80 + 160 * k / 12)) ** 2,
             0.24 * math.cos(math.radians(-80 + 160 * k / 12))) for k in range(13)]
    tube(kit, p, rail, 0.016, OAK, sides=7)
    for sx in (-1.0, 1.0):
        kit.post(p, (sx * 0.22, seat, -0.08), (sx * 0.23, seat + 0.2, -0.1), 0.01, OAK, sides=6)
    kit.collide((-0.27, 0.0, -0.27), (0.27, seat + 0.4, 0.27))


def ledger(kit: Kit):
    p = "Ledger"
    kit.box(p, (-0.22, 0.0, -0.15), (0.22, 0.012, 0.15), LEATHER, bevel=0.003, segments=1)
    for sx in (-1.0, 1.0):
        x0, x1 = sorted((sx * 0.004, sx * 0.205))
        leaf = Matrix.Translation(v3(0.0, 0.012, 0.0)) @ Matrix.Rotation(sx * -0.06, 4, "Z")
        kit.box(p, (x0, 0.0, -0.14), (x1, 0.035, 0.14), PAPER, bevel=0.002, segments=1, matrix=leaf)
        for k in range(9):
            z = -0.11 + 0.025 * k
            kit.box(p, (x0 + 0.02, 0.0355, z - 0.0008), (x1 - 0.02, 0.0356, z + 0.0008), SOOT, bevel=0.0, matrix=leaf)
    kit.box(p, (-0.19, 0.0355, -0.14), (-0.185, 0.0356, 0.14), RED, bevel=0.0)
    kit.post(p, (0.05, 0.045, 0.1), (0.19, 0.045, 0.02), 0.004, SOOT, sides=6)


def stock_ticker(kit: Kit):
    p = "StockTicker"
    h = 0.78
    lathe(kit, p, [(0.0, 0.0), (0.2, 0.0), (0.2, 0.02), (0.05, 0.05), (0.035, 0.08), (0.035, h - 0.08), (0.06, h - 0.03), (0.06, h), (0.0, h)], IRON, sides=16)
    lathe(kit, p, [(0.0, h), (0.17, h), (0.18, h + 0.015), (0.17, h + 0.03), (0.0, h + 0.03)], WALNUT, sides=24)
    lathe(kit, p, [(0.0, h + 0.03), (0.09, h + 0.03), (0.09, h + 0.1), (0.06, h + 0.12), (0.06, h + 0.2), (0.0, h + 0.2)], BRASS, sides=16)
    lathe(kit, p, [(0.0, h + 0.2), (0.05, h + 0.2), (0.05, h + 0.21), (0.0, h + 0.21)], BRASS, sides=12)
    torus(kit, p, (0.0, h + 0.15, 0.0), 0.06, 0.004, BRASS, sides=5, segments=16, axis="x")
    lathe(kit, p, [(0.165, h + 0.03), (0.165, h + 0.2), (0.14, h + 0.3), (0.08, h + 0.37), (0.0, h + 0.39)], GLASS, sides=20)
    # The tape, out through the dome's slot and down into a basket.
    pts = [(0.1, h + 0.14, 0.0), (0.2, h + 0.1, 0.02), (0.26, h - 0.1, 0.05), (0.24, h - 0.5, 0.08), (0.28, h - 0.7, 0.05)]
    tube(kit, p, pts, 0.012, PAPER, sides=4, radii=[0.012] * 5)
    lathe(kit, p, [(0.0, 0.0), (0.12, 0.0), (0.14, 0.25), (0.13, 0.25), (0.11, 0.01), (0.0, 0.01)], ROPE, sides=14,
          matrix=Matrix.Translation(v3(0.3, 0.0, 0.06)))
    kit.collide((-0.2, 0.0, -0.2), (0.45, h + 0.4, 0.22))


def iron_safe(kit: Kit):
    p = "IronSafe"
    w, h, d = 0.7, 1.05, 0.6
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, h, d / 2), IRON, bevel=0.012, segments=2)
    kit.box(p, (-w / 2 + 0.04, 0.06, -d / 2 - 0.012), (w / 2 - 0.04, h - 0.06, -d / 2), IRON, bevel=0.006, segments=1)
    for y in (0.1, h - 0.1):
        kit.box(p, (-w / 2 + 0.07, y - 0.003, -d / 2 - 0.013), (w / 2 - 0.07, y + 0.003, -d / 2 - 0.012), BRASS, bevel=0.0)
    for x in (-w / 2 + 0.07, w / 2 - 0.07):
        kit.box(p, (x - 0.003, 0.1, -d / 2 - 0.013), (x + 0.003, h - 0.1, -d / 2 - 0.012), BRASS, bevel=0.0)
    knob(kit, p, 0.1, h * 0.55, -d / 2 - 0.012, 0.04)
    lathe(kit, p, [(0.0, 0.0), (0.045, 0.0), (0.045, 0.006), (0.0, 0.006)], BRASS, sides=20,
          matrix=Matrix.Translation(v3(0.1, h * 0.55, -d / 2 - 0.014)) @ Matrix.Rotation(-math.pi / 2, 4, "X"))
    tube(kit, p, [(-0.1, h * 0.55, -d / 2 - 0.03), (-0.1, h * 0.55 + 0.1, -d / 2 - 0.03), (-0.1, h * 0.55 + 0.1, -d / 2 - 0.012)], 0.008,
         BRASS, sides=7)
    kit.box(p, (-0.18, h - 0.22, -d / 2 - 0.013), (0.18, h - 0.16, -d / 2 - 0.012), BRASS, bevel=0.0)
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            lathe(kit, p, [(0.0, -0.03), (0.04, -0.03), (0.04, 0.0), (0.0, 0.0)], IRON, sides=10,
                  matrix=Matrix.Translation(v3(sx * (w / 2 - 0.08), 0.0, sz * (d / 2 - 0.08))))
    kit.collide((-w / 2, 0.0, -d / 2 - 0.02), (w / 2, h, d / 2))


def barrister_bookcase(kit: Kit):
    p = "Barrister"
    w, d = 1.0, 0.36
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, 0.12, d / 2), OAK, bevel=0.004, segments=1)
    rng = random.Random(23)
    y = 0.12
    for k in range(3):
        sec = 0.4
        kit.box(p, (-w / 2, y, -d / 2 + 0.03), (w / 2, y + sec, d / 2), OAK, bevel=0.003, segments=1, skip=())
        kit.box(p, (-w / 2 + 0.02, y + 0.02, -d / 2 + 0.035), (w / 2 - 0.02, y + sec - 0.02, d / 2 - 0.02), SOOT, bevel=0.0)
        books_row(kit, p, rng, Matrix.Translation(v3(-w / 2 + 0.03, y + 0.02, -d / 2 + 0.06)), w - 0.06, sec - 0.06, 0.24, fill=0.92)
        # The glass front, hinged at the top, closed.
        kit.box(p, (-w / 2 + 0.02, y + 0.02, -d / 2 - 0.01), (w / 2 - 0.02, y + sec - 0.02, -d / 2 + 0.0), GLASS, bevel=0.0)
        for x0, x1 in ((-w / 2, -w / 2 + 0.03), (w / 2 - 0.03, w / 2)):
            kit.box(p, (x0, y, -d / 2 - 0.012), (x1, y + sec, -d / 2 + 0.03), OAK, bevel=0.002, segments=1)
        kit.box(p, (-w / 2, y + sec - 0.03, -d / 2 - 0.012), (w / 2, y + sec, -d / 2 + 0.03), OAK, bevel=0.002, segments=1)
        knob(kit, p, 0.0, y + sec - 0.06, -d / 2 - 0.012, 0.008)
        y += sec
    kit.box(p, (-w / 2 - 0.01, y, -d / 2 - 0.01), (w / 2 + 0.01, y + 0.04, d / 2 + 0.01), OAK, bevel=0.004, segments=1)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, y + 0.04, d / 2))


def sample_barrel(kit: Kit):
    p = "SampleBarrel"
    lathe(kit, p, [(0.0, 0.0), (0.11, 0.0), (0.125, 0.1), (0.13, 0.2), (0.125, 0.3), (0.11, 0.4), (0.0, 0.4)], OAK, sides=18, crease=70.0)
    for y in (0.06, 0.34):
        torus(kit, p, (0.0, y, 0.0), 0.121 if y < 0.2 else 0.118, 0.006, IRON, sides=5, segments=18)
    lathe(kit, p, [(0.0, 0.4), (0.03, 0.4), (0.03, 0.415), (0.0, 0.415)], OAK, sides=8)


def kerosene_can(kit: Kit):
    p = "KeroseneCan"
    kit.box(p, (-0.1, 0.0, -0.07), (0.1, 0.26, 0.07), TIN, bevel=0.006, segments=1)
    lathe(kit, p, [(0.0, 0.26), (0.035, 0.26), (0.03, 0.29), (0.02, 0.3), (0.0, 0.3)], TIN, sides=10,
          matrix=Matrix.Translation(v3(-0.05, 0.0, 0.0)))
    tube(kit, p, [(0.06, 0.25, 0.0), (0.1, 0.3, 0.0), (0.12, 0.36, 0.0)], 0.008, TIN, sides=6, radii=[0.012, 0.008, 0.006])
    handle_arc(kit, p, (-0.02, 0.26, -0.04), (0.04, 0.26, -0.04), 0.04, 0.004, STEEL)


# ---- the lenses' studies ---------------------------------------------------------------------------------------------

def _chess_piece(kit: Kit, p, kind: str, material: str, place: Matrix):
    base = [(0.0, 0.0), (0.018, 0.0), (0.02, 0.006), (0.014, 0.012)]
    if kind == "pawn":
        profile = base + [(0.008, 0.02), (0.012, 0.03), (0.007, 0.036), (0.011, 0.045), (0.0, 0.052)]
    elif kind == "rook":
        profile = base + [(0.009, 0.02), (0.009, 0.04), (0.015, 0.045), (0.015, 0.058), (0.0, 0.058)]
    elif kind == "knight":
        profile = base + [(0.009, 0.02), (0.012, 0.035), (0.0, 0.036)]
    elif kind == "bishop":
        profile = base + [(0.008, 0.022), (0.012, 0.045), (0.007, 0.056), (0.004, 0.066), (0.0, 0.07)]
    elif kind == "queen":
        profile = base + [(0.009, 0.022), (0.013, 0.05), (0.016, 0.064), (0.01, 0.07), (0.005, 0.078), (0.0, 0.08)]
    else:
        profile = base + [(0.009, 0.022), (0.013, 0.05), (0.017, 0.07), (0.009, 0.078), (0.004, 0.086), (0.0, 0.09)]
    lathe(kit, p, profile, material, sides=10, matrix=place)
    if kind == "knight":
        kit.box(p, (-0.007, 0.034, -0.008), (0.007, 0.062, 0.012), material, bevel=0.003, segments=1, matrix=place)
        kit.box(p, (-0.006, 0.05, -0.018), (0.006, 0.062, -0.004), material, bevel=0.002, segments=1, matrix=place)
    if kind == "king":
        kit.box(p, (-0.002, 0.086, -0.002), (0.002, 0.1, 0.002), material, bevel=0.0, matrix=place)
        kit.box(p, (-0.006, 0.092, -0.002), (0.006, 0.095, 0.002), material, bevel=0.0, matrix=place)


def chess_table(kit: Kit):
    """A small walnut table with an inlaid board, a middlegame on it (a Sicilian a few moves in: both sides
    developed, a knight out, a bishop fianchettoed), a captured pawn beside the board."""
    p = "ChessTable"
    w, h = 0.7, 0.72
    kit.box(p, (-w / 2, h - 0.03, -w / 2), (w / 2, h, w / 2), WALNUT, bevel=0.004, segments=1)
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            tapered_leg(kit, p, sx * (w / 2 - 0.05), sz * (w / 2 - 0.05), h - 0.03, 0.016, 0.026, WALNUT)
    sq = 0.052
    for i in range(8):
        for j in range(8):
            x0, z0 = -4 * sq + i * sq, -4 * sq + j * sq
            kit.box(p, (x0, h, z0), (x0 + sq, h + 0.002, z0 + sq), WALNUT if (i + j) % 2 else PAPER, bevel=0.0)
    # The position: a bare king-and-pawn endgame (the Contrarian's dossier: study the endgame first), white to play
    # and win by opposition. (file a..h, rank 1..8, white or black, kind); rank 1 toward -Z (the chair there is white's).
    position = [("e", 5, "w", "king"), ("d", 5, "w", "pawn"), ("d", 7, "b", "king")]
    for file, rank, side, kind in position:
        x = -4 * sq + ("abcdefgh".index(file) + 0.5) * sq
        z = -4 * sq + (rank - 0.5) * sq
        _chess_piece(kit, p, kind, CERAMIC if side == "w" else GLAZE, _tr(x, h + 0.002, z, 0.0 if side == "w" else math.pi))
    # The captured pieces in two rows along the table's edges, and Capablanca's Chess Fundamentals (1921, public
    # domain) open beside the board.
    rng = random.Random(7)
    for k, kind in enumerate(("queen", "rook", "rook", "bishop", "bishop", "knight", "knight", "pawn", "pawn", "pawn")):
        _chess_piece(kit, p, kind, GLAZE, _tr(-0.31 + 0.062 * k, h, 0.3, rng.uniform(-0.3, 0.3)))
        _chess_piece(kit, p, kind, CERAMIC, _tr(0.31 - 0.062 * k, h, -0.3, rng.uniform(-0.3, 0.3)))
    book = _tr(0.44, h, 0.0, 0.2)
    kit.box(p, (-0.1, 0.0, -0.075), (0.1, 0.012, 0.075), LEATHER, bevel=0.002, segments=1, matrix=book)
    for sx in (-1.0, 1.0):
        x0, x1 = sorted((sx * 0.003, sx * 0.095))
        kit.box(p, (x0, 0.012, -0.07), (x1, 0.03, 0.07), PAPER, bevel=0.002, segments=1,
                matrix=book @ Matrix.Rotation(sx * -0.05, 4, "Z"))
        for k in range(6):
            kit.box(p, (x0 + 0.012, 0.0305, -0.05 + 0.02 * k), (x1 - 0.012, 0.0306, -0.049 + 0.02 * k), SOOT, bevel=0.0,
                    matrix=book @ Matrix.Rotation(sx * -0.05, 4, "Z"))
    kit.collide((-w / 2, 0.0, -w / 2), (w / 2 + 0.2, h, w / 2))


def slate(kit: Kit):
    """A slate in an oak frame on the wall with one curve chalked on it: a steep power law, one tall bar and a long
    low tail, and nothing else (the Contrarian's dossier)."""
    p = "Slate"
    w, h, y0 = 1.6, 1.0, 1.05
    kit.box(p, (-w / 2, y0, -0.02), (w / 2, y0 + h, 0.0), "nordic_board", bevel=0.0)
    for x0, x1 in ((-w / 2 - 0.03, -w / 2), (w / 2, w / 2 + 0.03)):
        kit.box(p, (x0, y0 - 0.03, -0.03), (x1, y0 + h + 0.03, 0.0), OAK, bevel=0.003, segments=1)
    for ya, yb in ((y0 - 0.03, y0), (y0 + h, y0 + h + 0.03)):
        kit.box(p, (-w / 2 - 0.03, ya, -0.03), (w / 2 + 0.03, yb, 0.0), OAK, bevel=0.003, segments=1)
    chalk = "nordic_ceramic"
    # The axes, the curve: a tall bar at the left falling to a long tail.
    tube(kit, p, [(-0.65, y0 + 0.12, -0.022), (0.65, y0 + 0.12, -0.022)], 0.004, chalk, sides=4)
    tube(kit, p, [(-0.65, y0 + 0.12, -0.022), (-0.65, y0 + 0.88, -0.022)], 0.004, chalk, sides=4)
    curve = [(-0.6 + 1.2 * (k / 24), y0 + 0.12 + 0.74 / (1.0 + 30.0 * (k / 24)) ** 1.1, -0.022) for k in range(25)]
    tube(kit, p, curve, 0.005, chalk, sides=4)
    kit.box(p, (-0.62, y0 + 0.12, -0.023), (-0.58, y0 + 0.86, -0.021), chalk, bevel=0.0)
    kit.box(p, (-0.4, y0 - 0.06, -0.06), (0.4, y0 - 0.03, 0.0), OAK, bevel=0.003, segments=1)
    kit.post(p, (-0.2, y0 - 0.045, -0.045), (-0.12, y0 - 0.045, -0.04), 0.006, chalk, sides=6)


def card_rack(kit: Kit):
    """A small wooden rack of nineteen numbered index cards standing in a row, one turned face-down: the nineteen
    classes of CS183 and the secret (the Contrarian's dossier)."""
    p = "CardRack"
    w, d = 0.62, 0.11
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, 0.025, d / 2), WALNUT, bevel=0.003, segments=1)
    kit.box(p, (-w / 2, 0.025, d / 2 - 0.02), (w / 2, 0.06, d / 2), WALNUT, bevel=0.002, segments=1)
    rng = random.Random(19)
    for k in range(19):
        x = -w / 2 + 0.03 + (w - 0.06) * k / 18
        lean = Matrix.Translation(v3(x, 0.025, 0.02)) @ Matrix.Rotation(0.18 + rng.uniform(-0.03, 0.03), 4, "X")
        kit.box(p, (-0.012, 0.0, -0.0006), (0.012, 0.125, 0.0006), KRAFT if k == 11 else PAPER, bevel=0.0, matrix=lean)
        if k != 11:
            kit.box(p, (-0.006, 0.095, -0.0012), (0.006, 0.11, -0.0006), SOOT, bevel=0.0, matrix=lean)


def camp_table(kit: Kit):
    """A folding wooden camp table with crossed legs; on it a ruggedised field laptop, closed, a paper map with pins
    and red string between them (the network mapped by hand) and a worn paperback with a blank cover."""
    p = "CampTable"
    w, d, h = 1.2, 0.7, 0.75
    kit.box(p, (-w / 2, h - 0.03, -d / 2), (w / 2, h, d / 2), PINE, bevel=0.004, segments=1)
    for sx in (-1.0, 1.0):
        x = sx * (w / 2 - 0.1)
        kit.beam(p, (x, 0.02, -d / 2 + 0.04), (x, h - 0.03, d / 2 - 0.04), 0.035, 0.045, PINE, bevel=0.003)
        kit.beam(p, (x, 0.02, d / 2 - 0.04), (x, h - 0.03, -d / 2 + 0.04), 0.035, 0.045, PINE, bevel=0.003)
    kit.beam(p, (-w / 2 + 0.1, 0.24, 0.0), (w / 2 - 0.1, 0.24, 0.0), 0.03, 0.04, PINE, bevel=0.003)
    cushion(kit, p, (-0.52, h, -0.14), (-0.18, h + 0.035, 0.12), POWDER, 0.008)
    rng = random.Random(41)
    sheet = _tr(0.18, h, 0.0, 0.12)
    kit.box(p, (-0.3, 0.0, -0.22), (0.3, 0.002, 0.22), KRAFT, bevel=0.0, matrix=sheet)
    coast = [(-0.26, -0.1), (-0.15, 0.02), (-0.02, -0.04), (0.1, 0.1), (0.22, 0.05), (0.27, 0.16)]
    tube(kit, p, [(x, 0.003, z) for x, z in coast], 0.0025, SOOT, sides=4, matrix=sheet)
    pins = [(rng.uniform(-0.25, 0.25), rng.uniform(-0.18, 0.18)) for _ in range(9)]
    for x, z in pins:
        lathe(kit, p, [(0.0, 0.0), (0.003, 0.0), (0.003, 0.012), (0.009, 0.016), (0.009, 0.024), (0.0, 0.027)], RED, sides=8,
              matrix=sheet @ Matrix.Translation(v3(x, 0.002, z)))
    for k in range(len(pins) - 1):
        (x0, z0), (x1, z1) = pins[k], pins[k + 1]
        tube(kit, p, [(x0, 0.02, z0), (x1, 0.02, z1)], 0.0012, RED, sides=3, matrix=sheet)
    kit.box(p, (-0.055, 0.0, -0.09), (0.055, 0.02, 0.09), KRAFT, bevel=0.002, segments=1, matrix=_tr(0.5, h, -0.18, -0.4))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def wax_bench(kit: Kit):
    """A ski waxing bench: a long narrow bench on trestle legs with a ski clamped in it, a waxing iron and a block of
    glide wax at its end."""
    p = "WaxBench"
    w, d, h = 1.7, 0.3, 0.85
    kit.box(p, (-w / 2, h - 0.03, -d / 2), (w / 2, h, d / 2), PINE, bevel=0.004, segments=1)
    for sx in (-1.0, 1.0):
        x = sx * (w / 2 - 0.2)
        for sz in (-1.0, 1.0):
            kit.post(p, (x, 0.0, sz * 0.2), (x, h - 0.03, sz * 0.05), 0.02, PINE, sides=7)
        kit.beam(p, (x, 0.35, -0.2), (x, 0.35, 0.2), 0.03, 0.03, PINE)
    for x in (-0.5, 0.5):
        kit.box(p, (x - 0.03, h, -0.05), (x + 0.03, h + 0.06, 0.05), STEEL, bevel=0.003, segments=1)
    pts = [(0.0, 0.0), (0.75, 0.0), (0.82, 0.03), (0.86, 0.06), (0.85, 0.07), (0.8, 0.045), (0.72, 0.025), (0.0, 0.025)]
    kit.prism(p, [(z - 0.8, y + h + 0.03) for z, y in pts], "x", -0.024, 0.024, CERAMIC, bevel=0.002,
              matrix=Matrix.Rotation(math.pi / 2, 4, "Y"))
    # The iron: a small flat iron with a wooden handle; the wax block.
    iron = _tr(0.72, h, 0.08, 0.3)
    kit.box(p, (-0.05, 0.0, -0.03), (0.05, 0.02, 0.03), ALU, bevel=0.004, segments=1, matrix=iron)
    kit.box(p, (-0.03, 0.02, -0.012), (0.03, 0.06, 0.012), SOOT, bevel=0.006, segments=1, matrix=iron)
    kit.box(p, (-0.03, 0.0, -0.02), (0.03, 0.025, 0.02), "nordic_wax", bevel=0.003, segments=1, matrix=_tr(0.62, h, -0.08, 0.5))
    kit.collide((-w / 2, 0.0, -d / 2 - 0.1), (w / 2, h + 0.1, d / 2 + 0.1))


def bee_frame(kit: Kit):
    """A wooden honeybee frame in a glass-fronted case on the wall (the Deployer's dossier: The Technological
    Republic's chapter on the Eck swarm)."""
    p = "BeeFrame"
    w, h, y0 = 0.55, 0.32, 1.45
    kit.box(p, (-w / 2, y0, -0.02), (w / 2, y0 + h, 0.0), DARK_WOOD, bevel=0.003, segments=1)
    kit.box(p, (-w / 2 + 0.03, y0 + 0.03, -0.1), (w / 2 - 0.03, y0 + h - 0.03, -0.02), "nordic_wax", bevel=0.0)
    for k in range(12):
        x = -w / 2 + 0.05 + (w - 0.1) * k / 11
        kit.box(p, (x - 0.002, y0 + 0.04, -0.101), (x + 0.002, y0 + h - 0.04, -0.1), KRAFT, bevel=0.0)
    for x0, x1 in ((-w / 2 - 0.02, -w / 2), (w / 2, w / 2 + 0.02)):
        kit.box(p, (x0, y0 - 0.02, -0.14), (x1, y0 + h + 0.02, 0.0), DARK_WOOD, bevel=0.002, segments=1)
    for ya, yb in ((y0 - 0.02, y0), (y0 + h, y0 + h + 0.02)):
        kit.box(p, (-w / 2 - 0.02, ya, -0.14), (w / 2 + 0.02, yb, 0.0), DARK_WOOD, bevel=0.002, segments=1)
    kit.box(p, (-w / 2, y0, -0.142), (w / 2, y0 + h, -0.14), GLASS, bevel=0.0)


def shop_counter(kit: Kit):
    """A shop counter in pine with a wooden cash drawer half open and a brown-paper parcel tied with string on top,
    ready to ship (the Toolmaker's dossier: the merchant)."""
    p = "ShopCounter"
    w, d, h = 1.4, 0.6, 0.95
    kit.box(p, (-w / 2, 0.0, -d / 2 + 0.04), (w / 2, h - 0.04, d / 2), PINE, bevel=0.004, segments=1)
    kit.box(p, (-w / 2 - 0.03, h - 0.04, -d / 2), (w / 2 + 0.03, h, d / 2 + 0.03), OAK, bevel=0.005, segments=1)
    kit.box(p, (-w / 2 + 0.03, 0.08, -d / 2 + 0.035), (w / 2 - 0.03, h - 0.12, -d / 2 + 0.04), PINE, bevel=0.0)
    drawer = _tr(0.3, h - 0.18, d / 2 + 0.1)
    kit.box(p, (-0.2, 0.0, -0.25), (0.2, 0.1, 0.0), WALNUT, bevel=0.003, segments=1, matrix=drawer)
    kit.box(p, (-0.18, 0.02, -0.23), (0.18, 0.1, -0.02), SOOT, bevel=0.0, matrix=drawer)
    for k in range(4):
        kit.box(p, (-0.17 + 0.09 * k, 0.03, -0.22), (-0.1 + 0.09 * k, 0.1, -0.03), WALNUT, bevel=0.0, matrix=drawer)
    knob(kit, p, 0.3, h - 0.13, d / 2 + 0.1, 0.01)
    parcel = _tr(-0.3, h, 0.0, 0.25)
    kit.box(p, (-0.17, 0.0, -0.12), (0.17, 0.14, 0.12), KRAFT, bevel=0.004, segments=1, matrix=parcel)
    for z in (-0.04, 0.04):
        kit.box(p, (-0.172, 0.0, z - 0.004), (0.172, 0.142, z + 0.004), ROPE, bevel=0.0, matrix=parcel)
    kit.box(p, (-0.03, 0.0, -0.122), (0.03, 0.142, 0.122), ROPE, bevel=0.0, matrix=parcel)
    kit.collide((-w / 2 - 0.03, 0.0, -d / 2), (w / 2 + 0.03, h, d / 2 + 0.3))


def tool_board(kit: Kit):
    """A pegboard of hand tools on the wall, each outlined in chalk where it hangs (the Toolmaker's dossier: tools
    made for other people)."""
    p = "ToolBoard"
    w, h, y0 = 1.2, 0.9, 1.1
    kit.box(p, (-w / 2, y0, -0.025), (w / 2, y0 + h, 0.0), DARK_WOOD, bevel=0.003, segments=1)
    chalk = "nordic_ceramic"

    def outline(points):
        tube(kit, p, [(x, y, -0.028) for x, y in points] + [(points[0][0], points[0][1], -0.028)], 0.0025, chalk, sides=4)

    # A hammer, a saw, two wrenches, pliers, a screwdriver; each on its hook with its chalk outline.
    hx, hy = -0.4, y0 + 0.5
    kit.box(p, (hx - 0.012, hy - 0.2, -0.05), (hx + 0.012, hy + 0.12, -0.03), OAK, bevel=0.003, segments=1)
    kit.box(p, (hx - 0.06, hy + 0.1, -0.06), (hx + 0.06, hy + 0.15, -0.025), STEEL, bevel=0.004, segments=1)
    outline([(hx - 0.03, hy - 0.22), (hx + 0.03, hy - 0.22), (hx + 0.03, hy + 0.08), (hx + 0.08, hy + 0.08), (hx + 0.08, hy + 0.17),
             (hx - 0.08, hy + 0.17), (hx - 0.08, hy + 0.08), (hx - 0.03, hy + 0.08)])
    sx, sy = -0.1, y0 + 0.45
    kit.box(p, (sx - 0.03, sy - 0.25, -0.03), (sx + 0.03, sy + 0.25, -0.027), ALU, bevel=0.0)
    kit.box(p, (sx - 0.02, sy + 0.25, -0.045), (sx + 0.02, sy + 0.36, -0.025), WALNUT, bevel=0.004, segments=1)
    outline([(sx - 0.05, sy - 0.27), (sx + 0.05, sy - 0.27), (sx + 0.05, sy + 0.38), (sx - 0.05, sy + 0.38)])
    for k, (wx, length) in enumerate(((0.15, 0.22), (0.27, 0.17))):
        wy = y0 + 0.5
        kit.box(p, (wx - 0.012, wy - length / 2, -0.035), (wx + 0.012, wy + length / 2, -0.027), STEEL, bevel=0.002, segments=1)
        kit.box(p, (wx - 0.025, wy + length / 2 - 0.03, -0.035), (wx + 0.025, wy + length / 2 + 0.01, -0.027), STEEL, bevel=0.002, segments=1)
        outline([(wx - 0.035, wy - length / 2 - 0.02), (wx + 0.035, wy - length / 2 - 0.02), (wx + 0.035, wy + length / 2 + 0.03),
                 (wx - 0.035, wy + length / 2 + 0.03)])
    px, py = 0.43, y0 + 0.5
    for sgn in (-1.0, 1.0):
        kit.post(p, (px + sgn * 0.02, py - 0.12, -0.035), (px - sgn * 0.015, py + 0.1, -0.035), 0.006, STEEL, sides=6)
    outline([(px - 0.045, py - 0.14), (px + 0.045, py - 0.14), (px + 0.045, py + 0.12), (px - 0.045, py + 0.12)])
    for k in range(6):
        y = y0 + 0.12 + 0.14 * k
        for x in (-0.5, -0.25, 0.0, 0.25, 0.5):
            kit.post(p, (x, y, -0.003), (x, y, -0.012), 0.004, SOOT, sides=5)


def trust_gauge(kit: Kit):
    """A small battery-shaped gauge standing on a desk, its bar filled to half: the trust battery (the Toolmaker's
    dossier)."""
    p = "TrustGauge"
    kit.box(p, (-0.07, 0.0, -0.02), (0.07, 0.04, 0.02), WALNUT, bevel=0.004, segments=1)
    kit.box(p, (-0.06, 0.04, -0.012), (0.06, 0.1, 0.012), ALU, bevel=0.004, segments=1)
    kit.box(p, (0.06, 0.055, -0.006), (0.07, 0.085, 0.006), ALU, bevel=0.002, segments=1)
    kit.box(p, (-0.052, 0.05, -0.0125), (0.052, 0.09, -0.011), SOOT, bevel=0.0)
    kit.box(p, (-0.05, 0.052, -0.013), (0.002, 0.088, -0.011), "nordic_phosphor", bevel=0.0)


def skis(kit: Kit):
    """Two cross-country skis standing on their tails, leaning back against the wall behind (+Z), their tips curling
    up; the poles beside them with their baskets."""
    p = "Skis"
    # A ski built lying along +Z (its length), then stood up: +Z to nearly +Y, leaning back on the wall.
    stand = Matrix.Rotation(-(math.pi / 2 - 0.14), 4, "X")
    for dx in (-0.07, 0.07):
        place = Matrix.Translation(v3(dx, 0.0, 0.0)) @ stand
        pts = [(0.0, 0.0), (1.55, 0.0), (1.78, 0.0), (1.88, 0.03), (1.95, 0.06), (1.955, 0.075), (1.9, 0.06), (1.8, 0.03),
               (1.6, 0.025), (0.0, 0.025)]
        kit.prism(p, pts, "x", -0.024, 0.024, CERAMIC, bevel=0.002, matrix=place)
        kit.box(p, (-0.016, 0.025, 0.05), (0.016, 0.027, 1.5), RED, bevel=0.0, matrix=place)
        kit.box(p, (-0.03, 0.025, 0.75), (0.03, 0.05, 0.88), STEEL, bevel=0.003, segments=1, matrix=place)
    for dx in (-0.17, 0.17):
        place = Matrix.Translation(v3(dx, 0.0, 0.03)) @ Matrix.Rotation(-0.1, 4, "X")
        tube(kit, p, [(0.0, 0.0, 0.0), (0.0, 1.55, 0.0)], 0.007, ALU, sides=6, matrix=place)
        torus(kit, p, (0.0, 0.1, 0.0), 0.045, 0.004, RUBBER, sides=4, segments=12, matrix=place)
        lathe(kit, p, [(0.0, 1.5), (0.014, 1.5), (0.014, 1.6), (0.0, 1.6)], RUBBER, sides=8, matrix=place)
    kit.collide((-0.22, 0.0, -0.12), (0.22, 1.9, 0.3))


def hard_case(kit: Kit):
    p = "HardCase"
    cushion(kit, p, (-0.3, 0.0, -0.22), (0.3, 0.25, 0.22), RUBBER, 0.02)
    kit.box(p, (-0.31, 0.14, -0.23), (0.31, 0.16, 0.23), RUBBER, bevel=0.003, segments=1)
    for x in (-0.18, 0.18):
        kit.box(p, (x - 0.03, 0.08, -0.235), (x + 0.03, 0.2, -0.22), ALU, bevel=0.003, segments=1)
    kit.box(p, (-0.08, 0.1, -0.25), (0.08, 0.13, -0.23), RUBBER, bevel=0.004, segments=1)


def home_computer(kit: Kit):
    """An early home computer as the 1980s had them: a beige wedge with its keyboard, a disk drive beside it, a small
    monochrome monitor on the drive with a line of green text."""
    p = "HomeComputer"
    kit.box(p, (-0.24, 0.0, -0.12), (0.24, 0.045, 0.12), BEIGE, bevel=0.006, segments=2)
    kit.box(p, (-0.24, 0.045, 0.0), (0.24, 0.07, 0.12), BEIGE, bevel=0.005, segments=1)
    for row in range(4):
        for col in range(13 - (row % 2)):
            x = -0.2 + col * 0.031 + (0.015 if row % 2 else 0.0)
            z = -0.1 + row * 0.028
            kit.box(p, (x - 0.011, 0.045, z - 0.01), (x + 0.011, 0.054, z + 0.01), POWDER if row == 3 and col in (3, 9) else BEIGE,
                    bevel=0.002, segments=1)
    kit.box(p, (-0.2, 0.045, 0.02), (0.2, 0.054, 0.04), BEIGE, bevel=0.002, segments=1)
    # The disk drive and the monitor on it, set back to the right.
    drive = _tr(0.08, 0.0, 0.3)
    kit.box(p, (-0.17, 0.0, -0.12), (0.17, 0.08, 0.12), BEIGE, bevel=0.005, segments=1, matrix=drive)
    kit.box(p, (-0.1, 0.03, -0.122), (0.1, 0.045, -0.12), SOOT, bevel=0.0, matrix=drive)
    kit.box(p, (-0.17, 0.08, -0.14), (0.17, 0.38, 0.14), BEIGE, bevel=0.01, segments=2, matrix=drive)
    kit.box(p, (-0.14, 0.11, -0.145), (0.14, 0.35, -0.14), SCREEN, bevel=0.0, matrix=drive)
    for k, (x0, x1) in enumerate(((-0.12, -0.02), (-0.12, 0.06), (-0.12, -0.08), (-0.12, 0.1))):
        kit.box(p, (x0, 0.33 - k * 0.025, -0.1465), (x1, 0.336 - k * 0.025, -0.146), PHOSPHOR, bevel=0.0, matrix=drive)
    kit.box(p, (-0.12, 0.2, -0.1465), (-0.105, 0.21, -0.146), PHOSPHOR, bevel=0.0, matrix=drive)


def snowboard(kit: Kit):
    p = "Snowboard"
    place = Matrix.Translation(v3(0.0, 0.0, 0.0)) @ Matrix.Rotation(0.2, 4, "X")
    outline = []
    for k in range(13):
        t = k / 12
        y = 1.55 * t
        half = 0.14 * (1.0 - 0.45 * (2 * t - 1) ** 6) * (1.0 - 0.12 * math.cos(2 * math.pi * t) * 0.5)
        outline.append((half, y))
    pts = outline + [(-x, y) for x, y in reversed(outline)]
    # Its top (the graphic side) toward the room (-Z), its white base to the wall it leans on.
    kit.prism(p, [(x, y) for x, y in pts], "z", -0.016, -0.004, BOARD, bevel=0.003, matrix=place)
    kit.prism(p, [(x * 0.98, y) for x, y in pts], "z", -0.004, 0.0, CERAMIC, bevel=0.002, matrix=place)
    for y in (0.5, 0.95):
        kit.box(p, (-0.07, y - 0.1, -0.04), (0.07, y + 0.1, -0.016), POWDER, bevel=0.004, segments=1, matrix=place)
        kit.box(p, (-0.085, y - 0.02, -0.12), (0.085, y + 0.02, -0.04), RUBBER, bevel=0.006, segments=1, matrix=place)


def plain_desk(kit: Kit):
    p = "PlainDesk"
    w, d, h = 1.4, 0.7, 0.75
    kit.box(p, (-w / 2, h - 0.035, -d / 2), (w / 2, h, d / 2), PINE, bevel=0.004, segments=1)
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            square_leg(kit, p, sx * (w / 2 - 0.05), sz * (d / 2 - 0.05), h - 0.035, 0.045, PINE)
    kit.beam(p, (-w / 2 + 0.05, 0.2, d / 2 - 0.05), (w / 2 - 0.05, 0.2, d / 2 - 0.05), 0.03, 0.06, PINE, bevel=0.002)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


# ---- the club round the studies: a cigar lounge's leather and dark wood ---------------------------------------------

OXBLOOD = "nordic_oxblood"
MAHOGANY = "nordic_mahogany"
GREEN_GLASS = "nordic_green_glass"


def club_chair(kit: Kit):
    """A deep leather club chair of the London clubs (the 1900s pattern): a low, wide tub in oxblood leather, the arms
    rolled over at the top and as high as the back is low, a loose seat cushion, a buttoned back, on four short turned
    mahogany feet; a brass band round its base. The seat at 0.44 m. Faces -Z."""
    p = "ClubChair"
    w, d = 0.9, 0.92
    for sx in (-1, 1):
        for sz in (-1, 1):
            tapered_leg(kit, p, sx * (w / 2 - 0.08), sz * (d / 2 - 0.08), 0.1, 0.022, 0.03, MAHOGANY, sides=10)
    y0 = 0.1
    pillow(kit, p, (-w / 2 + 0.01, y0, -d / 2 + 0.01), (w / 2 - 0.01, y0 + 0.2, d / 2 - 0.01), OXBLOOD, 0.04, (0.0, 0.0, 0.008))
    kit.box(p, (-w / 2 + 0.02, y0 - 0.002, -d / 2 + 0.008), (w / 2 - 0.02, y0 + 0.02, -d / 2 + 0.012), BRASS, bevel=0.0)
    # The back: a tub, low and wide, leaning back a little, with a row of buttons.
    back = Matrix.Translation(v3(0.0, y0 + 0.12, d / 2 - 0.12)) @ Matrix.Rotation(0.14, 4, "X")
    pillow(kit, p, (-w / 2 + 0.03, 0.0, -0.1), (w / 2 - 0.03, 0.56, 0.1), OXBLOOD, 0.09, (0.0, 0.02, 0.025), matrix=back)
    for k in range(5):
        for row, y in enumerate((0.3, 0.44)):
            x = -0.26 + 0.13 * k + (0.065 if row else 0.0)
            if abs(x) < 0.3:
                kit.box(p, (x - 0.008, y - 0.008, -0.118), (x + 0.008, y + 0.008, -0.105), OXBLOOD, bevel=0.004, segments=1, matrix=back)
    # The arms: upholstered sides to the arm's height, each rolled over outward at its top (a long cylinder).
    arm_top = 0.6
    for sx in (-1, 1):
        x0, x1 = (-w / 2 + 0.005, -w / 2 + 0.17) if sx < 0 else (w / 2 - 0.17, w / 2 - 0.005)
        pillow(kit, p, (x0, y0 + 0.06, -d / 2 + 0.02), (x1, arm_top - 0.04, d / 2 - 0.05), OXBLOOD, 0.06, (0.01, 0.0, 0.004))
        cx = sx * (w / 2 - 0.085)
        kit.post(p, (cx, arm_top - 0.06, -d / 2 + 0.02), (cx, arm_top - 0.06, d / 2 - 0.06), 0.085, OXBLOOD, sides=14)
        # The scroll's face at the front of the roll.
        lathe(kit, p, [(0.0, 0.0), (0.075, 0.0), (0.086, 0.012), (0.0, 0.016)], OXBLOOD, sides=14,
              matrix=Matrix.Translation(v3(cx, arm_top - 0.06, -d / 2 + 0.02)) @ Matrix.Rotation(-math.pi / 2, 4, "X"))
    # The loose seat cushion between the arms, plump, its front edge rounded.
    pillow(kit, p, (-w / 2 + 0.17, y0 + 0.19, -d / 2 + 0.03), (w / 2 - 0.17, y0 + 0.34, d / 2 - 0.2), OXBLOOD, 0.05,
           (0.006, 0.022, 0.008))
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, arm_top, d / 2))


def bankers_lamp(kit: Kit):
    """A banker's lamp (the Emeralite pattern of 1909): a cased green glass shade, half a cylinder, on a brass harp over
    a brass stem and a weighted rectangular base, a pull chain hanging under the shade; lit (Marker_Light)."""
    p = "BankersLamp"
    kit.box(p, (-0.13, 0.0, -0.07), (0.13, 0.025, 0.07), BRASS, bevel=0.008, segments=2)
    lathe(kit, p, [(0.0, 0.025), (0.03, 0.025), (0.028, 0.04), (0.012, 0.05), (0.01, 0.31), (0.016, 0.32), (0.0, 0.33)], BRASS, sides=12,
          matrix=Matrix.Translation(v3(0.0, 0.0, 0.04)))
    # The harp: a bar from the stem's head forward to the shade's middle.
    kit.post(p, (0.0, 0.325, 0.04), (0.0, 0.36, -0.02), 0.006, BRASS, sides=6)
    # The shade: half a cylinder along X, its open side down, closed at its ends.
    rings = []
    half_len, r = 0.16, 0.075
    for x in (-half_len, half_len):
        ring = []
        for k in range(13):
            a = math.pi * k / 12
            ring.append(v3(x, 0.33 + r * 0.55 * math.sin(a), -0.02 + r * math.cos(a)))
        rings.append(ring)
    loft(kit, p, rings, GREEN_GLASS, close_ends=True)
    kit.box(p, (-half_len + 0.01, 0.329, -0.02 - r + 0.008), (half_len - 0.01, 0.333, -0.02 + r - 0.008), LANTERN, bevel=0.0)
    kit.post(p, (0.06, 0.33, -0.02), (0.06, 0.25, -0.02), 0.0015, BRASS, sides=4)
    lathe(kit, p, [(0.0, 0.0), (0.006, 0.0), (0.006, 0.015), (0.0, 0.015)], BRASS, sides=6, matrix=Matrix.Translation(v3(0.06, 0.235, -0.02)))
    kit.marker("Marker_Light", (0.0, 0.29, -0.02))


def wall_sconce(kit: Kit):
    """A brass wall sconce: a round backplate on the wall (its back at z = 0, the wall behind +Z), a swan-neck arm
    out, a candle tube and a small pleated silk shade glowing warm; its origin at the backplate's middle."""
    p = "WallSconce"
    lathe(kit, p, [(0.0, 0.0), (0.055, 0.0), (0.05, 0.012), (0.03, 0.02), (0.0, 0.02)], BRASS, sides=14,
          matrix=Matrix.Rotation(-math.pi / 2, 4, "X"))
    tube(kit, p, [v3(0.0, 0.0, -0.02), v3(0.0, -0.02, -0.08), v3(0.0, 0.02, -0.14), v3(0.0, 0.06, -0.15)], 0.007, BRASS, sides=6)
    lathe(kit, p, [(0.0, 0.0), (0.028, 0.0), (0.03, 0.01), (0.012, 0.016), (0.012, 0.09), (0.0, 0.09)], BRASS, sides=10,
          matrix=Matrix.Translation(v3(0.0, 0.06, -0.15)))
    lathe(kit, p, [(0.075, 0.1), (0.072, 0.105), (0.045, 0.2), (0.042, 0.205)], "nordic_shade", sides=16,
          matrix=Matrix.Translation(v3(0.0, 0.0, -0.15)))


def club_screen(kit: Kit):
    """A tall four-leaf folding screen of the club's kind: black-lacquered frames with a gilt line, each leaf an
    oxblood leather panel over a short lacquered dado, standing in a shallow zigzag. Faces -Z, 2.0 m wide, 1.9 high."""
    p = "ClubScreen"
    leaf_w, h = 0.5, 1.9
    lacquer = "nordic_soot"
    x = -1.0
    for k in range(4):
        yaw = 0.32 if k % 2 == 0 else -0.32
        span = leaf_w * math.cos(0.32)
        place = _tr(x + span / 2, 0.0, (0.07 if k % 2 == 0 else -0.07) * 0.0, yaw)
        x += span
        for sx in (-1.0, 1.0):
            kit.box(p, (sx * leaf_w / 2 - 0.025, 0.04, -0.016), (sx * leaf_w / 2 + 0.025, h, 0.016), lacquer, bevel=0.004, segments=1, matrix=place)
        for y0, y1 in ((0.04, 0.09), (0.5, 0.54), (h - 0.06, h)):
            kit.box(p, (-leaf_w / 2, y0, -0.014), (leaf_w / 2, y1, 0.014), lacquer, bevel=0.003, segments=1, matrix=place)
        kit.box(p, (-leaf_w / 2 + 0.02, 0.09, -0.006), (leaf_w / 2 - 0.02, 0.5, 0.006), lacquer, bevel=0.0, matrix=place)
        kit.box(p, (-leaf_w / 2 + 0.02, 0.54, -0.008), (leaf_w / 2 - 0.02, h - 0.06, 0.008), OXBLOOD, bevel=0.004, segments=1, matrix=place)
        # The gilt line round the leather panel, on both faces.
        for z in (-0.0095, 0.0085):
            for y0, y1 in ((0.565, 0.572), (h - 0.092, h - 0.085)):
                kit.box(p, (-leaf_w / 2 + 0.045, y0, z), (leaf_w / 2 - 0.045, y1, z + 0.001), BRASS, bevel=0.0, matrix=place)
            for sx in (-1.0, 1.0):
                kit.box(p, (sx * (leaf_w / 2 - 0.045) - 0.0035, 0.565, z), (sx * (leaf_w / 2 - 0.045) + 0.0035, h - 0.085, z + 0.001), BRASS, bevel=0.0, matrix=place)
        for sx in (-1.0, 1.0):
            kit.box(p, (sx * leaf_w / 2 - 0.02, 0.0, -0.02), (sx * leaf_w / 2 + 0.02, 0.04, 0.02), BRASS, bevel=0.003, segments=1, matrix=place)
    kit.collide((-1.0, 0.0, -0.12), (1.0, h, 0.12))


def low_bookcase(kit: Kit):
    """A low mahogany bookcase of a club's library, to the dado: a plinth, two shelves of books behind a moulded
    top, the top clear for a lamp. 1.2 m wide, 1.0 high, 0.36 deep. Faces -Z."""
    p = "LowBookcase"
    w, d, h = 1.2, 0.36, 1.0
    kit.box(p, (-w / 2 + 0.01, 0.0, -d / 2 + 0.01), (w / 2 - 0.01, 0.08, d / 2), MAHOGANY, bevel=0.004, segments=1)
    for sx in (-1, 1):
        kit.box(p, (sx * w / 2 - 0.025 * (sx + 1), 0.0, -d / 2), (sx * w / 2 + 0.025 * (1 - sx), h - 0.04, d / 2), MAHOGANY,
                bevel=0.004, segments=1, wall_run="v")
    kit.box(p, (-w / 2 + 0.025, 0.08, d / 2 - 0.02), (w / 2 - 0.025, h - 0.04, d / 2), MAHOGANY, bevel=0.0)
    kit.box(p, (-w / 2 + 0.025, 0.08, -d / 2 + 0.03), (w / 2 - 0.025, 0.1, d / 2 - 0.02), MAHOGANY, bevel=0.0)
    kit.box(p, (-w / 2 + 0.025, 0.5, -d / 2 + 0.01), (w / 2 - 0.025, 0.525, d / 2 - 0.02), MAHOGANY, bevel=0.003, segments=1)
    rng = random.Random(41)
    for y, clear in ((0.1, 0.39), (0.525, 0.4)):
        books_row(kit, p, rng, Matrix.Translation(v3(-w / 2 + 0.035, y, -d / 2 + 0.035)), w - 0.07, clear, 0.26, fill=0.94)
    # The top: a moulded slab with a lip all round.
    kit.box(p, (-w / 2 - 0.02, h - 0.04, -d / 2 - 0.025), (w / 2 + 0.02, h - 0.01, d / 2 + 0.005), MAHOGANY, bevel=0.008, segments=2)
    kit.box(p, (-w / 2 - 0.005, h - 0.01, -d / 2 - 0.01), (w / 2 + 0.005, h, d / 2), MAHOGANY, bevel=0.004, segments=1)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h, d / 2))


def humidor(kit: Kit):
    """A cigar humidor: a mahogany box lined in cedar, its lid closed with a brass hygrometer set in it and a brass
    escutcheon, on a small stand of its own. Grant's cigars (the ten thousand sent to him after Fort Donelson)."""
    p = "Humidor"
    w, d, h = 0.4, 0.27, 0.16
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, h, d / 2), MAHOGANY, bevel=0.005, segments=2)
    kit.box(p, (-w / 2 - 0.004, h - 0.045, -d / 2 - 0.004), (w / 2 + 0.004, h - 0.04, d / 2 + 0.004), BRASS, bevel=0.0)
    kit.box(p, (-w / 2 + 0.01, h, -d / 2 + 0.01), (w / 2 - 0.01, h + 0.012, d / 2 - 0.01), MAHOGANY, bevel=0.004, segments=1)
    lathe(kit, p, [(0.0, 0.0), (0.034, 0.0), (0.036, 0.004), (0.03, 0.006), (0.0, 0.006)], BRASS, sides=18,
          matrix=Matrix.Translation(v3(0.0, h + 0.012, 0.0)))
    lathe(kit, p, [(0.0, 0.0), (0.028, 0.0), (0.0, 0.001)], PAPER, sides=18, matrix=Matrix.Translation(v3(0.0, h + 0.0185, 0.0)))
    kit.box(p, (-0.015, h - 0.07, -d / 2 - 0.004), (0.015, h - 0.035, -d / 2), BRASS, bevel=0.002, segments=1)
    kit.collide((-w / 2, 0.0, -d / 2), (w / 2, h + 0.02, d / 2))


def carafe(kit: Kit):
    """Rockefeller's water: a cut-glass carafe of water with its tumbler upturned over its neck, on a small silver
    tray. He neither drank nor smoked (Chernow, Titan, 1998)."""
    p = "Carafe"
    lathe(kit, p, [(0.0, 0.0), (0.12, 0.0), (0.125, 0.006), (0.118, 0.01), (0.0, 0.01)], TIN, sides=24)
    lathe(kit, p, [(0.0, 0.01), (0.05, 0.01), (0.068, 0.06), (0.066, 0.12), (0.04, 0.17), (0.022, 0.2), (0.022, 0.235),
                   (0.026, 0.24), (0.0, 0.24)], GLASS, sides=18, matrix=Matrix.Translation(v3(-0.03, 0.0, 0.0)))
    lathe(kit, p, [(0.0, 0.012), (0.047, 0.012), (0.063, 0.06), (0.061, 0.11), (0.0, 0.11)], "nordic_glass", sides=16,
          matrix=Matrix.Translation(v3(-0.03, 0.0, 0.0)))
    lathe(kit, p, [(0.0, 0.0), (0.032, 0.0), (0.036, 0.085), (0.0, 0.085)], GLASS, sides=14, matrix=Matrix.Translation(v3(0.07, 0.01, 0.04)))
    kit.collide((-0.12, 0.0, -0.12), (0.12, 0.25, 0.12))


def bible(kit: Kit):
    """A family Bible: a thick quarto bound in black leather gone brown at the edges, raised bands on the spine, the
    page edges gilt, a red silk ribbon out at the foot. Lies flat, spine to +X."""
    p = "Bible"
    w, d, t = 0.24, 0.31, 0.075
    kit.box(p, (-w / 2, 0.0, -d / 2), (w / 2, 0.006, d / 2), OXBLOOD, bevel=0.002, segments=1)
    kit.box(p, (-w / 2, t - 0.006, -d / 2), (w / 2, t, d / 2), OXBLOOD, bevel=0.002, segments=1)
    kit.box(p, (-w / 2 + 0.006, 0.006, -d / 2 + 0.006), (w / 2 - 0.004, t - 0.006, d / 2 - 0.006), BRASS, bevel=0.0)
    kit.box(p, (w / 2 - 0.012, 0.0, -d / 2), (w / 2 + 0.004, t, d / 2), OXBLOOD, bevel=0.006, segments=2)
    for z in (-0.09, -0.03, 0.03, 0.09):
        kit.box(p, (w / 2 + 0.002, 0.004, z - 0.005), (w / 2 + 0.008, t - 0.004, z + 0.005), OXBLOOD, bevel=0.002, segments=1)
    kit.box(p, (0.02, 0.03, -d / 2 - 0.06), (0.03, 0.032, -d / 2 + 0.004), RED, bevel=0.0)


G = "eras"
MODELS = {
    "kline": {"build": kline, "group": G}, "trapeza": {"build": trapeza, "group": G}, "capsa": {"build": capsa, "group": G},
    "krater": {"build": krater, "group": G}, "kylix": {"build": kylix, "group": G},
    "oil_lamp": {"build": oil_lamp, "group": G, "light": True}, "wax_tablet": {"build": wax_tablet, "group": G},
    "specimen_table": {"build": specimen_table, "group": G}, "scroll_nidi": {"build": scroll_nidi, "group": G},
    "writing_table": {"build": writing_table, "group": G}, "cafe_chair": {"build": cafe_chair, "group": G},
    "writing_ball": {"build": writing_ball, "group": G}, "notebooks": {"build": notebooks, "group": G},
    "kerosene_lamp": {"build": kerosene_lamp, "group": G, "light": True}, "walking_stick": {"build": walking_stick, "group": G},
    "campaign_desk": {"build": campaign_desk, "group": G}, "camp_chair": {"build": camp_chair, "group": G},
    "camp_stool": {"build": camp_stool, "group": G}, "field_chest": {"build": field_chest, "group": G},
    "map_board": {"build": map_board, "group": G}, "tin_lantern": {"build": tin_lantern, "group": G, "light": True},
    "dispatch_case": {"build": dispatch_case, "group": G}, "cigar_box": {"build": cigar_box, "group": G},
    "camp_screen": {"build": camp_screen, "group": G}, "telegraph_key": {"build": telegraph_key, "group": G},
    "coffee_pot": {"build": coffee_pot, "group": G},
    "rolltop_desk": {"build": rolltop_desk, "group": G}, "swivel_chair": {"build": swivel_chair, "group": G},
    "ledger": {"build": ledger, "group": G}, "stock_ticker": {"build": stock_ticker, "group": G},
    "iron_safe": {"build": iron_safe, "group": G}, "barrister_bookcase": {"build": barrister_bookcase, "group": G},
    "sample_barrel": {"build": sample_barrel, "group": G}, "kerosene_can": {"build": kerosene_can, "group": G},
    "chess_table": {"build": chess_table, "group": G}, "slate": {"build": slate, "group": G},
    "card_rack": {"build": card_rack, "group": G},
    "skis": {"build": skis, "group": G}, "camp_table": {"build": camp_table, "group": G}, "wax_bench": {"build": wax_bench, "group": G},
    "bee_frame": {"build": bee_frame, "group": G}, "hard_case": {"build": hard_case, "group": G},
    "home_computer": {"build": home_computer, "group": G}, "snowboard": {"build": snowboard, "group": G},
    "shop_counter": {"build": shop_counter, "group": G}, "tool_board": {"build": tool_board, "group": G},
    "trust_gauge": {"build": trust_gauge, "group": G}, "plain_desk": {"build": plain_desk, "group": G},
    "club_chair": {"build": club_chair, "group": G}, "bankers_lamp": {"build": bankers_lamp, "group": G, "light": True},
    "wall_sconce": {"build": wall_sconce, "group": G}, "club_screen": {"build": club_screen, "group": G},
    "low_bookcase": {"build": low_bookcase, "group": G}, "humidor": {"build": humidor, "group": G},
    "carafe": {"build": carafe, "group": G}, "bible": {"build": bible, "group": G},
}
