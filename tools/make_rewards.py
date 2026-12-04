#!/usr/bin/env python3
"""Plans the morning checklist's rewards ahead (stdlib only): which one each child gets on
which day for a finished list. Nothing is drawn by lot on the Kindle: loop.sh looks today
up in the file this writes, so a reward is the day's, however often the list is finished.

Run: python3 tools/make_rewards.py   ->  extensions/dashboard/rewards.txt
Rerun after adding or removing a drawing in kindle-all-icons/rewards/ (then make_icons.py
too), or after changing KID1, KID2, KID1_ONLY, KID2_ONLY, FRIEND_KINDS, MORNING_DAYS or
WEEKEND_DAYS in config.sh.

A child's rewards are the avatars named like their face (KID1=boy-curly-hair: every
boy-*.png) and every drawing that is neither child's avatar: the friends. Both children
have those, except the ones config.sh keeps for one of them (KID1_ONLY, KID2_ONLY).
Rewards come in kinds: the avatars, one kind of friend for each name beginning in
FRIEND_KINDS (rescue-pup: the pups), and the other friends (the animals).
On the days a checklist shows, the long one or the weekend's short one (MORNING_DAYS and
WEEKEND_DAYS, as far as they have hours set):
  - both children get the same kind, and never the same friend;
  - a kind comes on no more than RUN of them running;
  - for each child, a reward does not come back on any of the next APART checklist days;
  - and it is back within WITHIN of them. A calendar month has at least 20 weekdays, so
    every reward shows in every month.
Within those rules each day's pick is random, from a fixed seed. How much room that leaves
depends on how many rewards a child has: with APART + 2 of them only two are allowed on
any one day. And every kind needs enough rewards for both children: one child's three
animals can't keep up with five of the other's.
The other days get a pair of one kind too, for "Try the checklist": not one of the days
around it.
The days up to today are kept as the file has them (they may have been seen) and count for
the rules; the plan is new from tomorrow to the end of the year YEARS years on. Right after
a change of the rewards or the settings those old days can make the rules impossible to
keep at first. Then, in this order and only as far as needed: the first round may take
longer than WITHIN; a kind may run on for the first APART + 1 days; the old days are not
reckoned with at all. The tool says which, and from where every rule holds again.
A rerun with nothing changed (the drawings, the settings, the year) leaves the file as it is.
"""
import datetime as dt
import itertools
import random
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXT = ROOT / "extensions" / "dashboard"
OUT = EXT / "rewards.txt"
GIVEN = ROOT / "kindle-all-icons" / "rewards"
APART, WITHIN = 10, 20
RUN = 2     # the same kind of reward on at most this many checklist days running
YEARS = 5
NEAR = 5    # a day the checklist doesn't show gets none of the rewards this many days either side
KEEP = 60   # days of the past that stay in the file: enough for the rules to reach back
EPOCH = dt.date(1970, 1, 1)  # loop.sh finds a day by its number: days since then, local time
NEVER = -10 ** 9
TRIES = 2000  # steps back before one attempt at a plan is given up
LOOK = 150    # steps of looking ahead from one day before it is given up


class Stuck(Exception):
    pass


def setting(name):
    """A setting from config.sh, or from the household's own config.local.sh, whose lines
    replace the ones of the same name."""
    text = "\n".join(f.read_text() for f in (EXT / "config.sh", EXT / "config.local.sh") if f.exists())
    found = re.findall(rf'^{name}=(?:"([^"]*)"|([^\s#]*))', text, re.M)
    return (found[-1][0] or found[-1][1]) if found else ""


def kinds_of(names, faces, only, beginnings):
    """{kind: (the first child's rewards of it, the second child's)}: "avatar", one kind
    for each name beginning, and "friend" for the friends that have none of them."""
    own = [face.split("-")[0] + "-" for face in faces]
    kinds = {"avatar": tuple([n for n in names if n.startswith(own[child])] for child in (0, 1))}
    friends = [n for n in names if not n.startswith(tuple(own))]
    for kind in beginnings + ["friend"]:
        mine = [n for n in friends if n.startswith(kind)] if kind != "friend" else friends
        friends = [n for n in friends if n not in mine]
        kinds[kind] = tuple([n for n in mine if n not in only[1 - child]] for child in (0, 1))
    return {kind: both for kind, both in kinds.items() if both[0] or both[1]}


