#!/bin/sh
# Mac-side checks of render.awk and loop.sh's scheduling against a fixed forecast:
#   sh extensions/dashboard/check.sh      (prints "ok")
# Run it with sh or dash, not zsh.
cd "$(dirname "$0")" || exit 1
# The fixture's place is at UTC+1 and "now" is Wednesday 4 November 2026.
# at D H M = the epoch D days after that Wednesday at H:M local time.
at() { echo $((1793746800 + $1 * 86400 + $2 * 3600 + $3 * 60)); }
fixture() {
    printf 'latitude,longitude,elevation,utc_offset_seconds,timezone,timezone_abbreviation\r\n48.2,16.37,181.0,3600,Europe/Vienna,GMT+1\r\n\r\n'
    printf 'time,temperature_2m (C),weather_code (wmo code),relative_humidity_2m (%%),is_day (),apparent_temperature (C),wind_speed_10m (km/h)\n2026-11-04T20:45,7.6,61,80,0,4.6,12.4\n\n'
    printf 'time,temperature_2m (C),weather_code (wmo code),precipitation_probability (%%),is_day ()\n'
    awk 'BEGIN { for (h = 0; h < 48; h++) printf "2026-11-%02dT%02d:00,-3.6,999,,%d\n", 4 + int(h / 24), h % 24, (h % 24 >= 7 && h % 24 < 17) }'
    printf '\ntime,weather_code (wmo code),temperature_2m_max (C),temperature_2m_min (C),precipitation_probability_max (%%),precipitation_sum (mm),sunrise (iso8601),sunset (iso8601)\n'
    printf '2026-11-04,3,9.0,2.0,40,0.3,2026-11-04T06:45,2026-11-04T16:31\n2026-11-05,0,11.0,3.0,0,0.0,,\n'
    awk 'BEGIN { for (d = 6; d <= 13; d++) printf "2026-11-%02d,63,12.0,5.0,37,16.2,,\n", d }'
}
# The layout's own 600x800 units, so the numbers below read like the ones in render.awk.
render() { awk -v place=Vienna -v batt=87 "$@" -f render.awk; }
fail=0
expect() { printf '%s\n' "$1" | grep -qF -- "$2" || { echo "missing: $2"; fail=1; }; }
same() { [ "$1" = "$2" ] || { echo "$3: got $1, want $2"; fail=1; }; }

# Today, drawn at 20:52 from a forecast fetched at 20:52.
out=$(fixture | render -v stale=0 -v epoch="$(at 0 20 52)" -v fetched="$(at 0 20 52)")
expect "$out" "S|600|800"
expect "$out" "T|B|22|20|300|42||Vienna"
expect "$out" "||87%"
expect "$out" "R|493|50|20|9|B"            # 87% of the 24 px battery bar
expect "$out" "R|20|74|560|1|B"           # rule above the tabs
expect "$out" "T|B|22|20|300|86|c|Today"       # active tab is bold, tabs split the width
expect "$out" "T|R|22|300|20|86|cg|10 days"    # inactive tab is grey
expect "$out" "|g|Updated 20:52"          # the Kindle's clock (UTC) + 3600 s
expect "$out" "T|B|124|199|240|158||8°"    # 7.6 rounds up; icon + temp centred left of the Today column
expect "$out" "I|rain-160|43|130"          # current code 61
expect "$out" "|cg|Feels like 5° · Humidity 80%"
expect "$(fixture | sed "s/T20:45,7.6/T20:45,-12.3/" | render -v epoch="$(at 0 20 52)")" "T|B|105|160|240|167||-12°"  # shrinks to fit
expect "$out" "||9° / 2°"
expect "$out" "|g|40% rain · 12 km/h"
expect "$out" "||11° / 3°"                 # tomorrow uses tomorrow's values
expect "$out" "|g|0% rain"
expect "$out" "|cg|21:00"                  # first slot after 20:52
expect "$out" "|c|-4°"                     # negative temperatures round away from zero
expect "$out" "I|storm-48|"                # unknown codes >= 95 count as storms
expect "$out" "|cg|-"                      # missing rain chance
expect "$out" "T|B|110|20|400|542|c|4"     # big day number
expect "$out" "R|20|360|560|1|B"          # single rules between widgets, no boxes
expect "$out" "R|20|532|560|1|B"
# The days of the week across the very top, Monday to Sunday, as a row of boxes with a
# border round it and between the days: a black slab with a white box painted into it for
# each day. Today's is left black, its name bold and white; Saturday's and Sunday's are grey.
# The row is laid out in the checklist's 920 units on every screen (here 600 wide, so
# scaled down), and the forecast starts under it.
expect "$out" "R|21|5|558|25|B"
expect "$out" "R|22|7|78|22|W"
expect "$out" "T|R|16|21|499|8|c|Mon"
expect "$out" "T|B|16|180|340|8|ci|Wed"
expect "$out" "R|420|7|79|22|GRAYC"
expect "$out" "R|500|7|78|22|GRAYC"
expect "$out" "T|R|16|499|21|8|c|Sun"
same "$(printf '%s\n' "$out" | grep -c '^T|[RB]|16|[0-9]*|[0-9]*|8|c')" 7 "seven days of the week on the forecast"
same "$(printf '%s\n' "$out" | grep -c '|ci|')" 1 "one of them marked"
same "$(printf '%s\n' "$out" | grep -c '^R|[0-9]*|7|[0-9]*|22|')" 6 "today's box is not painted over: it stays black"
sat=$(fixture | render -v epoch="$(at 3 12 0)")
expect "$sat" "T|B|16|420|101|8|ci|Sat"
same "$(printf '%s\n' "$sat" | grep -c GRAYC)" 1 "on a Saturday only Sunday is grey: today's black comes first"
# The row is in the same place, to the pixel, on the forecast's two tabs and on the
# checklist, at any screen size: only its marked day can differ.
row() { grep -B2 -e GRAYC -e '|c|Mon$' -e '|c|Sun$' | grep -v -e '^--' -e '|c|Fri$'; }  # the slab, Monday's box and name, the weekend's
for size in "600 800" "920 1240" "1072 1448"; do
    set -- $size
    a=$(fixture | render -v W="$1" -v H="$2" -v epoch="$(at 0 12 0)" | row)
    same "$(fixture | render -v W="$1" -v H="$2" -v epoch="$(at 0 12 0)" -v tab=10d | row)" "$a" "the days row on the 10 days tab at $1x$2"
    same "$(fixture | render -v W="$1" -v H="$2" -v epoch="$(at 0 12 0)" -v tab=morning | row)" "$a" "the days row on the checklist at $1x$2"
    same "$(printf '%s\n' "$a" | grep -c .)" 8 "the row's slab, Monday, Friday's box and the weekend at $1x$2"
