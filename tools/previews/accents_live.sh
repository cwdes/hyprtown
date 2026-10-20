#!/bin/bash
# The live world's four agents by their colours (DECISIONS 262, 264): tools/shot.gd --world opens the game's own world,
# tools/previews/accents_live.gd stands Genesis, the Mason, the Mailman and the Analyst in a row on the
# post boardwalk wearing exactly what the game gives them, and the cameras east of the row photograph them from the
# front and from behind: 3 m on each, 10 m and 25 m on the row (2560x1440, the owner's vertical fov 80), and close
# three-quarter views of the shoulders. Overcast and dusk. Writes contact sheets: near_<light>.jpg (3 m), far_<light>.jpg
# (10 and 25 m, the 25 m views enlarged by pixel repetition) and close.jpg; with BEFORE=<an earlier run's photo folder>
# (rendered from main) each sheet sets that run above this one.
#   tools/previews/accents_live.sh <out_dir> [work_dir]      # REUSE=1: lay the sheets out again from work_dir's photos
# Needs a real window (through ~/.local/bin/gpu-slot when it is there), ImageMagick and the baked world
# (tools/bake_environment.gd). Offline: AGORA_PORT=1; XDG_DATA_HOME is kept apart unless set.
cd "$(dirname "$0")/../.." || exit 1
out=${1:?out dir}
work=${2:-$(mktemp -d "${TMPDIR:-/tmp}/accents_live.XXXXXX")}
mkdir -p "$out" "$work"
slot=$(command -v gpu-slot || echo "$HOME/.local/bin/gpu-slot")
[ -x "$slot" ] || slot=""
font=$(fc-match -f '%{file}' 'sans' 2>/dev/null || true)
names=(Genesis Mason Mailman Analyst)
# The cameras (accents_live.gd's FROM, TO, SPACING, SHIFT). The fov's thousandths carry the facing: .001 the row turned
# away. rows: 3 m on each agent, then 10 m and 25 m on the middle, front then back; close: 1.25 m on each, a little
# above the shoulders, front then back.
cameras() {
	python3 - "$1" <<'EOF'
import math, sys
fx, fz, tx, tz, deck, spacing, shift, n = 3.5, 0.5, 8.5, -12.0, 1.6, 1.3, -1.65, 4
L = math.hypot(tx - fx, tz - fz); ax, az = (tx - fx) / L, (tz - fz) / L; ex, ez = -az, ax
mx, mz = (fx + tx) / 2 + ax * shift, (fz + tz) / 2 + az * shift
heights = [2.2, 1.8, 1.75, 1.76]
out = []
for back in (0, 1):
    def cam(s, d, ty, side=0.0, ey=deck + 1.7, fov=80):
        bx, bz = mx + ax * s, mz + az * s
        return "%.3f,%.3f,%.3f>%.3f,%.3f,%.3f@%.3f" % (bx + ex * d + ax * side, ey, bz + ez * d + az * side, bx, ty, bz,
                                                     fov + back / 1000.0)
    for k in range(n):
        s = (k - (n - 1) / 2) * spacing
        if sys.argv[1] == "close":
            out.append(cam(s, 1.1, deck + heights[k] * 0.8, side=0.6, ey=deck + heights[k] * 0.95, fov=45))
        else:
            out.append(cam(s, 3, deck + 1.1))
    if sys.argv[1] != "close":
        out.append(cam(0, 10, deck + 1.0))
        out.append(cam(0, 25, deck + 0.95))
print(" ".join(out))
EOF
}
render() { # name, mode, lights
	[ -n "${REUSE:-}" ] && return
	local args=() cams
	read -r -a cams < <(cameras "$2")
	for c in "${cams[@]}"; do args+=("--cam=${c//>/ > }"); done
	AGORA_PORT=1 XDG_DATA_HOME=${XDG_DATA_HOME:-$work/xdg} $slot tools/run_godot.sh 1400 "$work/$1.log" --path . --disable-vsync \
		--max-fps 40 --script tools/shot.gd -- --window=1280x720 --size=2560x1440 --world \
		--build=res://tools/previews/accents_live.gd --light="$3" --quality=ultra --still --out="$work/$1" --sheet=none \
		--seconds=0.4 --wait=45 "${args[@]}"
	grep -q "SHOTS DONE" "$work/$1.log" || { echo "no pictures for $1: $work/$1.log"; exit 1; }
}
render rows rows overcast,dusk
render close close overcast,dusk
caption() { # image, text -> stdout path
	magick "$1" -background '#202224' -gravity northwest -splice 0x30 ${font:+-font "$font"} -pointsize 20 -fill '#e8e8e8' \
		-annotate +8+5 "$2" "$1.cap.png"
	echo "$1.cap.png"
}
near() { # folder, light, label -> a strip of the four at 3 m, front then back
	local tiles=()
	for back in 0 1; do
		for k in 0 1 2 3; do
			magick "$1/rows_$((back * 6 + k))_$2.png" -crop 640x760+960+330 +repage -resize 300x "$work/n_$back$k.png"
			tiles+=("$work/n_$back$k.png")
		done
	done
	magick "${tiles[@]}" +append "$work/near_$3_$2.png"
	caption "$work/near_$3_$2.png" "$3 · 3 m · front: ${names[*]} · back: ${names[*]}"
}
far() { # folder, light, label -> 10 m and 25 m, front and back
	local tiles=()
	for back in 0 1; do
		magick "$1/rows_$((back * 6 + 4))_$2.png" -crop 700x350+930+530 +repage -resize 760x "$work/f10_$back.png"
		magick "$1/rows_$((back * 6 + 5))_$2.png" -crop 260x130+1150+645 +repage -filter point -resize 760x "$work/f25_$back.png"
		tiles+=("$work/f10_$back.png" "$work/f25_$back.png")
	done
	magick "${tiles[@]}" +append "$work/far_$3_$2.png"
	caption "$work/far_$3_$2.png" "$3 · 10 m front | 25 m front (x2.9) | 10 m back | 25 m back (x2.9)"
}
close() { # folder, light, label -> each agent's shoulders, front and back
	local tiles=()
	for back in 0 1; do
		for k in 0 1 2 3; do
			magick "$1/close_$((back * 4 + k))_$2.png" -crop 1400x1300+580+0 +repage -resize 400x "$work/c_$back$k.png"
			tiles+=("$work/c_$back$k.png")
		done
	done
	magick "${tiles[@]:0:4}" +append "$work/c_front.png"
	magick "${tiles[@]:4:4}" +append "$work/c_back.png"
	magick "$work/c_front.png" "$work/c_back.png" -append "$work/close_$3_$2.png"
	caption "$work/close_$3_$2.png" "$3 · the shoulders at 1.25 m, front and back ($2)"
}
for light in overcast dusk; do
	for part in near far; do
		rows=()
		[ -n "${BEFORE:-}" ] && rows+=("$($part "$BEFORE" "$light" before)")
		rows+=("$($part "$work" "$light" "${LABEL:-after}")")
		magick "${rows[@]}" -append -strip -quality 84 "$out/${part}_$light.jpg"
		echo "SHEET $out/${part}_$light.jpg"
	done
done
rows=()
for light in overcast dusk; do
	[ -n "${BEFORE:-}" ] && [ -f "$BEFORE/close_0_$light.png" ] && rows+=("$(close "$BEFORE" "$light" before)")
	rows+=("$(close "$work" "$light" "${LABEL:-after}")")
done
magick "${rows[@]}" -append -resize 2000x -strip -quality 84 "$out/close.jpg"
echo "SHEET $out/close.jpg"
