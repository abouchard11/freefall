# Real-app click test for #2890

The real Freefall Mac client (release build, Background mode, whole-screen capture) gets the task "Click the green tile." on a covered built-in display. A small light blinks beside the tile, the size and distance from [#3212](https://github.com/walidboulanouar/freefall/issues/3212#issuecomment-8098920367): 5x7 px, 16 px left of and 15 px above its centre.

GPT-6.1 Terra planned the clicks. A trial ends on the click or when Freefall gives up after 6 turns. Order was random. `trials.jsonl` has all 38.

| Situation | main 855d3ee | #2890 10f4ab5 | #2890 52aa617 |
| --- | ---: | ---: | ---: |
| Light blinking beside the tile | 0 of 5 | 0 of 5 | 4 of 5 |
| The light, plus a panel changing far away | 0 of 5 | 0 of 5 | 5 of 5 |
| Two far corners changing | not run here | not run here | 5 of 5 |
| A window scrolling in the tile's row, plus a clock | not run here | not run here | 0 of 3 |

In the one miss with the light, the model aimed level with it, so the click was in a changed row.

**The light results don't apply to the current #2890.** After the review, `212a803` refuses any change within 48 px of the target, the light included, as main does. The corner results still apply: `212a803` refuses nothing in them that `10f4ab5` allowed.

## Two far corners changing, two models

Same setup, 10 trials for each cell, run earlier the same day. `trials-real-model.jsonl` has every trial of that run.

| Model | main 855d3ee | #2890 10f4ab5 |
| --- | ---: | ---: |
| GPT-6.1 Terra | 1 of 10 | 10 of 10 |
| Claude Haiku 5.5 | 8 of 10 | 10 of 10 |

With a window scrolling in the tile's row, both versions finished 1 of 10. On a quiet screen, both finished every trial.

**What isn't real:** the activity is simulated, and the tile is in a small test app that accepts background clicks by position. This isn't Gmail.

`test-only-display.patch` pins capture to the covered display. Nothing else in the client changes. `guard.py` checks before each trial that only the test screen is visible.

Run `bash real-app/setup.sh <clone> <provider>`, then the command it prints.
