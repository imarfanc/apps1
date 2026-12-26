# Changelog

## 1.6 Beta — 2026-12-26

- An App Palette button can run a **menu bar item** of its app, so commands without a shortcut can be buttons too. In Settings › App Palette › Actions, **Pick menu item…** lists the app’s menus with a search box. A click brings the window forward and runs the item without opening the menu.
- A menu item is found by its exact names. If it is missing, turned off or there are two with the same name, nothing runs and a small message says why.
- ArfanMenu3 1.5 and earlier cannot read App Palette settings or backups that hold a menu item button. Settings and backups from earlier versions load here unchanged.

## 1.5 Beta — 2026-12-26

- `arfanmenu settings open` jumps to five Settings pages. The CLI can also add shortcuts, dividers and blank spacers to an app’s palette and remove items by ID.
- App Palette’s Actions editor now has keyboard-accessible app icons, reorderable layout items and an optional multi-app draft. Review and confirm before replacing selected layouts, or cancel without saving.

## 1.4 Beta — 2026-12-26

- The bundled `arfanmenu` CLI now manages launcher pins and visibility, toggles App Palette per app, works with individual Clipboard History items and opens the interactive screenshot picker or reveals saved shots. Clipboard lists and screenshot status omit content. Same-user processes can request individual clipboard contents.

## 1.30 Beta — 2026-12-25

- Local builds now sign ArfanMenu3 and its CLI with a persistent keychain identity to help preserve permissions across updates. The installer can repair an ad hoc installation at the same version.

## 1.20.11 Beta — 2026-12-25

- The bundled `arfanmenu` CLI can inspect the running App Launcher, preview a batch of pins and category assignments, and apply it if the launcher has not changed.

## apps1 port — 2026-12-24

- App Switcher now has separate distances from the placement and alignment edges. Both start at your previous screen-edge distance.
- Removed automatic crash reporting and usage analytics. Local statistics and user-submitted feedback remain available.

## 1.20.10 Beta — 2026-12-17

- The center switcher has Keys while it's open (Settings › App Switcher › Center switcher). Hold Option, highlight an app with Tab, then press a key to act on it, as ⌘Tab's Q and H do. Pick any letter, number, punctuation key, Space or Delete, and Quit app, Force quit app, Hide app, Close window or Minimize window for it. W quits and H hides to start. The switcher stays open on the changed row.
- The center switcher and Stop at the end while holding Tab are now on by default.
- A shortcut can use fn, such as fn-Space for the Quick Panel. It used to beep and refuse it. The arrows and F-keys still ignore the fn they always send.

## 1.20.9 Beta — 2026-12-17

- The center switcher (Option-Tab) now opens on the app in front, with its active window highlighted, instead of the app you used last. Keep holding the key and press Tab to move on from there.
- New option, Stop at the end while holding Tab (Settings › App Switcher › Center switcher): holding Tab down moves through the apps and stops at the last one instead of starting over. Shift-Tab, ← and → stop at their end too. Let go of Tab and press it again to go round to the start.

## 1.20.8 Beta — 2026-12-16

- Clicking an app with no window open in App Switcher now does what a Dock click does. Finder opens a new window, and other apps open whatever they open from the Dock, instead of the warning "This app has no accessible windows to cycle." An app with only minimized windows restores one.
- App Switcher › Clicks & windows has Exceptions: give an app its own single, double, middle or right click. Each click starts on Use default, which follows the global setting. Add apps from the running list or from Applications. Skydive is listed to start with.

## 1.20.7 Beta — 2026-12-14

- **Memory no longer climbs into the gigabytes.** ArfanMenu sent its pages a full update for every tiny step when macOS fades the screen's brightness range (about 60 a second, as HDR video comes and goes), and hidden pages never let go of the old copies. One Mac reached 7.67 GB.
- **Brightness fades are ignored.** App Switcher, App Palette and the OLED dimmer react only when a display is really added, removed, renamed, moved or resized.
- **Hidden pages wait.** App Switcher, App Launcher, Quick Panel, Clipboard History and the Window get one fresh update as they open, instead of every update while nobody can see them.

## 1.20.6 Beta — 2026-12-12

- **MiddleClick** recognizes a three-finger press when two fingers rest first and the third lands just before the click. After a pause or reconnection, it ignores the old finger positions. If the trackpad is missing at startup or wake, the app checks again a second later.
- **SuperKey** checks Caps Lock or Fn automatically. You can use the first press for a shortcut. Selecting the same key again keeps the current status, and setup problems still appear in Keyboard and Status.

## 1.20.5 Beta — 2026-12-08

- **⌘`, DockClick, App Switcher and App Palette share one memory of each app's window order.** They already ran the same cycling code, but each remembered the order by itself, so a window opened later could sit in a different place depending on how you cycled. Now they always walk an app's windows in the same order.
- **macOS's own ⌘` comes back whenever ArfanMenu can't see the keyboard**: with Accessibility switched off, or while a password field holds the keys (Secure Input). In 1.20.4, ⌘` would have done nothing in those moments.
- **Center switcher on Command**: with Show windows on, macOS's own ⌘` is turned off there too, so a press no longer also moves windows behind the panel.
- **Tidying, nothing you can see**: one shared way to read a window's details (it was copied in five places), one shared floating panel for App Launcher and Clipboard History (it was two identical copies), and two more unused bits removed.
- **Self-test repaired.** 13 checks had failed since 1.20.2 because the test still looked for the old "Add menu bar item" button, now a **+**. The app itself was fine. Six test pictures that were silently never saved are saved again.

## 1.20.4 Beta — 2026-12-08