done
case "$out" in *"I|boy-"*|*"I|girl-"*) echo "no children on the forecast unless it is told who they are"; fail=1 ;; esac
# Under the date the two children: each one's face, or what a finished checklist got them
# that day (won1, won2): an avatar in the face's place, a friend to the right of the face.
# The pictures are the checklist's own files: 144 and 128 of its 920 units, here 94 and 83.
children() { fixture | render -v epoch="$(at 0 20 52)" -v kid1=boy-curly-hair -v kid2=girl-original-hairstyle "$@"; }
kids=$(children -v reward1=boy-ninja -v reward2=unicorn -v won1=1 -v won2=1)
expect "$kids" "I|boy-ninja-94|113|684"
expect "$kids" "I|girl-original-hairstyle-94|393|684"
expect "$kids" "I|unicorn-83|489|697"
case "$kids" in *"I|boy-curly-hair-"*) echo "an avatar won takes the face's place on the forecast too"; fail=1 ;; esac
lost=$(children -v reward1=boy-ninja -v reward2=unicorn)
expect "$lost" "I|boy-curly-hair-94|113|684"
expect "$lost" "I|girl-original-hairstyle-94|393|684"
case "$lost" in *ninja*|*unicorn*) echo "an unfinished checklist shows the faces alone"; fail=1 ;; esac
one=$(children -v reward1=dragon -v reward2=unicorn -v won1=1)
expect "$one" "I|boy-curly-hair-94|113|684"
expect "$one" "I|dragon-83|209|697"
case "$one" in *unicorn*) echo "each child's reward is her own to win"; fail=1 ;; esac
same "$(children -v won1=1 -v won2=1 | grep -c '^I|boy-\|^I|girl-')" 2 "finished on a day without a reward listed: the faces"
expect "$out" "||November"
expect "$out" "|g|2026"
expect "$out" "|g|Sunrise 06:45 · Sunset 16:31"
expect "$(fixture | render -v stale=1 -v fetched="$(at 0 20 52)")" "T|B|18|330|120|45||Offline · 20:52"
expect "$(fixture | render -v batt=15)" "T|B|18|528|12|45||15%"  # low battery in bold

# Tap zones come from the layout: home on the place name, the two tabs, no card zone with one card.
expect "$out" "Z|0|0|220|78|home"
expect "$out" "Z|0|78|300|124|tab:today"
expect "$out" "Z|300|78|600|124|tab:10d"
case "$out" in *"|card:"*) echo "a single card should have no tap zone"; fail=1 ;; esac

# The date and "today" follow the Kindle's clock, not the time of the last fetch: the next
# day at 07:10, with the forecast still from Wednesday 20:45.
next=$(fixture | render -v stale=1 -v epoch="$(at 1 7 10)" -v fetched="$(at 0 20 52)")
expect "$next" "T|B|110|20|400|542|c|5"    # Thursday the 5th
expect "$next" "T|B|16|260|260|8|ci|Thu"
expect "$next" "||11° / 3°"                # the 5th's forecast is now "Today"
expect "$next" "|cg|08:00"                 # first slot after 07:10
expect "$next" "Offline · 20:52"
expect "$(fixture | render -v epoch=1709164800)" "T|B|110|20|400|542|c|29"  # 29 Feb 2024 00:00 UTC, 01:00 local
expect "$(fixture | render -v epoch=1709164800)" "||February"
expect "$(fixture | render -v epoch=1798758000)" "T|B|110|20|400|542|c|1"   # 31 Dec 2026 23:00 UTC is 1 January local
expect "$(fixture | render -v epoch=1798758000)" "|g|2027"

# The texts come in English, Slovenian and German (lang). The other two write a percentage
# with a no-break space before the sign, and Slovenian's longer word for "offline" starts
# further left.
sl=$(fixture | render -v lang=sl -v stale=0 -v epoch="$(at 0 20 52)" -v fetched="$(at 0 20 52)")
expect "$sl" "T|B|22|20|300|86|c|Danes"
expect "$sl" "T|R|22|300|20|86|cg|10 dni"
expect "$sl" "|g|Osveženo 20:52"
expect "$sl" "||87 %"
expect "$sl" "|cg|Občutek kot 5° · vlaga 80 %"
expect "$sl" "|g|Padavine 40 % · 12 km/h"
expect "$sl" "|g|Jutri"
expect "$sl" "|g|Vzhod 06:45 · Zahod 16:31"
expect "$sl" "T|B|16|180|340|8|ci|sre"
expect "$sl" "T|R|16|499|21|8|c|ned"
expect "$(fixture | render -v lang=sl -v stale=1 -v fetched="$(at 0 20 52)")" "T|B|18|280|120|45||Ni povezave · 20:52"
expect "$(fixture | render -v lang=sl -v epoch="$(at 0 20 52)" -v tab=10d)" "|g|suho"
expect "$(printf '' | render -v lang=sl -v why='curl:60')" "Zadnji prenos ni uspel: napaka curl 60"
expect "$(printf '' | render -v lang=sl -v why='reply')" "Zadnji prenos ni uspel: nepričakovan odgovor"
de=$(fixture | render -v lang=de -v stale=0 -v epoch="$(at 0 20 52)" -v fetched="$(at 0 20 52)")
expect "$de" "T|B|22|20|300|86|c|Heute"
expect "$de" "T|R|22|300|20|86|cg|10 Tage"
expect "$de" "|g|Stand 20:52"
expect "$de" "|cg|Gefühlt 5° · Feuchte 80 %"
expect "$de" "|g|Regen 40 % · 12 km/h"
expect "$de" "|g|Morgen"
expect "$de" "|g|Aufgang 06:45 · Untergang 16:31"
expect "$de" "T|B|16|180|340|8|ci|Mi"
expect "$(fixture | render -v lang=de -v stale=1 -v fetched="$(at 0 20 52)")" "T|B|18|330|120|45||Offline · 20:52"
expect "$(fixture | render -v lang=de -v epoch=1709164800)" "||Februar"
expect "$(printf '' | render -v lang=de -v why='broke')" "Der letzte Abruf ist fehlgeschlagen: Abruf abgebrochen"
expect "$(printf '' | render -v lang=xx)" "No weather data yet"   # a language it doesn't have: English
expect "$(printf '' | render -v why='something else')" "The last fetch failed: something else"
# Whatever the language, the screens are the same but for their texts.
shape() { sed 's/^\(T|[^|]*|[^|]*\)|.*/\1/'; }
same "$(printf '%s\n' "$sl" | grep -v '^T|B|18|' | shape)" "$(printf '%s\n' "$out" | grep -v '^T|B|18|' | shape)" "Slovenian has the English screen's layout"
same "$(printf '%s\n' "$de" | shape)" "$(printf '%s\n' "$out" | shape)" "German has the English screen's layout"

