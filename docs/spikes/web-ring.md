# Spike: the ring as a web overlay

This spike answers one question: can a WebView2 page draw the action ring and the format ring fast enough to feel as instant as today's GDI+ ring? If it can, the plan is option C from the stack comparison: keep the AutoHotkey core and move the UI to web pages.

It is a measurement branch, not a feature. The native ring stays the default. Nothing changes unless `RingRenderer=web` is set.

## What was built

- **`ui/ring/`** is the Knurl ring from the design kit: staged open, hover glow, level changes and close. It only draws. It never takes input or focus.
- **`src/ui/web/WebRing.ahk`** hosts that page in its own see-through, always-on-top window that never activates. The window is created at startup and stays loaded. Between opens it has an empty window region, so it is invisible and clicks pass through.
- **`Ring.ahk`** is unchanged in behaviour. Keys, hit testing, flicks, paging and the picked result all stay in AutoHotkey. With the web renderer on, `Ring.Present` sends each redraw to the page as JSON instead of painting with GDI+.
- **Warm-up.** Once the page loads, it plays one full open, a few hovers and a close while only one transparent pixel of the window is shown. This pays the first-draw costs (GPU path, glow filters, icon font) before anyone opens the ring. The log says `warm-up done in … ms`, and only then does the web ring take over.
- **No focus.** The overlay window is disabled, so a click on the ring can't give the page keyboard focus. Clicks are still read by `Ring.ahk`'s own mouse hotkeys.
- **Fallback.** If the page is not loaded yet when a ring opens, or the overlay failed to start, that open is drawn natively as before.

## How to run it

The switch is **Settings > Appearance > Style: Flat / Knurl / Plate** (`[Main] Style=flat`, `Style=knurl` (the default) or `Style=plate` in `settings.ini`). Clipnik offers a restart when it changes, because the overlays are set up at startup. Without a `Style` line, the older `[Advanced] RingRenderer=web` below still means Knurl.

To measure the ring by hand:

1. Quit Clipnik.
2. In `settings.ini`, under `[Advanced]`, add:

   ```ini
   RingRenderer=web
   RingTimingLog=1
   ```

3. Start Clipnik and wait about 3 seconds for the overlay to preload.
4. Use the rings as normal: Action Mode (Ctrl+Shift+A by default), and Z in paste mode for the format ring.
5. Read `%TEMP%\Clipnik\webring.log`.

To compare with the native ring, set `RingRenderer=native` but keep `RingTimingLog=1`, restart, and repeat. The log then gets `native open` lines.

If the ring shows a black or solid box instead of a see-through one, quit, add `WebRingWindow=2` under `[Advanced]` and try again. This switches to the second way of making the window see-through, and the log names the mode in use.

## What to check

| Check | Where | Pass |
| --- | --- | --- |
| Open time | `open #n ... ring call -> page drew it` lines, and the running median and p95 on `close` lines | median under 35 ms, p95 under 50 ms (native is typically 5 to 15 ms) |
| Hover response | `hover updates: median / worst` on `close` lines | median under 20 ms |
| Smoothness | `slow (>25 ms)` and `longest gap` on `close` lines | almost no slow frames after the first open |
| Focus | any `FOCUS:` line | none. Also by hand: type in Notepad, open and pick from the ring, keep typing. The caret must stay put. |
| Clicks | by hand | a click outside the ring still reaches the app under it, as with the native ring |
| Memory | `memory:` lines (after load, after the first close, then every 10th) | note the private number; the working set number counts shared pages once per process, so it overstates |
| Look | by eye | the ring is see-through over any window, with no black box, flicker or white flash on open |
| Cold path | first ring within 3 s of starting Clipnik | it opens natively and the log shows the web ring taking over afterwards |

The open time is measured from the moment `Ring.Pick` starts to the moment the page reports that the frame has been on screen for two animation frames. It does not include the time from the key press to `Ring.Pick`, which is the same for both renderers.

## Paste card and toasts (step 2)

With `RingRenderer=web` the paste card and the copy toasts are web overlays too, in the same shared browser:

- **`ui/card/`** draws the Knurl paste card in every mode: the clip with one-line peeks of the clips C and V would show, the rolling step when V or C moves, the X modes, search, help, the Z menu, confirm and messages. `Hud.ahk` keeps the state, keys and modes; `src/ui/web/WebCard.ahk` resolves the state to text, the page answers with the card's size, and the window is placed where the native card would go.
- **`ui/toast/`** draws the copy toasts with the arrival glow. `Toast.ahk` keeps the list, slots, timers and actions; `src/ui/web/WebToast.ahk` sends the list and places the stack by the same rules (near the cursor, or the corner). An action chip such as Open is clicked by watching the left button while it is on screen, because the overlay window never takes input.
- **`src/ui/web/WebOverlay.ahk`** is the shared see-through window for both, with the same warm-up and focus guard as the ring.

