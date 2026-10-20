#!/bin/bash
# Before-and-after sheets for a look change, from two tools/review_nordic.sh runs (each with its own --out):
#   tools/compare_nordic.sh <before out> <after out> <sheet dir> <view>... [--light=both|overcast|dusk]
#                           [--before-label=BEFORE] [--after-label=AFTER]
# For each view, one sheet: per light a colour row (the reference image for a ref_* view, then the view before and
# after) and the same row squinted (greyscale, blurred 8 px: docs/LOOK_PLAYBOOK.md, Art-direction process), labelled
# in the game's own Chakra Petch. Writes <sheet dir>/<view>.jpg (a ref_ view without its prefix and number: ref_04_hall_
# exterior -> hall_exterior.jpg) and prints each path. Needs ImageMagick's magick.
cd "$(dirname "$0")/.." || exit 1
light=both
before_label=BEFORE
after_label=AFTER
args=()
for arg in "$@"; do
	case $arg in
		--light=*) light=${arg#*=} ;;
		--before-label=*) before_label=${arg#*=} ;;
		--after-label=*) after_label=${arg#*=} ;;
		-h|--help) sed -n '2,8p' "$0"; exit 0 ;;
		*) args+=("$arg") ;;
	esac
done
[ ${#args[@]} -ge 4 ] || { sed -n '2,8p' "$0"; exit 2; }
before=${args[0]}
after=${args[1]}
out=${args[2]}
views=("${args[@]:3}")
case $light in
	both) lights=(overcast dusk) ;;
	*) lights=("$light") ;;
esac
command -v magick > /dev/null || { echo "Needs ImageMagick's magick."; exit 1; }
mkdir -p "$out"
work=$(mktemp -d "${TMPDIR:-/tmp}/nordic-compare.XXXXXX")
trap 'rm -rf "$work"' EXIT
font=assets/fonts/chakra_petch/ChakraPetch-Regular.ttf
style=(-background '#1b1d1f' -fill '#e8e4dc' -pointsize 15 -font "$font")
for view in "${views[@]}"; do
	name=$view
	reference=""
	if [[ $view == ref_* ]]; then
		number=${view#ref_}
		number=${number%%_*}
		reference=$(ls docs/reference/nordic/round2/"$number"_*.jpg 2> /dev/null | head -1)
		name=${view#ref_??_}
	fi
	rows=()
	for l in "${lights[@]}"; do
		tiles=()
		[ -n "$reference" ] && tiles+=(-label "REFERENCE  $(basename "$reference")" "$reference")
		for side in before after; do
			dir=$before
			label=$before_label
			[ $side = after ] && dir=$after && label=$after_label
			file="$dir/shots/nordic_${view}_$l.jpg"
			[ -f "$file" ] && tiles+=(-label "$label  $view  ($l)" "$file")
		done
		[ ${#tiles[@]} -gt 2 ] || continue
		columns="$(( ${#tiles[@]} / 3 ))x1"
		magick montage "${tiles[@]}" -tile "$columns" -geometry 800x450+4+4 "${style[@]}" -quality 92 "$work/$view.$l.colour.jpg"
		squinted=()
		while [ ${#tiles[@]} -ge 3 ]; do
			made="$work/squint.$view.$l.${#squinted[@]}.jpg"
			magick "${tiles[2]}" -resize 800x450 -grayscale Rec709Luma -blur 0x8 -quality 90 "$made"
			squinted+=(-label "SQUINT" "$made")
			tiles=("${tiles[@]:3}")
		done
		magick montage "${squinted[@]}" -tile "$columns" -geometry 800x450+4+4 "${style[@]}" -quality 92 "$work/$view.$l.squint.jpg"
		rows+=("$work/$view.$l.colour.jpg" "$work/$view.$l.squint.jpg")
	done
	[ ${#rows[@]} -gt 0 ] || { echo "No renders of $view in $before or $after."; continue; }
	magick "${rows[@]}" -append -resize '1940x>' -quality 82 "$out/$name.jpg"
	echo "$out/$name.jpg"
done
