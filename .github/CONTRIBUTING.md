# Contributing to EllesmereUI

Bug reports and feature requests now live on the website, and contributors
pick them up there: the [Bug Tracker](https://ellesmereui.com/bugs) and
[Feature Requests](https://ellesmereui.com/features). Claim what you work on
so nobody doubles up, link your pull request, and the site follows it to the
release with your name on it. A feature request gets a review before you
build, because not every feature fits EllesmereUI. The
[Contributor Guide](https://ellesmereui.com/spotlight-contributing) shows how
it all works, step by step.

To become a contributor, sign in on the website with Discord, then DM me on
Discord (`@ellesmere`) to request contributor access.

Thanks for wanting to contribute! Pull requests are welcome. This document
explains how PRs are reviewed and the hard rules the codebase lives by, so
your change can merge quickly instead of bouncing through review rounds.

Translating the addon? That has its own guide:
[CONTRIBUTING_TRANSLATIONS.md](../CONTRIBUTING_TRANSLATIONS.md).

For a larger feature, please dm me directly on discord @ellesmere and describe
what you want to build. Review here is strict (the rules below are acceptance
criteria, not suggestions), and it is much better to align on the approach before
you write 500 lines of code.

## The five acceptance criteria

Every PR is carefully reviewed against all five. If any are not followed the
PR will either be closed with a comment, asked to be fixed, or merged and I
will make changes to it myself.

1. **Zero cost unless enabled.** If your change adds a setting, users who
   never turn it on must pay nothing: no event registrations, no hooks doing
   work, no OnUpdate, no tickers. An event frame or a combat queue
   (`EllesmereUI.NewCombatQueue`) may be created inert at load, in your
   file's main chunk so the profiler bills it to your addon: no events
   registered on it and no work done while the feature is off. Build
   everything else lazily on first enable, and register events only while
   the feature is active.

2. **Zero behavior change without opt-in.** New settings default **OFF**. A
   feature that appears for everyone after an update is a violation, even if
   it is good. Only genuine bug fixes may change behavior without opt-in.

3. **Low cost when enabled.** Opted-in features must still be cheap:
   event-driven, never OnUpdate polling; no wall-clock timers as logic gates;
   no per-frame table allocations in hot paths; small loops.

4. **Zero taint risk.** See the next section. This is the one that gets PRs
   rejected most often, and the one I will not compromise on. Any feature
   that can cause lua errors in any way will be rejected, for this reason
   I also DO NOT ACCEPT ANY PRS FOR THE CHAT MODULE due to its current
   architecture of reskinning Blizzards chat and the dangerous taint risks
   involved in that.

5. **Midnight and WoW Forever.** EllesmereUI runs on two clients from one
   codebase: retail Midnight 12.1+ and WoW Forever, which runs the same 12.1
   engine with vanilla content. Do not add version gates or compatibility
   branches for older builds, and do not reference APIs or CVars that
   Midnight replaced. Aura displays go through `EllesmereUI.AuraKit` and the
   container system rather than the pre-12.1 aura APIs.
   - A change for one client must not affect the other: WoW Forever work
     changes nothing on retail, and retail work must not break WoW Forever.
     Most changes apply to both, so say in the PR which clients you tested.
   - Gate content that vanilla lacks with `EllesmereUI.IS_FOREVER`, and keep
     such gates rare.
   - WoW Forever lacks the legacy global spec and item functions
     (`GetSpecialization`, `GetItemInfo` and the rest): use the `C_` forms
     (`C_SpecializationInfo.*`, `C_Item.*`). CI's guardrails check flags
     them.

## Code style

- **Lua 5.1 only.** No `goto`, no `::labels::`.
- **ASCII only** in code, comments, and strings. No em dashes, no curly
  quotes. Multi-byte punctuation corrupts in the packaging pipeline.
- **Match the surrounding code.** Before building any options widget (row,
  slider, swatch, cog popup), find the nearest existing example in the same
  file and copy its shape. The codebase is consistent on purpose.
- **Every options write is undoable.** Factory rows record their changes
  on their own. A control you build by hand (a swatch, a cog row, a popup,
  a module action, a confirm prompt whose Enable writes) goes through the
  undo helpers listed at the top of `EllesmereUIOptions/EUI_Options_Undo.lua`.
  A hand-built write that cannot be undone still calls
  `EllesmereUI._NotifySettingWrite` after it, so Undo says "The last change
  can't be undone." instead of silently skipping it; `noUndo` marks it as
  deliberate. While dev mode is on (`/euidev`), the chat names writes that
  notify without an undo step, and clicks that change saved settings
  without reaching undo at all (silent writes).
- **House UI systems, not Blizzard defaults:** plain-text tooltips use
  `EllesmereUI.ShowWidgetTooltip` / `HideWidgetTooltip` (item/spell tooltips
  via `GameTooltip:SetHyperlink` and friends are fine); confirmations use
  `EllesmereUI:ShowConfirmPopup`, never `StaticPopup_Show`.
- Options pages use two-slot rows (`W:DualRow`). Fill slots left to right
  with no gaps; never pass `nil` as the right slot (use
  `EllesmereUI.BlankRowCfg()`, a fresh blank label on every call); only the
  last row of a section may have an empty slot.

## PR etiquette

- One focused change per PR; keep the diff minimal.
- Screenshots (before/after) for anything visual.
- Fill in the PR template checklist honestly - "not applicable" is a fine
  answer, silence is not.
- Leave test files and tooling scripts out of your PR. Of `.tools` only what
  CI runs is tracked (`guardrails.py` with its own test, and
  `extract-locale-keys.sh`): everything else there is the maintainer's local
  tooling. Say how you tested in the PR description instead.

## AI coding rules

Using an AI coding assistant is fine, but these rules apply to you, to your
AI tools, and to every line of code they write for you:

- **Never study or look at another addon's code unless it has an open source
  license or its author has given permission**. That includes letting an AI tool
  read, search, summarize, or learn from it.
- **Research the game through Blizzard's own UI source**
  ([wow-ui-source](https://github.com/Gethe/wow-ui-source)) **and look up game
  data on [wago.tools](https://wago.tools).**
- **Only submit original code.** Nothing in a PR may be copied from another
  addon or project, including code an AI tool reproduces from somewhere
  else. Check what your assistant generates before you submit it.
- **Keep comments brief.** Only what is needed to understand the code: no
  restating what a line does, no change history.
- **Reuse what already exists.** Build on the existing logic and the shared,
  centralized helpers instead of writing your own copies, and follow the
  patterns already in the file.

## Contribution license

By submitting a PR, you retain copyright to your contribution but grant
EllesmereUI a perpetual, worldwide, royalty-free license to use, modify,
incorporate, and distribute that contribution as part of EllesmereUI.
