# The Nordic props

The things that make the Nordic world lived in: deck furniture, lanterns, firewood, planters, crates and oars by the
water, cairns along the paths, and inside the homes their furniture, plants, lamps, tools, books and instruments. They
are glTF 2.0 binaries made in Blender by the scripts in [`tools/blender/props/`](../../../tools/blender/props), on top
of the buildings' kit ([`tools/blender/nordic_kit.py`](../../../tools/blender/nordic_kit.py)), and a paper atlas painted
by the same scripts (our own art: no downloads, no fonts in it). **Do not edit the `.glb`, `.jpg` or `.json` files by
hand: change a script and rebuild.** References: [`docs/reference/nordic/round2/`](../../../docs/reference/nordic/round2/README.md)
(`03`, `05`, `06`, `07`); the sheet: [`docs/images/nordic/props/sheet.jpg`](../../../docs/images/nordic/props/sheet.jpg).

## Rebuild

```sh
tools/blender/props/build.sh                     # the atlas and every prop (about ten seconds)
tools/blender/props/build.sh bench cairn         # just these, or a group: outdoor, lodge, workshop, mail, library
tools/blender/props/build.sh --no-atlas          # keep the painted atlas
tools/blender/props/build.sh --sheet             # and the sheet (Cycles on the CPU, a minute or two)
tools/blender/props/build.sh --list              # the props and their groups
tools/import_assets.sh                           # let Godot import what changed
tools/run_tests.sh nordic_interiors_test nordic_test
```

Blender 5.2.2 LTS (`$BLENDER`, else `blender` on the `PATH`, else `~/.local/bin/blender`). Every random choice comes from
a fixed seed: the same scripts give the same files. The sheet wants the textures and the overcast sky that
`python3 tools/fetch_assets.py` fetches; its work files go to `tools/blender/props/.build/` (not committed). Each prop's
triangles, bounds, collider and markers are in `stats.json` (and printed as `PROPS <name>: ...`).

## Conventions

