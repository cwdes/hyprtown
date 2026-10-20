# The Nordic flora

The conifers, birches and ground plants of the Nordic world, as glTF 2.0 binaries made in Blender by the scripts in
[`tools/blender/flora/`](../../../tools/blender/flora), and the foliage atlases they are cut from: the pine's and the
spruce's modelled needle by needle as real geometry and rendered by Cycles (`twigs.py`), the ground plants' blade by
blade and leaf by leaf the same way (`herbs.py`), the ground's painted (`textures.py`, `paint.py`); our own art: no downloads in them. **Do not edit the `.glb` or `.png` files by hand:
change a script and rebuild.** References: [`docs/reference/nordic/round2/`](../../../docs/reference/nordic/round2/README.md)
(`02`, `03`, `04`, `06`); preview renders: [`docs/images/nordic/flora/`](../../../docs/images/nordic/flora).

## Rebuild

```sh
tools/blender/flora/build.sh                       # the five atlases and every model (under a minute)
tools/blender/flora/build.sh --only pine_old_a,fern # just these (an atlas name, pine/spruce/plants/ground, repaints it)
tools/blender/flora/build.sh --no-textures         # the models only, keeping the atlases
tools/blender/flora/build.sh --sheet               # and the previews (Cycles on the CPU, a minute or two)
tools/import_assets.sh                             # let Godot import what changed
```

Blender 5.2 (`AGORA_BLENDER`, else `blender` on the `PATH`, else `~/.local/bin/blender`). Every random choice comes
from a fixed seed, so the same scripts give the same files byte for byte. The previews want the bark texture and the
overcast sky that `python3 tools/fetch_assets.py` fetches; work files go to `tools/blender/flora/.build/` (not
committed). Each model's triangle counts, height and spread are in `stats.json` (and printed as `FLORA <name>: ...`).

## Conventions

- **Metres, +Y up, the trunk's (or stems') base at the origin at ground level.** Trunks and stems run on 0.4 m
  below 0, so a tree set on a slope never shows a gap. Scale them by about ±25% when scattering; turn them freely
  about Y. **`pine_bent` leans to +X** (its leeward side): turn it so +X points downwind, away from open water.
- **Levels of detail are separate nodes at the origin:** `LOD0`, `LOD1`, `LOD2` for trees, `LOD0`, `LOD1` for plants.
  LOD0 is for up to about 35 m, LOD1 to about 120 m (it keeps LOD0's silhouette and mass), LOD2 beyond, and from
  above: it reads as a dense dark tree from the side, at 35 degrees down and straight down (lying rosette cards, or a
  conical tree's tiers as ragged textured cones, plus crossed standing cards).
- **Materials, by name only** (plain factors in the file; Godot puts the real ones on):
  - `bark`: UVs in metres (u round the trunk, 1 per metre of the tube's base circumference; v along it, 1 per
    metre), for a tiling photo bark such as Poly Haven's `pine_bark`.
  - `deadwood` (the snag): the same UVs; silver-grey, weathered.
  - `needles` (trees) and `foliage` (plants): UVs into the atlas (below), alpha cut-out at 0.5. Every card is
    meant to be drawn **from both sides**.
  - `stone` (`stones` only): no meaningful UVs; meant for a world-projected rock shader.
- **Vertex colours** (`COLOR_0`, linear values exactly as authored, stored as normalised 16-bit):
  - **r occlusion**: about 0.25 deep inside a crown to 1 on its outside, from the foliage's own density (marched up
    and out through LOD0's cards). LOD1 and LOD2 are darkened to LOD0's mean, so a tree doesn't brighten as it steps
    down. Plants: darker low and in the middle. Bark: darker low and under the crown. `litter` and `lichen`: 1, down
    to 0.78 toward the patch's edge.
  - **g wind weight**: 0 at the base, rising along trunks (to about 0.15 at the top) and limbs, up to 1 at twig and
    leaf tips; 0 throughout `litter` and `lichen`.
  - **b random** 0..1, one value per card (or per branch, or per tier face): for tint variation. On a pine's or a
    spruce's (or a birch's) `bark`: how much of the trunk's foot it is, 1 at the ground fading out a couple of metres up
    and on the roots (the shader lays the old, furrowed, mossy foot bark there).
  - **a**: on `bark`, how orange it is: a Scots pine's grey-brown furrowed lower trunk 0, its thin orange upper
    trunk and limbs 1 (a smooth ramp over a fifth of its height, from 45% on the old pines, 35% on the young one,
    30% on the bent one); spruce and juniper bark 0; on a birch's `bark`, how dark: its black foot 1, the white trunk 0, its thin limbs between. Everywhere
    else (needles, foliage, deadwood, stone) 1.
- **Limb pivots** (`TEXCOORD_2`, `TEXCOORD_3`; Godot reads them as `CUSTOM0`): every corner of a limb, its branches,
  twigs and tufts carries its limb's base (x, y, z in Godot's axes) and its flexibility (0 to 1; 0 on the trunk, the
  stubs and every plant), so the wind can turn the limb about its base as a rigid arm (`nordic_flora.gdshaderinc`
  `flora_limb()`). Pine, spruce and birch only.
