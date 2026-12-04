# rekindle-kids

A jailbroken Kindle Paperwhite 3 as a wall display: the weather forecast for most of the day, and on mornings a checklist in pictures for two children who can't read yet. It runs on the Kindle itself, fetches the forecast from [Open-Meteo](https://open-meteo.com/) over Wi-Fi and sleeps between refreshes, so a charge lasts.

<table>
  <tr>
    <td><img src="docs/checklist.png" width="200" alt="The weekday checklist, partly ticked"></td>
    <td><img src="docs/checklist-done.png" width="200" alt="Both lists finished, with a dinosaur and a unicorn beside the faces"></td>
    <td><img src="docs/weekend.png" width="200" alt="The weekend's short checklist"></td>
    <td><img src="docs/today.png" width="200" alt="The forecast for today"></td>
  </tr>
  <tr>
    <td>A weekday morning</td>
    <td>Everything ticked: the day's reward</td>
    <td>The weekend's short list</td>
    <td>The forecast</td>
  </tr>
</table>

The pictures are previews made on a computer with the example settings. On the Kindle the text is in Amazon Ember.

## What it shows

**The forecast.** Now, today and tomorrow, the next hours, and a second tab with ten days. It refreshes hourly, skips the hours you set as quiet (the night, the hours nobody is home), and suspends the Kindle in between.

**The weekday checklist.** In the morning's window the screen belongs to the children, side by side:

- seven things to tick with a finger: toilet, teeth, clothes, then shoes, coat, hat and gloves, backpack;
- a star once the first three are done;
- under the backpack, what that child has on that day (soccer, music school, the library...), so it gets packed;
- across the top, the days of the week with today marked and the weekend in grey, and the day's weather in pictures;
- for a finished list, a reward: the child's face turns into a firefighter or a ninja, or an animal friend comes to stand beside it.

A tick redraws only its own tile, in about a second. The Kindle stays awake for the whole window.

**The weekend's checklist.** Only the first three things, with everything bigger.

**Rewards** are planned years ahead by a script, not drawn by lot on the Kindle, so unticking and ticking again brings the same one back. On any day both children get the same kind of reward and never the same friend, and a child doesn't see a reward again for ten checklist days.

## What you need

- A **Kindle Paperwhite 3** (7th generation, 1072×1448) that is jailbroken. This was developed on one with firmware 5.9.6.1, jailbroken with WinterBreak2, where every `.sh` file in `documents/` shows up in the library and runs when tapped. Nothing else has been tried.
- Wi-Fi the Kindle already knows.
- A computer with `sh`, `awk` and `python3` if you want to change pictures or settings and preview them. Nothing needs installing: the tools use only Python's standard library.

Another Kindle of the same era may work: the included FBInk build covers several (see [FBInk-SOURCE.txt](extensions/dashboard/bin/FBInk-SOURCE.txt)), and a different screen needs `SCREEN_W` and `SCREEN_H` set and the icons made again. For a Kindle with KUAL there is a menu (`config.xml`, `menu.json`) that has not been tested.

A jailbroken Kindle and a script that pauses its interface are yours to answer for.

## Installing

