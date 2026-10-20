#!/bin/bash
# The agents' accent colours in the world, every look side by side (DECISIONS 262): the cast in a row on the post
# boardwalk (tools/previews/accents.gd), photographed front and back at 3 m (true size at 1440p and the game's 72°),
# at 7 m, and at 28 m across the water (true pixels, then enlarged 3x), in the overcast and at dusk; the council at
# 7 m. Writes one contact sheet per look and light, and a sheet setting the looks against each other.
#   tools/previews/accents.sh [out_dir] [looks]     # looks: "seam trim lit" (Nordic.ACCENT_LOOKS), "game" for the
#                                                   # game's own (a checkout without the looks: the before)
# REUSE=1 WORK=<folder> lays the sheets out again from an earlier run's photos; BEFORE=<folder> puts that run's "game"
# photos (rendered from a checkout without the looks, main before DECISIONS 262) on top of the comparison.
# Needs a real window (renders go through ~/.local/bin/gpu-slot when it is there), ImageMagick, and the baked world
# (tools/bake_environment.gd). Offline: AGORA_PORT=1.
cd "$(dirname "$0")/../.." || exit 1
out=${1:-docs/screenshots/look/accents}
looks=${2:-seam trim lit}
work=${WORK:-$(mktemp -d "${TMPDIR:-/tmp}/accents.XXXXXX")}
mkdir -p "$out" "$work"
slot=$(command -v gpu-slot || echo "$HOME/.local/bin/gpu-slot")
[ -x "$slot" ] || slot=""
font=$(fc-match -f '%{file}' 'sans' 2>/dev/null || true)
# The cameras, east of the row (accents.gd's FROM, TO, SPACING, SHIFT): the three groups at 3 m, the row at 7 and 28 m.
read -r -a cams < <(python3 - <<'EOF'
import math
fx, fz, tx, tz, deck, spacing, shift, count = 3.5, 0.5, 8.5, -12.0, 1.6, 1.1, -1.65, 7
L = math.hypot(tx - fx, tz - fz); ax, az = (tx - fx) / L, (tz - fz) / L; ex, ez = -az, ax
mx, mz = (fx + tx) / 2 + ax * shift, (fz + tz) / 2 + az * shift
eye = deck + 1.55
def cam(s, d, ty, fov=72):
    bx, bz = mx + ax * s, mz + az * s
    return "%.3f,%.3f,%.3f>%.3f,%.3f,%.3f@%d" % (bx + ex * d, eye, bz + ez * d, bx, ty, bz, fov)
k = lambda i: (i - (count - 1) / 2) * spacing
print(cam(k(1), 3, deck + 1.0), cam(k(4), 3, deck + 1.0), cam(k(6), 3, deck + 1.0),
      cam(0, 7, deck + 0.95), cam(0, 28, deck + 0.9))
EOF
)
render() { # name, size, facing, row, cameras...
	local name=$1 size=$2 facing=$3 row=$4; shift 4
	# REUSE=1 with WORK=<an earlier run's folder>: lay the sheets out again from its photos.
	[ -n "${REUSE:-}" ] && [ -f "$work/${name}_$(($# - 1))_dusk.png" ] && return
	local args=() look_arg=()
	for c in "$@"; do args+=("--cam=${c//>/ > }"); done
	[ "$look" != game ] && look_arg=(--accent="$look")
	AGORA_PORT=1 XDG_DATA_HOME=${XDG_DATA_HOME:-$work/xdg} $slot tools/run_godot.sh 400 "$work/$name.log" --path . --disable-vsync \
		--script tools/shot.gd -- --window=1280x720 --size="$size" --scene=res://scenes/nordic_environment.scn \
		--build=res://tools/previews/accents.gd "${look_arg[@]}" --facing="$facing" --row="$row" \
		--light=overcast,dusk --quality=ultra --still --out="$work/$name" --sheet=none --seconds=1.0 --wait=90 "${args[@]}"
	[ -f "$work/${name}_$(($# - 1))_dusk.png" ] || { echo "no pictures for $name: $work/$name.log"; exit 1; }
}
label() { # image, width, title -> stdout path
	magick "$1" +repage -resize "$2"x -gravity north -background '#202224' -splice 0x34 ${font:+-font "$font"} -pointsize 21 \
		-fill '#e8e8e8' -annotate +0+6 "$3" "$1.lab.png"
	echo "$1.lab.png"
}
crop() { # image, geometry, scale -> stdout path (the scale by pixel repetition: true pixels, larger)
	magick "$1" +repage -crop "$2" +repage -filter point -resize "$3" "$1.$2.png"
	echo "$1.$2.png"
}
# Where the row stands in the pictures: at 7 m (2560x1440) and at 28 m, and the upper bodies at 3 m (1080x1440).
ROW7=1520x430+520+470
ROW28=320x110+1120+655
UPPER=1080x640+0+250
title() { [ "$1" = game ] && echo "before (main)" || echo "$1"; }
file() { [ "$1" = game ] && echo before || echo "$1"; }
for look in $looks; do
	for facing in front back; do
		render "${look}_${facing}_near" 1080x1440 "$facing" cast "${cams[0]}" "${cams[1]}" "${cams[2]}"
		render "${look}_${facing}_far" 2560x1440 "$facing" cast "${cams[3]}" "${cams[4]}"
	done
	render "${look}_council" 2560x1440 front council "${cams[3]}"
	for light in overcast dusk; do
		w="$work/${look}_$light"
		magick "$work/${look}_front_near_0_$light.png" "$work/${look}_front_near_1_$light.png" "$work/${look}_front_near_2_$light.png" +append +repage "$w.nf.png"
		magick "$work/${look}_back_near_0_$light.png" "$work/${look}_back_near_1_$light.png" "$work/${look}_back_near_2_$light.png" +append +repage "$w.nb.png"
		magick "$(label "$w.nf.png" 1400 "3 m, front: Genesis, Mason, Mailman | Analyst, you, a desk agent | a created agent")" \
			"$(label "$w.nb.png" 1400 "3 m, back (same order, turned away)")" \
			"$(label "$(crop "$work/${look}_front_far_0_$light.png" $ROW7 100%)" 1400 "7 m, front")" \
			"$(label "$(crop "$work/${look}_back_far_0_$light.png" $ROW7 100%)" 1400 "7 m, back")" \
			\( "$(label "$(crop "$work/${look}_front_far_1_$light.png" $ROW28 300%)" 700 "28 m across the water, front (true pixels x3)")" \
			   "$(label "$(crop "$work/${look}_back_far_1_$light.png" $ROW28 300%)" 700 "28 m, back (x3)")" +append \) \
			"$(label "$(crop "$work/${look}_council_0_$light.png" $ROW7 100%)" 1400 "the council at 7 m: Plato, Aristotle, Nietzsche, Grant, Rockefeller, Contrarian, Deployer, Toolmaker")" \
			-append +repage -gravity north -background '#202224' -splice 0x48 ${font:+-font "$font"} -pointsize 28 -fill '#ffffff' \
			-annotate +0+8 "Accent look: $(title "$look"), $light" -quality 76 "$out/$(file "$look")_$light.jpg"
		echo "SHEET $out/$(file "$look")_$light.jpg"
	done