- **Billboards** (`TEXCOORD_1`, Godot's `UV2`; DECISIONS 120): a pine's tufts, a birch's strands and a spruce's hanging
  curtains are cards that turn to the camera (`nordic_needles.gdshader`): every corner carries its offset from the
  card's middle in metres (x right, y up; x + 8 on a card that turns only about the vertical), and in the file the card
  faces +Z. Every other corner has (0, 0). Cards are cut to their cell's outline (an octagon, `<atlas>_cells.json`).
- **Normals**: tubes are smooth, and a trunk's foot is fluted over its roots (the normals follow the flutes). Every
  pine tuft, pine pad, spruce branch and birch twig group has a round normal of its own (`geom.Geo.card`'s `sphere`:
  out from a point a little under the pad's middle), taking about half of each card's normal, and a darker underside
  in its vertex occlusion, so each pad shades as a lit-on-top mass (research 5.3: per-clump hull normals). Cards' normals lean 60% toward the outside of the crown (away from the trunk, and
  up), so a crown shades as a volume, and every face is wound so its front is the side its normals face. A renderer
  that draws both sides flips the normal on the back: for foliage, keep the vertex normal there instead (or flip
  it back), or the far side of a crown shades dark. Tangents are exported (for the normal maps).

## The atlases (`textures/`)

Each atlas is `<name>_albedo.png` (RGBA, sRGB colour, straight alpha: cut out at 0.5; the colour is padded out into
the empty pixels so mipmaps don't fringe, and every cell has a clear margin) and `<name>_normal.png` (OpenGL, +Y up,
painted with each needle a little cylinder). `pine`, `spruce` and `birch` are 2048 x 2048 and rendered from modelled
twigs (`twigs.py`): the colour pass with the render's own ambient occlusion multiplied in (half of it), the camera-space
normals as the tangent-space normal map, and beside them `<atlas>_cells.json`, each cell's size in metres and its
outline (an 8-sided fence round its foliage, as fractions of the cell, v up). `plants` is 2048 x 4096, rendered from
modelled plants (`herbs.py`, the same three passes, the occlusion's reach a few centimetres): every grass blade a strip
folded along its midrib (lit on one half, shaded on the other) whose colour runs from a dark sheath through green to a
straw tip, dry and dead blades among them, every leaf and scale leaf its own little blade; its moss cell is painted.
`ground` is 1024 x 1024, painted.

| Atlas | Used by | Cells |
| --- | --- | --- |
| `pine` (2 x 2, rendered) | `pine_*` | 0 `pine_tuft_0`..`3` (its quarters: branch ends true to size, about 0.3 m, a whorl of five to seven shoots on last year's with older shoots at its base, seen from four sides: bristly bursts of needle brushes, needles 4 to 6.6 cm, stiff, blue-green with paler new growth; 2 is two ends side by side), 1 `pine_brush_0`..`3` (quarters: two to four of the year's shoots rising together, seen from the side), 2 clump (tufts gathered into a mound seen from the side, its foliage in the lower 78%), 3 rosette (branch ends seen from above, centred) |
| `birch` (2 x 2, rendered) | `birch_*` | spray (a branchlet arching out and over with its strands hanging), shoot (strands hanging side by side from a short twig), clump (branchlets arching up and out, strands hanging), rosette (branchlets radiating, seen from above): toothed ovate leaves 3 to 5 cm on short stalks, alternating along fine dark pendulous twigs, a tenth turning yellow |
| `spruce` (2 x 2, rendered) | `spruce_*` | frond (a flat spray, base at the bottom middle), curtain (a branch along the top with twigs hanging from it), clump (fronds stacked, dense), rosette (fronds radiating from the middle) |
| `plants` (4 x 4, cells 512 x 1024, rendered: each plant from the side, its base at the bottom middle) | the plants, `juniper` | 0 `heather` (sprigs in leaf: wiry red-brown stems hidden in short leafy shoots of scale leaves in four ranks, olive-bronze, paler tips), 1 `heather_dense` (the same in late flower: dull mauve bells, half gone over to rust), 2 `crowberry` (sprawling stems bristling with needle-like leaves, nearly black-green, a few black berries), 3 `fern` (a frond from above: pinnae of rounded pinnules angled down, a few browning), 4 `grass` (a tussock of 110 blades 2.8 to 4.8 mm wide, green drying to straw at the tips, a fifth dry, some dead and broken over), 5 `grass_dry` (the same mostly straw, two culms in seed), 6 `juniper` (a spray: needles in whorls of three, grey-green with a pale band, dusty blue berries), 7 `moss` (painted, opaque), 8 `bilberry` (green angled stems, toothed ovate leaves, a third turning crimson and orange, a few berries), 9 `lingonberry` (glossy dark rounded leaves crowding woody stems, red berries), 10 `hairgrass` (wavy hair-grass: a dense tuft of hair-fine leaves under wavy silvery panicles), 11 `sedge` (broad keeled leaves arching over, dark with brown tips, small brown spikes), 12 `fireweed` (three stems a metre high, crimson lanceolate leaves, pods split into white fluff), 13 `yarrow` (feathery leaves, flat heads of faded flowers), 14 `dwarfbirch` (zigzag dark twigs, small round toothed leaves turned red, orange and yellow), 15 `grass_seed` (culms with open straw panicles over a low tussock) |
| `ground` (2 x 2, cells 512 x 512, seen from above, each an irregular patch round its middle) | `litter`, `lichen` | 0 `litter_pine` (pine needles, often paired, rusty and grey-brown over dark duff, a twig or two, pine cones), 1 `litter_spruce` (short spruce needles, a twig, spruce cones), 2 `lichen_reindeer` (pale sage reindeer-lichen cushions), 3 `lichen_rosettes` (grey crust, leafy grey-green rosettes, yellow-green map lichen with thin black lines, a little orange) |

Needle cut-out cards thin out with distance as their mipmaps average the alpha away, and a mipmapped tuft's cut
outline is a rounded lobe: the trees draw a far card's alpha as the share of the pixel it covers (`soft_alpha`,
DECISIONS 120) rather than sharpening the cut-out.

## The impostors (`impostors/`)

Each tree's far level (`nordic_impostor.gdshader`, from 120 m): `<variant>_albedo.png` (8 x 8 frames over the sky's
half on a hemi-octahedral grid, 256 pixels each, 128 for the small trees; sRGB colour with the crown's occlusion,
straight alpha) and `_normal.png` (at half the size: model-space normals, 0..1), baked by `tools/bake_impostors.gd`
from LOD0 with the forest's own materials; `impostors.json` holds each one's sphere (middle and diameter). Rebake after
rebuilding the trees. The models' LOD2 now only casts the trees' shadows.