- **⌘` goes through every window of an app in order**, the way DockClick and App Switcher do. macOS was running its own ⌘` (Move focus to next window) on top of ArfanMenu's, so each press jumped two windows and some were skipped. While **Keyboard › Window cycling** is on, macOS's own ⌘` is now turned off, and it comes back when you turn cycling off or quit ArfanMenu, even after a crash, the same way ⌘Tab already does for the center switcher.
- Quick presses with Command held no longer lose their place while an app is still catching up.
- Removed two bits of unused screenshot code. Nothing you can see changes.

## 1.20.2 Beta — 2026-12-08

- **Menu Bar Items shows a small menu bar.** Your items sit in a strip that looks like the top of the screen, each drawn the way it shows up there (symbol, text, line or gap). Click one to edit it, or **+** to add one. Turned-off items are dimmed.

## 1.20.1 Beta — 2026-12-08

- **Link cards with a picture show only the site name** over the picture. The full address is already in the footer, so it is no longer shown twice.
- **Plain link cards show the address once**, in the footer, too.
- **⌘C closes Clipboard History** after copying a card, so you can paste right away. Turn off **Settings › Clipboard › Close after copying** to keep it open.
- **Card footers show the type.** A copied picture shows its format first (PNG, JPEG, HEIC, GIF, WebP or TIFF), and a single copied file shows its type from its name (PNG, PDF, ZIP…). Pictures copied before this update show no format.

## 1.20.0 Beta — 2026-11-30

- **Pictures on link cards** in Clipboard History. A YouTube link (a video, a Short, or a youtu.be link) shows the video's thumbnail. A link straight to a picture (.png, .jpg, .gif, .webp and the like) shows that picture, and a link to a video file (.mp4, .mov, .webm) shows its first frame. The site and address sit on a dark fade along the bottom. The picture is fetched from the web each time the card is drawn and is never saved. If it can't load, the card stays as it was.
- **Pinned items stay out of Main** to start: they show only under Pinned. To have them first in Main again, turn on **Settings › Clipboard › Pinned items in Main**.
- **Clipboard History remembers its board.** Open Pinned or Trash, close the panel, and it opens there again, unless you haven't used it for 3 minutes; then it opens on Main. **Settings › Clipboard › Back to Main after** sets the time: right away, 1 to 60 minutes, or never.
- **Pinned is yellow.** Its tab is yellow, and while you're on Pinned the whole panel takes a yellow tint. Turn off **Tint the panel for Pinned** in Settings › Clipboard to keep only the yellow tab.
- A greyed-out **More · Soon** tab between Pinned and Trash marks where boards of your own will go. It does nothing yet.

## 1.13.1 Beta — 2026-11-27

- Settings › Screenshots has a **Sounds** card: **Shot** (the chime), **Copy** (the tick), and two new ones, **Save** (two notes going up, when you click Save on the card or in the editor) and **Discard** (two notes going down, when a shot is thrown away with Trash or ✕). Each has **Play** to hear it and its own switch; all are on to start. If the chime was off before, the Copy tick stays off too.

## 1.13.0 Beta — 2026-11-26

- **Clipboard History**, a simpler take on Paste: everything you copy (text, code, links, pictures, files and colours) is kept on this Mac, with the app it came from and when. No folders, no cloud.
  - Open it with **⇧⌘V**, the new clipboard button next to Quick Panel, App Launcher and Screenshot, or the new **Clipboard History** action (Hot Corners, gestures, Menu Bar Items, F-keys).
  - It appears as a shelf along the bottom of the screen, a column on the left or right, or a window in the middle, as Settings › Clipboard chooses.
  - Type to search; chips show only Text, Links, Images, Files, Colours or Pinned. Arrows pick, Return (or a double-click) pastes into the app you were in, ⌘1–⌘9 paste one of the first nine, Space shows it larger, ⌘P pins, ⌘C copies, ⌫ deletes. Right-click a card for the same.
  - Pinned items stay first and are never dropped. 200 items are kept to start; Settings can keep 50 to 1,000, and forget anything older than a day, a week, 30 or 90 days.
  - **Settings › Clipboard** has a live preview of the cards: size, header colour (each app's, one per kind, or none), corners, text lines, and whether the app icon, time, details line and ⌘1–9 numbers show.
  - Anything an app marks as private (password managers do) is never kept; Keychain Access, 1Password, Bitwarden and Passwords are ignored to start with, and you can add apps. Import & Export carries the settings, never the history.

## 1.12.1 Beta — 2026-11-26

- The card's **Copy** and **Save** are stacked in its bottom-right corner, Copy on top, and show only while the pointer is on the card, like ✕.
- While the pointer is away, a small **countdown** sits in that corner: the seconds until the card leaves, with a ring that empties. It starts again each time the pointer leaves the card. With Stays for set to Until I close it, there is no countdown.

## 1.12.0 Beta — 2026-11-26

- **A shot isn't a file until you keep it.** The corner card has **Copy** and **Save** buttons along its bottom. Save (on the card or in the editor) makes the file. If you do neither, the shot is saved when the card goes away on its own, when ✕ keeps it, when you drag it out, or when you close the editor. Copy only puts it on the clipboard and makes no file.
- Three new settings in Settings › Screenshots › Where shots go:
  - **Save each shot**: *When I save it or the card goes* (new, the default) or *Right away* (as before).
  - **Copy also saves**: off to start. Turn it on to make Copy save the shot too.
  - **Copy each shot**: on to start, as before. Turn it off to stop each shot going on the clipboard as it is taken.
- ✕ on the card now keeps or throws away the *shot*: *Keep the shot* saves it if it wasn't yet; *Throw it away* drops it (or moves a saved file to the Trash); *Ask each time* offers Save / Don't Save (or Keep File / Move to Trash).
- New **arrows** in the editor: one filled shape that widens from a thin, rounded tail to a broad head with swept-back wings, with every corner softened. Short arrows get a smaller head.
- The editor's **Trash** button is red. On a shot not saved yet it throws the shot away.
- Under the picture, the editor shows the file's **name**, its size in **pixels** (after any crop) and its size on disk in KB or MB in the chosen format, and says *not saved yet* until it is.
- **Resizable crop.** With Crop picked, a finished crop has round handles: drag an edge or corner to resize it, or drag inside to move it. ⌘Z undoes each change.
- The editor's Save on a shot not saved yet writes it under its own name; once saved, Save writes the edits to a new "… edited" file beside it, as before.

## 1.11.0 Beta — 2026-11-26

- The screenshot editor's toolbar is laid out again. It sits on the same row as the red close button, and Trash, Show in Finder, Save and Copy reach the right edge instead of bunching up beside the tools.
- **Crop** is now on its own, first in the toolbar, before Pen, Arrow, Box and Text.
- **Five colours** for marks: red, yellow, green, blue and black. Pick one before drawing; text being typed changes with it. The editor remembers the last colour until ArfanMenu3 quits.
- **Trash** button (or ⌘⌫): moves the shot's file to the Trash, where Finder's Put Back can restore it, and closes the editor and its card. A copy made with Save stays.
- **Copy** plays a short, soft tick, quieter than the shot's chime. Settings › Screenshots › Play a sound turns both off.
- A **Screenshot** button joins the row of icons after Quick Panel and App Launcher, in the menu bar popover and along the bottom of the Settings window. It opens the screenshot picker; from the popover, the popover closes first so it isn't in the shot.

## 1.10.0 Beta — 2026-11-24

- The screenshot picker has three new keys, listed in its help card:
  - **L — last area.** Brings back the area you shot last, with a yellow "Last area 1 of 3" label; press L again for the one before, and so on round. Press Return or click **Done** to shoot it, drag it or its edges to adjust it first, or press **S** to make it a scrolling capture. Settings › Screenshots › **Last areas** sets how many it keeps (1–10, 3 to start, or Off). They are kept on this Mac only, and Import & Export leaves them out. Whole-display clicks are not kept.
  - **P — precise.** With P on, an area you drag stays on screen with round handles: drag inside to move it, drag an edge or corner to resize it, or use the arrow keys (Shift for 10 points at a time). Then press Return or click **Done**. In scrolling capture the button says **Start**. Escape clears the area to draw another; Escape again closes the picker.
  - **T — timer.** With T on, the shot waits: a large number counts down where it will be taken, then it is shot. Escape, or the screenshot hotkey again, stops it. Settings › Screenshots › **Timer** sets the wait (3, 5, 10, 15 or 30 seconds; 5 to start). The timer does not apply to scrolling capture.
  - P and T stay on until the picker closes, and the help card says so in yellow.
- **S** on a chosen area (from L or P) starts a scrolling capture of exactly that area.

## 1.9.1 Beta — 2026-11-24

- Scrolling capture works in more apps. It used to need each piece to repeat the last one pixel for pixel, so it lost its place in ArfanTerminal1 (text scrolling over a still picture, with a blinking cursor) and skipped stretches elsewhere. It now lines pieces up by the outline of what is on screen (where text and shapes have edges), allows small differences, and leaves out the worst parts of each comparison, so a picture behind the text, a blinking cursor or a still sidebar no longer stops it. Near-identical lines, such as terminal lines that differ only in their numbers, still line up exactly, and a small scroll up is recognised as one instead of being mistaken for a scroll down. The approach follows ScrollSnap's (an open-source Mac app, MIT), written afresh.
- Screenshots, scrolling capture included, can now take ArfanMenu3's own windows. Only the capture's own frame, bar and strip are left out, and in window mode the Settings window can be picked like any other.
- The strip beside a scrolling capture now grows down from the area's top edge as the picture grows, instead of a tall box with an empty top.
- The picker's help is a two-line card: what to do in large type, then each key (Space, S, Escape) as a small yellow key cap with what it does. In scrolling capture the first line is orange and a second line says what comes next.
- Joining pieces happens off the main thread, and the area is shot about 12 times a second.

## 1.9.0 Beta — 2026-11-24

- **Scrolling capture.** Open the screenshot picker and press **S**, then drag over the part of the screen that scrolls (a web page, a chat, a long document). An orange dashed frame stays around it and the rest of the screen dims; scroll the content as usual and ArfanMenu3 keeps shooting that area, joining the pieces into one tall picture. A strip beside the area shows the picture growing, and the bar under it counts how tall it is. Press **Return**, click **Done**, or press the screenshot hotkey again to keep it: it is saved, copied and shown in the corner like any shot. **Escape** or **Cancel** throws it away. Scroll down slowly: if you scroll too far at once, or upward, the bar asks you to scroll back a little and that stretch is skipped. Sticky headers and footers are kept once, at the top and the bottom. A scrolling shot can be about 8,000 points tall (16,384 pixels); past that the bar says so. Press S again in the picker to go back to picking an area. The preview's Screenshot picker tab shows the same flow.

## 1.8.1 Beta — 2026-11-22

- The app icon on Settings › About can be **dragged into System Settings** to give ArfanMenu3 a permission, as dragging the app out of Finder would. Open System Settings › Privacy & Security › Screen & System Audio Recording (or Accessibility), drag the icon into the list, and type your Mac password when macOS asks. A line under the icon says so. About has a new **Permissions** card whose **Open** buttons go straight to those two lists. Dropping the icon into a Finder folder copies the app; it never moves it out of Applications.

## 1.8.0 Beta — 2026-11-22

- **Feedback…** in the Menu Panel (right-click the Menu Bar Icon) opens a small Feedback window: write a message, add your name if you like, and press **Send** (or ⌘Return). Feedback is public, and the window says so before you send. It goes to cf4's Mac App Feedback, which replaced the old ArfanMenu3 feedback service on Val Town; **View Public Feedback** opens the page in your browser. The window says in plain words whether it was sent or what went wrong, and keeps your text when it fails. Pressing Send again on the same text reuses the same message id, so a retry never posts it twice. The same window opens from Settings › About (**Feedback…**), and from the app's own menu bar while an ArfanMenu3 window is in front: **ArfanMenu3 › Feedback…** and **Help › Send Feedback…**. About's Privacy card lists it too. The address is in `Feedback.yaml`, a commented file in the app's Resources. Nothing else is sent: no usage counts, no settings.
- The center switcher says when it can't hear the keyboard, instead of silently doing nothing. When macOS **Secure Input** is on, macOS hides every key press from ArfanMenu3, so Option-Tab and keyboard shortcuts do nothing. A **Needs attention** note at the top of every Popover tab (also in Status, on the Home Page's Accessibility card, and in Settings › App Switcher › Center switcher) now says so, names the app holding it, and says what to do. When it is loginwindow, which can leave Secure Input stuck on after the screen was locked or the Mac woke, lock the screen with ⌃⌘Q and unlock it. If the center switcher can't start listening for Tab although Accessibility is on, the same places say so and how to fix it.
- With **Hold key** set to Command, macOS's own ⌘Tab comes back while Secure Input is on, so there is always an app switcher. If ArfanMenu3 crashes or is force-quit while it holds ⌘Tab, a small helper it starts for this turns macOS's ⌘Tab back on at once, and the next launch checks again.
- Key presses ArfanMenu3 sends itself (a gesture's or Hot Corner's shortcut, SuperKey's modifiers, a handed-back ⌘`) no longer open, move or close the center switcher.
- A hotkey the center switcher uses (its hold key with Tab or Shift-Tab, and with ` or Shift-` when Show windows is on) is flagged as taken when you record it for a script shortcut, the Quick Panel, App Switcher, the App Launcher or screenshots.
- Finding an app's front window gives up after 0.3 seconds, like listing its windows already did, so a frozen app can't hold up the center switcher.
- App Switcher has a **Center switcher**, a stand-in for macOS's ⌘Tab, off by default. Turn it on in Settings › App Switcher › **Center switcher**. Hold Option and press Tab: App Switcher's own apps appear large in a row in the middle of the screen with the pointer, in the same order and with the same pins and exclusions, starting on the app you used before this one, so a quick Option-Tab flips between your last two apps. Keep holding Option and press Tab or → to move right, Shift-Tab or ← to move left; let go (or press Return) to switch, or press Esc to close without switching. Choosing a pinned app that is not open opens it. Under the icons, **Show windows** (on) lists windows in the order set in Window order › **Sort windows**, as in App Switcher's app menu; minimized ones are marked. **Show windows as** is **Previews** (a picture of each window when ArfanMenu3 already has Screen Recording permission, which it never asks for here, or the app's icon otherwise) or **Text list** (names only). **Windows shown** is the **Highlighted app only** or **Every app**: every app's list goes in a column under each app's icon, falling back to the highlighted app's list when the columns would not fit the screen, and every app's previews go in one row grouped by app. Option-` (the key above Tab) moves through the highlighted app's windows, Shift-` goes back, and ↓ and ↑ move between apps and windows; letting go brings the highlighted window forward. Pressed with nothing open, Option-` starts on the front app's next window, like ⌘`. With Every app, ` goes through every app's windows in turn, highlighting each app as it reaches it (**` goes through every app's windows**, on by default; turn it off to keep ` within the highlighted app). Clicking any app or window switches too. **Hold key** can be Option (the default), Control or Command; Command takes over macOS's own ⌘Tab while it is on and gives it back when you turn it off or quit, and, with Show windows on, takes ⌘` from Window cycling. **App icon size** (48–160 points, 96 to start) and **Window size** (120–320 points, 176 to start) are set separately. It uses App Switcher's appearance and background, works even when the edge switcher is off, and needs Accessibility permission.
- App Switcher can **cycle to full-screen windows**, and does so by default. Clicking an app that is already in front goes on from its normal windows to its full-screen ones, switching to their Space, and from a full-screen window back to the others. Turn it off in Settings › App Switcher › Window order › **Full-screen windows**, or with **Cycle Full-Screen Windows** in the switcher's right-click menu, to cycle only the windows on the Space you are in. With it on, full-screen windows also appear in an app's menu. Needs Accessibility permission, like the rest of cycling.
- App Switcher's app menu has **Enter Full Screen** or **Exit Full Screen**, after Activate, for the app's front window.
- Settings › App Switcher › Window order has **Window names**: Full title (the default), **File or page name**, which drops the app, browser profile and folder (" - Google Chrome - Arfan", " — cf4"), or **Folder, project or profile**, which keeps the folder an editor like Cursor shows after the file, or a browser's profile ("Arfan", "Incognito"). The switcher's right-click menu has the same choice.
- App Palette shows only beside the **active window**, the one you are working in, by default. Turn off Settings › App Palette › **Active window only**, or **Active Window Only** in a palette's right-click menu, to put one beside every window of the app again.
- Settings › Extras › Warm Screen has a **Warm HDR displays** switch. Off, the default, leaves a display running in HDR at its original colors and says so under the slider; on warms it like any other display. Turning it off gives an HDR display its colors back at once.
- **Screenshots**, a new Settings Page modelled on Hex's screenshots. A hotkey you record there, its Take Screenshot button, or the new **Take Screenshot** action opens a picker over every display: drag for an area, click for the whole display, Space to pick a window instead, Escape to cancel. The shot is saved as a PNG on the Desktop or a folder you choose, copied to the clipboard, and shown as a card in the corner that opens an editor with a pen, an arrow, a box, text and a crop. It needs Screen Recording permission.
- Settings › Screenshots now chooses how shots are saved and how the card in the corner behaves. **File name** takes a pattern with {date}, {time} and {app}; the default name is now `ArfanMenu3-Screenshot-26.11.08 at 03.01.04`. **Format** is PNG, JPEG, HEIC or TIFF; the editor's Save uses it too. The card can be **Small, Medium or Large**, sit in the **bottom-left or bottom-right** corner, and **stay** 3, 6, 10 or 30 seconds, a minute, or until you close it. **When you click ✕** keeps the file, moves it to the Trash (the clipboard keeps the picture), or asks each time with a menu. Import & Export carries these settings with the rest.
- Screenshots can **play a sound**: a soft two-note chime, made in code rather than read from a file, as each shot is taken. It is on by default; the Screenshots Page has a switch for it and a **Play** button to hear it. The same Page now has **Open Keyboard Settings…**, for turning off macOS's own ⌘⇧3, ⌘⇧4 and ⌘⇧5 so they can be used here.
- The Settings Sidebar's groups have clearer names. Features is now **Input & system** (Mouse, Keyboard, Trackpad, Corners, Dock, Finder and Extras), and Launchers is now **Tools** (App Palette, App Switcher, App Launcher, Quick Panel and Screenshots), with Menu Bar Items moved to the end, below Screenshots.
- The App Palette Page has an **Export or import App Palette settings…** link under its title. It opens Import & Export with only App Palette ticked.
- Shortcut fields can now record shortcuts macOS keeps for itself, such as ⌃← and ⌃→ (Mission Control's Move left a space and Move right a space). Before, pressing one while a field said Type shortcut… switched Spaces and recorded nothing. macOS's own shortcuts now pause while a field waits and come back as soon as it stops: on a recorded key, Escape, closing the window, switching apps or quitting. Pausing them needs Accessibility permission; without it macOS still takes those keys.
- A gesture, Hot Corner, function key or Menu Bar Item that sends an arrow, navigation or F-key chord now sends it exactly as the keyboard does, Fn flag included. macOS's own shortcuts on those keys now run from it too: a gesture on ⌃← or ⌃→ moves a Space, and one on ⌃↑ opens Mission Control. Before, those chords reached the front app instead.
- A Trackpad row on one of macOS's keyboard shortcuts now says so, such as "⌃→ runs macOS's Move right a space", since macOS then takes the chord and the front app never gets it. ArfanMenu3 only reads those keyboard settings.
- Warm Screen waits for the displays to settle before rewarming them: after wake or a display change it writes once, two seconds after the last change, instead of on every notification while the display is still coming up. It skips displays that are asleep, and reads a display's colors again after its resolution or refresh rate changes instead of reapplying a table read in the old mode.

## 1.7.0 Beta — 2026-11-04

- Usage statistics can be exported and imported: Settings › Import & Export has a **Usage statistics** part, ticked with the rest. Importing a file that holds them replaces the totals, and the app counts on from there; backups from 1.6.0 and earlier, which never held them, leave them alone.
- The Popover and the Window's tools strip have an **App Launcher** button, after Quick Panel. In the Popover, the mark and the tab strip now scroll with the tiles, so a long tab gets the whole height; the buttons, Restart and Quit stay put.
- App Palette is now **App Switcher**: the same running apps and pins along a screen edge, under a name that says what it does. Its settings, pins, exclusions, hotkey, statistics, background image, and any gesture, Hot Corner, function key or Menu Bar Item that opened it carry over.
- A new **App Palette**: a small row of buttons beside every window of the apps you turn it on for, near the traffic lights, each sending that app a keyboard shortcut. Turn it on per app in Settings › App Palette. Apps start with their preset's actions: Finder, Google Chrome, ChatGPT, Claude and Cursor have their own, and any other app gets Hide ⌘H, Quit ⌘Q, New ⌘N and New ⇧⌘N. Add, rename, reorder and remove actions, or reset them to the preset. Each action can send a different shortcut on a right-click or a middle-click. Right-clicking an action without one, or the palette's background or window count, opens its menu, like App Switcher's: Next Window, this app's side and look, the start gap, the window count and drag switches, Edit Actions…, Turn Off, All Settings…, Quit and Restart. Clicking the window count brings the app's next window forward in layout order. A start gap moves the palette away from the traffic-light corner. The palette sits down the window's left edge (the default) or along its top, as icons, text, or icons and text, for every app or for one, and ends with the app's window count unless you turn it off. It follows its window frame by frame as it moves and resizes, or, with Hide while dragging on, steps aside during a drag and comes back where the window lands. It hides while the window is minimized, in full screen or in another Space, and needs Accessibility permission. Presets are YAML files, one per app. Statistics counts its actions.
- Settings › **Import & Export**, next to Statistics, replaces About's Settings backup. Export as JSON or YAML (laid out to read: what the file is first, then each part's settings under a comment naming the part), all settings or the parts you tick: App Palette, App Switcher, App Launcher, Shortcuts, mouse, keyboard and trackpad, and everything else. Import reads either format, checks the whole file before writing anything, says what was wrong (down to the YAML line) and changes nothing when a file has a problem, and replaces only the parts the file holds. Backups from 1.6.0 and earlier still import.
- App Launcher pins can be assigned to categories, each shown as its own section: **first**, **second** and **third** to start with. Pins start unassigned, under Pinned, below the categories that hold apps. In Settings › App Launcher › Apps you can rename, reorder, add and remove categories and pick each pin's. In the App Launcher, right-click a pin to move it to a category or remove it from one, or drag it onto a pin in another section. Empty categories stay out of sight, ⌘1–⌘9 and the arrow keys follow what is on screen, and removing a category leaves its apps unassigned.
- App Switcher's app menu has **Force Quit…** right after Quit. It asks first, since unsaved changes are lost, and is off for protected apps like Finder. It is only in the menu, not offered as a click action.
- The Launcher is now called App Launcher.
- Settings › Statistics counts more: App Launcher opens and apps opened from it, App Switcher opens and apps opened from it, function key actions, Menu Bar Item actions, Dock clicks and Launch Group opens. These start at zero. The totals are grouped by feature, with each group's rows indented under its name.
- Settings › Keyboard has a **Function keys** tab: put an action on any of F1 through F12, with a switch on each row like the Trackpad's. A key that is off keeps its normal behavior and remembers its action; a key that is on no longer reaches the front app, and ⌘F5 and other chords stay free. A saved hotkey on the bare key is not taken: the row says so and refuses to turn on. A row also says when macOS has its own shortcut on the key, such as Show Desktop on F11. With “Use F1, F2, etc. keys as standard function keys” off, hold Fn, or turn on the new option to run F1, F2 and F7–F12 from the brightness, media and sound keys in those places. F3 to F6 need Fn in that case.
- Every assignable action now comes from one list and one picker. Hot Corners, gestures, Menu Bar Items and function keys all offer a keyboard shortcut, the Quick Panel, the App Launcher, App Switcher, a website, a file or folder, and your script shortcuts, and an action added later appears in all of them. New for corners and gestures: websites, files and folders. New for Menu Bar Items: keyboard shortcuts. The picker has no None: corners, gestures and function keys have switches, and a menu entry with nothing recorded stays disabled until it has a shortcut. Saved corners, gestures and menu items keep doing what they did.
- Settings › App Launcher, Keyboard, Trackpad and Menu Bar Items are split into tabs like App Switcher's, and each remembers its tab. Menu Bar Items keeps the item picker above its tabs and Save below them.
- The App Launcher's Liquid Glass no longer has a square dark outline around its rounded results, nor a stray line above them. The window shadow had been traced from the glass's square frame; it now follows the rounded corners.
- Exports suggest `ArfanMenu3-settings-26.10.29.json` and `ArfanMenu3-shortcuts-26.10.29.json`: the app, the kind and the day as year.month.day.
- The Popover opens on a new first tab, **Sound & display**: Display holds Keep awake and the brightness, Extra Dim and Warmth sliders; one Volume card holds the Mac's volume and each app's; then the apps you can add. MiddleClick, SuperKey, DockClick, Gesture notifications, Fit Finder columns, Launch at login and the Dock icon moved to the second tab, **Features**. The System Audio Recording prompt names the new tab.
- Pages keep their scroll when they redraw. The Shortcuts editor no longer jumps to the top when you pick an icon or colour, change a setting, or switch back to ArfanMenu3; only choosing another shortcut or tab starts at the top. The App Launcher's results stay where you scrolled when an app opens or quits, the Window Sizes table keeps its place when you switch apps, and the Debug log can be scrolled while it refreshes.
- Settings › Trackpad has two-finger edge swipes: left from the right edge, right from the left edge, down from the top edge and up from the bottom edge. Each runs a keyboard shortcut, a script shortcut, the Quick Panel, the App Launcher or App Switcher, and all four start off with nothing assigned. Both fingers have to land at the edge, so a scroll that starts mid-trackpad never fires one, even when it reaches an edge. The right-edge row says when macOS's Notification Center gesture is on, and the left and right rows when Swipe between pages is, since both then run.
- MiddleClick misses fewer presses made with the fingers out of line or the hand turned. It counts only fingers touching the glass, not one hovering or just lifted, and a contact count that strays from three for a frame or two (two pads merging as you press, a thumb grazing the pad) no longer restarts the press or turns it into a left click. A click while three fingers slide, as in a swipe, now stays a left click; two- and four-finger presses still do.
- A gesture that sends a keyboard shortcut while Accessibility is off now asks for the permission, as Grant Access on the Home Page does, at most once every five minutes, instead of silently doing nothing. Gestures that run a script or open a panel never ask. The Gesture Engine also keeps running when Accessibility is revoked.
- Drag pinned apps to reorder them: on App Switcher itself, in Settings › App Switcher › Apps, and in Settings › App Launcher. The dragged app takes the place of the one it is dropped on; the ↑ and ↓ buttons still work. Sort by name, beside Pin apps…, puts either pin list back in name order.
- App Switcher shows the running dot under the active app too, beside its highlight. Before, the highlighted app lost its dot even though it was running.

## 1.6.0 Beta — 2026-10-27

- A Launcher, to find and open apps the way Spotlight does: press ⌥Space (or Open Launcher… in the Menu Panel) for a search field over a grid of every installed app, grouped into Pinned, Applications and Other. Type to filter; the best match comes first, matching a name's start, any word, its initials ("vsc"), or its letters in order, and apps you open often rise to the top. The arrow keys move, Return opens, ⌘Return shows the app in Finder, ⌘1–⌘9 open the first nine, and Escape clears the search, then closes. It does not take the focus from the app you were in.
- Pin apps to the top of the Launcher with ⌘P or its right-click menu, and drag pins to reorder them; ⌘⇧H hides an app from it. Settings › Launcher sets the hotkey, Grid or List layout (⌘L switches while it is open), icon size, background material (Liquid Glass on macOS 26 or later) and appearance, and lists pinned and hidden apps. To use ⌘Space, turn off Spotlight's shortcut in System Settings first. Hot Corners, gestures and Menu Bar Items can open the Launcher too.
- Settings › Trackpad has a five-finger Pinch and Spread, assignable like the swipes to a keyboard shortcut, a script shortcut, the Quick Panel or App Palette. Both start off with nothing assigned. Five fingers moving together run neither, and the fingers left behind as a pinch lifts no longer count as a three- or four-finger swipe.
- A gesture row now names the gesture that already sends its shortcut. Pinch and spread compare with every gesture; swipes still compare within their finger count, so the paired 3- and 4-finger left and right defaults stay quiet.
- The Pinch and Spread rows say when macOS's own Apps (or Launchpad) or Show Desktop gesture is on, since both then run. ArfanMenu3 only reads those trackpad and Dock settings.

## 1.5.0 Beta — 2026-10-22

- A Volume tab in the Popover, beside Toggles, sets each app's volume on its own. It shows the Mac's output volume, the apps you have adjusted with a slider, a mute button and × to put an app back at 100%, and a grid of the apps that hold a sound connection now, a dot on the ones playing; click one to adjust it. Volumes are saved by app and apply whenever it plays while ArfanMenu3 runs. Needs macOS 14.2 or later and, the first time an app is turned down, macOS's System Audio Recording consent; apps at 100% are never touched.
- Settings › About › Settings backup exports every setting and the Shortcut Library into one JSON file and imports one, replacing them all and restarting. Usage statistics, window positions, the App Palette background image and Finder's own column setting are not included.
- ⌘` no longer goes dead in an app whose windows window cycling cannot reach (some Electron and Java apps): the key is handed back, so the app's own ⌘` runs.
- A script hotkey on ⌘` or ⇧⌘` now says in the Shortcut Editor that it replaces window cycling, and the Keyboard Page names the shortcut that took the chord. Saving it is still allowed.
- Window cycling with ⌘`, App Palette and DockClick share one window order and skip floating panels and sheets, as macOS's own ⌘` does.
- The Popover shows current state the moment it opens, rather than what it last saw before it was closed.
- Switching apps with App Palette on costs less: volume, brightness, the display list and the Dock position are read once and kept until they change, and each State Snapshot is encoded once for every open surface.
- The Debug Page is turned on with `defaults write io.github.imarfanc.arfanmenu3 debug -bool true`. A `debug: true` in the old `config.yaml` carries over once, and the file is removed.
- About shows the release channel from Info.plist instead of always saying Beta.
- 1.5.0 no longer carries data over from the pre-0.2.0 `Menu3` folder and `dev.local.menu3` settings, which 1.4.5 and earlier already moved. Data from `com.arfan.arfanmenu3` and former names still carries over.
- `./build.sh --selftest` also runs the JavaScript tests in `Tests/`, including a new check that the preview's mock answers every bridge request. Bridge switches accept only `true` or `false`, not `0` or `1`.
- The app icon is drawn into the macOS rounded-square shape at build time.
- `./build.sh` takes the same flags as every macos-apps1 app (`--selftest`, `--rosetta`, `--zip`, `--install`, `--open`), stops on an unknown flag, and builds for this Mac's architecture unless `--rosetta` is given. `build.py` now runs it.
- `--zip` writes `build/dist/ArfanMenu3-<version>-<arch>.zip` with a `.sha256` for each architecture. `--install` asks a running copy to quit and stops it after 5 seconds.
- Added 200pt of bottom padding after the sidebar's last item and a subtle edge around the App Palette settings tabs, retaining their original size and styling.
- Pinned apps in Settings → App Palette → Apps now show their app icons beside their names, with a generic icon when an app is unavailable.
- When an App Palette window action needs Accessibility permission, dismissing its warning now requests macOS access and opens System Settings → Privacy & Security → Accessibility. Ordinary window errors do not open Settings.
- App Palette hover labels can optionally show RAM, CPU, disk read/write rates, and network receive/send rates. Enable each independently under Hover usage in the palette's background menu or Settings → App Palette → Appearance. All start off; sampling includes child processes, runs only while the label is visible, and labels unavailable counters explicitly.
- Drop files or folders onto an App Palette icon to open them with that app, including pinned apps that are not running. The target icon highlights during the drag, and Auto-hide stays visible until the drag finishes. Files are handed to the selected app through macOS; cmux2 uses its folder/file terminal behavior.
- Fixed menu symbols missing on macOS 27, which hides menu item images by default: the power symbol on an App Palette tile's Quit and the shortcut symbols in the Menu Panel show again. This holds for builds from Xcode and from the Command Line Tools alike, which compile against an older SDK.
- The Window now reopens where you left it. Settings from the Menu Panel, ⌘, the Dock icon, or the Popover no longer resets to Home, and Preset Shortcuts returns to its last Preset Page.
- Keep awake is now remembered: if it was on when ArfanMenu3 quit, it turns on again at the next launch, with its count starting from zero.
- App Palette now shows immediate, native Dock-style app-name labels (Liquid Glass on macOS 26 or later) beside hovered or keyboard-focused icons, positioned inward from every screen edge. A pinned app that is no longer installed is labelled as missing.
- Right-clicking empty App Palette space opens a native menu with Sort windows, Visibility, Edge, Alignment, Background, Icon size, App count, All settings, Quit ArfanMenu3 (in red), and Restart ArfanMenu3, the last two with symbols. App-icon menus and configured click actions stay available.
- App Palette backgrounds can use a local image or an HTTPS image URL from the background menu or Settings → App Palette → Appearance. Images are saved locally for offline use; switching back to a material retains the saved image until you remove it in Settings.