class Plan:
    """The rewards of both children, slot by slot (a slot is a day the checklist shows).
    last[child][reward] is the slot it was last shown in; due[child][reward] the slot it
    has to be shown again by."""

    def __init__(self, kinds, first, last, before, longer=0, loose=0):
        """`before`: the kinds of the slots just before the first, the latest last.
        `longer`: slots more than WITHIN that the rewards have for their first turn.
        `loose`: slots at the start in which a kind may come more than RUN times running."""
        self.kinds = kinds
        self.strict = first + loose
        self.kind_in = {first - 1 - n: kind for n, kind in enumerate(reversed(before))}  # slot -> its kind
        self.last = [dict(d) for d in last]
        self.due = [{r: max(last[c].get(r, NEVER) + WITHIN, first + WITHIN - 1) + longer
                     for both in kinds.values() for r in both[c]} for c in (0, 1)]

    def options(self, slot):
        """Every (kind, first child's reward, second child's) allowed in this slot: one
        kind, which the RUN slots before were not all of; neither reward shown in the last
        APART slots; and not the same friend."""
        found = []
        for kind, both in self.kinds.items():
            if slot >= self.strict and all(self.kind_in.get(slot - n) == kind for n in range(1, RUN + 1)):
                continue
            free = [[r for r in both[c] if slot - self.last[c].get(r, NEVER) > APART] for c in (0, 1)]
            found += [(kind, a, b) for a in free[0] for b in free[1] if a != b]
        return found

    def urgency(self, slot, option):
        """What to try first when looking ahead: what is due soonest, and between two
        alike the kind that has not come for longer."""
        ago = next((n for n in range(1, 2 * WITHIN) if self.kind_in.get(slot - n) == option[0]), 2 * WITHIN)
        return tuple(sorted((self.due[0][option[1]], self.due[1][option[2]]))) + (-ago,) + option

    def take(self, slot, option):
        """Shows an option's rewards in a slot. Returns what undoes that."""
        undo = [slot]
        self.kind_in[slot] = option[0]
        for c in (0, 1):
            r = option[1 + c]
            undo.append((self.last[c].get(r), self.due[c][r]))
            self.last[c][r], self.due[c][r] = slot, slot + WITHIN
        return undo

    def untake(self, option, undo):
        del self.kind_in[undo[0]]
        undo = undo[1:]
        for c in (0, 1):
            r = option[1 + c]
            self.due[c][r] = undo[c][1]
            if undo[c][0] is None:
                del self.last[c][r]
            else:
                self.last[c][r] = undo[c][0]

    def can_go_on(self, slot):
        """Whether from this slot on every reward can still be shown by the slot it is due:
        looked for by taking what is most urgent slot after slot, until each has had its
        turn, and going back on that where it leads nowhere (LOOK steps at most)."""
        self.steps = 0
        return self.reach(slot, [set(d) for d in self.due])

    def reach(self, slot, waiting):
        if not (waiting[0] or waiting[1]):
            return True
        self.steps += 1
        if self.steps > LOOK or any(self.due[c][r] < slot for c in (0, 1) for r in waiting[c]):
            return False
        for option in sorted(self.options(slot), key=lambda o: self.urgency(slot, o)):
            undo = self.take(slot, option)
            had = [c for c in (0, 1) if option[1 + c] in waiting[c]]
            for c in had:
                waiting[c].discard(option[1 + c])
            found = self.reach(slot + 1, waiting)
            for c in had:
                waiting[c].add(option[1 + c])
            self.untake(option, undo)
            if found:
                return True
        return False

    def fill(self, first, count, rng):
        """Rewards for the slots first .. first+count-1: [(kind, reward, reward), ...]. Each
        slot gets the first of its options, shuffled, after which the rest can go on. A
        slot with no such option means an earlier one was a mistake: back to that one, for
        its next option."""
        filled = []  # per slot: [the option taken, what undoes it, the options not tried yet]
        untried, back = None, 0
        while len(filled) < count:
            slot = first + len(filled)
            if untried is None:
                untried = self.options(slot)
                rng.shuffle(untried)
            while untried:
                option = untried.pop()
                undo = self.take(slot, option)
                if self.can_go_on(slot + 1):
                    filled.append([option, undo, untried])
                    untried = None
                    break
                self.untake(option, undo)
            else:
                back += 1
                if not filled or back > TRIES:
                    raise Stuck
                option, undo, untried = filled.pop()
                self.untake(option, undo)
        return [entry[0] for entry in filled]