1. Put your own place and week into a file `extensions/dashboard/config.local.sh` (see [Settings](#settings)). Without it you get Vienna and a made-up week.
2. Plug the Kindle into the computer and copy two things onto it:
   - the folder `extensions/dashboard` into the Kindle's `extensions/` folder;
   - the files `documents/dashboard-*.sh` into the Kindle's `documents/` folder.

   On a Mac, copy with `cp -X` or remove the `._*` files afterwards: `find /Volumes/Kindle/extensions -name '._*' -delete`.
3. Eject. In the Kindle's library tap **Dashboard - Probe** and leave the screen alone for half a minute. Plug the Kindle in again and read `extensions/dashboard/probe.txt`: under `curl https exit code` it should say `exit 0`, and `/tmp` should be on tmpfs.
4. Eject and tap **Dashboard - Start**.

To get the Kindle back, tap the place's name at the top left of the forecast. Plugging the Kindle into a computer also ends the dashboard.

| In the library | What it does |
| --- | --- |
| Dashboard - Start | Starts the dashboard. |
| Dashboard - Stop | Stops it and puts Wi-Fi, the front light and the screensaver back as they were. |
| Dashboard - Try the checklist | Shows the checklist for 15 minutes at any hour. A tap on the row of days goes on to the next day, and a list finished again gets the next reward. |
| Dashboard - Probe | Writes what this Kindle has into `probe.txt`. |
| Dashboard - Autostart on / off | Starts the dashboard 90 seconds after every boot, or stops doing so. This writes a boot job to the Kindle's system partition. |

Changed settings count after Stop and Start.

## Settings

Everything is in [config.sh](extensions/dashboard/config.sh), with a comment on each line. The values there are examples. Put your own into `config.local.sh` next to it: a line there replaces the line of the same name, and git ignores the file, so your address and your children's week stay out of anything you publish.

```sh
# extensions/dashboard/config.local.sh
PLACE="Graz"
LAT=47.0707
LON=15.4395
UI_LANG="de"                 # en, sl or de
MORNING="6:45-8:15"          # the weekday checklist, local time
WEEKEND="7:30-10:00"         # the short one; "" for none
QUIET_WEEKDAYS="8-15"        # no refreshes while nobody is home
KID1_TAKE="- soccer - - library - -"      # Monday to Sunday, "-" for nothing,
KID2_TAKE="swimming - art-class+music-school - - - -"   # "+" between two
```

The words in `KID1_TAKE` and `KID2_TAKE` are the names of the drawings in `kindle-all-icons/routine-and-activities/`.

The texts on screen are English, with Slovenian and German to choose. They are one table at the top of [render.awk](extensions/dashboard/render.awk); another language is another block there.

## Your own pictures

The pictures are drawings in [kindle-all-icons](kindle-all-icons): black outlines on a transparent background.

| Folder | What is in it |
| --- | --- |
| `kid-portraits/` | The two faces. `KID1` and `KID2` in the settings name them. |
| `checklist-states/` | Each thing to tick, as `<name>-outline.png` (to do) and `<name>-filled.png` (done). |
| `routine-and-activities/` | What a child takes along on a day. |
| `rewards/` | A drawing named like a face (`boy-ninja.png` for `boy-curly-hair`) is an avatar and takes the face's place. Anything else is a friend and stands beside it. |

After changing a drawing, make the icons again. After changing the rewards or the children, plan the rewards again:

```sh
python3 tools/make_icons.py      # about a minute
python3 tools/make_rewards.py    # says so if the rules can't be kept with these drawings
```

## Trying it on a computer

```sh
sh extensions/dashboard/check.sh     # every check; prints "ok"
```

To see a screen, fetch a forecast the way the Kindle does and turn it into a page:

```sh
. extensions/dashboard/config.sh
eval "$(grep '^URL=' extensions/dashboard/loop.sh)"
curl -sf "$URL" > weather.csv

awk -v W=1072 -v H=1448 -v place="$PLACE" -v batt=87 -v epoch="$(date +%s)" -v tab=today \
    -f extensions/dashboard/render.awk weather.csv | python3 tools/preview.py > preview.html
```

For the checklist add `-v tab=morning -v morning=1 -v kid1="$KID1" -v kid2="$KID2" -v take1="$KID1_TAKE" -v take2="$KID2_TAKE" -v ticks="11 12 21"`, and `-v lang=de` for another language. The preview uses Helvetica, so spacing differs a little from the Kindle's.

## How it works

- `loop.sh` is the only process that draws. It turns Wi-Fi on, fetches, turns it off, renders, and suspends the Kindle with a wake alarm for the next refresh or the next checklist.
- `render.awk` turns the forecast into a list of drawing commands and tap zones in screen pixels. It runs on the Kindle's busybox awk and on a computer alike, which is what the checks and the preview rely on.
- [FBInk](https://github.com/NiLuJe/FBInk) draws the commands. A watcher reads raw touches and looks them up in the zones of the screen being shown.
- The Kindle's own interface is paused while the dashboard runs and resumed when it ends, however it ends.

[CLAUDE.md](CLAUDE.md) has the long version: the working notes of this project, which was written with Claude Code. It records what has been seen working on the device and what has not.