- Fixed gestures staying unresponsive after a contact-stream interruption. Swipes now reset after lost lift frames, stream re-registration, or a native timestamp reset.

- Added Settings > Finder > Auto-adjust column widths and a Popover toggle. On macOS 26.1 or later, these control Finder’s native “Resize columns to fit filenames” setting across all Finder windows, with no Accessibility permission needed. Turning the feature off restores the setting Finder had before. Older macOS versions show an unsupported-version message.

- Added a Default browser Preset Page that lists installed browsers and makes one the default for web links. macOS confirms each change with its own alert. Apps that only claim web links, such as ChatGPT, are left out unless one is already the default.
- Added a Presets tab to the Popover: a compact default browser switcher and a link to each Preset Shortcuts page.
- Added Settings → Statistics with local totals for MiddleClick, SuperKey sessions, gestures, shortcut run requests, Quick Panel opens, Hot Corners, keyboard window cycles, and cumulative successful Keep Awake time. Totals persist across launches, with manual refresh and no additional input monitoring.
- Usage totals are never sent to telemetry. The page distinguishes these local counters from existing crash/startup/window analytics and describes minimal-overhead design without claiming zero cost. Saves are batched roughly once a minute and flushed on normal quit; an abnormal exit may lose the latest unsaved activity.


## 1.4.5 Beta

