# Bot duels on Cyber and Ruin

Both versions ran headlessly at 60 physics ticks per second with the protocol-6 duel server and movement rules at `1563fff`. The baseline used the original bot with the same corrected benchmark harness and map ceilings. Each map, skill and seed combination ran 40 rounds per version with a 120-second draw limit. Win share uses decided rounds. Mean length includes draws.

| Map | Skill, both bots | Baseline jetpack share and mean length | Updated jetpack share and mean length |
| --- | ---: | ---: | ---: |
| cyber | 0.5 | 60.0% · 19.5 s · 0 draws | 62.5% · 27.2 s · 0 draws |
| cyber | 0.8 | 53.8% · 16.1 s · 0 draws | 61.3% · 21.7 s · 0 draws |
| ruin | 0.5 | 68.4% · 25.0 s · 1 draw | 59.5% · 33.6 s · 1 draw |
| ruin | 0.8 | 38.8% · 22.8 s · 0 draws | 58.8% · 27.3 s · 0 draws |

R is rifle, P is pistol, K is knife, H is heavy knife and S is sniper. Weapon counts show the killing shot.

| Map | Skill | Seed | Bot | Jetpack wins | Climber wins | Draws | Jetpack share | Mean seconds | Jetpack kills | Climber kills |
| --- | ---: | ---: | --- | ---: | ---: | ---: | ---: | ---: | --- | --- |
| cyber | 0.5 | 0 | Baseline | 24 | 16 | 0 | 60.0% | 18.6 | R20 P4 | R13 P2 K1 |
| cyber | 0.5 | 0 | Updated | 25 | 15 | 0 | 62.5% | 32.3 | R23 P2 | R15 |
| cyber | 0.5 | 1 | Baseline | 24 | 16 | 0 | 60.0% | 20.4 | R22 P2 | R14 P2 |
| cyber | 0.5 | 1 | Updated | 25 | 15 | 0 | 62.5% | 22.1 | R25 | R13 P1 K1 |
| cyber | 0.8 | 0 | Baseline | 23 | 17 | 0 | 57.5% | 16.7 | R23 | R16 K1 |
| cyber | 0.8 | 0 | Updated | 28 | 12 | 0 | 70.0% | 23.0 | R28 | R12 |
| cyber | 0.8 | 1 | Baseline | 20 | 20 | 0 | 50.0% | 15.5 | R20 | R20 |
| cyber | 0.8 | 1 | Updated | 21 | 19 | 0 | 52.5% | 20.4 | R21 | R19 |
| ruin | 0.5 | 0 | Baseline | 27 | 12 | 1 | 69.2% | 27.5 | R21 P6 | R12 |
| ruin | 0.5 | 0 | Updated | 26 | 14 | 0 | 65.0% | 32.3 | R24 K2 | R14 |
| ruin | 0.5 | 1 | Baseline | 27 | 13 | 0 | 67.5% | 22.5 | R23 P4 | R9 P4 |
| ruin | 0.5 | 1 | Updated | 21 | 18 | 1 | 53.8% | 35.0 | R21 | R18 |
| ruin | 0.8 | 0 | Baseline | 16 | 24 | 0 | 40.0% | 21.7 | R16 | R24 |
| ruin | 0.8 | 0 | Updated | 20 | 20 | 0 | 50.0% | 28.6 | R19 K1 | R20 |
| ruin | 0.8 | 1 | Baseline | 15 | 25 | 0 | 37.5% | 23.9 | R13 P2 | R24 P1 |
| ruin | 0.8 | 1 | Updated | 27 | 13 | 0 | 67.5% | 26.0 | R27 | R13 |

The baseline measured 41.0–43.2 µs per bot tick, with a worst tick of 476 µs. The updated matrix ran four processes concurrently and measured 50.6–54.3 µs per bot tick, with a worst tick of 9.4 ms. In separate five-round samples at skill 0.5 and seed 0, the updated bot averaged 43.8 µs on Cyber and 48.0 µs on Ruin, with worst ticks of 1.8 ms and 2.7 ms respectively. These timings cover command generation and include the one-time street graph build.

