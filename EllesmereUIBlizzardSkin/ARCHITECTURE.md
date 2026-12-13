# Blizzard Skinning Architecture

This document defines the architecture and technical boundaries of the Blizzard skinning ecosystem. Repository rules remain authoritative. The current task determines what may be changed; this document does not authorize additional work.

## Structure

```text
EllesmereUIBlizzardSkin/
  Core/
    EUI_BlizzardSkin_Core.lua
    EUI_BlizzardSkin_WindowEngine.lua
    EUI_BlizzardSkin_SkinAPI.lua
  Frames/
    EUI_BlizzardSkin_<FrameName>.lua
  Media/
  EllesmereUIBlizzardSkin.toc
  ARCHITECTURE.md
```

- `Core/` contains module-wide infrastructure. `EUI_BlizzardSkin_Core.lua` owns module configuration, settings, profile integration and initialization.
- `Frames/` contains individual skin implementations. Use one file per logical Blizzard window or tightly related frame family, following `EUI_BlizzardSkin_<FrameName>.lua`. Share client implementations where practical; use a client suffix only when genuine client differences require separate files.
- `Media/` contains module assets. Keep the TOC at the module root. Add subdirectories only when a concrete need arises.
- WindowEngine is the single shared foundation for visual primitives, theme values, frame state, appearance refresh, registration and lifecycle. Keep the existing `ns.WSkin` interface. Do not introduce parallel engines, themes or registries.
- SkinAPI remains the existing public third-party interface. Preserve its contracts and independent lifecycle. Built-in third-party AddOn skins require separate maintainer agreement.

## Component ownership

| WindowEngine | Individual skin files |
| --- | --- |
| Reusable visual primitives and their state | Native frame references and frame-specific hooks |
| Shared design tokens and appearance settings | Frame-specific layout, dimensions and composition |
| Shells, borders, rounding and texture management | Unique controls and visual treatments |
| Buttons, inputs, tabs, pagination, scrollbars and item primitives where shared | Content updates and native interaction handling |
| Shared visual refresh and Motion integration | Coordination of the frame's visual components |
| Registration and load-on-demand dispatch | Registration of the skin's own callback |

## Shared component rules

1. Check existing EllesmereUI parent helpers and WindowEngine primitives first. Reuse existing borders, gradients, corner rounding, popup buttons and other applicable systems.
2. Prefer extending an existing `WSkin` function with a backward-compatible option over adding another function.
3. Keep a new, frame-specific treatment in its skin file. Extract it into WindowEngine only when a second skin needs the same reusable component, in a separate PR.
4. Extract only the reusable portion. Keep native references, anchors, content, hooks and frame-specific behavior in the owning skin.
5. New visual treatments must be opt-in for their consumers. Preserve existing skins until explicitly migrated. Changes affecting all users require maintainer approval per PR.

## State and lifecycle

- Use one `NewFrameData` pair per file where needed, with one owner per frame's state record. Preserve engine-owned primitive state and access it through existing interfaces. Never store custom state directly on Blizzard frames.
- Build once and reuse. Update only what changes; avoid per-show reconstruction, duplicate hooks and polling.
- Use existing secure hooks, combat deferral, secret-value protections and enable/disable systems. Animate only EUI-owned frames through Relaxed Animations' Blizzard Windows category.
- Preserve the existing registration and restrip systems, including callback order, enable checks, load-on-demand behavior, error isolation and texture ownership. Keep initialization safe to repeat.

## Refactoring boundaries

- Keep mechanical moves, visual redesigns and shared-component extractions in separate PRs. Mechanical moves preserve implementation byte-identically; limit wiring changes to what is required.
- Follow the established split pattern from PR #2730 (`ns._internals` and `I.last` chain guards where applicable). Preserve lexical dependencies, initialization order and failure behavior.
- Check relevant open PRs and existing ownership before moving code. Keep moves small; never leave duplicate active implementations.
- Develop Forever-first. Preserve behavior on the other client unless its changes are explicitly in scope. Behavior-neutral moves must preserve both clients.