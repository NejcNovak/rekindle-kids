# Turns an Open-Meteo CSV (sections: meta, current, hourly, daily) into drawing commands
# and tap zones, in screen pixels, for loop.sh:
#   S|width|height                         the screen these commands are for
#   T|style|px|left|right|top|flags|text   style R/B; flags: c = centred between margins, i = white text, g = grey text
#   R|x|y|w|h|color                        filled box: B (black), W (white) or an FBInk grey like GRAYA
#   I|name|x|y                             icons/<name>.png
#   Z|x1|y1|x2|y2|action                   a tap inside does: home, tab:<name>, card:<number>, check:<key> or day:next
#   E                                      the last line: without it loop.sh takes the render as failed
# The layouts below are written in their own units and scaled to W x H by the helpers
# (sx, sy): the forecast for a 600x800 portrait screen, the morning checklist for the
# 920x1240 artboard its design was drawn on. units() says which applies.
# Plain POSIX awk so busybox on the Kindle runs it. Never write `name (...)` to join a
# variable and a bracketed expression: busybox reads it as a call to a function "name".
# Vars: W, H (screen pixels), place, stale (1 = last fetch failed), why (the reason),
#       epoch (the Kindle's clock, seconds UTC: the date and time on screen come from it;
#       without it, from the forecast), fetched (epoch of the last good fetch),
#       tab ("today", "10d" or "morning"), card (bottom card on Today), batt (battery %, empty to hide),
#       off (UTC offset in seconds to use when there is no forecast to take it from).
#       For the morning checklist: morning (1 = it is on now, so the forecast gets a tab back to
#       it), kid1, kid2 (the face above each list), take1, take2 (what each child takes along,
#       one word per weekday from Monday: picture names joined by "+", or "-"), ticks (the keys
#       ticked so far, space separated: child 1 or 2, then the thing's number 1-7), tryout
#       (1 = the "Try the checklist" launcher: the checklist gets a "next day" button),
#       reward1, reward2 (the picture each child gets today for a list with everything ticked),
#       won1, won2 (1 = that child's list is finished today: the forecast then shows the reward),
#       shortdays (the weekdays, 1 = Monday, with the short checklist: the weekend's),
#       lang (the language of the texts: "en", "sl" or "de"; anything else is English).
# Input: weather.csv.

