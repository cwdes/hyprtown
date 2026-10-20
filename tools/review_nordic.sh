#!/bin/bash
# One command to judge the Nordic world against its references (docs/NORDIC_LAYOUT.md, Checking it):
#   tools/review_nordic.sh [--light=overcast|dusk|both] [--quality=fast|high|ultra] [--group=ref,vista,route,interior,detail,cast,sky,views|all]
#                          [--out=DIR] [--size=1600x900] [--grants=all|charter|none] [--no-bench] [--sheets-only]
# Bakes the Nordic world if it is missing or older than what it is built from, photographs the chosen groups of named
# views (tools/nordic_views.gd) in the game's own world (tools/shot.gd --world: offline, everyone held still, the
# interiors, forest and cast as the game adds them) at 1600 x 900 as small JPEGs, and builds contact sheets with
# ImageMagick: for every ref_* view the reference image and the render(s) side by side, labelled, with the same row
# again in greyscale (value) and greyscale blurred (squint) under it, and one labelled sheet per other group, each with
# a squinted copy (<group>_squint.jpg; ref_all_squint.jpg for the references). Then the squint check
# (tools/value_check.sh): in every view of the world from outside, whether the brightest blob in the world (the sky
# and the far ranges left out by shot.gd's --skymask) is warm, a window or a lamp, as the light and value hierarchy in
# docs/ART_DIRECTION.md asks; value_check.jpg boxes it in each squinted view and the flagged views are printed. Then
# times the six baked views (tools/bench.gd). Prints the sheets' paths.
# Defaults: both lights, ultra, every group, a new folder under $TMPDIR, the charter's grant architecture and a made-up
# draft's formwork (--grants=all; tools/shot.gd). Needs a real window (it opens on the agents' hidden workspace) and
# `magick`. A few minutes on the RX 9070 XT. --sheets-only rebuilds the sheets from the renders already in --out.
cd "$(dirname "$0")/.." || exit 1
. tools/godot_path.sh
light=both
quality=ultra
group=all
out=""
size=1600x900
grants=all
bench=true
render=true
for arg in "$@"; do
	case $arg in
		--light=*) light=${arg#*=} ;;
		--quality=*) quality=${arg#*=} ;;
		--group=*) group=${arg#*=} ;;
		--out=*) out=${arg#*=} ;;
		--size=*) size=${arg#*=} ;;
		--grants=*) grants=${arg#*=} ;;
		--no-bench) bench=false ;;
		--sheets-only) render=false; bench=false ;;
		-h|--help) sed -n '2,14p' "$0"; exit 0 ;;
		*) echo "Unknown option $arg (--help)"; exit 2 ;;
	esac
done
command -v magick > /dev/null || { echo "Needs ImageMagick's magick."; exit 1; }
case $light in
	both) lights=(overcast dusk) ;;
	overcast|dusk) lights=("$light") ;;
	*) echo "--light is overcast, dusk or both."; exit 2 ;;
esac
[ -z "$out" ] && out=$(mktemp -d "${TMPDIR:-/tmp}/nordic-review.XXXXXX")
mkdir -p "$out/shots" "$out/sheets"
out=$(cd "$out" && pwd)
started=$SECONDS

if $render; then
	# 1. The baked world, if it is missing or older than any script, Nordic asset, the seed or the bake tool.
	scene=scenes/nordic_environment.scn
	if [ ! -f "$scene" ] || [ -n "$(find scripts assets/nordic data/world_seed.json tools/bake_environment.gd -newer "$scene" -print -quit)" ]; then
		echo "Baking the Nordic world (missing or older than its sources)..."
		tools/import_assets.sh > "$out/import.log" 2>&1
		if ! "$GODOT" --headless --path . --script tools/bake_environment.gd > "$out/bake.log" 2>&1; then
			echo "The bake failed: $out/bake.log"
			exit 1
		fi
	fi

	# 2. The renders: <out>/shots/nordic_<view>_<light>.jpg.
	echo "Rendering --group=$group in ${lights[*]} at $size, $quality..."
	tools/run_godot.sh 900 "$out/shots.log" --path . --script tools/shot.gd -- --world --grants="$grants" \
		--size="$size" --quality="$quality" --sheet=none --format=jpg --jpg-quality=0.8 --out="$out/shots/nordic" \
		--group="$group" --light="$light" --skymask
	code=$?
	grep -E '^(NOVIEW|NOFLOOR|SCRIPT ERROR|ERROR|TIMEOUT)' "$out/shots.log" | grep -v 'leaked at exit\|PagedAllocator' | head -20
	if [ $code -ne 0 ] || ! grep -q '^SHOTS DONE' "$out/shots.log"; then
		echo "The renders did not finish (exit $code): $out/shots.log"
		exit 1
	fi