- **Metres, Y up, the front facing -Z** (where you sit, a shelf's open side, a drawer's face, a lantern's glass), the
  **origin at the centre of the footprint on the floor** (y = 0). Two exceptions, said in the table: the door lantern's
  origin is its wall plate (on the wall's face, the lantern out along -Z), and the cable tray's is the tray's underside
  (its hanger rods reach up 0.6 m to the ceiling).
- **Tilts:** the scripts build in this Y-up frame, so `Matrix.Rotation(a, 4, "X")` with a **positive** `a` leans a
  part's top **back** (+Z, away from where you sit) and a negative one leans it forward. A backrest, a back cushion or
  a pillow propped against one leans back (DECISIONS 104: the lounge chair's, the deck chair's, the sofas', the
  armchair's and the desk chair's had the sign the other way and leaned at the sitter); a lounge chair's sling seat
  tilts its front up with a negative angle. Seating measures a prop's backrest on its mesh
  (`scripts/seating/seat_spots.gd` `backrest()`), so a sitter's back lies on it.
- **Colliders** come in the file where a prop is solid (furniture, crates, the barrel, the firewood, the cart, the
  canoe's rack, cairns): `Collision-colonly`, which Godot imports as a `StaticBody3D` with a trimesh shape. Small things
  (lanterns, books, tools, what stands on a table) have none.
- **Markers:** `Marker_Light` where a lamp, lantern or candle's light belongs (the files carry the glowing glass, shade
  or flame, never a light).
- **Normals:** smooth with face-area weighted normals, edges sharper than 40 degrees kept sharp: a box stays a box, a
  cushion's rounded edges blend into its flat faces.
- **Triangles:** furniture 300 to 4,000 (a stocked shelf or a kitchen run at the top), small things 30 to 600. They are
  drawn merged (below), so a room or a deck of them is a handful of draw calls; the outdoor sites get levels of detail
  when they are merged at bake time (`Mesher.with_lods`), so the props carry none of their own.
- **Static:** nothing here moves or stands for work under way. Instruments' screens are dark glass; the unfinished parts
  are parts lying on a bench. The mail room's lit pigeonholes come only from the mail desk's counts (AGENTS.md).

## Materials

Every surface uses a material named in [`../materials/materials.json`](../materials/materials.json): the buildings' own
(`nordic_oak`, `nordic_concrete`, `nordic_timber_black`, `nordic_deck`, `nordic_steel_black`, `nordic_glass`, ...) and
the props' (`nordic_wool`, `nordic_wool_dark`, `nordic_linen`, `nordic_leather`, `nordic_walnut`, `nordic_oiled`,
`nordic_granite`, `nordic_bark`, `nordic_brass`, `nordic_iron`, `nordic_ceramic`, `nordic_stoneware`, `nordic_rope`,
`nordic_paper`, `nordic_kraft`, the glows `nordic_lantern`, `nordic_shade` and `nordic_flame`, ...). As for the
buildings, the files carry plain glTF factors and UVs at real scale (one UV unit is one tile of the material's photograph);
`scripts/nordic/props.gd` puts the photographed CC0 surfaces on in Godot (`BuildingMaterials.photographed()`), and
the wool and linen are the blue-grey `rough_linen` photograph tinted a soft warm grey (wool), charcoal (dark wool) and
pale (linen), and the oak's orange photograph is tinted towards a light Nordic oak (the references keep grey concrete,
pale oak and black steel, the warmth in the lamps). **`nordic_atlas`** is the paper atlas,
`textures/atlas.jpg` (2048 x 2048, sRGB, imported as a 3D texture), its cells in `textures/atlas.json` (pixels, row 0 at
the top): 96 book spines (cloth and leather, raised bands and gilt rules, titles and authors in a small built-in
lettering: capitals drawn as anti-aliased strokes, no font), 16 covers, page edges (cream, white, aged, gilt), parchment, a birch pegboard and an old globe
(equirectangular). The Godot books (`scripts/nordic/interiors/books.gd`) use the same atlas.

## Using them

```gdscript
# In an interior (scripts/nordic/interiors/): merged into the room's own mesh, a surface per material.
Kit.place_prop(m, boxes, "sofa", Vector3(-9, 0, -4.55), PI)      # turned to face +Z; its collider box into `boxes`
Kit.prop_lights(self, m)                                         # a soft light at each Marker_Light placed

# Anywhere else (the outdoor sites, at bake time: scripts/nordic/outdoor_props.gd, placed from Layout.anchors()
# into Props/<Site> and Grants/Jetty/Props, docs/NORDIC_LAYOUT.md): a batch.
const PropBatch = preload("res://scripts/nordic/prop_batch.gd")
var batch := PropBatch.new()
batch.add("deck_chair", Transform3D(Basis(Vector3.UP, 0.4), Vector3(3, 0, -9)))
batch.commit(parent, "DeckProps")     # one MeshInstance3D; batch.lights, batch.collider(parent)
```

## The props

Triangles are the visible meshes'. The sheet shows them all.

| Group | Prop | Triangles | What |
| --- | --- | --- | --- |
| outdoor | `deck_chair` | 816 | Low lounge chair (03): oiled frame on runners, deep grey wool seat and back |
| | `lounge_sofa` | 1,480 | Low outdoor sofa, 2.1 m, two loose pillows |
| | `side_table` | 288 | Round black steel side table, 0.5 m |
| | `low_table` | 528 | Low slatted table, 1.1 x 0.6 m |
| | `deck_lantern` | 288 | Square black lantern for a deck or table, frosted glass lit warm; `Marker_Light` |
| | `door_lantern` | 248 | Lantern on a wall bracket by a door (origin: the wall plate); `Marker_Light` |
| | `firewood_stack` | 1,960 | Split pine stacked between black timber end frames, 1.5 m, for under the eaves |
| | `planter` | 596 | Board-formed concrete planter of low dry grasses, 1.2 m |
| | `grass_pot` | 434 | Dark stoneware pot of grass |
| | `rope_coil` | 1,040 | A coil of hemp rope lying flat |
| | `fish_crate` | 852 | Slatted raw-timber crate with floats and line, stackable |
| | `creel` | 840 | Lobster creel: slatted base, hoops, netting |
| | `oars` | 496 | A pair of oars lying side by side, 2.4 m |
| | `canoe_rack` | 1,816 | A painted canvas canoe, 4.6 m, upside down on a black timber rack |
| | `handcart` | 2,068 | Two-wheeled oak and iron handcart on its stand |
| | `bench` | 484 | Weathered three-plank bench on black steel frames, 1.8 m |
| | `stepping_stone` | 80 | A flat granite stepping stone |
| | `rain_barrel` | 1,058 | Oak barrel with iron hoops, lid and brass tap |
| | `cairn`, `cairn_small` | 400, 240 | Flat stones stacked as a path marker, 0.38 / 0.22 m |
| | `stove_flue` | 204 | A sauna stove's black flue and rain cap (origin: its collar on the roof) |
| lodge | `sofa`, `sofa_dark` | 7,044 each | Deep low sofa on four turned, splayed oak legs and an oak frame: an upholstered base, back and rounded arms, three plump seat and three back cushions (`pillow()`: rounded, their faces swelling), throw pillows, a throw over an arm |
| | `armchair` | 3,420 | Soft wool tub chair on turned, splayed oak legs, a plump loose cushion, a linen pillow |
| | `lounge_chair` | 816 | Oak frame, slung leather seat and back |
| | `coffee_table` | 2,392 | Low oak table, its top's corners and edge rounded, turned splayed legs, a shelf |
| | `rug` | 1,052 | Wool rug with a woven border and fringe, 3 x 2.2 m |
| | `bookshelf` | 2,228 | Tall open oak bookcase stocked with atlas books, vases, bowls, boxes |
| | `dining_table`, `dining_chair` | 332, 644 | Long oak table; oak chair with a spindle back and linen seat |
| | `kitchen_island`, `kitchen_counter` | 944, 4,212 | Black timber block with a concrete top, sink and tap; a wall run with a hob and an open shelf |
| | `bar_stool` | 400 | Oak and steel counter stool |
| | `plant_tree`, `plant_floor`, `plant_pot` | 1,244, 284, 392 | Olive tree, fiddle-leaf fig, trailing plant |
| | `floor_lamp`, `table_lamp` | 736, 280 | Brass and linen; `Marker_Light` |
| | `vase_branches`, `bowl`, `book_stack` | 420, 192, 30 | Decor |
| workshop | `parts_shelf` | 3,580 | Steel shelving stocked with bins, boxes, spools and coils (05) |
| | `parts_bins`, `spools` | 392, 592 | A row of parts bins two tiers high; spools of wire and a coil, for a shelf |
| | `pegboard` | 1,184 | Birch pegboard (the atlas's) in an oak frame with hand tools |
| | `tool_chest` | 568 | Rolling powder-coated tool chest |
| | `cable_tray` | 570 | Ladder cable tray, 3 m, with cables, on hanger rods (origin: the tray's underside) |
| | `bench_instrument`, `microscope`, `printer_3d`, `vise`, `soldering_station` | 284 to 602 | Bench instruments and small machines, screens dark |
| | `part_arm`, `part_board`, `part_frame` | 652, 376, 612 | Unfinished parts lying on a bench |
| | `shop_stool` | 328 | Round oak seat on a steel frame |
| mail | `sorting_desk` | 1,540 | Stamp and sorting desk: blotter, brass stamp rack, ink pad, letter scale, pens, twine, blank paper |
| | `side_cabinet` | 336 | Pale oak sideboard, drawers over doors, brass pulls |
| | `archive_boxes`, `paper_stack` | 336, 244 | Lidded kraft boxes with labels; reams of blank paper |
| | `library_ladder` | 544 | Rolling oak library ladder, 3.5 m, brass hooks and wheels |
| | `basket_scrolls` | 864 | A woven basket of rolled maps (07) |
| library | `globe` | 1,716 | The atlas's old globe on a walnut tripod, brass meridian |
| | `armillary` | 1,752 | Brass rings round a small globe on a turned walnut stand |
| | `candelabra`, `candles`, `brass_lamp` | 620, 336, 212 | Lit candles and a brass reading lamp; `Marker_Light` |
| | `scrolls`, `book_stack_tall` | 614, 50 | Scrolls, one unrolled; a stack of old books |
| | `library_ladder_tall` | 616 | The library ladder, 4.45 m |
| home | `desk` | 564 | Writing desk (DECISIONS 103): a thick oak top on black steel sled frames, a slim drawer, a leather pad, a cable tray; the sitter's side -Z |
| | `desk_chair` | 2,176 | Swivel desk chair: a five-star base on casters, a leather seat, an oak shell back with a leather cushion, oak arms |
| | `desk_lamp` | 352 | Black steel architect's lamp leaning out over a desk; `Marker_Light` |
| | `record_cabinet` | 2,650 | Low oak cabinet of records standing in four bays (sleeves on the atlas), a turntable, a stack of sleeves, a plant |
| | `bar_cabinet` | 1,368 | Walnut drinks cabinet on brass feet: bottles, glasses and a bowl on a brass tray |
| council | `council_chair` | 948 | The council's klismos (DECISIONS 191): pale oak sabre legs curving out front and back, a broad back rail bent round the sitter, a leather cushion |
| | `council_chair_owner` | 1,220 | The owner's klismos at the head of the table: walnut, a taller back rail with a bronze roundel, arms |
| | `council_table` | 3,108 | The round table, 3 m: a walnut top, a marble roundel in a bronze ring, a bronze disc at each of its seven places, a pedestal of honed concrete |
| | `council_lectern` | 352 | An oak reading desk on a cross foot, an open book on its sloping top |
| | `council_lamp` | 2,832 | A bronze hoop of twelve lamp cups hung on three rods 4.1 m long (origin: the hoop's middle); `Marker_Light` |
| | `council_tripod` | 780 | A bronze lampstand after the Greek lampadarion, three legs on paw feet, its flame at 1.5 m; `Marker_Light` |
| eras | `kline` | 2,524 | The Athenian corner (DECISIONS 195): a couch on turned legs of the Greek kind, a wool mattress with a Tyrian-purple border, a bolster, a raised fulcrum; a lounge seat |
| | `trapeza` | 480 | The low three-legged table with paw feet pulled up to the kline |
| | `capsa` | 1,684 | A round leather scroll box with its lid leaning against it, papyrus rolls standing in it |
| | `krater` | 2,924 | A bell krater, black gloss with the figured band in the clay's red, on a marble stand |
| | `kylix` | 600 | A stemmed cup, black gloss with a red band, two handles |
| | `oil_lamp` | 300 | A clay lamp with one nozzle, lit; `Marker_Light` |
| | `wax_tablet` | 332 | A diptych of waxed boards and a bronze stylus |
| | `specimen_table` | 1,818 | Aristotle's table of specimens: a nautilus, scallops, a sea urchin, a tortoise shell, a starfish, a cuttlebone, a tablet of notes |
| | `scroll_nidi` | 2,332 | Pigeonholes of scrolls, their ends toward the room |
| | `writing_table` | 420 | Nietzsche's plain pine writing table with one drawer |
| | `cafe_chair` | 984 | A bentwood café chair after Thonet's No. 14, caned; a seat |
| | `writing_ball` | 2,652 | The Malling-Hansen writing ball of 1882: 52 keys on pistons over a brass hemisphere, a curved paper carriage, a wooden base |
| | `notebooks` | 188 | A short stack of cloth notebooks and a pencil |
| | `kerosene_lamp` | 652 | A brass lamp with a glass font and chimney, lit; `Marker_Light` |
| | `walking_stick` | 112 | A walking stick with a crook, leaning |
| | `campaign_desk` | 904 | Grant's folding field desk: a leather-topped box with pigeonholes and brass corners on crossed legs |
| | `camp_chair` | 556 | A folding camp chair with a canvas seat and back; a seat |
| | `camp_stool` | 104 | A folding tripod stool with a leather seat; a stool |
| | `field_chest` | 436 | A wooden chest with iron straps and a hasp |
| | `map_board` | 652 | A field map (the James and the roads, red and blue pins along the lines) on a board on an easel |
| | `tin_lantern` | 384 | A pierced tin candle lantern, lit; `Marker_Light` |
| | `dispatch_case` | 276 | A flat leather dispatch case with a brass buckle |
| | `cigar_box` | 268 | A cedar cigar box, open, cigars in it |
| | `camp_screen` | 564 | A three-leaf canvas screen in a wooden frame |
| | `telegraph_key` | 160 | A telegraph key on a wooden base |
| | `coffee_pot` | 414 | A tin coffee pot and cup |
| | `rolltop_desk` | 1,980 | Rockefeller's oak roll-top desk, its tambour up, pigeonholes and papers inside |
| | `swivel_chair` | 814 | A wooden swivel chair with a spindle back on an iron column; a seat that turns |
| | `ledger` | 380 | A large account book open on the desk (the room letters it Ledger A) |
| | `stock_ticker` | 992 | A stock ticker under a glass dome on an iron stand, its tape spilling into a basket |
| | `iron_safe` | 570 | An iron safe with a brass dial, handle and pinstripes |
| | `barrister_bookcase` | 1,308 | A stacked bookcase with glass fronts, full of books |
| | `sample_barrel` | 572 | A small oak sample barrel with iron hoops |
| | `kerosene_can` | 216 | A tin kerosene can with a spout and a wire handle |
| | `chess_table` | 4,868 | The Contrarian's chess table: a bare king-and-pawn endgame, the captured pieces along the edges, Capablanca's Chess Fundamentals open beside the board |
| | `slate` | 484 | A slate in an oak frame with one chalked curve, a steep power law |
| | `card_rack` | 532 | A rack of nineteen numbered index cards, one turned face-down |
| | `skis` | 640 | A pair of cross-country skis and poles leaning on the wall |
| | `camp_table` | 1,192 | The Deployer's folding camp table: a rugged field laptop, a paper map with pins and red string, a worn paperback |
| | `wax_bench` | 476 | A ski waxing bench with a ski clamped in it, an iron and a block of glide wax |
| | `bee_frame` | 388 | A honeybee frame in a glass-fronted case on the wall |
| | `hard_case` | 364 | A rugged equipment case on the floor |
| | `home_computer` | 2,632 | An early home computer of the 1980s, unbranded: a beige keyboard unit, a monochrome monitor with green text on its disk drive |
| | `snowboard` | 792 | A snowboard leaning against a wall |
| | `shop_counter` | 364 | A shop counter with a wooden cash drawer half open and a brown-paper parcel tied with string |
| | `tool_board` | 1,096 | A pegboard of hand tools, each outlined in chalk where it hangs |
| | `trust_gauge` | 156 | A small battery-shaped gauge on a desk, its bar at half charge |
| | `plain_desk` | 264 | A plain pine desk |
| *The club round the studies (DECISIONS 195, round three)* | `club_chair` | 3,024 | A deep oxblood leather club chair, rolled arms, a loose cushion, short mahogany feet |
| | `bankers_lamp` | 344 | A banker's lamp: a cased green glass shade on brass, lit |
| | `wall_sconce` | 304 | A brass wall sconce with a small silk shade glowing warm |
| | `club_screen` | 1,840 | A tall four-leaf folding screen: black lacquer, a gilt line, oxblood leather panels |
| | `low_bookcase` | 802 | A low mahogany bookcase to the dado, two shelves of books |
| | `humidor` | 320 | A mahogany cigar humidor with a hygrometer in its lid (Grant's) |
| | `carafe` | 548 | A carafe of water and its tumbler on a small tray (Rockefeller's) |
| | `bible` | 396 | A black leather family Bible, gilt edges, a red ribbon (Rockefeller's) |

## Licences

All geometry and the atlas are made by the scripts in this repository. The photographs the materials use in Godot are
CC0 from [Poly Haven](https://polyhaven.com) (listed in `assets/manifest.json`, fetched by `tools/fetch_assets.py`, never
committed): `rough_linen`, `brown_leather`, `walnut_veneer`, `pine_bark`, `gray_rocks`, and the buildings' own.