# 10 days.
week=$(fixture | render -v stale=0 -v epoch="$(at 0 20 52)" -v tab=10d)
expect "$week" "T|B|22|300|20|86|c|10 days"
expect "$week" "|Today"
expect "$week" "|g|Thu"                    # 5 November
expect "$week" "|g|Fri"
expect "$week" "I|dots-2|"                 # 40% and 37% -> two dots
expect "$week" "I|dots-0|"                 # 0%
expect "$week" "|g|<1 mm"
expect "$week" "|g|dry"
expect "$week" "|g|16 mm"
expect "$week" "R|434|157|80|6|GRAYD"      # range track on the first row
expect "$week" "R|434|157|56|6|B"          # today 2-9 within the 10 days' 2-12
expect "$week" "Z|0|0|220|78|home"
[ "$(printf '%s\n' "$week" | grep -c '^I|dots-')" = 10 ] || { echo "10d tab should have 10 rows"; fail=1; }
case "$week" in *Tomorrow*) echo "10d tab drew the Today view"; fail=1 ;; esac

# The morning checklist, at 06:30 on Tuesday 10 November, at the size of its design (a
# 920x1240 artboard), so that the numbers here are the design's: under each child's face
# tiles 198x170 two to a row, each a thing to do with a tap zone, a star beside the first
# three, and under the bag what the child has on that day.
morning() {
    fixture | render -v W=920 -v H=1240 -v tab=morning -v morning=1 -v kid1=boy-curly-hair -v kid2=girl-original-hairstyle \
        -v take1="- soccer - swimming+music-school library - -" -v take2="swimming art-class - dance-lessons - - -" "$@"
}
tue=$(morning -v epoch="$(at 6 6 30)" -v ticks="11 12 24")
expect "$tue" "S|920|1240"
expect "$tue" "I|boy-curly-hair-144|164|201"           # the faces: centred over each half
expect "$tue" "I|girl-original-hairstyle-144|612|201"
expect "$tue" "I|toilet-done-202x174|30|352"           # ticked. The file is 2 bigger all round than the tile
expect "$tue" "Z|26|348|236|530|check:11"              # a tap counts half way into the gaps
expect "$tue" "I|brush-teeth-done-202x174|240|352"
expect "$tue" "I|get-dressed-todo-202x174|30|534"      # not yet,
expect "$tue" "I|star-todo-132|275|555"                # so the star is still a dashed outline
expect "$tue" "R|32|724|856|2|B"                       # the rule under the first three, right across
expect "$tue" "R|459|214|2|990|B"                      # between the children
expect "$tue" "I|put-on-shoes-todo-202x174|30|742"     # then shoes, coat, hat and gloves, bag
expect "$tue" "I|winter-coat-todo-202x174|240|742"
expect "$tue" "Z|236|738|446|920|check:15"
expect "$tue" "I|hat-and-gloves-todo-202x174|30|924"
expect "$tue" "I|backpack-todo-202x174|240|924"
expect "$tue" "Z|236|920|446|1102|check:17"
expect "$tue" "I|soccer-96|293|1108"                   # Tuesday: soccer for the boy, under his bag
expect "$tue" "I|toilet-todo-202x174|478|352"          # the girl's list is its own
expect "$tue" "I|put-on-shoes-done-202x174|478|742"
expect "$tue" "I|star-todo-132|723|555"
expect "$tue" "I|backpack-todo-202x174|688|924"
expect "$tue" "Z|684|920|894|1102|check:27"
expect "$tue" "I|art-class-96|741|1108"                # and the art class for the girl
expect "$tue" "Z|0|0|920|192|tab:today"                # a tap on the weather opens the forecast
same "$(printf '%s\n' "$tue" | sed -n '$p')" "E" "a finished render ends with E"
same "$(printf '%s\n' "$tue" | grep -c '|check:')" 14 "7 things for each child"
case "$tue" in *"|home"*) echo "the checklist should have no Home zone for small fingers"; fail=1 ;; esac
case "$tue" in *"I|star-done"*) echo "no star before the first three are done"; fail=1 ;; esac
# With the third of the first three the star is filled in, for that child only. Nothing
# else changes or moves, and the star itself is not a button.
star=$(morning -v epoch="$(at 6 6 30)" -v ticks="13 11 21 12 22")
expect "$star" "I|star-done-132|275|555"
expect "$star" "I|star-todo-132|723|555"               # the girl still has her third to do
expect "$star" "I|get-dressed-done-202x174|30|534"
expect "$star" "I|get-dressed-todo-202x174|478|534"
strip_states() { grep -v '^I|star-\|^I|[a-z-]*-done-\|^I|[a-z-]*-todo-'; }
same "$(printf '%s\n' "$star" | strip_states)" "$(printf '%s\n' "$tue" | strip_states)" "the star moves nothing and adds no zone"
case "$(morning -v epoch="$(at 6 6 30)" -v ticks="14 15 16 17 11 12")" in *"I|star-done"*) echo "two of three is no star"; fail=1 ;; esac
# The day's reward, for a child with everything ticked. An avatar (a picture named like the
# child's face) takes the face's place, at its size; anything else is a friend, and stands
# to the right of the face. Before the last tick, and after an untick, nothing shows of it.
all="11 12 13 14 15 16 17 21 22 23 24 25 26 27"
won=$(morning -v epoch="$(at 6 6 30)" -v ticks="$all" -v reward1=boy-ninja -v reward2=unicorn)
expect "$won" "I|boy-ninja-144|164|201"
case "$won" in *"I|boy-curly-hair-"*) echo "an avatar should take the face's place"; fail=1 ;; esac
expect "$won" "I|girl-original-hairstyle-144|612|201"
expect "$won" "I|unicorn-128|760|219"
won2=$(morning -v epoch="$(at 6 6 30)" -v ticks="$all" -v reward1=dragon -v reward2=girl-fairy)
expect "$won2" "I|boy-curly-hair-144|164|201"
expect "$won2" "I|dragon-128|312|219"
expect "$won2" "I|girl-fairy-144|612|201"
almost=$(morning -v epoch="$(at 6 6 30)" -v ticks="11 12 13 14 15 16 21 22 23 24 25 26 27" -v reward1=boy-ninja -v reward2=unicorn)
expect "$almost" "I|boy-curly-hair-144|164|201"        # six of seven: still his own face
expect "$almost" "I|unicorn-128|760|219"               # she has hers
case "$almost" in *boy-ninja*) echo "six of seven is no reward"; fail=1 ;; esac
same "$(morning -v epoch="$(at 6 6 30)" -v ticks="$all" | grep -c '^I|')" "$(printf '%s\n' "$tue" | grep -c '^I|')" "a day without a reward listed: nothing more to draw"
case "$tue" in *unicorn*|*ninja*) echo "no reward without being told one"; fail=1 ;; esac
# The bag is on both lists every day; on a day with nothing on (here Wednesday) there is
# just nothing under it. One thing to take along is one picture; two (the boy's Thursday)
# are side by side, a little smaller.
wed=$(morning -v epoch="$(at 0 6 30)")
expect "$wed" "I|backpack-todo-202x174|240|924"
expect "$wed" "I|backpack-todo-202x174|688|924"
expect "$wed" "Z|684|920|894|1102|check:27"
activities() { grep -c '^I|[a-z-]*-9[26]|'; }
same "$(printf '%s\n' "$wed" | grep -c '|check:')" 14 "Wednesday: 7 things each, bag included"
same "$(printf '%s\n' "$wed" | activities)" 0 "Wednesday: nothing on, nothing under the bags"
thu=$(morning -v epoch="$(at 1 6 30)")
expect "$thu" "I|swimming-92|244|1110"                 # Thursday: swimming and music for the boy,
expect "$thu" "I|music-school-92|346|1110"             # side by side under his bag
expect "$thu" "I|dance-lessons-96|741|1108"            # dancing for the girl: one picture, a little bigger
same "$(printf '%s\n' "$thu" | activities)" 3 "Thursday: two for the boy, one for the girl"
fri=$(morning -v epoch="$(at 2 6 30)")
expect "$fri" "I|library-96|293|1108"
same "$(printf '%s\n' "$fri" | activities)" 1 "Friday: one activity, the boy's"
mon=$(morning -v epoch="$(at 5 6 30)")
expect "$mon" "I|swimming-96|741|1108"
same "$(printf '%s\n' "$mon" | activities)" 1 "Monday: one activity, the girl's"
# A tryout ("Try the checklist") is the same screen with one thing more: left of the first
# face a button with the weekday this is the checklist of, which goes on to the next day.
# Every day shows what it really has.
try=$(morning -v epoch="$(at 1 6 30)" -v tryout=1)
expect "$try" "Z|0|192|160|348|day:next"
expect "$try" "R|32|222|112|100|B"
expect "$try" "T|B|36|32|776|234|c|Thu"
expect "$try" "T|R|20|32|776|284|c|next day"
same "$(printf '%s\n' "$try" | activities)" 3 "a tryout shows the day's own things to take along"
same "$(printf '%s\n' "$try" | grep -v -e 'day:next' -e '^R|3[24]|22[24]|' -e '^T|B|36|32|776|234|c|Thu$' -e '|next day$')" "$thu" "but for its button a tryout is the day's own screen"
expect "$(morning -v epoch="$(at 5 6 30)" -v tryout=1)" "T|B|36|32|776|234|c|Mon"
case "$thu$tue$won" in *"day:next"*|*"|next day"*) echo "the next-day button is the tryout's only"; fail=1 ;; esac
# The weekend's checklist is a short one: only the first three things, with the faces, the
# tiles and the friends bigger. The tiles (268x230, files 3 bigger all round) are one under
# the other in the middle of each half, with a tap zone each that reaches half way into the
# 24 between them. It has no star: its three things are the whole list, and a finished list
# gets the reward. Which days have it is the loop's to say (shortdays).
weekend() { morning -v shortdays=67 "$@"; }
sat=$(weekend -v epoch="$(at 3 7 30)" -v ticks="11 12 24 25")
expect "$sat" "I|boy-curly-hair-216|128|208"           # the face, bigger, in the middle of its half
expect "$sat" "I|girl-original-hairstyle-216|576|208"
expect "$sat" "I|toilet-done-274x236|99|445"
expect "$sat" "Z|96|436|376|690|check:11"
expect "$sat" "I|brush-teeth-done-274x236|99|699"
expect "$sat" "I|get-dressed-todo-274x236|99|953"
expect "$sat" "Z|96|944|376|1198|check:13"
expect "$sat" "I|toilet-todo-274x236|547|445"
expect "$sat" "Z|544|944|824|1198|check:23"
expect "$sat" "T|B|24|643|154|13|ci|Sat"               # the days of the week, as everywhere
same "$(printf '%s\n' "$sat" | grep -c '|check:')" 6 "three things for each child on the weekend"
case "$sat" in *shoes*|*coat*|*backpack*|*gloves*|*soccer*|*swimming*|*library*|*"R|32|724|"*) echo "the weekend's list has nothing of the way out"; fail=1 ;; esac
# All three are the whole list, and get the day's reward. An avatar takes the face's place;
# with a friend the face moves over and the two stand side by side.
satwon=$(weekend -v epoch="$(at 3 7 30)" -v ticks="11 12 13 21 22 23" -v reward1=dragon -v reward2=girl-queen)
expect "$satwon" "I|boy-curly-hair-216|36|208"
expect "$satwon" "I|dragon-180|256|247"
expect "$satwon" "I|girl-queen-216|576|208"
case "$satwon" in *"I|girl-original-hairstyle-"*) echo "an avatar takes the face's place on the weekend too"; fail=1 ;; esac
case "$(weekend -v epoch="$(at 3 7 30)" -v ticks="11 12 21 22 23" -v reward1=dragon -v reward2=girl-queen)" in
*dragon*) echo "two of three is no reward"; fail=1 ;; esac
case "$sat$satwon" in *"I|star-"*) echo "the weekend's list has no star"; fail=1 ;; esac
# Things 4 to 7 ticked on a weekday don't count on the weekend, and a weekday stays as it was.
same "$(weekend -v epoch="$(at 3 7 30)" -v ticks="14 15 16 17" | grep -c -e '-done-')" 0 "what a weekday's list has more is nothing here"
same "$(weekend -v epoch="$(at 6 6 30)" -v ticks="11 12 24")" "$tue" "a weekday with the weekend's days set is the long list"
# A tryout: a tap on the days of the week goes on to the next day, on either list. The long
# list has its button as well; the short one has no room for it.
expect "$(weekend -v epoch="$(at 3 7 30)" -v tryout=1)" "Z|0|0|920|54|day:next"
same "$(weekend -v epoch="$(at 3 7 30)" -v tryout=1 | grep -c 'day:next\|next day')" 1 "the weekend's tryout has the days row alone to tap"
expect "$try" "Z|0|0|920|54|day:next"
case "$sat$tue" in *"day:next"*) echo "no next-day zone outside a tryout"; fail=1 ;; esac

