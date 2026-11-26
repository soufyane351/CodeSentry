# Galaxy Redeemer — SAB Code Detector

Galaxy Redeemer is a standalone Lua 5.4 program that reads announcement text
for the Roblox game *Steal a Brainrot* (SAB), extracts code announcements,
identifies their format, ignores duplicates and keeps a local history.

It only processes text. It does not touch the game, a game client, or any
executor — what you do with a detected code is up to you.

## Features

- **Mode 3 – three-word codes**, e.g. `ALPHA BETA GAMMA`
- **Mode 4 – four-digit codes**, e.g. `0042` (leading zeros preserved)
- **Auto mode** tries both and reports which format matched
- Ignores unrelated announcement text
- Case-insensitive; extra spaces, tabs and simple Markdown (`**Code:**`) are handled
- Duplicate protection, also across runs (history is saved to disk)
- Clear console messages: `[NEW]`, `[DUPLICATE]`, `[IGNORED]`, `[ERROR]`
- Safe on empty, non-string and malformed input
- Prefixes, default mode and file paths live in `config.lua` — no need to edit the detection logic
- No dependencies; 37 automated tests; GitHub Actions workflow included

## Requirements

- Lua 5.4 (`lua` or `lua5.4` on your PATH). No other libraries.

## Installation

```bash
git clone https://github.com/<your-user>/Galaxy-redeemer.git
cd Galaxy-redeemer
lua -v        # should print Lua 5.4.x
```

Or download the ZIP, extract it, and open a terminal in the extracted folder.
The program can be started from any directory; paths in `config.lua` are
relative to the project folder.

## Running the program

```bash
lua main.lua "New code: ALPHA BETA GAMMA"     # one announcement
lua main.lua --mode 4 --text "Code: 0042"      # restrict to four-digit codes
lua main.lua --file announcements.txt          # one announcement per line
lua main.lua                                   # interactive: type or paste lines, Ctrl-D to finish
lua main.lua --show-history                    # list stored codes
lua main.lua --clear-history                   # forget all codes
lua main.lua --help
```

| Option | Meaning |
|---|---|
| `-t, --text TEXT` | Process one announcement (positional text works too) |
| `-f, --file PATH` | Process every line of a file |
| `--stdin` | Read lines from standard input without prompts (for pipes) |
| `-m, --mode 3\|4\|auto` | Detection mode (default from `config.lua`) |
| `--bare` | Also accept messages that contain only a code |
| `--history-file PATH` | Use another history file |
| `--show-history`, `--clear-history` | Inspect or reset the history |
| `--self-test` | Run the test suite |

Exit codes: `0` success, `1` runtime error or failed tests, `2` invalid usage.

## Running the tests

```bash
lua main.lua --self-test      # through the application
lua tests/run.lua             # directly
```

Both print one `PASS`/`FAIL` line per test and end with a summary; the exit
status is non-zero if any test fails. The same checks run in GitHub Actions
(`.github/workflows/lua-tests.yml`) on every push and pull request, and can be
started manually from the **Actions** tab (*Run workflow*).

## Examples

### Mode 3 — three-word codes

```text
$ lua main.lua --mode 3 "New code: ALPHA BETA GAMMA"
[NEW]       three-word code: ALPHA BETA GAMMA

$ lua main.lua --mode 3 "CODE:   alpha beta gamma"
[DUPLICATE] three-word code: ALPHA BETA GAMMA (first seen 2026-11-26T22:30:43Z)

$ lua main.lua --mode 3 "Code: ALPHA BETA"
[IGNORED]   a three-word code needs exactly 3 words (found 2 word(s))
```

### Mode 4 — four-digit codes

```text
$ lua main.lua --mode 4 --text "Code: 0042"
[NEW]       four-digit code: 0042

$ lua main.lua --mode 4 --text "Code: 12345"
[IGNORED]   a four-digit code needs exactly 4 digits (found 5 digit(s))

$ lua main.lua "Server restarts at 5pm"
[IGNORED]   no code announcement found
```

