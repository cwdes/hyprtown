#!/bin/bash
# The motion review (docs/research/case_studies_life.md action 22): stills can't judge motion or sound, so this films
# each judging view for a few seconds, camera still, the world going on as in the game (tools/film_view.gd under
# Godot's Movie Maker: every frame at a fixed 30 fps, the ambience recorded with it), and for each view writes
#   <out>/<view>_<light>.mp4          the clip (960 wide, with its sound)
#   <out>/<view>_<light>_strip.jpg    six frames across the clip in a row, a second and a half apart
#   <out>/<view>_<light>.gif          (with --gif) a small looping GIF
# and a table, <out>/motion.md: per view, how much of the picture moves (the mean frame-to-frame change, and the share
# of the frame that changes noticeably over a second, measured by ffmpeg) and how loud it is (EBU R128, LUFS, at the
# "?" sheet's default ambience), with the checklist to judge by eye beside it:
#   - something moves at three scales (the far: cloud, mist, water; the middle: trees, gulls, the boat; the near: grass,
#     flame, ripples);
#   - a living event at least every 30 s on a walk (a gull lifting, a call, a creak, a fish ring);
#   - nothing moves that claims work (helpers, lamps, screens move only for records).
#   tools/review_motion.sh [--views=Arrival,Hall,Jetty,Falls,Overview] [--light=overcast|dusk|both] [--seconds=8]
#                          [--out=DIR] [--gif] [--quality=ultra] [--size=1280x720] [--walk=METRES]
#                          [--force=fish,eagle,boat,traces,chimes] [--panel=builder]
#                          [--weather=clear|drizzle|rain|clearing|changing] [--weather-from=STAGE] [--weather-blend=SECONDS]
#                          [--track=correspondent[:metres]] [--brisk] [--seed=N] [--demo=turn:builder]
#                          [--server [--mail-setup=ADDRESS]]
# --server films against the Agora server on AGORA_PORT, which must be a throwaway --fake one (never the live 8765): the
# agents at the work it reports (tools/seed_work_demo.py starts some; docs/images/nordic/working/). --mail-setup saves
# that address in the Mailman's setup form on camera, so the desk reads the sample mailbox.
# --track follows that body (a contractor id) with the camera, --brisk shortens everyone's pauses (the movement
# review: tools/film_view.gd); the clips are named <view>_<light>_<track>.
# --walk walks the camera that far toward the view (tools/film_view.gd --walk), carrying the player with it: the
# bodies that notice you turn to it, and its footsteps sound (life_notice, life_notice_post: walk up to Builder).
# --force makes the rare things happen in the clip (a fish jumping ahead of the camera, the eagle, the far boat).
# --weather films it in that weather (scripts/nordic/weather.gd: a stage held, soaked as it would be, or the Changing
# cycle), the clips named <view>_<light>_<weather>; --weather-from=STAGE starts there and blends into --weather;
# --weather-blend=SECONDS shortens the weather's blends (with
# --weather=changing, a change happening within the clip).
# Needs a real window, ffmpeg and ImageMagick; on a shared machine, a GPU slot helper (gpu-slot) if one is installed. Offline (AGORA_PORT=1).
cd "$(dirname "$0")/.." || exit 1
. tools/godot_path.sh
views=Arrival,Hall,Jetty,Falls,Overview,interior_home_living
light=overcast
seconds=8
out=""
gif=false
quality=ultra
size=1280x720
walk=0
force=""
panel=""
weather=""
blend=""
from=""
track=""
brisk=""
seed=""
demo=""
server=""
mailsetup=""
for arg in "$@"; do
	case $arg in
		--views=*) views=${arg#*=} ;;
		--light=*) light=${arg#*=} ;;
		--seconds=*) seconds=${arg#*=} ;;
		--out=*) out=${arg#*=} ;;
		--gif) gif=true ;;
		--quality=*) quality=${arg#*=} ;;
		--size=*) size=${arg#*=} ;;
		--walk=*) walk=${arg#*=} ;;
		--force=*) force=${arg#*=} ;;
		--panel=*) panel=${arg#*=} ;;
		--weather=*) weather=${arg#*=} ;;
		--weather-blend=*) blend=${arg#*=} ;;
		--weather-from=*) from=${arg#*=} ;;
		--track=*) track=${arg#*=} ;;
		--brisk) brisk=--brisk ;;
		--seed=*) seed=${arg#*=} ;;
		--demo=*) demo=${arg#*=} ;;
		--server) server=--server ;;
		--mail-setup=*) mailsetup=${arg#*=} ;;
		-h|--help) sed -n '2,20p' "$0"; exit 0 ;;
		*) echo "Unknown option $arg (--help)"; exit 2 ;;
	esac