# The texts, in the language asked for: L[] by a short English key. English is the main
# language; Slovenian and German are there as well, and one more is one more block here.
# Things to mind when adding or changing a text:
# - FBInk can't measure or right-align, and wraps what doesn't fit: a text longer than the
#   English one may need another word. The rain line and the row under the big temperature
#   have the least room.
# - busybox awk counts bytes, not letters: never cut a text with substr(). That is why the
#   short weekday names are lists of their own.
# - "sp" goes between a number and its percent sign: nothing in English, a no-break space
#   in Slovenian and German (a plain space would let FBInk put the sign on a line of its own).
function words(   n) {
    if (lang == "sl") {
        split("Jasno|Pretežno jasno|Delno oblačno|Oblačno|Megla|Rosenje|Dež|Sneg|Plohe|Snežne plohe|Nevihta", SKY, "|")
        split("pon tor sre čet pet sob ned", dayshort, " ")
        split("Januar Februar Marec April Maj Junij Julij Avgust September Oktober November December", monname, " ")
        L["tabs"] = "Danes|10 dni|Seznam"; L["today"] = "Danes"; L["tomorrow"] = "Jutri"; L["dry"] = "suho"
        L["updated"] = "Osveženo "; L["offline"] = "Ni povezave · "; L["offline x"] = 280
        L["feels"] = "Občutek kot "; L["humidity"] = "Vlaga "; L["and humidity"] = " · vlaga "
        L["chance of"] = "Padavine "; L["chance"] = ""; L["sp"] = " "
        L["sunrise"] = "Vzhod "; L["sunset"] = "Zahod "
        L["no data"] = "Vremenskih podatkov še ni"; L["no data yet"] = "Prikažejo se po prvi osvežitvi prek Wi-Fi."
        L["failed"] = "Zadnji prenos ni uspel: "; L["no forecast"] = "Za danes ni napovedi"
        L["back"] = "Nazaj na seznam"; L["next day"] = "naslednji"
        L["curl"] = "napaka curl "; L["reply"] = "nepričakovan odgovor"; L["broke"] = "prenos se je prekinil"
    } else if (lang == "de") {
        split("Klar|Meist klar|Teils bewölkt|Bewölkt|Nebel|Nieselregen|Regen|Schnee|Schauer|Schneeschauer|Gewitter", SKY, "|")
        split("Mo Di Mi Do Fr Sa So", dayshort, " ")
        split("Januar Februar März April Mai Juni Juli August September Oktober November Dezember", monname, " ")
        L["tabs"] = "Heute|10 Tage|Liste"; L["today"] = "Heute"; L["tomorrow"] = "Morgen"; L["dry"] = "trocken"
        L["updated"] = "Stand "; L["offline"] = "Offline · "; L["offline x"] = 330
        L["feels"] = "Gefühlt "; L["humidity"] = "Feuchte "; L["and humidity"] = " · Feuchte "
        L["chance of"] = "Regen "; L["chance"] = ""; L["sp"] = " "
        L["sunrise"] = "Aufgang "; L["sunset"] = "Untergang "
        L["no data"] = "Noch keine Wetterdaten"; L["no data yet"] = "Sie erscheinen nach dem ersten Abruf über WLAN."
        L["failed"] = "Der letzte Abruf ist fehlgeschlagen: "; L["no forecast"] = "Keine Vorhersage für heute"
        L["back"] = "Zurück zur Liste"; L["next day"] = "weiter"
        L["curl"] = "curl-Fehler "; L["reply"] = "unerwartete Antwort"; L["broke"] = "Abruf abgebrochen"
    } else {
        split("Clear|Mostly clear|Partly cloudy|Cloudy|Fog|Drizzle|Rain|Snow|Showers|Snow showers|Storm", SKY, "|")
        split("Mon Tue Wed Thu Fri Sat Sun", dayshort, " ")
        split("January February March April May June July August September October November December", monname, " ")
        L["tabs"] = "Today|10 days|Checklist"; L["today"] = "Today"; L["tomorrow"] = "Tomorrow"; L["dry"] = "dry"
        L["updated"] = "Updated "; L["offline"] = "Offline · "; L["offline x"] = 330
        L["feels"] = "Feels like "; L["humidity"] = "Humidity "; L["and humidity"] = " · Humidity "
        L["chance of"] = ""; L["chance"] = " rain"; L["sp"] = ""
        L["sunrise"] = "Sunrise "; L["sunset"] = "Sunset "
        L["no data"] = "No weather data yet"; L["no data yet"] = "It appears after the first refresh over Wi-Fi."
        L["failed"] = "The last fetch failed: "; L["no forecast"] = "No forecast for today"
        L["back"] = "Back to the checklist"; L["next day"] = "next day"
        L["curl"] = "curl error "; L["reply"] = "unexpected reply"; L["broke"] = "the fetch broke off"
    }
}

# The sky in a word, from a WMO weather code.
function cond(c) {
    c = int(c)
    if (c == 0) return SKY[1]
    if (c == 1) return SKY[2]
    if (c == 2) return SKY[3]
    if (c == 3) return SKY[4]
    if (c == 45 || c == 48) return SKY[5]
    if (c >= 51 && c <= 57) return SKY[6]
    if (c >= 61 && c <= 67) return SKY[7]
    if (c >= 71 && c <= 77) return SKY[8]
    if (c >= 80 && c <= 82) return SKY[9]
    if (c == 85 || c == 86) return SKY[10]
    if (c >= 95) return SKY[11]
    return "-"
}

function icon(c, day) {
    c = int(c)
    if (c <= 1) return day == "0" ? "moon" : "sun"
    if (c == 2) return day == "0" ? "partly-night" : "partly"
    if (c == 3) return "cloud"
    if (c == 45 || c == 48) return "fog"
    if (c >= 51 && c <= 57) return "drizzle"
    if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return "rain"
    if ((c >= 71 && c <= 77) || c == 85 || c == 86) return "snow"
    if (c >= 95) return "storm"
    return "cloud"
}

