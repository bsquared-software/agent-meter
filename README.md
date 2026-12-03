<p align="center"><img src="docs/images/icon.png" width="128" alt="Agent Meter app icon"></p>

<h1 align="center">Agent Meter</h1>

<p align="center">Your Claude Code session and weekly limits, in the macOS menu bar and the terminal.</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-08090A?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.10-08090A?logo=swift&logoColor=F05138" alt="Swift 5.10">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-3FCB86" alt="MIT licence"></a>
  <a href="https://bsquared.software"><img src="https://img.shields.io/badge/built%20by-BSquared-3FCB86" alt="Built by BSquared"></a>
</p>

<p align="center"><img src="docs/images/hero.png" alt="Agent Meter in the menu bar showing Work at 42% of the five-hour limit and 61% of the weekly limit, above the matching terminal statusline"></p>

A small menu bar app for people who use Claude Code on a Pro, Max or Ultra plan and want to
know how close they are to a limit without typing `/usage`.

- **Both limits, always in the same place.** `● Work  5h 42%  7d 61%`. Amber from 80%, red from 95%.
- **When each limit resets**, under every account in the dropdown, and as a countdown in the
  menu bar once a limit is reached.
- **Every account you use.** Sign in to another account in Claude Code and it gets its own row,
  colour and last known figures, so you can see which one has room.
- **A warning at 90%**, once per limit per reset period.
- **A pace forecast** on hover: "At this rate, 7d full by about Thu 15:00".
- **A matching statusline** for the terminal, with context usage and a nudge to `/compact`.

<p align="center"><img src="docs/images/dropdown.png" width="440" alt="The Agent Meter dropdown: three accounts, Work, Personal and Studio, each with its five-hour and weekly figures and when both reset. Personal's weekly figure is amber at 92% and Studio's five-hour figure is red at 100%"></p>

## It never reads your login

Claude Code passes its rate limit figures to whatever
[statusline command](https://code.claude.com/docs/en/statusline) you configure. Agent Meter's
statusline script shows those figures and writes them to a small file. The menu bar app reads
that file, and that is all it reads.

- No keychain access, no tokens, no session cookies.
- No network requests at all. Nothing leaves your Mac.
- The account name comes from one block of Claude Code's own config, `~/.claude.json`: the
  email, organisation, plan and account ids. The script reads that block and nothing else.

## Install

Requires macOS 14 or later and the Xcode command line tools (`xcode-select --install`).
Xcode itself is not needed to build, only to run the tests.

```sh
git clone https://github.com/bsquared-software/agent-meter.git
cd agent-meter
./scripts/install.sh
```

That builds the app, puts it in `/Applications` and opens it. There is no download to
install yet: the app is not notarised, so for now it is built from source.

## Set up

Add this to `~/.claude/settings.json`, inside the outer braces:

```json
"statusLine": {
  "type": "command",
  "command": "bash '/Applications/Agent Meter.app/Contents/Resources/statusline.sh'"
}
```

Send a message in Claude Code and the figures appear in the menu bar within a few seconds.
The app's **Set Up…** menu item copies the same setting for you.

### Keeping your own statusline

If you already have a statusline you like, keep it. Pass its input on to Agent Meter's
script with `--record-only`, which records the figures and prints nothing:

```sh
input=$(cat)
printf '%s' "$input" | bash '/Applications/Agent Meter.app/Contents/Resources/statusline.sh' --record-only
# ...the rest of your own statusline, reading from "$input"
```

## Good to know

- **The figures are as fresh as your last message.** Claude Code runs the statusline when a
  session is active, so the menu bar updates while you work and holds the last figures while
  you don't. The dropdown says how old they are. A limit whose reset time has passed is shown
  as 0%, in grey, until Claude Code reports again.
- **Subscription plans only.** Claude Code sends limits for Pro, Max and Ultra plans, after
  the first reply in a session. With an API key there is nothing to show.
- **Some plans have no five-hour limit.** That column is left out for them.
- **Renaming, reordering and removing accounts** is in **Manage Accounts…**. Drag to reorder.

## How it works

| Piece | What it does |
|---|---|
| `Resources/statusline.sh` | Run by Claude Code. Prints the statusline and writes `reading` (the figures and which account they belong to). |
| `Sources/MeterCore` | Pure logic, no AppKit: parses the reading, keeps the account list, builds the menu bar text, the 90% warning and the pace forecast. |
| `Sources/AgentMeter` | The menu bar app. Reads the file every five seconds and draws the menu. |

Everything the app keeps is in `~/Library/Application Support/Agent Meter/`: the latest
`reading`, the list of `accounts.json` with their last figures, and `account` (the name and
colour the script shows). Delete the folder to start again.

## Development

```sh
swift build
swift test          # includes tests that run the real statusline script against made-up input
swift run AgentMeter --demo     # made-up accounts; reads and writes nothing
swift run AgentMeter --print    # what the menu bar shows, as text
```

## Not affiliated with Anthropic

Agent Meter is an independent project by [BSquared](https://bsquared.software). It is not
made, endorsed or supported by Anthropic. "Claude" and "Claude Code" are Anthropic's
trademarks, used here only to say what the app works with.

## Licence

MIT. See [LICENSE](LICENSE).