A skill of 0.8 now needs about 250 ms of initial visual contact before a shot. The bot checks its view cone even at close range and uses rough gunfire locations. Taking damage no longer reveals the hidden shooter's position. It samples visible motion every 90 ms, and hard flight turns increase aim error and narrow the firing window. Height and fast access to new sightlines still favour the jetpack, especially over open streets and exposed walls. The owner’s human scores predate this change.

`film_test` passed on both maps with seeds 0 and 1. The longest stationary stretch was 1.4 s, and all four runs recorded zero dry tanks in flight and zero ticks outside the arena. Both headless reels reached the final kill, and all four still setups ran on each map. The headless runs produced logs only.

The ramp-grab, walk-to-wall auto-attach and wall-following dash commits were pending on the integration branch when this matrix ran.

## night-12: cover, height and varied openings

Eight runs each (both maps, skill 0.5 and 0.8, seeds 0 and 1, 40 rounds); route spread over the first 20 rounds. "Before" is night-11 with the same harness.

| Measure | Before | After |
| --- | ---: | ---: |
| Jetpack share of decided rounds, mean | 61.4% | 55.4% |
| Jetpack searching time on the street | 11.7% | 2.4% |
| Climber searching time on the street | 50.7% | 19.9% |
| Jetpack exposed (seen, not seeing), share / per round | 1.6% / 0.47 s | 1.3% / 0.61 s |
| Climber exposed, share / per round | 3.8% / 1.07 s | 2.3% / 1.06 s |
| Jetpack largest opening route | 95-100% | 10-40% (8-18 routes) |
| Climber largest opening route | 26-60% | 15-30% (7-12 routes) |
| Mean round length | 21-36 s | 31-61 s |

Head to head, skill 0.8 beats 0.5 in 85-94% of decided rounds as jetpack and 77-90% as climber (seed 0, 40 rounds each).

Not done: hanging under bridge decks. Rounds are slower because both bots hide more.

## The jetpack bot flies

40 rounds per map and skill (after: seeds 21 and 22, 20 rounds each; before: seed 0). Hard is skill 0.8. Shares are of the jetpack's time alive.

| Measure | Hard, before | Hard, after | 0.5, before | 0.5, after |
| --- | ---: | ---: | ---: | ---: |
| Jetpack-climber-draw, concrete | 24-16-0 | 18-21-1 | 16-23-1 | 24-15-1 |
| Jetpack-climber-draw, neon | 19-20-1 | 15-25-0 | 18-20-2 | 15-24-1 |
| Flying, concrete / neon | 27% / 33% | 45% / 48% | 25% / 30% | 36% / 36% |
| On a roof standing still | 22% / 22% | 8% / 8% | 24% / 25% | 12% / 12% |
| On a roof moving | 37% / 32% | 38% / 36% | 37% / 34% | 43% / 45% |
| Standing still in the climber's clear line | 2.9% / 2.4% | 0.6% / 0.8% | 4.4% / 3.8% | 1.0% / 1.5% |
| Tanks burnt a minute | 4.1 / 5.0 | 6.9 / 7.3 | 3.8 / 4.5 | 5.5 / 5.5 |
| Shots flying / standing still / all, both maps | 654 / 292 / 1751 | 1058 / 44 / 1639 | 761 / 544 / 2442 | 1685 / 125 / 2658 |
| Over 6 m away 2 s after a hit, both maps | 51 of 68 | 50 of 61 | 46 of 98 | 94 of 119 |
| Longest stand still, jetpack / climber | 2.1 s / 2.0 s | 2.2 s / 1.8 s | 2.2 s / 1.9 s | 2.1 s / 1.9 s |

The tank never ran dry in the air. Three falls in the 160 rounds after ended on the street with too little fuel to restart. The two 20-round halves of one sample differed by up to 28 points, so splits of this size are rough. The bots cost about 56 µs a tick, from 50 before, four runs at once both times.