function deg(x) { return x == "" ? "-" : sprintf("%d", x < 0 ? x - 0.5 : x + 0.5) "°" }
function pct(x) { return x == "" ? "-" : x L["sp"] "%" }
# The chance of rain or snow: "40% rain", "Padavine 40 %", "Regen 40 %".
function chance(x) { return L["chance of"] pct(x) L["chance"] }
# Why the last fetch failed, as loop.sh says it ("curl:60", "reply", "broke"), in words.
function reason(w) {
    if (substr(w, 1, 5) == "curl:") return L["curl"] substr(w, 6)
    if (w == "reply" || w == "broke") return L[w]
    return w
}

function weekday(y, m, d,   t) {  # 0 = Monday
    split("0 3 2 5 0 3 5 1 4 6 2 4", t, " ")
    if (m < 3) y--
    return (y + int(y / 4) - int(y / 100) + int(y / 400) + t[m] + d + 6) % 7
}

# Days since 1 Jan 1970 -> the date, left in CY, CM, CD.
function civil(z,   era, doe, yoe, doy, mp) {
    z += 719468; era = int(z / 146097); doe = z - era * 146097
    yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365)
    doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
    mp = int((5 * doy + 2) / 153)
    CD = doy - int((153 * mp + 2) / 5) + 1
    CM = mp < 10 ? mp + 3 : mp - 9
    CY = yoe + era * 400
    if (CM <= 2) CY++
}

# Layout units -> screen pixels. The layout, w units wide and h high, fills the width; what
# is left of the height is split above and below it.
function units(w, h) {
    UW = w; UH = h; S = W / w; YOFF = int((H - h * S) / 2)
    if (YOFF < 0) YOFF = 0
}
function sx(v) { return int(v * S + 0.5) }
function sy(v) { return YOFF + int(v * S + 0.5) }

function text(style, px, left, right, top, flags, s) {
    print "T|" style "|" sx(px) "|" sx(left) "|" sx(right) "|" sy(top) "|" flags "|" s
}
function box(x, y, w, h, color,   x1, y1, pw, ph) {
    x1 = sx(x); y1 = sy(y); pw = sx(x + w) - x1; ph = sy(y + h) - y1
    if (pw < 1) pw = 1
    if (ph < 1) ph = 1
    print "R|" x1 "|" y1 "|" pw "|" ph "|" color
}
function frame(x, y, w, h, t) { box(x, y, w, h, "B"); box(x + t, y + t, w - 2 * t, h - 2 * t, "W") }
# Icons are files named by their size in pixels: the size given here in layout units, scaled
# like everything else (tools/make_icons.py makes them for this screen with the same
# rounding). The forecast's weather icons come in 48 and 160; the checklist's sizes are at
# the top of the second half of make_icons.py.
function img(name, size, x, y) { print "I|" name "-" sx(size) "|" sx(x) "|" sy(y) }
function strip(name, x, y) { print "I|" name "|" sx(x) "|" sy(y) }
# A tap zone, x1 <= x < x2 and y1 <= y < y2. Zones at the layout's top or bottom edge
# reach the screen's edge. The first zone containing a tap wins.
function zone(x1, y1, x2, y2, action,   py1, py2) {
    py1 = y1 <= 0 ? 0 : sy(y1); py2 = y2 >= UH ? H : sy(y2)
    print "Z|" sx(x1) "|" py1 "|" sx(x2) "|" py2 "|" action
}
function hm(t) { return substr(t, 12, 5) }  # "2026-11-07T06:58" -> "06:58"
# The days of the week as a row of seven boxes across the very top of the screen, Monday to
# Sunday by their short names. A border runs round the row and between the days. Today's
# box (wd, 0 = Monday) is black with its name bold and white; Saturday's and Sunday's are
# grey, so that the weekend can be seen coming.
# Every screen has the row, and in the same place to the pixel: so it is always worked out
# in the checklist's units, whatever units the screen calling this is laid out in.
function weekdays(   i, cw, x, l, r, t, y, h, px, uw, uh, us, uo) {
    uw = UW; uh = UH; us = S; uo = YOFF
    units(920, 1240)
    t = 2; y = 8; h = 38; px = 24; cw = 856 / 7
    box(32, y, 856, h, "B")  # all black: the boxes painted into it leave the borders standing
    for (i = 0; i < 7; i++) {
        x = 32 + cw * i
        l = i == 0 ? x + t : x + t / 2; r = i == 6 ? x + cw - t : x + cw - t / 2
        if (i != wd) box(l, y + t, r - l, h - 2 * t, i >= 5 ? "GRAYC" : "W")
        text(i == wd ? "B" : "R", px, x, UW - x - cw, y + h / 2 - px * 0.6, i == wd ? "ci" : "c", dayshort[i + 1])
    }
    UW = uw; UH = uh; S = us; YOFF = uo
}
# The two children on the forecast, their pictures' tops at y: each one's face, or what a
# finished checklist got them today (won1, won2): the avatar in the face's place, or the
# friend to the right of the face, as on the checklist. The pictures are the checklist's
# own files, so their sizes are worked out in its units (144 and 128 of 920), not this
# layout's.
function kids(y,   k, who, prize, pre, i, fs, ps, fx, fy) {
    fs = int(144 * W / 920 + 0.5); ps = int(128 * W / 920 + 0.5)
    for (k = 1; k <= 2; k++) {
        who = k == 1 ? kid1 : kid2
        if (who == "") continue
        prize = k == 1 ? reward1 : reward2
        if (k == 1 && !won1) prize = ""
        if (k == 2 && !won2) prize = ""
        i = index(who, "-"); pre = i ? substr(who, 1, i) : who "-"  # "boy-"
        if (prize != "" && substr(prize, 1, length(pre)) == pre) { who = prize; prize = "" }
        fx = sx(k == 1 ? 160 : 440) - int(fs / 2); fy = sy(y)
        print "I|" who "-" fs "|" fx "|" fy
        if (prize != "") {
            fx = fx + fs + sx(2); fy = fy + fs - ps + 2
            print "I|" prize "-" ps "|" fx "|" fy
        }
    }
}
function ticked(key) { return index(" " ticks " ", " " key " ") > 0 }

