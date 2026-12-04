# Dashboard settings. Sourced by loop.sh and stop.sh (through common.sh): plain sh
# assignments only. Changes take effect after Stop then Start.
# The values here are examples. Put your own in a file config.local.sh next to this one:
# any line there replaces the line of the same name here, and that file stays out of the
# repository.

PLACE="Vienna"                 # shown top left; tapping it goes back to the Kindle Home
LAT=48.2082
LON=16.3738                   # the timezone is derived from these by Open-Meteo

UI_LANG="en"                # the language of the texts on screen: en, sl or de

SCREEN_W=1072               # Kindle Paperwhite 3 (7th gen). The layout is written for 600x800
SCREEN_H=1448               # and scaled to this; rerun tools/make_icons.py after changing it.

INTERVAL=3600               # seconds between weather refreshes (forecasts update about hourly)
RETRY=600                   # after a failed fetch try again this soon, doubling up to INTERVAL
QUIET_DAILY="0-6"           # local hour ranges with no weather fetch, every day: "0-6" means
                            # from 00:00 until 06:00. Several ranges: "0-6 13-14". Empty = none.
QUIET_WEEKDAYS="8-16"       # extra ranges on Monday to Friday only

# The morning checklist: in this window the screen shows a checklist in pictures for each of
# two children instead of the forecast, and the Kindle stays awake so that every tap works.
# The forecast is fetched when the window opens (taps are taken meanwhile) and not again
# until it closes.
MORNING="6:30-8:00"         # local time, from-to. Empty = no checklist.
MORNING_DAYS="12345"        # the weekdays it shows on: 1 = Monday ... 7 = Sunday
# On the weekend the checklist is a short one: only the first three things (toilet, teeth,
# getting dressed), with the faces and the pictures bigger. It has its own hours.
WEEKEND="7:00-9:30"         # local time, from-to. Empty = no checklist on the weekend.
WEEKEND_DAYS="67"           # the weekdays of the short checklist
# The pictures are the drawings in kindle-all-icons/ (in the project, next to extensions/),
# named here by their file names; rerun tools/make_icons.py after changing or adding one.
KID1=boy-curly-hair             # the face above the left list, from kid-portraits/
KID2=girl-original-hairstyle    # and above the right one
# What each child has on that day and so has to take along, from Monday to Sunday: one word
# per day, "-" for nothing, "+" between two. The pictures are the ones in
# routine-and-activities/: athletics, general-exercise-boy, general-exercise-girl,
# music-school, dance-lessons, library, art-class, soccer, swimming. Each day's
# activities appear under the backpack.
KID1_TAKE="- soccer - swimming+music-school library - -"
KID2_TAKE="swimming art-class - dance-lessons - - -"
# A child with everything ticked gets the day's reward, a drawing from rewards/: an avatar
# named like their face (KID1=boy-curly-hair: any boy-*.png), which takes the face's place,
# or a friend (every other drawing: living things only), which stands beside it. Both
# children can get every friend, except the ones listed here for one of them: those the
# other never gets.
KID1_ONLY="dragon"
KID2_ONLY="unicorn cat"
# On any one day both children get the same kind of reward, and never the same friend: an
# avatar each, or a friend each of one kind. The friends whose names begin with a word
# listed here are a kind of their own (the rescue pups); all the others are one more kind
# (the animals). A kind comes on no more than two checklist days running.
FRIEND_KINDS="rescue-pup"
# Which reward on which day is planned ahead in rewards.txt: rerun tools/make_rewards.py
# after adding or removing a drawing in rewards/, or after changing KID1, KID2, the three
# lines above or MORNING_DAYS.

IDLE=20                     # seconds after the last touch (or a power-button wake) before going
                            # back to the home screen and to sleep
WIFI_WAIT=60                # longest wait for Wi-Fi to bring data after turning it on
SLEEP=1                     # 1 = suspend between refreshes, 0 = stay awake (Wi-Fi still goes off)
FRONTLIGHT=0                # front light level (0-24) while the dashboard runs; the old level
                            # comes back on Stop. Empty = leave the light alone.

TOUCH=/dev/input/event1     # touchscreen device (Probe records what this Kindle has)
FONT=""                     # leave empty to pick a Kindle system font automatically
FONT_BOLD=""
GREY=BLACK                  # colour of secondary text: BLACK, or a grey from GRAY1 (darkest) to GRAYE
LOG="/mnt/us/extensions/dashboard/log.txt"  # a file to log to (a few lines per refresh). On for
                            # the first runs on the device; set to "" once it works.
