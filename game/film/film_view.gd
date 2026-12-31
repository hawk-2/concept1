extends RefCounted
## What the film is watched through. The menu sets `chosen` before the film starts; in the film keys switch it.

enum { DIRECTOR, BOT_1, BOT_2, OVERVIEW, TOP }

## The number key for each, in the order above.
const KEYS: Array[String] = ["0", "1", "2", "3", "4"]
const NAMES: Array[String] = ["Director", "Bot 1 eyes", "Bot 2 eyes", "Overview", "Top-down"]

static var chosen: int = DIRECTOR