# Now, local: the Kindle's clock plus the forecast's UTC offset. The forecast only says when
# it was fetched, which goes stale between refreshes and when a fetch fails.
# Sets y, m, d, nowhm, today, now, wd (0 = Monday, -1 = unknown) and ti (today's daily row, or -1).
function clock(   l, i) {
    wd = -1; ti = -1
    if (epoch != "") {
        l = epoch + offset; civil(int(l / 86400)); y = CY; m = CM; d = CD
        nowhm = sprintf("%02d:%02d", int((l % 86400) / 3600), int((l % 3600) / 60))
    } else if (ftime != "") {
        y = substr(ftime, 1, 4) + 0; m = substr(ftime, 6, 2) + 0; d = substr(ftime, 9, 2) + 0
        nowhm = substr(ftime, 12, 5)
    } else return
    wd = weekday(y, m, d)
    today = sprintf("%04d-%02d-%02d", y, m, d); now = today "T" nowhm
    for (i = 0; i < nd; i++) if (dt[i] == today) ti = i
}

BEGIN {
    FS = ","; sec = 0; nh = 0; nd = 0; offset = off + 0  # counters must start numeric: an unset one indexes as ""
    if (W == "") W = 600
    if (H == "") H = 800
    units(600, 800)
    NCARDS = 1  # bottom cards on Today; with more than one, tapping the card shows the next
    NTHING = split("toilet brush-teeth get-dressed put-on-shoes winter-coat hat-and-gloves backpack", THING, " ")  # the checklist, in order
    words()
}
{ sub(/\r$/, "") }
/^$/ { sec++; next }
$1 == "time" || $1 == "latitude" { next }
sec == 0 { offset = $4 + 0 }
sec == 1 { ftime = $1; temp = $2; code = $3; hum = $4; isday = $5; feel = $6; wind = $7 }
sec == 2 { ht[nh] = $1; htemp[nh] = $2; hcode[nh] = $3; hrain[nh] = $4; hday[nh] = $5; nh++ }
sec == 3 { dt[nd] = $1; dcode[nd] = $2; dmax[nd] = $3; dmin[nd] = $4; drain[nd] = $5; dsum[nd] = $6; drise[nd] = $7; dset[nd] = $8; nd++ }