# The weather: six columns. For 6, 9, 12, 15 and 18 o'clock that day the time, the sky and
# the temperature; then an umbrella over the day's chance of rain.
expect "$wed" "I|storm-84|61|50"            # the fixture's code for every hour; the icon comes before its text
expect "$wed" "T|B|44|32|745|131|c|-4°"
expect "$wed" "I|storm-84|632|50"
expect "$wed" "T|B|44|603|175|131|c|-4°"
expect "$wed" "R|745|60|2|116|B"            # the rule before the last column
expect "$wed" "I|umbrella-84|775|50"
expect "$wed" "T|B|44|745|32|131|c|40%"     # Wednesday's chance of rain
expect "$wed" "R|32|190|856|2|B"
same "$(printf '%s\n' "$wed" | grep -c '^I|storm-84|')" 5 "five hours of weather"
case "$wed" in *":00"*) echo "the checklist has no hours over its weather any more"; fail=1 ;; esac
# Over the weather the days of the week, the same row of boxes as on the forecast: today's
# black, the weekend's grey. They come after the weather icons, whose white edges would
# otherwise paint over them.
expect "$wed" "R|32|8|856|38|B"
expect "$wed" "R|34|10|119|34|W"
expect "$wed" "T|R|24|32|766|13|c|Mon"
expect "$wed" "T|B|24|277|521|13|ci|Wed"
expect "$wed" "R|644|10|121|34|GRAYC"
expect "$wed" "R|767|10|119|34|GRAYC"
expect "$wed" "T|R|24|766|32|13|c|Sun"
same "$(printf '%s\n' "$wed" | grep -c '|13|c')" 7 "seven days of the week on the checklist"
same "$(printf '%s\n' "$wed" | grep -c '|ci|')" 1 "one of them marked"
expect "$tue" "T|B|24|154|643|13|ci|Tue"
same "$(printf '%s\n' "$wed" | sed -n '/umbrella/,$p' | grep -c '|ci|Wed')" 1 "the days of the week are drawn after the weather"
hours=$(fixture | sed -e 's/^2026-11-04T09:00,-3.6,999,,1/2026-11-04T09:00,5.4,0,,1/' -e 's/^2026-11-04T18:00,-3.6,999,,0/2026-11-04T18:00,2.5,0,,0/' \
    | render -v W=920 -v H=1240 -v tab=morning -v epoch="$(at 0 6 30)")