done
# The looks against each other, a row each (BEFORE=<an earlier run's folder> adds its "game" photos, the before, on top):
# the upper bodies at 3 m from the front, and the row at 28 m from the front and from behind.
for light in overcast dusk; do
	rows=()
	for entry in ${BEFORE:+$BEFORE:game} $(for look in $looks; do echo "$work:$look"; done); do
		dir=${entry%%:*} look=${entry##*:}
		[ -f "$dir/${look}_front_near_1_$light.png" ] || continue
		magick "$(crop "$dir/${look}_front_near_0_$light.png" $UPPER 100%)" "$(crop "$dir/${look}_front_near_1_$light.png" $UPPER 100%)" \
			+append -resize x380 "$dir/${look}_$light.cmp_near.png"
		magick "$dir/${look}_$light.cmp_near.png" "$(crop "$dir/${look}_front_far_1_$light.png" $ROW28 300%)" \
			"$(crop "$dir/${look}_back_far_1_$light.png" $ROW28 300%)" -resize x330 +append -resize 1800x \
			-gravity northwest -background '#202224' -splice 0x34 ${font:+-font "$font"} -pointsize 22 -fill '#ffffff' \
			-annotate +10+5 "$(title "$look"):  3 m front (Genesis, Mason, Mailman, Analyst, you, a desk agent)  |  28 m front (x3)  |  28 m back (x3)" \
			"$dir/${look}_$light.cmp.png"
		rows+=("$dir/${look}_$light.cmp.png")
	done
	[ ${#rows[@]} -gt 1 ] || continue
	magick "${rows[@]}" -append +repage -gravity north -background '#202224' -splice 0x48 ${font:+-font "$font"} -pointsize 28 \
		-fill '#ffffff' -annotate +0+8 "The accent looks side by side, $light" -quality 78 "$out/compare_$light.jpg"
	echo "SHEET $out/compare_$light.jpg"
done
echo "WORK $work"