# The morning checklist: one list per child, side by side, in pictures. It follows a design
# drawn on a 920x1240 artboard, and every number here is that design's own.
# Across the top the days of the week, today's marked (the design has none: the user asked
# for them, in place of the hours the design had over the weather). Under them the day's
# weather in six columns: for 6, 9, 12, 15 and 18 o'clock the sky and the temperature, then
# an umbrella over the day's chance of rain. A tap on any of that opens the forecast, which
# has the way to the Kindle's home screen.
# Under it, for each child: the face, then tiles 198x170 two to a row, 12 apart. A thing to
# do is the "-todo" tile (a thin frame around its outlined picture) until it is tapped, then
# the "-done" one (thick frame, filled picture, a tick); another tap undoes it. Beside the
# first three is a star, a dashed outline until all three are done. Under the bag, what the
# child has on that day: one picture, or two side by side.
# With everything ticked the child has the day's reward (the design has none; untick one
# and it is gone again): an avatar, a picture named like the child's face ("boy-..."), takes
# the face's place at the face's size; anything else is a friend, and stands beside the face.
# A tryout has one thing more, left of the first face: a button with the weekday this is
# the checklist of, which goes on to the next day (loop.sh moves the clock it passes).
function checklist(   k, j, i, x0, x, col, who, take, n, na, tk, act, s, st, hrs, prize, few, nt) {
    clock()
    units(920, 1240)
    # In a tryout a tap on the days of the week goes on to the next day. (Its zone comes
    # before the weather's, which it lies in: the first zone a tap is in wins.)
    if (tryout) zone(0, 0, 920, 54, "day:next")
    zone(0, 0, 920, 192, "tab:today")
    col = 856 / 6
    if (ftime == "") text("R", 26, 32, 32, 96, "g", L["no data"])
    else if (ti < 0) text("R", 26, 32, 32, 96, "g", L["no forecast"])
    else {
        # Each icon before its text: its file is a little bigger than its place in the
        # column, and its white edge would paint over it. For the same reason the days of
        # the week, which the icons' top edges reach, are drawn after all this.
        n = split("06 09 12 15 18", hrs, " ")
        for (j = 1; j <= n; j++) {
            x = 32 + col * (j - 1); s = today "T" hrs[j] ":00"
            for (i = 0; i < nh; i++) if (ht[i] == s) {
                img(icon(hcode[i], hday[i]), 84, x + col / 2 - 42, 50)
                text("B", 44, x, 920 - x - col, 131, "c", deg(htemp[i]))
            }
        }
        x = 32 + col * 5
        box(x, 60, 2, 116, "B")
        img("umbrella", 84, x + col / 2 - 42, 50)
        text("B", 44, x, 32, 131, "c", pct(drain[ti]))
    }
    weekdays()
    box(32, 190, 856, 2, "B")
    box(459, 214, 2, 990, "B")  # between the two children
    # The weekend's list is the short one: the first three things only, with the face, the
    # tiles and a friend all bigger (the user's: "the kids can be bigger and the icons as
    # well"). The tiles are one under the other in the middle of each half. There is no
    # star: the three things are the whole list, and what a finished list gets is the reward.
    few = wd >= 0 && index(shortdays, wd + 1) > 0
    nt = few ? 3 : NTHING
    if (!few) box(32, 724, 856, 2, "B")   # above: before the star. Below: on the way out.
    if (tryout && !few) {  # the long list has room for a button as well; on the short one the days above are it
        zone(0, 192, 160, 348, "day:next")
        frame(32, 222, 112, 100, 2)
        if (wd >= 0) text("B", 36, 32, 776, 234, "c", dayshort[wd + 1])
        text("R", 20, 32, 776, 284, "c", L["next day"])
    }
    for (k = 1; k <= 2; k++) {
        x0 = k == 1 ? 32 : 480
        who = k == 1 ? kid1 : kid2; take = k == 1 ? take1 : take2
        prize = k == 1 ? reward1 : reward2
        for (i = 1; i <= nt; i++) if (!ticked(k i)) prize = ""
        i = index(who, "-"); s = i ? substr(who, 1, i) : who "-"  # "boy-"
        if (prize != "" && substr(prize, 1, length(s)) == s) { who = prize; prize = "" }
        st = "star-todo"
        if (ticked(k "1") && ticked(k "2") && ticked(k "3")) st = "star-done"
        if (few) {
            # The face in the middle; with a friend, the two side by side take the width.
            if (who != "") img(who, 216, prize == "" ? x0 + 96 : x0 + 4, 208)
            if (prize != "") img(prize, 180, x0 + 224, 247)
            bigthing(k, 1, x0 + 70, 448); bigthing(k, 2, x0 + 70, 702); bigthing(k, 3, x0 + 70, 956)
            continue
        }
        if (who != "") img(who, 144, x0 + 132, 201)
        if (prize != "") img(prize, 128, x0 + 280, 219)
        na = 0
        if (wd >= 0) {
            n = split(take, tk, " ")
            if (wd < n && tk[wd + 1] != "-") na = split(tk[wd + 1], act, "+")
        }
        if (na > 2) na = 2
        thing(k, 1, x0, 354); thing(k, 2, x0 + 210, 354); thing(k, 3, x0, 536)
        img(st, 132, x0 + 243, 555)
        thing(k, 4, x0, 744); thing(k, 5, x0 + 210, 744); thing(k, 6, x0, 926); thing(k, 7, x0 + 210, 926)
        if (na == 1) img(act[1], 96, x0 + 261, 1108)
        else for (i = 1; i <= na; i++) img(act[i], 92, x0 + 110 + 102 * i, 1110)
    }
}