expect "$hours" "I|sun-84|204|50"           # clear at 9:00, in daylight
expect "$hours" "T|B|44|175|603|131|c|5°"
expect "$hours" "I|moon-84|632|50"          # clear at 18:00, after dark
expect "$hours" "T|B|44|603|175|131|c|3°"
expect "$tue" "T|B|44|745|32|131|c|37%"     # the 10th: the forecast has the day but no hours for it
case "$tue" in *"|44|"[0-9]*"|131|c|"*"°"*) echo "no temperatures without hourly data"; fail=1 ;; esac
same "$(printf '%s\n' "$tue" | grep -c '^I|[a-z-]*-84|')" 1 "without hourly data the umbrella is the only weather icon"
expect "$(fixture | render -v W=920 -v H=1240 -v tab=morning -v epoch="$(at 20 6 30)")" "No forecast for today"
# Without a forecast the checklist still works: the weekday comes from the clock and the
# last known UTC offset (Monday 00:30 at UTC+1 is still Sunday in UTC).
nodata=$(printf '' | render -v W=920 -v H=1240 -v tab=morning -v kid1=boy-curly-hair -v take1="swimming - - - - - -" -v epoch="$(at 5 0 30)" -v off=3600)
expect "$nodata" "No weather data yet"
expect "$nodata" "I|swimming-96|293|1108"
expect "$nodata" "|check:11"
case "$(printf '' | render -v W=920 -v H=1240 -v tab=morning -v kid1=boy-curly-hair -v take1="swimming - - - - - -" -v epoch="$(at 5 0 30)")" in
*swimming*) echo "without the offset Monday 00:30 should still be Sunday"; fail=1 ;; esac
# While the checklist is on, the forecast has a third tab back to it.
back=$(fixture | render -v morning=1 -v epoch="$(at 6 6 30)")
expect "$back" "Z|400|78|600|124|tab:morning"
expect "$back" "T|R|22|400|20|86|cg|Checklist"
expect "$back" "T|B|22|20|400|86|c|Today"
expect "$back" "Z|0|78|200|124|tab:today"
expect "$back" "R|40|116|140|4|B"           # the underline is centred on its tab
expect "$back" "Z|0|0|220|78|home"
expect "$(printf '' | render -v morning=1)" "|tab:morning"   # also with no forecast to show
case "$out" in *"tab:morning"*|*Checklist*) echo "no Checklist tab outside the morning"; fail=1 ;; esac

# No data yet: the place name is still the way Home, and a failed fetch says why.
empty=$(printf '' | render)
expect "$empty" "||Vienna"
expect "$empty" "|home"
expect "$empty" "No weather data yet"
expect "$(printf '' | render -v why='curl:60')" "The last fetch failed: curl error 60"

# The real screen: the same layout scaled to the size in config.sh.
. ./config.sh
big=$(fixture | render -v W="$SCREEN_W" -v H="$SCREEN_H" -v epoch="$(at 0 20 52)")
# With the children on it, one with an avatar won and one with a friend: the same files as
# the checklist's.
bigkids=$(fixture | render -v W="$SCREEN_W" -v H="$SCREEN_H" -v epoch="$(at 0 20 52)" -v kid1="$KID1" -v kid2="$KID2" \
    -v reward1="$(awk '!/^#/ && $4 ~ /^'"${KID1%%-*}"'-/ { print $4; exit }' rewards.txt)" -v won1=1 \
    -v reward2="$(awk '!/^#/ && $5 !~ /^'"${KID2%%-*}"'-/ { print $5; exit }' rewards.txt)" -v won2=1)
same "$(printf '%s\n' "$bigkids" | grep -c "^I|${KID1%%-*}-\|^I|$KID2-")" 2 "both children on the real screen's forecast"
big="$big
$bigkids"
bigweek=$(fixture | render -v W="$SCREEN_W" -v H="$SCREEN_H" -v epoch="$(at 0 20 52)" -v tab=10d)
expect "$big" "S|$SCREEN_W|$SCREEN_H"
expect "$big" "Z|0|0|"                     # the home zone starts at the screen's top edge
# The checklist as the settings have it, on every day of the week, with nothing and with
# everything ticked: all of its pictures must exist. Once with config.sh's examples, and
# once more with the household's own settings on top, if there are any (config.local.sh):
# those are what the Kindle gets.
mornings() {
    for day in 0 1 2 3 4 5 6; do for ticks in "" "11 12 13 14 15 16 17 21 22 23 24 25 26 27"; do
        fixture | render -v W="$SCREEN_W" -v H="$SCREEN_H" -v epoch="$(at $day 6 30)" -v tab=morning -v morning=1 -v lang="$UI_LANG" \
            -v kid1="$KID1" -v kid2="$KID2" -v take1="$KID1_TAKE" -v take2="$KID2_TAKE" -v ticks="$ticks" -v shortdays="$WEEKEND_DAYS"
    done; done
}
bigmorning=$(mornings)
if [ -f ./config.local.sh ]; then
    . ./config.local.sh
    bigmorning="$bigmorning