done
command -v ffmpeg > /dev/null || { echo "Needs ffmpeg."; exit 1; }
command -v magick > /dev/null || { echo "Needs ImageMagick's magick."; exit 1; }
port=1
if [ -n "$server" ]; then
	port=${AGORA_PORT:-}
	case $port in ""|8765) echo "--server films only a throwaway --fake server: set AGORA_PORT to its port (never 8765)."; exit 2 ;; esac
fi
case $light in
	both) lights=(overcast dusk) ;;
	overcast|dusk) lights=("$light") ;;
	*) echo "--light is overcast, dusk or both."; exit 2 ;;
esac
[ -z "$out" ] && out=$(mktemp -d "${TMPDIR:-/tmp}/nordic-motion.XXXXXX")
mkdir -p "$out"
out=$(cd "$out" && pwd)
warm=2
table="$out/motion.md"
{
	echo "| View | Light | Mean change (of 255) | Moving share | Loudness (LUFS) | Peak (dBTP) |"
	echo "|---|---|---|---|---|---|"
} > "$table"
IFS=, read -r -a names <<< "$views"
for view in "${names[@]}"; do
	for l in "${lights[@]}"; do
		base="$out/${view}_$l${from:+_$from}${weather:+_$weather}${track:+_${track%%:*}}${demo:+_${demo//:/_}}"
		echo "Filming $view ($l, ${seconds}s)..."
		rm -rf "$base.frames"
		AGORA_PORT=$port tools/run_godot.sh 900 "$base.log" --path . --resolution 640x360 --write-movie "$base.avi" --fixed-fps 30 \
			--script tools/film_view.gd -- --view="$view" --seconds="$seconds" --light="$l" --quality="$quality" --warm=$warm \
			--size="$size" --frames="$base.frames" --walk="$walk" --force="$force" --panel="$panel" \
			${weather:+--weather=$weather} ${blend:+--weather-blend=$blend} ${from:+--weather-from=$from} \
			${track:+--track=$track} $brisk ${seed:+--seed=$seed} ${demo:+--demo=$demo} $server ${mailsetup:+--mail-setup=$mailsetup}
		if ! grep -q '^FILM DONE' "$base.log" || [ ! -s "$base.avi" ] || [ ! -s "$base.frames/0000.jpg" ]; then
			echo "  did not film: $base.log"
			continue
		fi
		# The clip: the frames drawn at --size, 960 wide, with the movie's sound from after the warm-up.
		ffmpeg -v error -y -framerate 30 -i "$base.frames/%04d.jpg" -ss $warm -i "$base.avi" -map 0:v -map 1:a -shortest \
			-vf scale=960:-2 -c:v libx264 -crf 26 -preset slow -pix_fmt yuv420p -c:a aac -b:a 96k -movflags +faststart "$base.mp4"
		rm -rf "$base.frames"
		# Six frames a second and a half apart, in a row.
		frames=()
		for k in 0 1 2 3 4 5; do
			at=$(awk -v k=$k -v s="$seconds" 'BEGIN { printf "%.2f", 0.3 + k * (s - 0.6) / 5 }')
			ffmpeg -v error -y -ss "$at" -i "$base.mp4" -frames:v 1 -vf scale=480:-2 "$base.f$k.jpg"
			frames+=("$base.f$k.jpg")
		done
		magick "${frames[@]}" +append -quality 82 "${base}_strip.jpg"
		rm -f "${frames[@]}"
		if $gif; then
			ffmpeg -v error -y -i "$base.mp4" -vf "fps=12,scale=480:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=96[p];[b][p]paletteuse=dither=bayer" "$base.gif"
		fi
		# How much moves: the mean change between frames (whole frame), and the share of pixels that change by more than
		# 6 levels over a second.
		mean=$(ffmpeg -v error -i "$base.mp4" -vf "format=gray,tblend=all_mode=difference,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f null - 2> /dev/null \
			| awk -F= '/YAVG/ { s += $2; n++ } END { if (n) printf "%.2f", s / n; else print "?" }')
		share=$(ffmpeg -v error -i "$base.mp4" -vf "fps=1,format=gray,tblend=all_mode=difference,lutyuv=y='if(gt(val,6),255,0)',signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f null - 2> /dev/null \
			| awk -F= '/YAVG/ { s += $2; n++ } END { if (n) printf "%.1f%%", s / n / 255 * 100; else print "?" }')
		loud=$(ffmpeg -hide_banner -nostats -i "$base.mp4" -af ebur128=peak=true -f null - 2>&1 | awk '/Summary/ { s = 1 } s && /I:/ { i = $2 } s && /Peak:/ { p = $2 } END { printf "%s %s", i, p }')
		echo "| $view | $l${weather:+ ($weather)} | $mean | $share | ${loud% *} | ${loud#* } |" >> "$table"
		rm -f "$base.avi"
	done
done
echo "Motion review: $out"
cat "$table"