- The Menu Bar Icon now turns amber while Keep awake is running and returns to monochrome when off. Settings > Extras offers saved amber, orange, green, blue, and purple icon colors.

- Added Keep awake in the Popover and Settings > Extras to prevent automatic Mac and display sleep, with a live elapsed-time count-up. Turning it off or quitting releases the sleep prevention; each new session starts from zero. Closing the lid, explicit Sleep, and low-battery protections remain under macOS control.

- Updated defaults: window cycling, SuperKey notifications, gesture notifications, and Dock middle-click new window are enabled. App Palette starts with Finder pinned, Start alignment, single-click Activate one window then cycle, and middle-click Quit app. Saved choices, including disabled switches and empty pin lists, are preserved.

- Added an enabled-by-default Settings → Keyboard switch to cycle the front app’s accessible windows in stable layout order with Command–` (Shift–Command–` reverses). Includes minimized windows and preserves existing custom hotkey assignments.

## 1.4.4 Beta

- Fixed Popover buttons needing a second click when the app was inactive. Opening the Popover now activates and focuses its Web Content, which also accepts the first click. State refreshes defer while pressing any Popover control so they cannot replace a button mid-click.

- Fixed distribution ZIP signing by preserving the Sentry framework's symbolic links when staging the app.

- Added Sentry native crash and Web Content error reporting, plus Aptabase app-start and Window-open analytics. Telemetry excludes script contents and input, runs asynchronously, and is disabled in self-tests. The About Page now describes these services.