$(mornings)"
fi
# Every reward in the plan (rewards.txt), each for the child it is planned for.
all="11 12 13 14 15 16 17 21 22 23 24 25 26 27"
# On a Wednesday and on a Saturday: the weekend's list draws them bigger, from other files.
bigrewards=$(for kid in 1 2; do for r in $(awk -v c=$((kid + 3)) '!/^#/ { print $c }' rewards.txt | sort -u); do for day in 0 3; do
    fixture | render -v W="$SCREEN_W" -v H="$SCREEN_H" -v epoch="$(at $day 6 30)" -v tab=morning -v morning=1 \
        -v kid1="$KID1" -v kid2="$KID2" -v ticks="$all" -v "reward$kid=$r" -v shortdays="$WEEKEND_DAYS"
done; done; done)
same "$(printf '%s\n' "$bigrewards" | grep -c '^E$')" "$(($(awk '!/^#/ { print 1 $4; print 2 $5 }' rewards.txt | sort -u | grep -c .) * 2))" "two screens for every reward"
bigmorning="$bigmorning
$bigrewards"
expect "$bigmorning" "I|$KID1-"
expect "$bigmorning" "I|star-done-"
expect "$bigmorning" "I|star-todo-"
for name in $(printf '%s\n%s\n%s\n' "$big" "$bigweek" "$bigmorning" | sed -n 's/^I|\([^|]*\)|.*/\1/p' | sort -u); do
    [ -f "icons/$name.png" ] || { echo "icons/$name.png is missing: run tools/make_icons.py"; fail=1; }
done

# The rewards as planned ahead in rewards.txt (tools/make_rewards.py), from today on (or
# from where the plan is new, if that is later): a line for every day for two months at
# least; on every day the same kind of reward for both children (an avatar each, or a friend
# each of one kind: see FRIEND_KINDS in config.sh) and never the same one; and on the days
# the checklist shows, a kind on no more than two of them running, and for each child no
# reward again within 10 of them and every reward back within 20, which puts all of them in
# every month. A friend that config.sh keeps for one child (KID1_ONLY, KID2_ONLY) never
# goes to the other.
awk -v today="$(($(date +%s) / 86400))" -v days="${MORNING:+$MORNING_DAYS}${WEEKEND:+$WEEKEND_DAYS}" -v only1=" $KID1_ONLY " -v only2=" $KID2_ONLY " \
    -v own1="${KID1%%-*}-" -v own2="${KID2%%-*}-" -v begins="$FRIEND_KINDS" '
    function kind(name, own,   i) {
        if (index(name, own) == 1) return "avatar"
        for (i = 1; i <= nk; i++) if (index(name, pre[i]) == 1) return pre[i]
        return "friend"
    }
    BEGIN { nk = split(begins, pre, " ") }
    /^# new from day/ { if ($5 + 0 > today) today = $5 + 0; runs = $NF + 0 }  # "... day N, with ... from day M"
    /^#/ || $1 < today { next }
    {   if (n++ && $1 != prev + 1) { print "rewards.txt: a day is missing before " $3; bad = 1 }
        prev = $1
        if ($4 == $5) { print "rewards.txt: both children get " $4 " on " $3; bad = 1 }
        if (kind($4, own1) != kind($5, own2)) { print "rewards.txt: " $4 " and " $5 " on " $3 " are not the same kind of reward"; bad = 1 }
        if (index(only2, " " $4 " ")) { print "rewards.txt: the first child gets " $4 " on " $3 ", which is the second one\047s only"; bad = 1 }
        if (index(only1, " " $5 " ")) { print "rewards.txt: the second child gets " $5 " on " $3 ", which is the first one\047s only"; bad = 1 }
        if (!index(days, ($1 + 3) % 7 + 1)) next  # 1 Jan 1970 was a Thursday
        k = kind($4, own1); run = k == lastkind ? run + 1 : 1; lastkind = k
        if (run > 2 && $1 >= runs) { print "rewards.txt: " $3 " is day " run " running of the kind " k; bad = 1 }
        p++; mon = substr($3, 1, 7)
        if (mon != lastmon) { month[++nm] = mon; lastmon = mon }
        shown[mon]++
        for (c = 1; c <= 2; c++) {
            r = $(3 + c); k = c " " r
            if (k in last) {
                gap = p - last[k]
                if (gap <= 10) { print "rewards.txt: " r " is back after " gap " checklist days, on " $3; bad = 1 }
                if (gap > 20) { print "rewards.txt: " r " was away for " gap " checklist days, until " $3; bad = 1 }
            } else kinds[c]++
            last[k] = p
            if (!((c " " mon " " r) in had)) { had[c " " mon " " r] = 1; inmonth[c " " mon]++ }
        }
    }
    END {
        if (n < 60) { print "rewards.txt ends in " n " days: run tools/make_rewards.py"; bad = 1 }
        for (i = 2; i < nm; i++) for (c = 1; c <= 2; c++)  # whole months, with enough checklist days
            if (shown[month[i]] >= 20 && inmonth[c " " month[i]] < kinds[c]) { print "rewards.txt: child " c " does not get every reward in " month[i]; bad = 1 }
        exit bad
    }' rewards.txt || fail=1

# Everything must fit on the screen, at both sizes.
onscreen() {
    awk -F'|' -v what="$1" '
    $1 == "S" { W = $2; H = $3; S = W / 600 }
    $1 == "R" { x = $2; y = $3; r = $2 + $4; b = $3 + $5 }
    $1 == "I" { n = split($2, p, "-"); w = h = p[n] + 0
                if (p[n] ~ /x/) { split(p[n], q, "x"); w = q[1] + 0; h = q[2] + 0 }  # not square: WIDTHxHEIGHT
                if ($2 ~ /^dots/) { w = int(24 * S + 0.5) * 4 + int(13 * S + 0.5) + 1; h = int(13 * S + 0.5) + 1 }
                x = $3; y = $4; r = $3 + w; b = $4 + h }
    $1 == "T" { x = $4; y = $6; r = W - $5; b = $6 + $3 * 1.2 }
    $1 == "Z" { x = $2; y = $3; r = $4; b = $5 }
    $1 != "S" && (x < 0 || y < 0 || r > W || b > H || x >= r || y >= b) { print what " off screen: " $0; bad = 1 }
    END { exit bad }' || fail=1
}
printf '%s\n' "$out" | onscreen "today 600x800"
printf '%s\n' "$kids" | onscreen "today with the children 600x800"
printf '%s\n' "$week" | onscreen "10d 600x800"
printf '%s\n' "$big" | onscreen "today ${SCREEN_W}x$SCREEN_H"
printf '%s\n' "$bigweek" | onscreen "10d ${SCREEN_W}x$SCREEN_H"
printf '%s\n' "$tue" | onscreen "morning 920x1240"
printf '%s\n' "$wed" | onscreen "morning with weather 920x1240"
printf '%s\n%s\n' "$won" "$won2" | grep -v '^S' | { echo "S|920|1240"; cat; } | onscreen "morning with rewards 920x1240"
printf '%s\n' "$try" | onscreen "a tryout's morning 920x1240"
printf '%s\n%s\n' "$sat" "$satwon" | grep -v '^S' | { echo "S|920|1240"; cat; } | onscreen "the weekend's morning 920x1240"
printf '%s\n' "$back" | onscreen "today with the Checklist tab 600x800"
printf '%s\n' "$bigmorning" | onscreen "morning ${SCREEN_W}x$SCREEN_H"

