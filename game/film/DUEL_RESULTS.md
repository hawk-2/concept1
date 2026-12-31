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