### Auto mode, files and pipes

```text
$ printf 'Welcome!\nNew code: SUN MOON STAR\nCode: 0007\n' | lua main.lua --stdin
[IGNORED]   no code announcement found
[NEW]       three-word code: SUN MOON STAR
[NEW]       four-digit code: 0007
Summary: 2 new, 0 duplicate, 1 ignored, 0 error(s).
```

### Using the modules in your own Lua code

```lua
local detector = require("detector")
local result = detector.detect("New code: Alpha Beta Gamma", "auto")
-- { ok = true, code = "ALPHA BETA GAMMA", mode = "3", format = "three-word" }

local bad = detector.detect("Code: 12345", "4")
-- { ok = false, reason = "invalid_digit_count", message = "..." }
```

## How detection works

1. Whitespace is normalized and the text is searched (case-insensitively) for
   a prefix from `config.lua`, such as `Code:` or `New code:`.
2. Only the rest of that line, up to the first `. ! ? ; ,`, is examined.
3. **Mode 3** needs exactly three words (letters, `'` and `-` allowed). The
   result is upper-cased and single-spaced.
4. **Mode 4** takes the first all-digit token and requires exactly four digits.
   The code is kept as text, so `0042` stays `0042`.
5. The code is stored in the history unless it is already there.

Possible rejection reasons: `empty_input`, `invalid_input`, `no_prefix`,
`no_code`, `invalid_word_count`, `invalid_words`, `no_digits`,
`invalid_digit_count`, `invalid_mode`, `invalid_config`.

## Configuration

Edit `config.lua`; nothing else needs to change.

| Setting | Default | Purpose |
|---|---|---|
| `default_mode` | `"auto"` | `"3"`, `"4"` or `"auto"` when `--mode` is not given |
| `prefixes` | `new code:`, `code:`, `codes:`, `redeem:`, … | Phrases that announce a code |
| `require_prefix` | `true` | `false` also accepts a message that is only a code |
| `history_path` | `"data/history.txt"` | Where codes are stored (relative to the project folder) |
| `max_history_display` | `20` | Entries shown by `--show-history` |

Example — also react to "Promo:" announcements:

```lua
prefixes = { "new code:", "code:", "codes:", "promo:" },
```

Prefixes ending in `:` are recommended. A bare phrase like `new code` would
match ordinary chat such as "new code coming soon everyone".

## Project layout

```text
Galaxy-redeemer/
├── README.md
├── LICENSE
├── config.lua        settings
├── detector.lua      detection and extraction (pure functions)
├── history.lua       duplicate tracking and persistence
├── main.lua          command line and module integration
├── data/
│   ├── .gitkeep
│   └── history.txt   detection history (one line per code)
├── tests/
│   └── run.lua       test suite
└── .github/workflows/lua-tests.yml
```

`data/history.txt` stores `timestamp<TAB>format<TAB>code` per line; lines
starting with `#` are comments. If you publish your fork, consider adding
`data/history.txt` to a `.gitignore` so personal history is not committed.

## Known limitations

- One code per line; a code must be on the same line as its prefix.
- A code followed by more words on the same sentence (`Code: ALPHA BETA GAMMA is live`) is rejected in mode 3; end the code with punctuation or a line break.
- Announcements without a recognized prefix are ignored unless `require_prefix = false`, and then only messages that consist solely of a code qualify. Three plain words in bare mode are always treated as a code.
- Letters are ASCII only (`A–Z`); accented or non-Latin words are rejected.
- In mode 4 / auto, extra words after the digits are ignored (`Code: 0042 expires soon` → `0042`).
- History is a plain text file with no locking; run one instance per history file.
- The program detects codes; it does not check whether SAB accepts them, and it does not interact with the game.

## License

MIT — see [LICENSE](LICENSE).