# Scheduling from loop.sh: hourly refreshes, none in the quiet windows, sooner after a failure.
eval "$(sed -n '/^utc_offset()/,/^}/p;/^next_refresh()/,/^}/p;/^next_midnight()/,/^}/p;/^morning_window()/,/^}/p;/^changed_icons()/,/^}/p;/^rewards()/,/^}/p;/^further()/,/^}/p;/^view_at()/,/^}/p;/^complete()/,/^}/p;/^wins()/,/^}/p' loop.sh)"
RUN=$(mktemp -d); DIR=$RUN; fixture > "$RUN/weather.csv"  # UTC+1
QUIET_DAILY="0-6"; QUIET_WEEKDAYS="8-16"
same "$(next_refresh "$(at 0 20 45)" 3600)" "$(at 0 21 45)" "Wed 20:45 -> 21:45"
same "$(next_refresh "$(at 0 23 30)" 3600)" "$(at 1 6 0)" "Wed 23:30 -> Thu 06:00, not at night"
same "$(next_refresh "$(at 0 2 0)" 3600)" "$(at 0 6 0)" "Wed 02:00 -> 06:00 the same morning"
same "$(next_refresh "$(at 0 6 0)" 3600)" "$(at 0 7 0)" "Wed 06:00 -> 07:00"
same "$(next_refresh "$(at 0 7 30)" 3600)" "$(at 0 16 0)" "Wed 07:30 -> 16:00, not during the day"
same "$(next_refresh "$(at 0 15 0)" 3600)" "$(at 0 16 0)" "Wed 15:00 -> 16:00, the window's end is free"
same "$(next_refresh "$(at 2 23 30)" 3600)" "$(at 3 6 0)" "Fri 23:30 -> Sat 06:00"
same "$(next_refresh "$(at 3 8 30)" 3600)" "$(at 3 9 30)" "Sat 08:30 -> 09:30, weekends have no such window"
same "$(next_refresh "$(at 4 8 30)" 3600)" "$(at 4 9 30)" "Sun 08:30 -> 09:30"
same "$(next_refresh "$(at 5 8 30)" 3600)" "$(at 5 16 0)" "Mon 08:30 -> 16:00"
same "$(next_refresh "$(at 0 20 45)" 600)" "$(at 0 20 55)" "a failed fetch is retried after RETRY"
same "$(next_refresh "$(at 0 7 55)" 600)" "$(at 0 16 0)" "retries respect the quiet windows too"
QUIET_DAILY="22-6"; QUIET_WEEKDAYS=""
same "$(next_refresh "$(at 0 21 30)" 3600)" "$(at 1 6 0)" "a window can wrap past midnight"
same "$(next_refresh "$(at 0 12 0)" 3600)" "$(at 0 13 0)" "no weekday window -> 13:00"
QUIET_DAILY="0-6"; QUIET_WEEKDAYS="6-15"
same "$(next_refresh "$(at 0 23 30)" 3600)" "$(at 1 15 0)" "back-to-back windows chain"
QUIET_DAILY=""; QUIET_WEEKDAYS=""
same "$(next_refresh "$(at 0 23 30)" 3600)" "$(at 1 0 30)" "no quiet windows -> 00:30"
same "$(next_midnight "$(at 0 20 45)")" "$(($(at 1 0 0) + 5))" "the date changes just after local midnight"

# The morning checklist's window: where the Kindle stays awake and the checklist is home.
MORNING="6:30-8:00"; MORNING_DAYS="12345"; WEEKEND=""; WEEKEND_DAYS=""
same "$(morning_window "$(at 0 5 0)")" "$(at 0 6 30) $(at 0 8 0)" "Wed 05:00 -> that morning"
same "$(morning_window "$(at 0 6 30)")" "$(at 0 6 30) $(at 0 8 0)" "in the window from 06:30"
same "$(morning_window "$(at 0 7 59)")" "$(at 0 6 30) $(at 0 8 0)" "still in it at 07:59"
same "$(morning_window "$(at 0 8 0)")" "$(at 1 6 30) $(at 1 8 0)" "over at 08:00 -> Thursday's"
same "$(morning_window "$(at 2 12 0)")" "$(at 5 6 30) $(at 5 8 0)" "Fri noon -> Monday, not the weekend"
same "$(morning_window "$(at 3 7 0)")" "$(at 5 6 30) $(at 5 8 0)" "Sat 07:00 is not a checklist morning"
MORNING_DAYS="1234567"
same "$(morning_window "$(at 3 7 0)")" "$(at 3 6 30) $(at 3 8 0)" "unless Saturday is listed"
MORNING="7-7:45"; MORNING_DAYS="3"
same "$(morning_window "$(at 0 12 0)")" "$(at 7 7 0) $(at 7 7 45)" "one weekday only, hours without minutes"
MORNING=""
same "$(morning_window "$(at 0 7 0)")" "2147483647 2147483647" "no MORNING, no checklist"
# The weekend's short checklist has its own days and hours.
MORNING="6:30-8:00"; MORNING_DAYS="12345"; WEEKEND="7:00-9:30"; WEEKEND_DAYS="67"
same "$(morning_window "$(at 2 12 0)")" "$(at 3 7 0) $(at 3 9 30)" "Fri noon -> Saturday's, at the weekend's hours"
same "$(morning_window "$(at 3 9 29)")" "$(at 3 7 0) $(at 3 9 30)" "Sat 09:29 is still in it"
same "$(morning_window "$(at 3 9 30)")" "$(at 4 7 0) $(at 4 9 30)" "Sat 09:30 -> Sunday's"
same "$(morning_window "$(at 4 12 0)")" "$(at 5 6 30) $(at 5 8 0)" "Sun noon -> Monday's, at the weekdays' hours"
MORNING=""
same "$(morning_window "$(at 0 7 0)")" "$(at 3 7 0) $(at 3 9 30)" "the weekend's alone"
WEEKEND=""; WEEKEND_DAYS=""
MORNING="6:30-8:00"; MORNING_DAYS="12345"; mv "$RUN/weather.csv" "$RUN/kept"
same "$(morning_window "$(at 0 5 0)")" "$(($(at 0 6 30) + 3600)) $(($(at 0 8 0) + 3600))" "no forecast and no saved offset: the clock's UTC"
echo 3600 > "$RUN/utc_offset"
same "$(morning_window "$(at 0 5 0)")" "$(at 0 6 30) $(at 0 8 0)" "no forecast: the offset saved from the last one"
mv "$RUN/kept" "$RUN/weather.csv"