One 20-round run each: Hard jetpack against Easy (0.3) climber on neon 18-2 (an earlier build of this change); Easy jetpack against Hard climber on concrete 2-17-1; rigs traded every round, Hard, neon 11-9; Hard with 15% more speed sideways, tried in a scratch copy, 10-10 on concrete and 11-9 on neon.

The bot fires at the claw (38 bursts, 35 claw hits in the 160 rounds) but never broke one: a break takes eight rifle hits inside one short pull.

`--duel-swap` trades rigs each round, `--duel-reels` keeps the climber on its long claw, `--duel-log` adds time, shots, hits and deaths by phase.

## dawn-6 speeds, flights planned with the strafe bonus

Climber 10% slower, jetpack up to 12.65 m/s sideways and 6.6 m/s on foot. The bot times its flights with `FLIGHT_STRAFE_BONUS` and `FLIGHT_STRAFE_RAMP` from the angle between its path and its view, and with nobody in sight it watches the likeliest place while it flies past. 40 rounds each, seed 31, one run at a time.

| Measure | Concrete, Hard | Neon, Hard | Concrete, 0.5 | Neon, 0.5 |
| --- | ---: | ---: | ---: | ---: |
| Jetpack-climber-draw | 19-21-0 | 20-20-0 | 23-16-1 | 23-14-3 |
| Flying | 48% | 48% | 37% | 34% |
| Falling | 9% | 9% | 9% | 8% |
| On a roof standing still / moving | 9% / 34% | 9% / 34% | 13% / 41% | 14% / 44% |
| Standing still in the climber's clear line | 0.7% | 1.0% | 1.3% | 1.2% |
| Tanks burnt a minute | 7.3 | 7.3 | 5.6 | 5.2 |
| Longest stand still, jetpack / climber | 2.1 s / 1.9 s | 1.5 s / 1.5 s | 2.1 s / 1.5 s | 1.8 s / 1.7 s |

A second Neon sample at Hard, seed 32, came out 18-22-0: 38-42 over 80 rounds, no clear lean, so nothing was tuned for that map. Most Hard jetpack deaths on Neon still come on the way down to a landing (12 of 20 in seed 31). No dry tanks; three falls in the 200 rounds ended on the street low on fuel.

## Bots that hear, trace shots, flank, snipe and never stand still

40 rounds each, seed 41, one run at a time, before dawn's fifteen movement techniques. "Before" is the last bot with rifles only; "after" picks rifle or sniper each life. Jetpack / climber throughout.

| Measure | Concrete Hard before | after | Neon Hard before | after | Concrete Easy before | after | Neon Easy before | after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Wins, draws | 23 / 17, 0 | 19 / 21, 0 | 21 / 19, 0 | 18 / 22, 0 | 14 / 26, 0 | 17 / 23, 0 | 18 / 18, 4 | 27 / 12, 1 |
| Mean round | 22.9 s | 18.6 s | 24.9 s | 20.4 s | 42.7 s | 52.4 s | 60.3 s | 58.4 s |
| Damage a minute | 340 / 315 | 396 / 411 | 296 / 283 | 353 / 365 | 153 / 180 | 135 / 149 | 113 / 112 | 140 / 107 |
| Jetpack shots moving, still | 905, 34 | 800, 4 | 764, 22 | 942, 7 | 1460, 96 | 2444, 18 | 1475, 96 | 2439, 11 |
| Climber shots moving, still | 247, 561 | 816, 9 | 207, 480 | 840, 10 | 481, 807 | 2304, 13 | 569, 838 | 2135, 22 |
| Longest stand still | 1.4 / 1.8 s | 0.52 / 0.65 s | 1.9 / 1.8 s | 0.55 / 0.70 s | 2.1 / 1.8 s | 0.55 / 0.73 s | 2.0 / 1.9 s | 0.62 / 0.68 s |