- Fixed a crash in App Palette’s running-app tracking: activation-policy observers are now kept per process and removed one at a time instead of being rebuilt on every launch and quit.
- Hardened reliability: a Caps Lock mapping left by an abnormal exit is removed at launch when SuperKey won’t reinstall it; web surfaces reload if WebKit’s page process ends; running a script again no longer loses track of the new run; script source is written off the main thread and a closed stdin can no longer terminate the app; the window survey drains both output pipes at once; script hotkeys recover cleanly after macOS disables their event tap; Accessibility calls time out after one second; the trackpad stream retries a failed start; SF Symbol lookups retry after a failure; launch-at-login failures are logged to the Debug Page.

- Added DockClick Sort windows with App order, Name, and Layout order. Layout order is the default, with the same stable geometry-based ordering as App Palette.

- Added App Palette Layout order for window menus and cycling, matching ArfanView1’s geometry-seeded, remembered window order. Layout order is the default for new configurations and those without a saved window sort; existing choices are preserved.

- Added Open Window at startup in Settings → Home → Startup. Turn it off to start in the menu bar; the default preserves opening the Window.

- Organized App Palette settings into General, Clicks & windows, Appearance, and Apps tabs. Double-click now defaults to Do nothing, preserving saved choices. Added window sorting by App order (default) or Name.