## The models

Triangles per level; heights are the model's own (scale them when scattering).

| Model | What | Height | LOD0 | LOD1 | LOD2 | Atlas |
| --- | --- | --- | --- | --- | --- | --- |
| `pine_old_a` | Mature Scots pine: a long clear bole, grey-brown, fluted over five or six roots at its foot, orange above; an open crown of crooked limbs forking into branches that end in flattish pads of tufts, sky between them | 18.25 m | 19955 | 3882 | 144 | pine |
| `pine_old_b` | Mature Scots pine, its leader forked near the top (flatter, broader crown) | 17.59 m | 23869 | 4116 | 144 | pine |
| `pine_young` | Young Scots pine: conical, a whorl of branches a year from about 1.5 m | 7.91 m | 11822 | 1466 | 62 | pine |
| `pine_bent` | Wind-bent skerry pine, leaning and bowed to **+X**, limbs long and low to leeward | 5.76 m | 5616 | 778 | 96 | pine |
| `pine_broad` | A skerry Scots pine in its prime: a shorter bole under a broad, flat-topped umbrella of pads (DECISIONS 96) | 14.21 m | 30649 | 4286 | 144 | pine |
| `pine_mound` | A low rounded pine shrub, pads from near the ground | 3.31 m | 12530 | 2282 | 144 | pine |
| `spruce_tall_a` | Norway spruce: narrow dark cone, branches sag and turn up, twigs hanging (comb form) | 20.75 m | 10707 | 1206 | 76 | spruce |
| `spruce_tall_b` | Norway spruce, lowest branches higher, more droop | 19.25 m | 8600 | 996 | 76 | spruce |
| `spruce_mid` | Norway spruce, middling | 10.84 m | 4117 | 616 | 76 | spruce |
| `spruce_small` | Young spruce, branches to the ground | 3.45 m | 804 | 158 | 76 | spruce |
| `birch_a` | Silver birch at a stand's edge: a slim white trunk, black and fissured at its foot (bark vertex alpha: how dark), a narrow oval crown of steep limbs arching over, hung with fine leafy twigs | 11.83 m | 9242 | 1726 | 120 | birch |
| `birch_b` | Silver birch, shorter and broader, leaning more | 8.61 m | 6032 | 1106 | 120 | birch |
| `snag` | Dead pine: silver-grey, snapped top, stubs and a few dead limbs (`deadwood`) | 11.0 m | 731 | 84 | 28 | none |
| `heather` | Calluna: a rounded cushion of 110 short sprigs about 0.9 m across, nearly half in late flower, a few sprawling out low round its rim and a few grass blades through it; dark inside and at its foot by how deep under the dome's surface a corner is | 0.36 m | 256 | 28 |  | plants |
| `crowberry` | Empetrum: an irregular low mat of three or four lobes, each a low mound with its own round normal, a few sprigs standing; dark inside with its own occlusion | 0.22 m | 222 | 16 |  | plants |
| `fern` | A fern's shuttlecock: eleven fronds rising from a crown and arching over, each a strip bent along its arch and twisted about its rachis | 0.49 m | 132 | 36 |  | plants |
| `grass` | A tussock: eighteen rendered fans of blades crossing at every angle and of varied heights, two culms in seed over it, a skirt of dry blades flopped out round its foot; one round normal, dark at its middle and foot | 0.56 m | 100 | 8 |  | plants |
| `hairgrass` | Wavy hair-grass: a low fine dark tuft with wavy silvery panicles | 0.3 m | 56 | 6 |  | plants |
| `sedge` | A sedge tussock: broad dark keeled leaves arching right over | 0.32 m | 52 | 6 |  | plants |
| `fireweed` | Fireweed in late September: a clone of tall crimson-leaved stems gone to fluff (six crossed cards of three stems) | 1.13 m | 24 | 6 |  | plants |
| `yarrow` | Yarrow: feathery leaves and stiff stems with flat faded flower heads | 0.41 m | 10 | 4 |  | plants |
| `dwarfbirch` | Dwarf birch: five dark stems spreading from the foot, clusters of red, orange and yellow leafy sprays along them, each with its own round normal, the bush dark inside | 0.6 m | 224 | 50 |  | plants |
| `moss` | A low cushion, irregular and lumpy, the opaque moss cell laid over it from above | 0.11 m | 98 | 7 |  | plants |
| `juniper` | Common juniper: five to seven grey stems rising and leaning out, each with five clusters of sprays along its upper two thirds, every cluster with its own round normal (lit on top, dark under), the bush dark inside with its own occlusion, sky between the clusters | 1.68 m | 740 | 138 |  | plants |
| `bilberry` | Bilberry: a loose upright little shrub of green stems and light leaves, a third turning crimson, shading as one mass | 0.29 m | 44 | 12 | | plants |
| `lingonberry` | Lingonberry: a low dense mat of glossy dark leaves with red berries, its sprays lying low | 0.1 m | 120 | 10 | | plants |
| `reindeer` | Reindeer lichen: a pale, lumpy cushion about 0.5 m across, the ground atlas's lichen laid over it | 0.08 m | 98 | 7 | | ground |
| `stones` | Four to six rounded cobbles, half sunk (`stone`) | 0.15 m | 480 | 120 | | |
| `litter` | Fallen needles with cones and a twig: an irregular patch about 1.2 m across (1.4 m of sheets) lying flat, all within 0.05 m of the ground | 0.04 m | 64 | 8 |  | ground |
| `lichen` | Lichen crusting bare rock: an irregular patch about 0.7 m across (0.8 m of sheets) lying flat, within 0.03 m of the rock | 0.02 m | 48 | 6 |  | ground |

Budgets: trees LOD0 at most 32000 triangles (the pines' tufts, DECISIONS 120), LOD1 4400, LOD2 260; plants LOD0 600 (juniper 800; grass and moss 200), LOD1 140;
`litter` 120 and 24, `lichen` 80 and 16.

`litter` and `lichen` lie flat, in the `foliage` material: each is a few sheets (2 x 2 quads in LOD0), each sheet a
layer of its own (5 and 4 mm apart, the lowest 8 and 3 mm above y = 0) tipped by at most a quarter of a degree, so
no two sheets cross or z-fight. Set them on the ground along its normal; on coarse or curved ground lift them a
centimetre or two, or give them a small depth offset, so the ground doesn't show through them far off.