# A tick on the checklist changes icons only, so only those are redrawn; anything else is a full redraw.
was='S|920|1240
I|get-dressed-todo-202x174|30|534
I|star-todo-132|275|555
T|R|20|0|0|0||x'
icons() { printf '%s\n' "$was" > "$RUN/screen.key"; printf '%s\n' "$1" > "$RUN/key.new"; changed_icons; }
same "$(icons "$(printf '%s\n' "$was" | sed 's/-todo-/-done-/')" && echo yes)" "I|get-dressed-done-202x174|30|534
I|star-done-132|275|555
yes" "the third tick and its star"
same "$(icons "$(printf '%s\n' "$was" | sed 's/||x/||y/')" > /dev/null && echo yes)" "" "changed text"
same "$(icons "$(printf '%s\n' "$was" | sed 's/get-dressed-todo-202x174/get-dressed-todo-202x170/')" > /dev/null && echo yes)" "" "an icon of another size"
same "$(icons "$(printf '%s\n' "$was" | sed 's/|30|534/|31|534/')" > /dev/null && echo yes)" "" "a moved icon"
same "$(icons "$was
I|backpack-todo-202x174|240|924" > /dev/null && echo yes)" "" "one more icon"
same "$(icons "$(printf '%s\n' "$was" | sed 1,2d)" > /dev/null && echo yes)" "" "fewer lines"

# The day's rewards: the line of the local day (its number: days since 1970) in rewards.txt.
printf '# a comment\n20761 Wed 2026-11-04 boy-ninja unicorn\n20762 Thu 2026-11-05 dragon girl-fairy\n20763 Fri 2026-11-06 a;b c\n' > "$RUN/rewards.txt"
rday=""; reward1=""; reward2=""; fin1=0; fin2=0; all1=""; all2=""; trial=0
rewards "$(at 0 6 30)"; same "$reward1 $reward2" "boy-ninja unicorn" "Wednesday's rewards"
fin1=3; rewards "$(at 0 6 30)"; same "$reward1 $reward2" "boy-ninja unicorn" "finished three times: still the day's reward"
fin1=0
rewards "$(at 0 23 59)"; same "$reward1 $reward2" "boy-ninja unicorn" "still Wednesday at 23:59"
rewards "$(at 1 0 0)"; same "$reward1 $reward2" "dragon girl-fairy" "Thursday's from local midnight (UTC is a day behind)"
rewards "$(at 2 7 0)"; same "$reward1 $reward2" " " "a line with more than picture names: no rewards"
rewards "$(at 30 7 0)"; same "$reward1 $reward2" " " "a day without a line: no rewards"
# In a tryout a list finished again on the same day gets the next of all the child's rewards.
trial=1; all1="dinosaur boy-ninja dragon"; all2="unicorn girl-fairy"
fin1=1; fin2=0; rewards "$(at 0 6 30)"; same "$reward1 $reward2" "boy-ninja unicorn" "a tryout, finished once: the day's own"
fin1=2; rewards "$(at 0 6 30)"; same "$reward1 $reward2" "dragon unicorn" "the second time: the next one"
fin1=3; fin2=2; rewards "$(at 0 6 30)"; same "$reward1 $reward2" "dinosaur girl-fairy" "the third: round to the first; each child counts alone"
fin1=4; fin2=3; rewards "$(at 0 6 30)"; same "$reward1 $reward2" "boy-ninja unicorn" "and round to the day's own"
same "$(further unknown 1 a b c) $(further unknown 4 a b c) $(further b 0 a b c) $(further b 5)" "a a b b" "a name the list doesn't have, and no list"
trial=0; fin1=0; fin2=0
rm -f "$RUN/rewards.txt"; rday=""; rewards "$(at 0 6 30)"; same "$reward1 $reward2" " " "no rewards.txt: no rewards"

# A finished list: every tick zone of the child's on the screen is ticked.
printf 'Z|0|0|9|9|tab:today\nZ|0|9|9|19|check:11\nZ|9|9|19|19|check:12\nZ|0|29|9|39|check:21\n' > "$RUN/zones"
ticks=" 11 21"; complete 1 && { echo "one of two is not a finished list"; fail=1; }
complete 2 || { echo "the girl's one of one is a finished list"; fail=1; }
ticks=" 11 21 12"; complete 1 || { echo "two of two is a finished list"; fail=1; }
# Who has finished is noted for the forecast, with the day (here Wednesday, day 20761), but
# not in a tryout.
trial=0; wins; same "$won1|$won2" "1|1" "both finished"
case "$(cat "$RUN/won")" in *"|1|1") ;; *) echo "who finished should be kept in \$RUN/won: $(cat "$RUN/won")"; fail=1 ;; esac
ticks=" 11 21"; wins; same "$won1|$won2 $(cut -d'|' -f2- "$RUN/won")" "|1 |1" "one unticked: not finished any more"
rm -f "$RUN/won"; trial=1; wins; same "$won2 $(ls "$RUN/won" 2>/dev/null)" "1 " "a tryout's finishes are not kept"
trial=0
rm -f "$RUN/zones"; complete 1 && { echo "no zones, no finished list"; fail=1; }

# A tryout's days: the mornings the checklist really shows on, from today's on.
MORNING="6:30-8:00"; MORNING_DAYS="12345"
view_at "$(at 0 0 0)"; same "$view $viewend" "$(at 0 6 30) $(at 0 8 0)" "Wednesday, from its midnight: Wednesday's morning"
view_at "$viewend"; same "$view" "$(at 1 6 30)" "next: Thursday"
view_at "$viewend"; view_at "$viewend"; same "$view" "$(at 5 6 30)" "after Friday: Monday"
view_at "$(at 3 0 0)"; same "$view" "$(at 5 6 30)" "a start on Saturday: Monday's"
WEEKEND="7:00-9:30"; WEEKEND_DAYS="67"
view_at "$(at 2 0 0)"; view_at "$viewend"; same "$view $viewend" "$(at 3 7 0) $(at 3 9 30)" "with a weekend checklist: after Friday, Saturday"
WEEKEND=""; WEEKEND_DAYS=""
MORNING=""; view_at "$(at 0 0 0)"; same "$view $viewend" "$(at 0 0 0) $(at 1 0 0)" "no MORNING: day by day"
rm -rf "$RUN"

[ $fail = 0 ] && echo ok || exit 1