- App Palette context menus list accessible app windows first for direct selection. Added single- and double-click actions, including activate one/all windows then cycle while active; double-click defaults to New window. Existing single-, middle-, and right-click behavior is preserved.

- Added configurable App Palette middle-click and right-click actions: Open menu, New window, Hide, Quit, Activate, Show all windows, Reveal in Finder, or Do nothing. Defaults are New window and Open menu respectively.

- Added App Palette Auto-show delay (0–5000 ms), defaulting to zero for immediate reveal when the edge is detected. Existing configurations receive the zero default.

- Added a native Vertical line display option for Menu Bar Items: a thin, centered divider that still opens its dropdown.

- Menu Bar Items now supports a blank clickable item, custom text only, symbol only, or custom text with a symbol. Existing saved appearances are preserved.

- Added Menu Bar Items: create independent menu bar dropdowns with title-only display, preset or custom SF Symbols, and ordered actions, separators, website links, and file/folder links. The Settings editor supports Save/Discard and per-item enable switches.

- Fixed App Palette’s top-edge auto-hide reveal boundary and added an adjustable hide delay (0–5000 ms), defaulting to zero. Existing placement settings are preserved.
- Reverted the Ghostty-specific DockClick override, restoring the previous shortcut selection.

- Refined Liquid theme Cards with a soft glass rim and a fainter bottom-edge reflection for clearer boundaries.

- Trackpad action menus now match Corners, including Quick Panel, Show/Hide App Palette, and a separator before saved shortcuts. Existing gesture assignments are preserved.

- Gave the About page app icon a squircle silhouette.

- Extra Dim now snaps to displayed 10% increments, matching Volume, while keeping the safe dimming limit.

- Removed separate build numbers from version labels and release filenames. Dim screen now displays 0–100% while retaining its 10% minimum brightness; saved dimming levels retain their physical strength.

- Fixed the blank Quick Panel Settings Page and interrupted rendering of later Pages by adding its missing Web Content container. Added offscreen navigation checks for every Settings Page.
- Includes the App Palette, Hot Corners, Launchers grouping, and control refinements listed below.

## 0.3.0 Beta · build 3

- Lowered the Window title slightly, grouped App Palette and the new dedicated Quick Panel Page under Launchers, tinted card notes subtle amber, and placed numeric stepper buttons side by side.

- App Palette hides running dots when the active highlight is shown, adds an optional pinned-app separator (on by default) and app count (off by default), and gives Quit a power icon in its native menu.

- Hot Corners now offer Quick Panel and Show/Hide App Palette actions, with independent enable switches in the Corner Map that preserve the assigned action. Existing corner assignments retain their enabled state. Refined screen guides match the Mac's Dock position.

- Added a separator after None in action pickers to separate it from saved shortcuts.

- Lowered App Palette running dots by 4 points and made the active outline scale with the icon, using CSS squircle corners where supported.

