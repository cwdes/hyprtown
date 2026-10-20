#!/bin/bash
# The squint check (docs/ART_DIRECTION.md, The light and value hierarchy): in each render, blurred and in greyscale as the
# review sheets' squint row draws it, finds the brightest blob in the world (the largest patch within BAND of the
# brightest value, the backdrop left out where a sky mask is beside the render) and says whether it is warm, as a lit
# window, the `ask` lamp or a lantern is. A cool or neutral brightest blob (sky reflected in water, falls foam, mist on
# the rock, a white figure, a pale floor) outranks the places that matter, and the view is flagged.
#   tools/value_check.sh [--marked=DIR] render.jpg...
# Prints one line per render: VALUE <name> ok|FLAG luma=<0..1 at the blob> warm=<mean R-B, 0..255> at=<x%,y%> size=<%>
# and, with --marked, writes each render's squint copy with the blob boxed (green ok, red flagged) to DIR.
# The check is by colour, so it cannot tell a lit window from another warm thing (a lamp-lit deck, a warm sky at dusk);
# it catches the common failure, something cool or white being the brightest thing in the frame.
# Needs ImageMagick 7 (`magick`). Exit status 0 always: it reports, review_nordic.sh shows the flags.
BAND=0.9      # the blob: within this share of the brightest value
WARM=6        # warm enough: mean R-B over the blob, in 8-bit levels
SIZE=400x225  # the squint is judged at this size (the review sheets' 8 px blur at 800 wide is 4 px here)
BLUR=4
marked=""
files=()
for arg in "$@"; do
	case $arg in
		--marked=*) marked=${arg#*=} ;;
		*) files+=("$arg") ;;
	esac
done
[ -n "$marked" ] && mkdir -p "$marked"
work=$(mktemp -d "${TMPDIR:-/tmp}/value-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
for file in "${files[@]}"; do
	name=$(basename "$file" .jpg)
	magick "$file" -resize "$SIZE!" -blur "0x$BLUR" -depth 8 "$work/colour.png"
	magick "$work/colour.png" -grayscale Rec709Luma "$work/grey.png"
	# The backdrop left out where tools/shot.gd --skymask drew it (<render>.sky.png): the sky, the far ranges, the cloud
	# and the sky display are the field the world stands in, brighter by day than any window, as in every reference.
	# The sky display is exempt by the owner's decision (2026-10-08, DECISIONS 127: it stays bold), and the mask leaves it
	# out with the sky it hangs in (it has no collider), so it is never the blob judged here.
	# Grown by the blur, so the sky's light blurred over a roofline does not count either.
	sky="${file%.*}.sky.png"
	if [ -f "$sky" ]; then
		magick "$work/grey.png" \( "$sky" -resize "$SIZE!" -threshold 50% -morphology Dilate "Disk:$BLUR" -negate \) \
			-compose multiply -composite "$work/grey.png"
	fi
	top=$(magick "$work/grey.png" -format '%[fx:maxima]' info:)
	cut=$(awk -v t="$top" -v b="$BAND" 'BEGIN { printf "%.3f", t * b * 100 }')
	magick "$work/grey.png" -threshold "$cut%" "$work/mask.png"
	# The largest white component: its bounding box.
	box=$(magick "$work/mask.png" -define connected-components:verbose=true -define connected-components:exclude-header=true \
		-connected-components 8 null: | awk '/gray\(255\)|#FFFFFF|white/ { if ($4 > best) { best = $4; box = $2 } } END { print box }')
	if [ -z "$box" ]; then
		echo "VALUE $name FLAG (no blob found)"
		continue
	fi
	# Mean R-B and luma over the blob: the mask cropped to its box times the colour cropped alike, over the mask's mean.
	magick "$work/mask.png" -crop "$box" +repage "$work/blob.png"
	magick "$work/colour.png" -crop "$box" +repage "$work/blob.png" -compose multiply -composite "$work/lit.png"
	read -r share r b g <<< "$(magick "$work/blob.png" -format '%[fx:mean] ' info:; magick "$work/lit.png" -format '%[fx:mean.r] %[fx:mean.b] %[fx:mean.g]' info:)"
	read -r warm luma <<< "$(awk -v s="$share" -v r="$r" -v b="$b" -v g="$g" 'BEGIN { if (s <= 0) s = 1; printf "%.1f %.2f", (r - b) / s * 255, (0.2126 * r + 0.7152 * g + 0.0722 * b) / s }')"
	# Where it is, as shares of the frame: the box's centre and its area.
	IFS='x+' read -r bw bh bx by <<< "$box"
	at=$(awk -v x="$bx" -v y="$by" -v w="$bw" -v h="$bh" 'BEGIN { printf "%d%%,%d%%", (x + w / 2) / 4, (y + h / 2) / 2.25 }')
	size=$(awk -v w="$bw" -v h="$bh" 'BEGIN { printf "%.1f%%", w * h / 900 }')
	verdict=$(awk -v w="$warm" -v m="$WARM" 'BEGIN { print (w >= m) ? "ok" : "FLAG" }')
	echo "VALUE $name $verdict luma=$luma warm=$warm at=$at size=$size"
	if [ -n "$marked" ]; then
		colour=$([ "$verdict" = ok ] && echo '#3ccf6a' || echo '#ff3b30')
		magick "$work/grey.png" -fill none -stroke "$colour" -strokewidth 2 \
			-draw "rectangle $((bx - 2)),$((by - 2)) $((bx + bw + 1)),$((by + bh + 1))" -quality 90 "$marked/$name.jpg"
	fi
done
exit 0