def main():
    today = dt.date.fromisoformat(sys.argv[1]) if len(sys.argv) > 1 else dt.date.today()
    names = sorted(p.stem for p in GIVEN.glob("*.png"))
    assert names, f"{GIVEN} has no drawings"
    faces = [setting("KID1"), setting("KID2")]
    shown_on = ((setting("MORNING_DAYS") if setting("MORNING") else "")
                + (setting("WEEKEND_DAYS") if setting("WEEKEND") else ""))
    only = [setting("KID1_ONLY").split(), setting("KID2_ONLY").split()]
    avatar = tuple(face.split("-")[0] + "-" for face in faces)
    for child in (0, 1):
        for name in only[child]:
            assert name in names and not name.startswith(avatar), \
                f"KID{child + 1}_ONLY in config.sh names {name}: {GIVEN.name}/ has no such friend"
    assert not set(only[0]) & set(only[1]), "a friend is in both KID1_ONLY and KID2_ONLY: then nobody gets it"
    kinds = kinds_of(names, faces, only, setting("FRIEND_KINDS").split())
    for kind, both in kinds.items():
        assert both[0] and both[1], f"only one child has rewards of the kind {kind}: {both[0] + both[1]}"
    kind_of = [{r: kind for kind, both in kinds.items() for r in both[c]} for c in (0, 1)]

    def shows(day):  # the checklist shows on this day number
        return str((EPOCH + dt.timedelta(day)).isoweekday()) in shown_on

    def allowed(pair):  # a day's two rewards: each one the child's, of one kind, not the same
        return (all(pair[c] in kind_of[c] for c in (0, 1)) and kind_of[0][pair[0]] == kind_of[1][pair[1]]
                and pair[0] != pair[1])

    # What the file already says about the days up to today.
    now = (today - EPOCH).days
    end = (dt.date(today.year + YEARS, 12, 31) - EPOCH).days
    made_for = (f"# made for: days {shown_on}; apart {APART}, within {WITHIN}, {RUN} running; "
                + "; ".join(f"{kind}: {' '.join(both[0])} / {' '.join(both[1])}" for kind, both in kinds.items())
                + f"; to day {end}")
    days = {}  # day number -> [reward of child 1, reward of child 2]
    if OUT.exists():
        if made_for in OUT.read_text().splitlines() and re.search(rf"^{now} ", OUT.read_text(), re.M):
            print(f"{OUT.name}: nothing has changed, kept as it is")
            return
        for line in OUT.read_text().splitlines():
            part = line.split()
            if len(part) == 5 and part[0].isdigit() and now - KEEP <= int(part[0]) <= now:
                days[int(part[0])] = part[3:]
    if now in days and not allowed(days[now]):
        del days[now]  # today's is not a pair the rules allow any more
    start = max(days) + 1 if days else now

    slots = [d for d in range(min(days, default=start), end + 1) if shows(d)]
    slot_of = {d: n for n, d in enumerate(slots)}
    first = sum(1 for d in slots if d < start)
    last = [{days[d][c]: slot_of[d] for d in slots[:first] if d in days} for c in (0, 1)]
    before = [kind_of[0].get(days[d][0]) for d in slots[:first][-RUN:] if d in days]
    # With every rule; or else, if there are days before the plan to reckon with, giving way
    # to them step by step (see the top of this file). Each from two seeds.
    ways = [(last, before, 0, 0)]
    if any(last):
        ways += [(last, before, 5, 0), (last, before, WITHIN, 0), (last, before, 0, APART + 1),
                 (last, before, WITHIN, APART + 1), ([{}, {}], [], 0, 0)]
    picked = None
    for way in ways:
        for attempt in ("", " b"):
            try:
                rng = random.Random(f"{EPOCH + dt.timedelta(start)}{attempt}")
                picked = Plan(kinds, first, *way).fill(first, len(slots) - first, rng)
                break
            except Stuck:
                continue
        if picked:
            break
    else:
        sys.exit("No plan keeps the rules with these rewards. Every kind needs enough of them for both\n"
                 f"children ({APART + 1} or more a child in all, and neither with far fewer of a kind than the other):\n"
                 + "\n".join(f"  {kind}: {len(both[0])} and {len(both[1])}" for kind, both in kinds.items()))
    forgot, longer, loose = way[0] is not last, way[2], way[3]
    for day, option in zip(slots[first:], picked):
        days[day] = list(option[1:])
    every = [(kind, a, b) for kind, both in kinds.items() for a in both[0] for b in both[1] if a != b]
    for day in range(start, end + 1):  # the days in between
        if shows(day):
            continue
        near = [{days[d][c] for d in range(day - NEAR, day + NEAR + 1) if d in days} for c in (0, 1)]
        days[day] = list(rng.choice([o for o in every if o[1] not in near[0] and o[2] not in near[1]] or every)[1:])

    # The rules, checked on what is about to be written, from today on.
    assert all(allowed(days[d]) for d in days if d >= now), "a day's two rewards are not of one kind, or the same"
    for child in (0, 1):
        seen, gaps = {}, []
        for day in slots:
            if day not in days:
                continue
            reward = days[day][child]
            if seen.get(reward, NEVER) >= first:  # both times in what is new
                gaps.append(slot_of[day] - seen[reward])
            seen[reward] = slot_of[day]
        months = {}
        for day in slots[first:]:
            date = EPOCH + dt.timedelta(day)
            months.setdefault((date.year, date.month), []).append(days[day][child])
        # Not the first month, which may have started before the plan (nor the second, if
        # the first round took longer), nor one with too few checklist days for the rule to
        # reach across (MORNING_DAYS with few days).
        whole = [m for m in sorted(months)[2 if longer or forgot else 1:] if len(months[m]) >= WITHIN]
        short = [m for m in whole if len(set(months[m])) < len(kind_of[child])]
        print(f"child {child + 1} ({faces[child]}): {len(kind_of[child])} rewards, the same one again after "
              f"{min(gaps)} to {max(gaps)} checklist days; all of them in {len(whole) - len(short)} of {len(whole)} months")
        assert min(gaps) > APART and max(gaps) <= WITHIN and not short, "the rules don't hold: see the numbers above"
    runs_from = slots[min(first + loose, len(slots) - 1)]  # the day from which a kind runs no longer than RUN
    said = EPOCH + dt.timedelta(runs_from)
    if forgot:
        print("after this change the days before it could not be reckoned with: in the first weeks a reward "
              f"can come back sooner than after {APART} checklist days, once")
    if longer:
        print(f"after this change the first round can take up to {longer} checklist days longer than {WITHIN}")
    if loose:
        print(f"after this change a kind can come on more than {RUN} checklist days running until {said}")
    share = {kind: sum(kind_of[0][days[d][0]] == kind for d in slots[first:]) for kind in kinds}
    row = [kind_of[0].get(days[d][0]) for d in slots[max(first + loose - (0 if forgot else RUN), 0):] if d in days]
    longest = max(sum(1 for _ in run) for _, run in itertools.groupby(row))
    print("days of each kind: " + ", ".join(f"{kind} {100 * n // (len(slots) - first)}%" for kind, n in share.items())
          + f"; the same kind on at most {longest} checklist days running")
    assert longest <= RUN, f"a kind comes on more than {RUN} days running"

    lines = ["# The reward each child gets for a finished morning checklist, day by day. Planned ahead",
             "# by tools/make_rewards.py (the rules are at its top); loop.sh looks today up by the",
             "# first number: the days since 1 January 1970, local time.",
             made_for,
             f"# new from day {start}, with a kind on no more than {RUN} days running from day {runs_from}",
             f"# day, weekday, date, {faces[0]}'s, {faces[1]}'s"]
    for day in sorted(days):
        date = EPOCH + dt.timedelta(day)
        lines.append(f"{day} {date:%a} {date} {days[day][0]} {days[day][1]}")
    OUT.write_text("\n".join(lines) + "\n")
    print(f"{OUT.name}: {EPOCH + dt.timedelta(min(days))} to {EPOCH + dt.timedelta(end)}, new from {EPOCH + dt.timedelta(start)}")


if __name__ == "__main__":
    sys.exit(main())