- App Palette hiding now checks the actual hidden state and falls back to Accessibility when macOS rejects the direct request, including Option-click actions.
- Split Placement and Appearance. Added Small (32), Medium (48), and Large (64) icon presets plus custom sizing, independent inner padding, and clearer icon-gap and screen-edge-distance controls. The active highlight now fits directly around the icon.

- App Palette now falls back to Launch Services when activation from an inactive app is rejected, and waits for activation before reporting success. Native secondary-click routing restores the app context menu.
- Added independent System/Light/Dark appearance, HUD/Sidebar/Popover backgrounds, running and active indicator switches, and Name/Recently used/Launch order sorting with reverse order. Existing palette settings and pinned order are preserved.
- Improved numeric fields with consistent styling and compact stepper buttons, and corrected switch thumb sizing and travel in both themes.

- Added App Palette: a native translucent, edge-anchored app switcher with Persistent, Auto-hide, and On-demand modes. Its Settings Page controls display, placement, icon size, spacing, margin, and an optional global hotkey.
- App Palette combines running apps with ordered pinned launchers and exclusions. Click and modifier-click switch apps; native context menus provide activation, hiding, protected polite quitting, Finder reveal, pinning, and exclusion. Missing pins remain saved with actionable errors.
- Added the Menu Panel’s Show/Hide App Palette command. Quick Panel remains dedicated to script shortcuts. App Palette starts disabled and preserves all existing settings.

- Escape closes the Window through the normal close path, preserving editor state. Hotkey recording and attached sheets retain their Escape handling.
- Fixed delayed Popover state refresh after dragging a control.

- Added Liquid and Classic themes in Extras, defaulting to Liquid and saving the choice across all web surfaces. Moved the Quick Panel button to the right edge of the Section Switcher.

- Refined sliders with larger capsule thumbs and expanding pressed highlights. Toggles now support dragging as well as tapping, with a soft thumb stretch and preserved keyboard control.

- Restyled the Window, Popover, and Quick Panel with liquid-test-inspired rounded panels, inset tracks, polished pill controls, and light/dark palettes. Kept the display sliders compact and added visible filled tracks.

- Grouped brightness, volume, Extra Dim, and warmth in compact icon-only Popover rows with wider sliders and 10% steps. Extra Dim now gets darker toward the left. Hardware controls show availability for the main display and current audio output.

- Added private usage stats and anonymous event ingestion to the feedback service, configured for `https://arfan-arfanmenu1.val.run/`.


- Added the ArfanMenu3 public feedback service in `vt-arfanmenu1/`, adapted from ArfanView1 with isolated storage and local regression tests.


### Identity and distribution

- Renamed the app to ArfanMenu3 and its project folder to `arfanmenu3/`, using bundle identifier `io.github.imarfanc.arfanmenu3`.
- Migrate existing Menu3 preferences and shortcut data while preserving newer destination data.
- Added `./build.py --zip`: tested Alpha ARM64 ZIP packaging, extracted-signature verification, and SHA-256 checksums, matching ArfanView1.


### Build

- Reset compiler caches and SDK compatibility files automatically when the checkout moves or the toolchain changes, fixing builds after repository extraction.
- Replaced `build.sh` with executable `build.py`, using the same uv/Rich workflow as Simple Mac App. Supports `--test` / `--selftest` and `--install`, retains icon generation and SDK compatibility, and treats compiler warnings as failures. Installation stages and verifies the bundle before replacement, then opens the installed app.

### Added

- **Extra Dim** adds a click-through black overlay on every screen for brightness below hardware minimums. Home and Popover controls for Extra Dim and Warm Screen now have saved strength sliders below their toggles, in steps of 10. Dimming runs from 0–90%; warmth runs from 0–100%, with 100% preserving the previous warmth. Both can run together.

- **Warm Screen** is a simple manual alternative to scheduled color utilities: one fixed warmth level, toggled from Home or the Popover. Captures each display's original gamma table, reapplies on display changes and wake, and restores on disable or normal quit. Unsupported displays report a diagnostic; other color utilities may override it.

### Fixed

- SuperKey no longer emits a modifier-up event for a modifier still held physically.
- MiddleClick recognizes a fresh three-finger press after a partial lift, resets qualification after tap recovery, and leaves generated clicks alone. Empty touch callbacks now clear contacts, and queued frames no longer reach removed observers.
- DockClick uses the application remembered at click time and cancels delayed cycling if another application becomes frontmost.

- **The Dock icon leaves when the window closes again.** Closing the window hides it rather than closing it, so the close notification Dock presence listened for never arrived and the icon stayed. The window now reports every show and hide.
- **Middle-clicking a Dock icon opens a new window instead of the Dock menu.** The Dock treats a middle click like a right click, so observing it was insufficient. DockClick now consumes the down, drag, and release of a middle click on an application icon, including MiddleClick's converted trackpad clicks, before opening the new window.

- **SuperKey no longer leaks its activation key or handled shortcuts to the front app.** Event taps preserve swallowed events, including shortcut repeats and releases. Modifier events are inserted before the chord, synthetic shortcuts keep their own modifiers, and release uses the current physical keys. Mouse releases, drags, and scrolling carry the same Hyper flags as the rest of the chord.
- **Solo Caps Lock updates the actual lock and keyboard LED.** Turning SuperKey off preserves Caps Lock mappings changed by another utility, and a failed mapping installation does not report readiness.
- **Middle-click opens a new window in the clicked Dock app.** DockClick observes converted trackpad middle clicks at the end of the event stream, identifies application icons by URL, and sends ⌘N directly to that process after activation. Closed apps launch normally. Pending commands are cancelled when the feature stops, is disabled, or another Dock app is clicked; documents and minimized windows cannot be mistaken for apps.

- **A route dispatched with a window's first open is no longer lost.** Events raised between the page starting to load and finishing were dropped on the floor; they are queued now, so opening the window straight at Custom Shortcuts or a Preset Page lands there instead of on Home.

### Changed

- **Right-click is quiet, except where it does something.** WebKit's browser menu (Reload, Inspect Element…) no longer appears anywhere. A shortcut in the library sidebar, and a pinned shortcut in the Popover, get a native macOS menu instead: Run or Stop, Pin or Unpin, Duplicate, Delete.
- **The Dock icon is a three-way choice.** "Hide the Dock icon" was one switch over a setting with three values. The Home page now shows three cards — Always, While a window is open, Never — each with a line saying what it means; the Popover tile carries a compact segmented control, and the Menu Panel a Dock Icon submenu with check marks.
- **SuperKey uses one three-state chord model.** Readiness follows verified setup and the first physical trigger press, without a timer polling key mappings. Repeated stops do not emit unrelated modifier releases.

