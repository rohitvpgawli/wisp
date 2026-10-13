# Wisp Side Utility — PRD and implementation plan

**Status:** Proposed · **Date:** 7 October 2026 · **Owner:** Wisp

## 1. Product decision

Add an **optional, local-first side utility** to Wisp. Its first job is to show which coding agents are working, waiting for the person, finished, or unavailable. Clicking an agent takes the person to that agent's app or conversation. A second small utility lets the person pin short sticky notes to the same edge.

**Recommended first release:** a right-edge, mid-screen handle like the supplied screenshot, with a compact dot stack and an expandable list. Ship status viewing and navigation first. Add sticky notes in a small follow-up once the rail feels reliable. Keep Wisp's dictation notch and shortcut behavior intact.

This is an original Wisp feature inspired by the *placement* and glanceability of [One](https://getone.one/) and the compact, local utility approach of [CodexBar](https://codexbar.app/?lang=en). Do not copy either product's assets, visual styling, copy, or interaction details.

## 2. Why this belongs in Wisp

Wisp already lives outside the current app as a lightweight macOS utility. Today it gives one fast action: dictate into the active app. A screen-edge rail can extend that promise to “see what needs me” and “keep a thought nearby” without turning Wisp into a replacement for Codex, Claude Code, or a notes app.

User jobs:

1. I am working elsewhere; tell me when an agent needs attention or finishes.
2. I click its indicator and land where I can continue the work.
3. I can park a short thought on the edge and retrieve it without changing apps.

## 3. Existing Wisp constraints

- Native SwiftUI + AppKit menu-bar app, macOS 26+, Apple silicon, no third-party dependencies. `AppDelegate` owns the status item and a high-level, nonactivating notch `NSPanel` ([`Sources/Wisp/App.swift`](../Sources/Wisp/App.swift)).
- The notch follows the pointer's screen, uses all-Spaces/full-screen window behavior, and manages mouse pass-through only over its visible shape. Its sizing and hit-test math are coupled to `HUDView` ([`Sources/Wisp/NotchView.swift`](../Sources/Wisp/NotchView.swift)). The side utility needs its **own** panel and geometry rather than extending the notch panel.
- Settings are in `MainView`; `Model` owns dictation and local persistence ([`Sources/Wisp/MainView.swift`](../Sources/Wisp/MainView.swift), [`Sources/Wisp/Model.swift`](../Sources/Wisp/Model.swift)). Keep agent monitoring and notes in separate models; only connect them at app setup and settings.
- Wisp currently has no network code or telemetry. Agent events and note contents should remain on device. Do not require microphone, screen recording, or broad Accessibility access merely to show the rail.

## 4. Scope

### MVP: agent glance and jump

- Explicit **Enable side utility** setting, default off for existing users. Explain local status access before enabling an adapter.
- Show up to five recent local agent sessions; overflow becomes `+N` in the expanded view. Each has app name, short title or project, state, and last-update time. Never put conversation text in the collapsed rail.
- States: **working** (blue), **needs you** (amber), **done** (green), **unknown/offline** (neutral gray). Pair color with shape/text and VoiceOver label. No inferred “needs you” from mere inactivity.
- **One click on an agent dot opens that agent**: the exact conversation **when a verified target is available**, otherwise the agent app. A distinct grip/chevron opens the expanded shelf for labels and details. When exact navigation is unavailable, the shelf says so clearly. Never silently open the wrong thread.
- Visible staleness: show “Updated Xm ago”; after the adapter's event lease expires, switch to unknown rather than leaving a false working state.
- Local-only, read-only agent monitoring. Wisp never replies, approves, starts, stops, or routes work.
- Hide/pause from the menu bar and settings. Rail must not appear on the lock screen, during screen sharing if macOS can reliably report it, or over another app's exclusive full-screen content by default. Full-screen visibility can be a later opt-in.

### Follow-up 1: hanging sticky notes

- `+ Note` in the expanded rail; a note can be pinned to the rail and shown as a small colored tab. Click to open its card, edit inline, close, pin/unpin, or delete.
- Plain text only, 1,000 characters per note, at most ten notes. Local persistence with stable IDs, creation/update timestamps, display order, and selected color. No AI summaries, reminders, sync, attachments, rich text, or dictation-specific commands.
- Notes are not agent sessions. Give them a separate icon/section so amber agent attention remains unambiguous. Optional use of Wisp dictation is simply standard insertion into the focused note editor.
- Start with a single open note card; no free-floating windows or manual pixel placement. This keeps multi-display and Space behavior tractable.

### Later, only if users ask

More agent adapters; per-agent notifications; quiet hours; search/history; note sync; agent replies; voice routing; usage-limit data like CodexBar. None is required for this PRD's MVP.

## 5. Side-placement options

The screenshot shows a narrow black tab attached to the **right screen edge near the vertical middle**, with two warm dots. Use that as a spatial reference, not a literal skin.

| Option | Collapsed state | Expanded state | Strength | Cost / concern |
| --- | --- | --- | --- | --- |
| **A. Edge handle (recommended)** | 32–40 pt wide rounded handle, 2–5 status dots | 280–340 pt shelf grows inward from the same edge | Closest to the screenshot; easy glance and deliberate expansion | Needs careful hit testing and collision handling |
| B. Separate edge chips | Individual 32–40 pt tabs for agents and notes | Each opens its own card | Strong identity for each item | More screen clutter; harder overflow and ordering |
| C. Hidden edge reveal | 4–8 pt grab strip or menu-bar-only entry | Full shelf on hover/click | Quietest when inactive | Poor discoverability and tiny target; avoid as default |

Default to the **right edge** of the pointer's current display, vertically centered in the usable frame. Provide left/right choice and drag-to-adjust vertical position after MVP if testing shows a need. Persist a *fraction of usable screen height*, not absolute pixels, so display and resolution changes do not strand it. Keep it clear of the Dock, menu bar, stage manager strip, and rounded corners. When an app uses full screen, auto-hide unless the person opts in. In a multi-display setup, show **one rail** on the chosen display; moving displays should not duplicate notes or agent indicators.

Collapsed example (conceptual):

```text
desktop content                       right edge
                                     ╭────╮
                                     │ ●  │  amber: needs you
                                     │ ●  │  blue: working
                                     │ ▣  │  pinned note (follow-up)
                                     ╰────╯
```

Expanded shelf order: **Needs you**, **Working**, **Done** (recent only), then **Notes**. A one-line summary and target app icon identify each row. Use Wisp's existing restrained visual language; dark and light appearances, reduced motion, increased contrast, and VoiceOver must work. The closed handle should be large enough to click but transparent elsewhere. Escape and outside click close the shelf.

## 6. Agent-state contract and integration gate

Use a small adapter boundary, not a general agent framework:

```text
AgentSnapshot {
  sourceID, sessionID, displayName, subtitle?, state,
  updatedAt, navigationTarget?, sourceAppID?
}
```

`sourceID + sessionID` is stable and deduplicates events. An adapter only publishes snapshots and an optional navigation target. The UI never parses provider logs directly. Treat all event payloads as untrusted data; cap lengths and render as text.

**First adapter candidate: Codex on this Mac.** Before UI wiring, perform a 1–2 day technical spike on the exact installed Codex desktop/CLI versions:

1. Verify that documented [Codex hooks](https://learn.chatgpt.com/docs/hooks) run for the relevant desktop and CLI sessions. Relevant events include `SessionStart`, `UserPromptSubmit`, `PermissionRequest`, `Stop`, `Interrupt`, and `SessionEnd`. Hooks expose a session ID; do **not** read or store prompt text or transcript paths. Their transcript format is explicitly not a stable interface.
2. Build an **opt-in** Wisp helper that receives only event name, session ID, timestamp, and optional safe app/project label, then atomically writes a bounded local event ledger under Wisp's Application Support directory. Preserve any existing user hook setup; offer install and remove actions with clear preview. Do not silently edit Codex configuration.
3. Map `UserPromptSubmit` to working, `PermissionRequest` to needs you, `Stop` to done, and `Interrupt`/`SessionEnd` to unknown/ended. Validate that hooks actually fire at the right times in desktop sessions. If a state cannot be observed reliably, label it unknown. A `Stop` event may mean a turn ended, not that the whole task is complete; UI wording should be **“Turn finished”** where that distinction matters.
4. Verify a supported way to open the **same** conversation from `sessionID`. Use a documented deep link/API if available and test it across fresh, resumed, and archived sessions. If none exists, MVP row activates Codex and explicitly signals that Wisp cannot jump to the exact conversation. Do not build a private database reader or synthesize undocumented URL schemes as the foundation of navigation.
5. If Codex desktop hooks do not cover the target sessions, either launch with a clearly labeled **Codex CLI-only beta** or switch the first adapter to another provider with supported events. Do not fake status from process existence or a window title.

The [Codex configuration reference](https://learn.chatgpt.com/docs/config-file/config-reference) also documents a notification command, but it should only be considered if it provides enough distinct events for the states above. [Codex app-server](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server) documents state events for conversations a client itself drives; it is not evidence that Wisp can observe every conversation in an unrelated Codex desktop process.

After Codex is reliable, add one adapter at a time. Claude Code's documented hooks are a plausible second candidate, with the same opt-in, data-minimizing contract. A provider that cannot supply session identity plus meaningful state stays unsupported.

### State and expiry rules

| Input | Shown state | Expiry / correction |
| --- | --- | --- |
| Turn begins | Working | If no event for 30 minutes, unknown |
| Permission/input request | Needs you | Remains until next turn/end event; after 24 hours, unknown |
| Turn stops successfully | Turn finished | Keep for 2 hours, then remove from visible list |
| Interrupt/session end | Unknown/ended | Remove after 15 minutes unless pinned |
| Adapter failure, missing permission, malformed event | Unknown | Show one actionable setup/error message in expanded shelf |

These are product defaults to tune with real event traces. They are not claims that every provider emits these events. Never change an item to “done” just because polling stopped.

## 7. Interactions and edge cases

- **First run:** settings toggle → brief explanation → enable adapter → show an empty state (“No active agents yet”) and a test event if desired. No dots until actual sessions are observed.
- **Attention:** amber dot and optional subtle pulse once on transition; no repeated animation or sound. Preserve a readable “Needs you” row. Prefer no system notification in MVP.
- **Click:** an agent dot immediately opens its verified conversation or provider app. The separate grip/chevron expands the shelf; clicking a shelf row has the same navigation action and closes the shelf. If the target is unavailable, show why and offer “Open Codex”.
- **Ordering:** needs you first, then working, then recent finished. Stable order within each group by latest update. Avoid jumping dots while pointer is over the handle; apply reorder after pointer leaves or shelf closes.
- **Many sessions:** collapsed handle shows at most three dots plus a count; expanded shelf lists at most five current/recent sessions, with an overflow count. This is a glance surface, not an archive.
- **Display/Space changes:** recompute frame from `NSScreen.visibleFrame`; clamp into safe area; remember chosen edge/relative vertical position. Hide on lock and sleep; restore only if enabled.
- **Interaction with dictation:** the side panel must not intercept Wisp's dictation shortcut, steal text insertion focus when collapsed, or alter the notch panel's geometry. An open note editor can receive ordinary text/dictation intentionally.
- **Accessibility:** 44 pt minimum effective pointer target for each row/tab where space permits, keyboard navigation in the expanded shelf, VoiceOver state labels, contrast that does not rely on hue alone.

## 8. Implementation plan for a coding agent

### Milestone 0 — integration proof

Build a tiny disposable probe for the first adapter and record event behavior and navigation results in `docs/agent-integration-findings.md`. Test Codex desktop and CLI separately. Exit criterion: a real session produces working → needs you (if permission requested) → finished/ended; IDs remain stable; no conversation text is captured. If this fails, update scope before product UI work.

### Milestone 1 — side rail shell

- Add `SideRailController` in `Sources/Wisp/` to own a distinct nonactivating `NSPanel`, screen placement, pass-through, show/hide, and accessibility. Wire it from `AppDelegate` without modifying notch sizing code.
- Add `SideRailView` and a lightweight observable `SideRailModel`; mock `AgentSnapshot` fixtures for UI previews/snapshots. Put layout constants and hit-test shape in one place, following Wisp's notch precedent.
- Add “Side utility” settings and menu-bar show/hide action. Default off. Test right-edge behavior on one and two displays, menu bar/Dock positions, Spaces, light/dark, and full screen.

### Milestone 2 — read-only agent adapter

- Implement the verified local event receiver and `CodexAgentAdapter` behind `AgentStatusSource`. Keep event ingestion off the main actor; publish compact snapshots on the main actor. Bound ledger size and expire stale records.
- Add opt-in setup/removal, explicit adapter health, and no-content logging. Fail closed to unknown. Avoid a polling loop when hooks can deliver events.
- Implement row navigation with exact-target support only if Milestone 0 proved it; otherwise activate the provider app with honest UI copy.
- Unit-test state transitions, duplicate/out-of-order events, corrupt ledger recovery, expiry, and navigation fallback. Do a real agent session smoke test.

### Milestone 3 — sticky notes

- Add `SideNote` and local persistence in a separate file such as `side-notes.json`, with atomic writes and migration-safe decode. Do not mix note text into dictation history or usage analytics.
- Add notes section, create/edit/pin/delete, a clear delete confirmation or Undo, and a single note card anchored to the rail. Test restart persistence, long text, empty notes, display changes, and keyboard focus.

### Suggested file boundaries

`App.swift` composes controllers; `SideRailController.swift` owns AppKit window behavior; `SideRailView.swift` owns rendering; `SideRailModel.swift` owns ordering/visibility; `AgentStatusSource.swift` defines the contract; `CodexAgentAdapter.swift` handles provider events; `SideNotesStore.swift` owns note persistence. Put pure state transition logic in `WispCore` only if it adds meaningful testability; keep platform hooks in `Wisp`.

## 9. Release gates and success measures

**Functional acceptance**

- With the feature off, no panel appears and existing dictation behavior is unchanged.
- An observed agent transition updates the correct dot within 2 seconds of the local event; duplicated or out-of-order events do not regress state.
- An agent asking for permission is unmistakably labeled “Needs you”; a completed turn is not confused with a completed project.
- One click on an agent dot or row opens the verified exact conversation, or clearly opens the provider app as a fallback. The expand control is distinct from agent dots.
- Collapsed rail never blocks clicks outside its visible shape; shelf closes on Escape/outside click; no stuck focus after opening an agent.
- A missing/broken adapter degrades to unknown with an actionable setup message, not a stale blue or amber dot.
- Notes persist through restart; no note text leaves the Mac.

**Quality checks**

- Verify with `./scripts/test-core.sh`, a debug build, UI snapshots, and hands-on behavior in common apps alongside dictation.
- Measure idle CPU and memory before/after with rail enabled and no agents; set a target of negligible idle CPU and no continuous screen scanning. Measure event-to-dot latency in real use rather than relying only on mock fixtures.
- Test multi-display, display unplug/replug, sleep/wake, Spaces, full screen, reduced motion, VoiceOver, high contrast, and an agent app that is quit or uninstalled.
- Review the helper/config changes and persisted event sample to confirm no prompt, output, transcript path, credential, or note content is sent to a provider or telemetry service.

**Early product signal:** after a week of use, the person can identify a waiting agent at a glance and open it with one click, without feeling the rail interferes with ordinary work. For notes, creating and retrieving a pinned thought should each take one deliberate action from the expanded shelf.

## 10. Risks and explicit decisions

1. **Agent observability is the main dependency.** A universal “all agents” promise would be premature. Ship one verified adapter and visibly show supported sources.
2. **Exact conversation navigation may be unavailable.** Treat app activation as the fallback, not equivalent functionality. Do not use undocumented Codex internals without a separate maintenance decision.
3. **Persistent overlays can annoy.** Default off; simple hide control; auto-hide in full screen; one rail per chosen display; honest click-through testing.
4. **Sticky notes can become a second app.** Cap scope to short local cards pinned to the edge. No canvas, sync, reminders, or collaboration in the first follow-up.
5. **Privacy is part of Wisp's identity.** Store only minimal session metadata; notes stay local; adapters are opt-in. If a provider integration requires reading full conversation files, reconsider it rather than quietly widening access.

## 11. Reference notes

- [One](https://getone.one/) describes an edge toolbar with a dot per agent, working/attention/done colors, and an inbox that can reply. Wisp's proposal uses the edge glance but keeps replies out of scope.
- [CodexBar](https://codexbar.app/?lang=en) demonstrates a dense, local macOS status utility, but its main focus is limits, credits, and spend. Those metrics are outside this MVP.
- [Codex hooks](https://learn.chatgpt.com/docs/hooks) and [configuration](https://learn.chatgpt.com/docs/config-file/config-reference) are the initial technical sources for an opt-in Codex adapter. Confirm behavior in the actual app versions before promising coverage.