elif ! grep -q '^SHOTS DONE' "$out/shots.log" 2> /dev/null; then
	echo "--sheets-only needs a finished review in --out ($out/shots.log)."
	exit 1
fi

# The views rendered, in order, each once.
views=()
while read -r path; do
	name=$(basename "$path" .jpg)
	name=${name#nordic_}
	name=${name%_overcast}
	name=${name%_dusk}
	[[ " ${views[*]} " == *" $name "* ]] || views+=("$name")
done < <(sed -n 's/^SHOT //p' "$out/shots.log")
shot() {  # view, light -> the render, or nothing
	local file="$out/shots/nordic_$1_$2.jpg"
	[ -f "$file" ] && echo "$file"
}
group_of() {  # view -> its sheet
	case $1 in
		ref_*) echo ref ;;
		route_*) echo route ;;
		interior_*) echo interior ;;
		detail_*) echo detail ;;
		cast_*) echo cast ;;
		sky_*) echo sky ;;
		vista_*) echo vista ;;
		*) echo views ;;
	esac
}
style=(-background '#1b1d1f' -fill '#e8e4dc' -pointsize 15)
# Plain, readable labels in the game's own sans-serif (Chakra Petch, in the repository, so every machine draws the same
# sheets); else a sans-serif ImageMagick knows (its default can be a serif or a script face).
font=assets/fonts/chakra_petch/ChakraPetch-Regular.ttf
[ -f "$font" ] || font=$(magick -list font 2> /dev/null | sed -n 's/^ *Font: \(DejaVu-Sans\|Adwaita-Sans\|Liberation-Sans\|Helvetica\|Arial\)$/\1/p' | head -1)
[ -n "$font" ] && style+=(-font "$font")
sheets=()
# The value check (the squint test: docs/LOOK_PLAYBOOK.md, Art-direction process): a copy of each picture in greyscale
# ("value", Rec. 709 luma) or greyscale and blurred ("squint", 8 px at the tile's size, so only the big shapes and
# where the light gathers remain). value_tiles <value|squint> <tile size> <-label text file>... fills `valued` with
# the same labelled tiles made so, under $out/value.
mkdir -p "$out/value"
value_tiles() {
	local kind=$1 geometry=$2 label file made
	shift 2
	valued=()
	while [ $# -ge 3 ]; do
		label=$2
		file=$3
		shift 3
		made="$out/value/$kind.$(basename "$(dirname "$file")").$(basename "$file" .jpg).jpg"
		if [ "$kind" = squint ]; then
			magick "$file" -resize "$geometry" -grayscale Rec709Luma -blur 0x8 -quality 90 "$made"
		else
			magick "$file" -resize "$geometry" -grayscale Rec709Luma -quality 90 "$made"
		fi
		valued+=(-label "${kind^^}  $label" "$made")
	done
}

# 3a. Every ref view beside its reference, one sheet each, and all of them on one sheet.
rows=()
squints=()
for view in "${views[@]}"; do
	[ "$(group_of "$view")" = ref ] || continue
	number=${view#ref_}
	number=${number%%_*}
	reference=$(ls docs/reference/nordic/round2/"$number"_*.jpg 2> /dev/null | head -1)
	tiles=()
	[ -n "$reference" ] && tiles+=(-label "REFERENCE  $(basename "$reference")" "$reference")
	for l in "${lights[@]}"; do
		file=$(shot "$view" "$l")
		# A view judged in a light of its own (a lamp at dusk) has only that one.
		[ -n "$file" ] && tiles+=(-label "RENDER  $view  ($l)" "$file")
	done
	[ ${#tiles[@]} -gt 2 ] || continue
	sheet="$out/sheets/$view.jpg"
	columns="$(( ${#tiles[@]} / 3 ))x1"
	# The colour row, then the same pictures as values (greyscale) and squinted (greyscale, blurred), each its own row.
	magick montage "${tiles[@]}" -tile "$columns" -geometry 800x450+4+4 "${style[@]}" -quality 92 "$out/value/$view.colour.jpg"
	value_tiles value 800x450 "${tiles[@]}"
	magick montage "${valued[@]}" -tile "$columns" -geometry 800x450+4+4 "${style[@]}" -quality 92 "$out/value/$view.value.jpg"
	value_tiles squint 800x450 "${tiles[@]}"
	magick montage "${valued[@]}" -tile "$columns" -geometry 800x450+4+4 "${style[@]}" -quality 92 "$out/value/$view.squint.jpg"
	magick "$out/value/$view.colour.jpg" "$out/value/$view.value.jpg" "$out/value/$view.squint.jpg" -append -quality 82 "$sheet"
	sheets+=("$sheet")
	rows+=("$out/value/$view.colour.jpg")
	squints+=("$out/value/$view.squint.jpg")
done
if [ ${#rows[@]} -gt 0 ]; then
	# All the references and renders in colour on one sheet, and all of them squinted on another.
	magick "${rows[@]}" -append -resize '1800x>' -quality 80 "$out/sheets/ref_all.jpg"
	magick "${squints[@]}" -append -resize '1800x>' -quality 80 "$out/sheets/ref_all_squint.jpg"
	sheets=("$out/sheets/ref_all.jpg" "$out/sheets/ref_all_squint.jpg" "${sheets[@]}")
fi

# 3b. One labelled sheet per other group (the lineup also on the cast's), each view in each light side by side.
for which in views vista route interior detail cast sky; do
	tiles=()
	for view in "${views[@]}"; do
		[ "$(group_of "$view")" = "$which" ] || [ "$which/$view" = cast/ref_10_cast ] || continue
		for l in "${lights[@]}"; do
			file=$(shot "$view" "$l")
			[ -n "$file" ] && tiles+=(-label "$view  ($l)" "$file")
		done
	done
	[ ${#tiles[@]} -gt 0 ] || continue
	columns=$(( ${#lights[@]} == 2 ? 4 : 3 ))
	sheet="$out/sheets/$which.jpg"
	magick montage "${tiles[@]}" -tile "${columns}x" -geometry 560x315+3+3 "${style[@]}" -quality 80 "$sheet"
	sheets+=("$sheet")
	# The same sheet squinted (value_tiles), to judge where the eye lands in each view.
	value_tiles squint 560x315 "${tiles[@]}"
	sheet="$out/sheets/${which}_squint.jpg"
	magick montage "${valued[@]}" -tile "${columns}x" -geometry 560x315+3+3 "${style[@]}" -quality 80 "$sheet"
	sheets+=("$sheet")
done

# 3c. The squint check (tools/value_check.sh; docs/ART_DIRECTION.md, The light and value hierarchy): in every view
# looking at the world from outside, is the brightest blob in the world (the backdrop left out) warm, a window or a lamp?
# A sheet of the squinted views with that blob boxed (green warm, red not), and the flagged views printed. Close-ups of a
# material (detail_*, and the ground's and the trees' judging views, ground_* and trees_*) are not views of the world and
# have no window by design: they are left out, as the interiors are.
checked=()
for view in "${views[@]}"; do
	case $view in
		interior_*|detail_*|ground_*|trees_*|cast_*|plate_*|sky_*|ref_01_*|ref_05_*|ref_07_*|ref_10_*|Plan) continue ;;
	esac
	for l in "${lights[@]}"; do
		file=$(shot "$view" "$l")
		[ -n "$file" ] && checked+=("$file")
	done
done
if [ ${#checked[@]} -gt 0 ]; then
	tools/value_check.sh --marked="$out/value/check" "${checked[@]}" > "$out/value_check.txt"
	tiles=()
	while read -r _ name verdict rest; do
		tiles+=(-label "$verdict  ${name#nordic_}  $rest" "$out/value/check/$name.jpg")
	done < "$out/value_check.txt"
	magick montage "${tiles[@]}" -tile 4x -geometry 400x225+3+3 "${style[@]}" -pointsize 11 -quality 85 "$out/sheets/value_check.jpg"
	sheets+=("$out/sheets/value_check.jpg")
fi

# 4. Frame times for the six baked views, as tools/bench.gd measures them.
if $bench; then
	echo "Timing the six baked views (tools/bench.gd -- --quality=$quality)..."
	tools/run_godot.sh 300 "$out/bench.log" --path . --resolution 2560x1440 --script tools/bench.gd -- --quality="$quality"
	sed -n '/^BENCH /,$p' "$out/bench.log" | grep -v '^\(WARNING\|ERROR\|   at:\)' | sed 's/^/  /'
fi

if [ -f "$out/value_check.txt" ]; then
	echo
	echo "Squint check: $(grep -c ' ok ' "$out/value_check.txt") of $(wc -l < "$out/value_check.txt") views have a warm brightest blob; flagged:"
	grep ' FLAG' "$out/value_check.txt" | sed 's/^VALUE nordic_/  /'
fi
echo
echo "Sheets ($(( SECONDS - started )) s; renders in $out/shots):"
for sheet in "${sheets[@]}"; do
	echo "  $sheet"
done