- **One window instead of three.** Settings, Preset Shortcuts, and Custom Shortcuts are now three sections of a single window rather than three windows. Each section keeps its own Sidebar; the Tools Strip along the bottom carries icon-only buttons for the three sections and the Quick Panel, and the button for the section you are in is disabled rather than left out, so the one you want never moves. The old `window.open` names still work — they open the window at that section.
- **Every Sidebar is grouped.** Settings is App and Features; Preset Shortcuts is Apps and Windows; the Shortcut Library is grouped by category, so a row's second line is free for its hotkey or language.
- **The Popover is grouped too**, in every tab: Input and App under Toggles, category runs under Shortcuts, and Permission, Diagnostics and This app under Status. Its Quick Panel and Preset Shortcuts tiles are gone from the list — a row of icon-only buttons for the three sections and the Quick Panel now sits above Restart and Quit.
- **Custom Shortcuts saves itself.** There is no Save or Revert button: an edit is written about ⅔ of a second after you stop, and switching shortcut, running one, adding, duplicating, or leaving the window flushes whatever is pending first. The editor bar says which of Editing…, Saving…, Saved, or a refusal applies. A snapshot arriving mid-edit no longer rebuilds the field the caret is in.
- **The Shortcut Library sidebar is reworked.** Sticky category headings with a count, a full-width search field over a row carrying the category filter and New and Delete, a row's second line saying what running it takes (its hotkey, else its language) now that the category is the heading, a dimmed icon while a shortcut runs, ↑/↓ through the filtered list from the search field, ⌘F to reach it, Escape to clear it, and an empty state that says whether the library or the filter is empty — with a Clear Filters button when it is the filter.
- **The Appearance Tab's icons are grouped** — Scripting, Files, Apps & windows, Web & network, System, Day to day — and there are 77 of them rather than 20. The chosen icon is drawn in the shortcut's own colour.
- **The Popover's icon row is ruled off** from the tiles above it, and its buttons are the same height as Restart and Quit below.
- **The Menu Bar Icon is Menu1's**, `cursorarrow.motionlines`, in the menu bar and on the Popover's crest.

## 0.2.0 — 2026-09-02

### Added


- **Preset Shortcuts window.** A third web view window, beside the renamed Custom Shortcuts window, with a sidebar over three ready-made pages: **Launch apps** (Launch Groups of apps as a wall of icons, opened one at a time or all at once, with renaming, adding and removing kept behind an **Edit** button so a group cannot be lost to a stray click), **Quit apps** (everything running as a list or a grid of icons, with a two-press quit and protected apps locked), and **Window sizes** (every window's origin and dimensions beside its app's icon, click a row to copy the frame). Nothing here is a script the user wrote — each page is one job the app already knows how to do.
- **Popover.** Left-clicking the Menu Bar Icon now drops a panel from the icon with three tabs — feature switches, pinned shortcuts, and status — plus Settings and Quit in the footer. It sizes itself to whichever tab is showing. The Main Window is still one click away, from the Popover, the Menu Panel, or ⌘,.
- **Hide the Dock icon.** A setting on the Home page, in the Popover, and in the Menu Panel that keeps ArfanMenu3 out of the Dock and ⌘Tab even while a window is open.
- **Restart ArfanMenu3** in the Menu Panel and the Popover's Status tab.

### Changed

- **Scripts are syntax-highlighted.** Zsh, AppleScript, and Python get comments, strings, keywords, numbers, and variables in Xcode's colours, live as you type, from a small scanner in the page — no library and no network. The language moved out of the Shortcut tab and onto the Script tab, beside the script it interprets.
- **The Quick Panel's hotkey moved to the Settings window**, onto the Home page. It is the app's hotkey rather than any one shortcut's. The band it used to occupy in the Custom Shortcuts window is gone with it — the Editor Tabs moved up onto the titlebar line, level with the title, so nothing is left holding empty space.
- **The Popover's footer is Restart and Quit.** Restart is what a menu bar utility is reached for most. Settings is unchanged in the Menu Panel — first item, ⌘, — and both other windows offer it from their sidebar.
- **The window title lines up with the traffic lights** instead of sitting on the middle of the 46pt drag strip.
- **The Main window is now the Settings window**, in its title, its page files, and the vocabulary.
- **One sidebar for all three windows.** The Settings and Preset Shortcuts windows now use the Custom Shortcuts window's column — the same width, the same real vibrancy, two-line rows, and a tools strip along the bottom. That strip is the same four buttons everywhere — Settings, Preset Shortcuts, Custom Shortcuts, Quick Panel — with the window you are in disabled rather than left out, so the button you want never moves. The Custom Shortcuts library's own actions moved to the wide editor bar, and its category filter up beside the search field.
- **The Shortcut Editor has tabs.** Shortcut, Appearance, Hotkey, Script and Last run replace the single long scroll; Save, Revert, Run and Stop moved into the bar along the bottom, so they stay put whichever tab is showing. The Last run tab carries a dot for how the last run went.
- **The Shortcuts window is now the Custom Shortcuts window**, in its title, in the Menu Panel, and in the docs — it holds the scripts you wrote, as against the Preset Shortcuts window's built-in ones.
- **The Corners page is a picture of a screen.** Four identical setting rows are gone; in their place is a Corner Map with a target in each corner, showing what each one runs, lighting up green while the pointer is actually sitting there, and opening the action picker for whichever corner you click.
- **The Quick Panel is a web view.** Same summoned search grid, now sharing the styling and the Web Bridge with every other surface, on an AppKit HUD panel with real vibrancy. Arrow keys, Return, and click-away dismissal all behave as before.
- **Native styling throughout.** The invented palette is gone; the pages now use macOS system colors, 13px SF, sentence-case group headers, Aqua push buttons, and the system switch. Translucency is a real `NSVisualEffectView` behind each surface rather than a CSS blur, so the sidebar, the Popover, and the Quick Panel pick up genuine macOS materials.

### Internal

- **One event tap helper.** MiddleClick, SuperKey, and the script hotkeys share `EventTap` for creating, enabling, recovering, and tearing down a `CGEvent` tap, so an Engine is left with only its own logic.
- **The Dock icon is a mode, not a switch.** `dockIconMode` (while a window is open, never, always) replaces the stored `dockIconHidden`; an existing choice migrates once. The pages still show the same switch.
- **Settings by table.** Boolean settings are listed once in `AppSettings.BoolKey`; the Web Bridge validates and applies them from that list. The App Model watches each settings store rather than each field.
- **Windows by kind.** The three Web Windows are described by `WebWindowKind`; `window.open` validates against it.

### Fixed

- **SuperKey no longer beeps in AppKit apps.** The SuperKey notification was built and animated inside the event tap callback; a slow callback gets the tap disabled by macOS, and the raw keys then reach the front app, which beeps at a chord it does not know. The notification is now shown after the callback returns. Script hotkeys also swallow their autorepeats and key-up, so none of the chord leaks either. A tap macOS disables is logged to stderr when it is re-enabled.
- Escape now closes the Quick Panel, handled in the panel's `sendEvent(_:)` — a `WKWebView` consumes the key and forwards it nowhere.

## 0.1.0

First release. ArfanMenu3 carries over every Menu1 feature and replaces the SwiftUI settings interface with local HTML pages in a web view.

### Added


- **Menu Bar Icon with two clicks.** Right-click (or Control-click) opens the Menu Panel; left-click shows the Main Window, and hides it again when it is already frontmost.
- **Menu Panel.** Settings…, MiddleClick / SuperKey / DockClick toggles with check marks, pinned shortcuts, a Shortcuts submenu grouped by category, Open Shortcuts Window…, Open Quick Panel…, Launch at Login, and Quit.
- **Main Window.** A titlebar-less web view window with the traffic lights kept in place, a draggable top strip, and an HTML sidebar over seven pages: Home, Mouse, Keyboard, Trackpad, Corners, Dock, About.
- **Shortcuts Window.** A second web view window with the script library, editor, icon and color pickers, global hotkey, run console, import and export, and the Quick Panel hotkey bar.
- **Web Bridge.** A validated request/reply channel plus a single State Snapshot that every page renders from; hotkey recording and SF Symbol rendering are done natively.
- **Features carried over unchanged from Menu1:** MiddleClick, SuperKey (Caps Lock or Fn), DockClick window cycling and middle-click new window, eight trackpad gestures, four hot corners, and the Shortcuts feature with its AppleScript, Zsh, and Python (uv) runners and the Quick Panel.

### Notes

- Fresh settings and a fresh shortcut library at `~/Library/Application Support/ArfanMenu3/Shortcuts/library.json`. Nothing is migrated from Menu1, and both apps can run at once.
- The web view loads bundled files only; `http` and `https` links open in the default browser.