| After only | Concrete Hard | Neon Hard | Concrete Easy | Neon Easy |
| --- | ---: | ---: | ---: | ---: |
| Jetpack found them by sight, tracer, shot, sound | 9, 0, 0, 34 | 9, 2, 0, 38 | 12, 0, 0, 39 | 17, 1, 1, 36 |
| Climber found them by sight, tracer, shot, sound | 7, 4, 0, 33 | 8, 4, 0, 35 | 8, 7, 2, 42 | 13, 9, 0, 34 |
| Jetpack flanks tried, landed | 13, 6 | 15, 5 | 30, 6 | 30, 6 |
| Climber flanks tried, landed | 2, 2 | 0, 0 | 7, 1 | 4, 1 |
| Jetpack time flying, falling, on roofs | 49.6, 17.9, 32.0% | 47.0, 15.0, 37.7% | 39.5, 17.6, 42.5% | 42.0, 18.1, 39.1% |
| Climber time on walls, roofs, street | 46.1, 19.9, 26.2% | 52.5, 15.8, 22.5% | 44.9, 20.9, 27.6% | 51.4, 17.1, 23.9% |

- New against old at Hard, 20 rounds each: the new climber beat the old jetpack 14-6 and 18-2; the new jetpack beat the old climber 14-5 and 12-7, with one draw each. The climber tried 32 flanks there and landed 11: bots that hear each other seldom look away.
- Hard beat Easy in all 52 rounds, whichever rig it had.
- A run fails if a living bot stays within a metre for any second (`still_watch.gd`). `film_test` makes the same check.
- A bot costs about 72 µs a tick, up from 50. The first tick builds the street graph, 21-41 ms. The Concrete Hard run shared the machine with another test, so its timings are not used.
- Not one of these has been played against by a person.

## The bots learn the movement techniques

On the movement of `3ac269e`, 40 rounds a run, one run at a time, picked weapons. Easy uses none on purpose, 0.45 and up a few, 0.7 and up all.

| Run | Jetpack wins | Climber wins | Draws | Jetpack share | Mean round | Damage a minute |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Concrete Hard, seed 41 | 20 | 20 | 0 | 50.0% | 14.9 s | 491 / 467 |
| Concrete Hard, seed 42 | 22 | 18 | 0 | 55.0% | 17.7 s | 411 / 391 |
| Neon Hard, seed 41 | 25 | 15 | 0 | 62.5% | 18.9 s | 414 / 342 |
| Neon Hard, seed 42 | 20 | 20 | 0 | 50.0% | 17.9 s | 427 / 417 |
| Concrete Easy, seed 41 | 19 | 19 | 2 | 50.0% | 56.9 s | 129 / 133 |
| Neon Easy, seed 41 | 24 | 14 | 2 | 63.2% | 60.9 s | 127 / 105 |

Uses in the 40 Hard rounds of seed 41. "Fired" is the player's own signal; dead stick, dead-stick shot and claw guard have none, so those are the bot's tries.

| Technique | Concrete | Neon |
| --- | ---: | ---: |
| Steam turn (of these, dodges when shot at) | 220 (24) | 254 (30) |
| Dead stick | 41 | 18 |
| Touch and go | 28 | 23 |
| Slam skid | 28 | 26 |
| Late burn | 5 | 3 |
| Dead-stick shot | 3 | 2 |
| Plant jump | 129 | 178 |
| Lip vault | 71 | 83 |
| Claw guard | 34 | 37 |
| Hot corner | 13 | 21 |
| Loaded winch | 5 | 10 |
| Ratchet swing | 4 | 8 |

- Steam turns, skids and slams also happen to Easy bots, as a result of how they fly, not by plan.
- The piton is left out: it takes a weapon swap and a stab in the middle of a fight.
- No bot stayed within a metre for a second in any run; the longest was 0.90 s, by an Easy jetpack. A claw on its way or biting is let off for half a second at most, a mantle for as long as it lasts.
- Hard beat Easy in all 24 rounds on Neon, 12 with each rig.
- Nobody has played against these bots.