Each falls back to the native one until its page is warm (about 3 s after start) and after any failure. The log gets `card:` and `toast:` lines, including how long a card render takes to reach the screen.

## Settings (step 3)

With `RingRenderer=web`, Settings opens as a Knurl web page (`ui/settings/`) in a normal resizable window, hosted like History and Organizer. `src/ui/web/WebSettings.ahk` sends every page and row with its text and current value, and on OK or Apply turns the page's values into the same Map `SettingsWin.Collect()` builds, so `save_Settings()`, `load_Settings()`, `validate_Settings()` and `trayMenu(1)` run unchanged. Same seven pages, same settings, same order.

- Hotkey fields are recorded by the host with the native window's InputHook, with Clipnik's own hotkeys suspended while a field listens (Esc keeps the old value, Backspace or Delete clears it).
- Rules: the host keeps the working copy; Add and Edit open the native rule dialog, and toggle, remove and move happen in the page.
- Pick (accent), Manage (ignored windows), Help and the folder link open the same native dialogs.
- Keys: Esc cancels, Enter in a text field is OK, Ctrl+Tab switches pages.
- If the page can't open, the native Settings window opens instead.

## History and Organizer (step 4)

With `RingRenderer=web`, WebHost adds a `knurl` class to every page, and `ui/common/knurl-win.css` (all rules under `html.knurl`) restyles History and the Channel Organizer: wells for search and fields, pill toggles, the metal primary button, the hatched selection with the glowing notch, mono headers and status bar, and numbered channel knobs. No markup or behavior changes; without the setting the file does nothing.

## Help and the tray menu (step 5)

- Help takes the same Knurl layer as History and Organizer (`ui/common/knurl-win.css`).
- The tray menu card is a web overlay (`ui/tray/`, `src/ui/web/WebTray.ahk`) once its page is warm. `TrayCard` keeps the menu content, so both cards list the same items. The host lays the cards out with fixed row heights and hit-tests the mouse itself; the overlay never takes focus, so keys come from TrayCard's existing hotkeys, a click is a press and release on the same row, and a press outside closes the card.

## Known limits of the spike

- Settings follows light or dark but keeps the Knurl orange glow, not a custom accent.
- The window is sized once at startup. Moving to a monitor with a different scale needs a restart.
- The page uses the Knurl accent (orange) and follows light or dark from Clipnik's theme, but not a custom accent.
- The ring's browser has its own profile (`%TEMP%\Clipnik\wv2ring`), so it runs as a separate set of processes from History and Organizer. A real build would share one.

## Result (2026-11-28)

Measured on one Windows machine, after the warm-up, focus and shared-browser fixes:

- Opens: median 11.5 ms, p95 20.6 ms over 31 opens. The first open after start is no slower.
- Smoothness: 60 fps, with at most one frame over 25 ms per open.
- Focus and clicks: no focus loss, and clicks outside the ring reach the app below.
- Look: no black box or flash.
- Memory: about 350 MB private, levelling off, for the ring, History and Organizer in one browser.

Speed and focus pass. Memory is the open cost.

## Plate

Plate is a second web style (Plate kit: https://claude.ai/artifact/2atqqYd53F9HgmNXFqNSet): a light machined disc with a black core (graphite with a white core in dark mode), labels and keys printed on the wedges, the description along the bottom of the rim, and selection shown by flipping to the core colour with an orange dot. It reuses everything Knurl set up and only adds looks:

- `[Main] Style=plate` sets `RingRenderer=web` like Knurl, so every host, fallback and timing above applies unchanged.
- The overlays are opened with `?style=plate`; `bridge.js` turns that into `html.plate`. `ring.js` then draws `renderPlate` instead of the Knurl ring (no side list, so `WebRing.SetRegion` shows just the disc, r 214 with its shadow), and `ui/overlay/plate.css` restyles the paste card, toasts and tray card.
- The window pages keep `html.knurl` and also get `html.plate` and `ui/common/plate-win.css` (added by `WebHost.ThemeScript` after the Knurl sheet, Settings included).
- Native dialogs and fallbacks take a Plate palette in `Theme.ahk` (aluminium or graphite, orange accent), and the Settings title bar uses the Plate chrome colour.