# One thing to do on the checklist: child k's thing number n, its tile's corner at x, y.
# The tile's file is 2 bigger all round than the tile (the thick frame of a done one), and
# a tap counts half way into the gap to the next tile.
function thing(k, n, x, y,   key, st) {
    key = k n
    st = ticked(key) ? "-done" : "-todo"
    print "I|" THING[n] st "-" sx(202) "x" sx(174) "|" sx(x - 2) "|" sy(y - 2)
    zone(x - 6, y - 6, x + 204, y + 176, "check:" key)
}

# The same on the weekend's short list: a tile of 268x230, its file 3 bigger all round, and
# 24 between one tile and the next.
function bigthing(k, n, x, y,   key, st) {
    key = k n
    st = ticked(key) ? "-done" : "-todo"
    print "I|" THING[n] st "-" sx(274) "x" sx(236) "|" sx(x - 3) "|" sy(y - 3)
    zone(x - 6, y - 12, x + 274, y + 242, "check:" key)
}

# The forecast: the Today and 10 days tabs.
function forecast() {
    # The days of the week are where the checklist has them, at the very top, on both tabs:
    # the row never moves, whatever screen is up. The forecast itself, laid out for 600x800,
    # starts under it: 26 of its units further down. (The row is 46 of the checklist's units
    # high from the top, which is 30 of these.)
    clock()
    weekdays()
    YOFF += sx(26)
    # The place name doubles as the Home button, so it is drawn (and its zone made) first.
    # The zone starts at the screen's top edge: the corner is still the way Home.
    text("B", 22, 20, 300, 16, "", place)
    zone(0, 0, 220, 52, "home")
    if (ftime == "") {
        text("B", 28, 20, 20, 90, "", L["no data"])
        text("R", 20, 20, 20, 134, "g", why == "" ? L["no data yet"] : L["failed"] reason(why))
        if (morning) { text("B", 22, 20, 20, 190, "", L["back"]); zone(0, 170, 600, 240, "tab:morning") }
        return
    }

    if (fetched != "") {
        l = fetched + offset
        stamp = sprintf("%02d:%02d", int((l % 86400) / 3600), int((l % 3600) / 60))
    } else stamp = substr(ftime, 12, 5)

    # Header: update time and battery beside the place, then the tabs.
    # (A long word for "offline" starts further left: FBInk can't align text to the right.)
    if (stale) text("B", 18, L["offline x"], 120, 19, "", L["offline"] stamp)
    else text("R", 18, 330, 120, 19, "g", L["updated"] stamp)
    if (batt != "") {  # battery outline with a level bar, then the percentage (bold when low)
        frame(490, 21, 30, 15, 2); box(520, 25, 3, 7, "B")
        box(493, 24, int(24 * (batt > 100 ? 100 : batt) / 100), 9, "B")
        text(batt <= 20 ? "B" : "R", 18, 528, 12, 19, "", pct(batt))  # "100 %", with its space, needs the 8 px more on the right
    }
    box(20, 48, 560, 1, "B")  # separates the place/update row from the tabs
    # The tabs split the width. While the morning checklist is on, a third one leads back to it.
    week = tab == "10d"
    ntabs = split(morning ? "today 10d morning" : "today 10d", tname, " ")
    split(L["tabs"], tlabel, "|")
    for (i = 1; i <= ntabs; i++) {
        x1 = i == 1 ? 20 : int(600 * (i - 1) / ntabs); x2 = i == ntabs ? 580 : int(600 * i / ntabs)
        cur = (i == 1 && !week) || (i == 2 && week)
        text(cur ? "B" : "R", 22, x1, 600 - x2, 60, cur ? "c" : "cg", tlabel[i])
        zone(i == 1 ? 0 : x1, 52, i == ntabs ? 600 : x2, 98, "tab:" tname[i])
        if (cur) box(int((x1 + x2) / 2) - 70, 90, 140, 4, "B")
    }
    box(20, 94, 560, 1, "B")

    if (week) {
        # One row per day: label, icon, rain-chance dots, rain amount, then min, a bar
        # placing the day's range within the 10 days' coldest-to-warmest, and max.
        lo = 999; hi = -999
        for (k = 0; k < 10 && ti >= 0 && ti + k < nd; k++) {
            i = ti + k
            if (dmin[i] != "" && dmin[i] + 0 < lo) lo = dmin[i] + 0
            if (dmax[i] != "" && dmax[i] + 0 > hi) hi = dmax[i] + 0
        }
        for (k = 0; k < 10 && ti >= 0 && ti + k < nd; k++) {
            i = ti + k; r = 100 + 68 * k
            if (k == 0) text("B", 24, 20, 470, r + 20, "", L["today"])
            else {
                dd = substr(dt[i], 9, 2) + 0
                text("R", 22, 20, 500, r + 22, "g", dayshort[weekday(substr(dt[i], 1, 4) + 0, substr(dt[i], 6, 2) + 0, dd) + 1])
                text("B", 24, 72, 480, r + 20, "", dd)
            }
            img(icon(dcode[i], 1), 48, 124, r + 10)
            dots = int((drain[i] + 10) / 20); if (dots > 5) dots = 5
            if (dots < 0) dots = 0
            strip("dots-" dots, 184, r + 27)
            if (dsum[i] == "" || dsum[i] < 0.05) rain = dots ? "0 mm" : L["dry"]  # "dry" beside filled dots reads as a contradiction
            else rain = (dsum[i] < 0.5 ? "<1" : sprintf("%.0f", dsum[i])) " mm"
            text("R", 18, 304, 228, r + 24, "g", rain)
            text("R", 26, 364, 172, r + 21, "c", deg(dmin[i]))
            text("R", 26, 520, 20, r + 21, "c", deg(dmax[i]))
            box(434, r + 31, 80, 6, "GRAYD")
            if (dmin[i] != "" && dmax[i] != "") {
                span = hi > lo ? hi - lo : 1
                x1 = 434 + int((dmin[i] - lo) * 80 / span + 0.5); x2 = 434 + int((dmax[i] - lo) * 80 / span + 0.5)
                if (x2 - x1 < 6) { x1 = x2 - 6 < 434 ? 434 : x2 - 6; x2 = x1 + 6 }
                box(x1, r + 31, x2 - x1, 6, "B")
            }
            if (k < 9) box(20, r + 67, 560, 1, "GRAYA")
        }
        if (ti < 0) text("R", 22, 20, 20, 130, "", L["no forecast"])
        return
    }

    # Now: big icon and temperature, then today and tomorrow.
    # Icon + temperature centred as a group between the frame line (x=20) and the
    # Today column (x=360). FBInk can't measure text, so estimate the temperature's
    # width from Amazon Ember Bold's rough advances (digits ~0.56 em, "-" ~0.36, "°" ~0.40).
    # Count digits and "-" only: awk counts the UTF-8 "°" as 2 bytes, so add it once.
    t = deg(temp); n = t; tw = 0.40
    tw += 0.56 * gsub(/[0-9]/, "", n) + 0.36 * gsub(/-/, "", n)
    # Icon art is ~124 px wide inside its 160 px box, 18 px in; 14 px gap to the number.
    # Shrink the number when it wouldn't fit (like -12°) instead of running into the column.
    px = 124; if (124 + 14 + tw * px > 336) px = int((336 - 138) / tw)
    gx = int(20 + (340 - (138 + tw * px)) / 2)
    img(icon(code, isday), 160, gx - 18, 104)
    text("B", px, gx + 138, 240, 132 + int((124 - px) / 2), "", t)
    text("R", 26, 20, 240, 268, "c", cond(code))
    s = feel == "" ? "" : L["feels"] deg(feel)
    if (hum != "") s = s == "" ? L["humidity"] pct(hum) : s L["and humidity"] pct(hum)
    text("R", 20, 20, 240, 304, "cg", s)
    if (ti < 0) text("R", 22, 360, 20, 120, "", L["no forecast"])
    else {
        text("R", 18, 360, 20, 112, "g", L["today"])
        text("B", 32, 360, 20, 132, "", deg(dmax[ti]) " / " deg(dmin[ti]))
        text("R", 22, 360, 20, 174, "", cond(dcode[ti]))
        w = wind == "" ? "" : " · " sprintf("%.0f", wind) " km/h"
        text("R", 18, 360, 20, 204, "g", chance(drain[ti]) w)
        if (ti + 1 < nd) {
            box(360, 238, 220, 1, "GRAYA")
            img(icon(dcode[ti + 1], 1), 48, 356, 256)
            text("R", 18, 414, 20, 248, "g", L["tomorrow"])
            text("B", 24, 414, 20, 270, "", deg(dmax[ti + 1]) " / " deg(dmin[ti + 1]))
            text("R", 18, 414, 20, 302, "g", chance(drain[ti + 1]))
        }
    }

    # Next hours, every 3 h. Widgets are separated by single rules, not boxed.
    box(20, 334, 560, 1, "B")
    start = nh
    for (i = nh - 1; i >= 0; i--) if (ht[i] > now) start = i
    for (s = 0; s < 7 && start + 3 * s < nh; s++) {
        i = start + 3 * s; x = 20 + 80 * s; r = 600 - x - 80
        text("R", 18, x, r, 354, "cg", hm(ht[i]))
        img(icon(hcode[i], hday[i]), 48, x + 16, 378)
        text("B", 24, x, r, 430, "c", deg(htemp[i]))
        text("R", 18, x, r, 466, "cg", pct(hrain[i]))
    }

    # Bottom card. To add one: raise NCARDS in BEGIN and draw it for its card number here.
    # Tapping the card then shows the next one, and dots show which one is up.
    box(20, 506, 560, 1, "B")
    card += 0
    if (card == 0) {  # the day: the date, and the two children
        text("B", 110, 20, 400, 516, "c", d)
        text("B", 44, 206, 20, 536, "", monname[m])  # "September" is the widest; it must stay on one line
        text("R", 24, 208, 20, 588, "g", y)
        if (ti >= 0 && drise[ti] != "") text("R", 18, 208, 20, 620, "g", L["sunrise"] hm(drise[ti]) " · " L["sunset"] hm(dset[ti]))
        kids(658)
    }
    if (NCARDS > 1) {
        nextcard = (card + 1) % NCARDS
        zone(0, 506, 600, 800, "card:" nextcard)
        x0 = 300 - 10 * NCARDS + 6
        for (j = 0; j < NCARDS; j++) if (j == card) box(x0 + 20 * j, 768, 8, 8, "B"); else frame(x0 + 20 * j, 768, 8, 8, 2)
    }
}

# Last in the file: every function it calls is defined above it.
END {
    print "S|" W "|" H
    if (tab == "morning") checklist(); else forecast()
    print "E"
}
