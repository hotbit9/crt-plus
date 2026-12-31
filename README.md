# CRT Plus

> **Old glow. New agents.**

A terminal emulator for engineers and developers who work with AI agents. One agent can open tabs, give Claude Code, Codex or Antigravity a task in each, and get their reports, while you watch and step in whenever you like. The retro glow is the fun part.

Free for macOS · [Download](https://crtplus.fromhelloworld.com/#download) · [Website](https://crtplus.fromhelloworld.com) · [Help](https://crtplus.fromhelloworld.com/help/) · [What’s new](https://crtplus.fromhelloworld.com/whats-new/)

<img src="screenshots/CRT-Plus-Agents.webp" alt="Four AI agents and a web page in the panes of one CRT Plus tab, each pane in its own profile" width="100%">

## Dashboard

All your agents on one live map. See who is working, who is done and who needs you, without opening a single tab.

<img src="screenshots/CRT-Plus-Dashboard.png" alt="The Dashboard: the panes of two tabs as cards joined by lines, one of them waiting for an answer" width="100%">

### Live, not a list

Every AI, shell, web page, file and simulator in the window is a card, grouped by tab and placed like its pane. Lines show who opened what, and a dot runs along a line when something passes between the two. Pick a card, and its lines stand out.

### Know who needs you

A card turns amber when its AI asks a question or needs your approval. The count stays on the Dashboard button, also while the Dashboard is closed.

### Work from the map

Point at a card and click its button: an agent's Chat View, a terminal, a web page, a file or a simulator opens in a small window over the map, live. Keep an agent, its page and its phone open side by side, or just send a quick prompt. Open and close panes and tabs from here too, rename a pane, and click a line to take a pane back from an AI.

### Every detail, one click away

Last prompt and answer, what it is doing now, tokens, git branch and recent activity. Click the folder, the branch or its pull request to open it. While Claude Code searches the web, reads a file, pushes to GitHub or another git server, or leaves a command running, a small card shows it. A bar at the top says how much of your Codex plan is used, and of Claude Code's once you turn that on.

Press ⌃⌘D, or click the Dashboard button in the title bar.

## Why CRT Plus?

> I built the terminal I wanted to use every day. It became the place where all my work happens.

CRT Plus started because I was running half a dozen AI coding agents at once and could not tell my windows apart. A different phosphor color per window — green for one project, amber for another — fixed that at a glance. The glow, the scanlines and the curved glass stayed, because they make the hours in a terminal feel like yours.

Since then it has grown into the one app I run my whole day in. Each project gets a tab, and in it each task gets its own AI: Claude Code on a feature, Codex on the tests, Antigravity on a bug, next to the web pages and apps I am building, the iOS and Android simulators I test them on, and the code editors I work in.

More agents used to mean more work for me, carrying messages from one to the next. Now they talk to each other. I make one of them the Orchestrator and tell it what I need. It opens a pane for each task, hands out the work, follows it and reports back to me, while I stay in control of what the agents are allowed to touch.

The Dashboard is my bird's-eye view of it all. Every project is a group of cards, updated live: who is working, who is waiting for me, and who is talking to whom. From there I can answer an agent or give it the next task, without hunting through tabs.

And work should be fun. Every tab or pane can wear its own profile: a green phosphor screen, a warm amber one, or colors and effects of my own. My favorite is Mother Ship 6000, where an agent's replies in Chat View print out slowly, with the sounds of a ship's computer from an old sci-fi movie. It makes a long day of work a lot more enjoyable.

And when I leave my desk, the work comes with me. CRT Plus for iOS picks up the same sessions on my iPhone or iPad, so I can check on an agent, answer it or give it the next task from anywhere.

CRT Plus is still a one-person project, and every feature in it exists because I needed it in my own work.

| | | |
|:-:|:-:|:-:|
| <img src="screenshots/CRT-Plus-2-Tabs.webp" alt="Tabs & Profiles" width="100%"><br>Tabs & Profiles | <img src="screenshots/CRT-Plus-3-Amber.webp" alt="Amber CRT" width="100%"><br>Amber CRT | <img src="screenshots/CRT-Plus-Settings-Profiles.webp" alt="Profile Manager" width="100%"><br>Profile Manager |

## Features

Everything you need from a modern terminal, with the look you've always wanted.

### Split Panes

Split your terminal horizontally or vertically with recursive nesting. Navigate with ⌘] and ⌘[, close with ⌘⇧W. Each pane runs its own independent session.

### Per-Tab Profiles

Every tab and pane remembers its own profile. Set Default, Update, and Reset buttons give you full control. A star indicator shows your default profile at a glance.

### Session Persistence

Your terminal sessions survive app restarts via a background daemon (`crt-sessiond`). Quit and relaunch — everything is right where you left it.

### Clickable Paths & URLs

⌘+click on file paths, URLs, and error locations. Handles spaces, wrapped lines, and quoted paths. Auto-detects Cursor, VS Code, Sublime — or respects `$VISUAL`/`$EDITOR`. With “Open files in an editor pane” on in Settings > Editor, a plain click opens a file beside the terminal. Right-click a path for Show in Finder, or anywhere else with nothing selected for Open Browser.

### Authentic CRT Simulation

Real phosphor glow, scanlines, and screen curvature. The 75Ω/Hi-Z impedance switch simulates CRT input termination — normal or boosted brightness, just like real hardware.

### 256 Color VGA

A dedicated 256-color VGA profile for when you need full-color output. Perfect for modern CLI tools, syntax highlighting, and everything that expects a real color terminal.

### Dock Badge Notifications

A bell in a pane you're not looking at badges the Dock icon; its tab shows a bell, the window title a ●. So does an AI CLI waiting for you. Badges clear when the pane is in front and focused, or with the title bar's bell.

### Dynamic Titles

Window and tab titles auto-update to show the current directory with tilde substitution and running process tracking. Rename any tab with ⌘R.

### Drag & Drop

Drop files or folders onto the terminal to insert their path. Drag a folder to the dock icon to open a new window at that location. Right-click any folder in Finder for "New CRT Plus at Folder."

### Tab Sidebar

Every tab and pane gets a card: drag to reorder, see each one's git branch and repository at a glance, and color the cards to group your work. The title bar has its own buttons.

### Browser Panes

Split a pane into a web page. History, address completion, bookmarks with folders, ad and tracker blocking, and login fill from macOS Passwords. Sign-in pop-ups open inside the pane, and links in the terminal open there too. A new pane opens your Home Page (Settings > Web) or a start page with a clock, the date and a search field.

### Simulator & Android Panes

Put an Xcode simulator's screen in a pane. Touch it, press its buttons, rotate it, fold it, and pick its microphone, all without leaving the terminal.

Android panes show an Android virtual device the same way, beside your terminal or next to an iPhone.

### Editor Panes

Open a file beside your terminal, or in a tab of its own, and edit it there. Code gets syntax colors, line numbers and Find; PDFs, images and web pages show as they look, and Quick Look shows most other files. A file explorer slides in at the side, and each group of languages can have its own theme. Turn on “Open files in an editor pane” in Settings > Editor, and a click on a path in a terminal opens the file at its line. Changes you have not saved are never dropped without asking.

### AI Tools

Orchestrate your AI agents from a retro terminal: they open tabs, hand each other tasks and report back, all where you can see them and step in. A bundled MCP server lets them work with your tabs and panes, use browser and simulator panes, edit files in editor panes and keep tab notes. Hand a tab or a pane to an AI and take it back with a click; the keyboard stays with you while AIs act.

### Pane Expand

Click the arrows in a pane’s header, or use the keys, to expand it across the width (⌥⇧⌘↩), top to bottom (⌃⇧⌘↩) or over the whole tab (⇧⌘↩). A lock keeps the focused pane of every tab expanded. Simulator panes expand too, and several panes can stay expanded at once.

### Translate

Select text and translate it with the macOS system translator.

### Pane Layout

Move to… swaps a pane with another of its tab. ⌥-drag inside a pane moves its nearest edge, up and down or sideways, snapping to the panes beside it; right-click the room it leaves for a new terminal, web page, simulator or file. A dragged divider moves only the two panes beside it; with ⌘ held it resizes the whole row or column in proportion. Drag a pane's frame corner to give it a frame of its own. A narrow pane keeps 80 columns (Settings > Terminal) and pans sideways with a two-finger swipe or Shift and the wheel.

### Notes

Give every tab, terminal pane and window a note: what it is for, where it stands, links to tickets and pull requests. The tab bar and the sidebar's cards carry a note button for each tab and terminal pane, and paired devices show the notes too. AI tools read and write them when you ask.

### Auto-Answers

CRT Plus can answer an AI CLI's recurring questions for you, each AI program with its own list. Auto-approve picks “proceed once” on permission prompts, never “don't ask again”, in every tab or just one. An AI tool can answer the questions on your list in other tabs, and a switch answers Claude Code's folder-trust question with “Yes, I trust this folder”. All of it is off until you turn it on.

### Room in a Crowded Tab

When a tab is full of panes, give a terminal, a web page or a simulator more room for a while, without rearranging the rest. On a pane’s ⟷ button, ⌘-click expands it over the pane on its right and ⌥-click over the one on its left; on ↕, ⌥-click goes up and ⌘-click down. From the keyboard, press ⌥⇧⌘ with an arrow key. Expand as many panes as you need: the ones underneath keep their place and size and go on working, and ⌥⌘-click puts a pane back.

### Profiles Made by AI

Describe a look and your AI builds it in front of you. It can set every look option a profile has: colors, font, text size, line spacing, cursor, frame, curvature, scanlines, bloom, burn-in, flicker and the rest. It saves the result as a profile of yours, and changes one thing when you ask for one thing. Built-in profiles are never touched, and it is off until you allow it in Settings > AI.

### Chat View

See Claude Code, Codex, Copilot CLI or Antigravity CLI as a conversation. One click turns a pane’s terminal into chat cards in your profile’s colors, with real tables, diagrams and highlighted code you can copy. Answer the AI’s questions with a click, drop in pictures, dictate a prompt or have replies read aloud. Prompts sent while it works wait in its queue. The terminal keeps running underneath, one click away.

### Orchestrator

Make one AI the lead of its tab. It is told to plan and delegate instead of doing the work itself: a pane for each task, free panes used again before new ones are opened, a layout you can read, and a check of each report before it calls a task done. Panes it opened are closed once their work is finished. You can limit how many it keeps open, and in Settings > AI edit its rules or write a set for each kind of work.

### Replies That Print

Pick the Mother Ship 6000 profile and Chat View prints replies a line at a time, with the chatter of an old ship’s computer and its own words for “Thinking…”. A click or a key shows the rest at once. Any profile can have it: set the speed, the sound, its volume and the messages in Settings > Effects, or mute it all in Settings > Chat.

### Answer Without the Terminal

When an AI stops to ask, Chat View shows the question with its options as buttons. Click one, or go to it with the arrow keys and press Return. For an answer of your own, type it in the box. An option that grants more than this once is marked, so you see it before you choose.

### Change What’s Queued

Prompts you send while Claude Code works wait in its queue, marked with a clock. Changed your mind? Press ↑ in the empty box and they come back, to change, send again or delete. In a hurry? Send Now hands them over right away.

### Move Tabs Between Windows

Drag a tab, or its sidebar card, onto the tabs of another window; a blue line shows where it will go. Drop it outside every window to give it one of its own. Everything that runs in it goes on, and Esc calls the drag off.

### Panes Trade Places

Right-click a pane’s header, choose Move to… and click another pane of the tab: the two trade places, each with the other’s size. ⌥⌘S swaps the focused pane with what is on the other side of its divider.

## Gallery

CRT Plus in action — from retro aesthetics to modern AI workflows.

| | |
|:-:|:-:|
| <img src="screenshots/CRT-Plus-Panes-Profiles.webp" alt="Four panes, four profiles" width="100%"><br>Four panes, four profiles | <img src="screenshots/CRT-Plus-Browser-Pane.webp" alt="Claude Code beside a browser pane" width="100%"><br>Claude Code beside a browser pane |
| <img src="screenshots/CRT-Plus-Simulator-Pane.webp" alt="Claude Code beside an iPhone simulator" width="100%"><br>Claude Code beside an iPhone simulator | <img src="screenshots/CRT-Plus-Gemini.webp" alt="Gemini CLI" width="100%"><br>Gemini CLI |
| <img src="screenshots/CRT-Plus-D1.webp" alt="CRT Plus profile" width="100%"><br>CRT Plus profile | <img src="screenshots/CRT-Plus-D2.webp" alt="Commodore 64 profile" width="100%"><br>Commodore 64 profile |
| <img src="screenshots/CRT-Plus-D3.webp" alt="Commodore PET profile" width="100%"><br>Commodore PET profile | <img src="screenshots/CRT-Plus-D4.webp" alt="Apple ][ profile" width="100%"><br>Apple ][ profile |
| <img src="screenshots/CRT-Plus-D5.webp" alt="MSX profile" width="100%"><br>MSX profile | <img src="screenshots/CRT-Plus-D6.webp" alt="256 Color VGA profile" width="100%"><br>256 Color VGA profile |

## Download

CRT Plus for Mac runs on macOS 14 Sonoma and later, with [separate downloads for Apple Silicon and Intel Macs](https://crtplus.fromhelloworld.com/#download).

Not sure which? Apple menu → About This Mac: a chip named “Apple M…” means Apple Silicon; a processor named “Intel” means Intel.

CRT Plus for Mac is free — no trial periods, no nag screens, no ads. The app has no telemetry and no analytics: on its own it only checks for updates, and web pages you open in a browser pane come straight from those sites. Every feature here came from my own workflow — no product team, no roadmap, just one developer and an unreasonable number of terminal windows.

If it saves you time or just makes your workflow look cooler, a coffee goes a long way toward keeping the phosphor glowing.

[Buy me a Ko-fi](https://ko-fi.com/hotbit9)

## Building

A build from source is the open-source terminal only. Session persistence
(`crt-sessiond`), the notes and device pairing that need it, and the AI tools (the `crtplus` helper and its MCP server) are
free, closed-source parts that come only with the download.

Building needs **Xcode**, not only the Command Line Tools: part of the app is
SwiftUI, whose macros come with Xcode. If `xcode-select -p` shows
`/Library/Developer/CommandLineTools`, build with
`export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` first.

```bash
brew install qt6
git clone --recursive https://github.com/hotbit9/crt-plus.git
cd crt-plus
qmake6 && make
open crt-plus.app
```

## CRT Plus for iOS

An optional companion for iPhone and iPad. CRT Plus for Mac is complete on its own; the iOS app is for when you want your Mac's sessions with you.

iPhone & iPad · iOS 26+ · One-time purchase · Coming soon to the App Store as “CRT Plus Terminal”

- **Chat View**: Read a tab's conversation with Claude Code, Codex, Copilot CLI or Antigravity CLI as chat cards, with tables, diagrams and highlighted code. Write the next prompt in a message box, dictate it, or add a picture from your photos, camera or files. When the AI asks a question, tap the answer. Copy, translate or listen to any reply, and switch back to the terminal at any time.
- **Pair with your Mac**: Pair the app with CRT Plus for Mac to bring your Mac's sessions to your iPhone or iPad.
- **Live sessions**: See the Mac's live terminal sessions and type into them.
- **Pinch to zoom**: Spread two fingers to make the terminal's text larger, or pinch to make it smaller. Only the size changes: no line wraps differently, your Mac's terminal stays as it was, and you can drag sideways to read a long line. Each profile remembers its size.
- **Type and dictate**: A key bar with Esc, Tab, arrows and sticky modifiers. Paste an image into a Mac tab, or dictate by voice instead of typing.
- **Arrange the key bar**: Hold the key bar's ‹ handle until its keys jiggle, then drag any key where you want it; the row scrolls along when you reach its end. Tap Done to finish, or Reset for the original order.
- **Share to CRT Plus**: Share a link or some text from Safari or any app, and CRT Plus keeps it, in order. Open CRT Plus, pick the Mac and the tab, add a prompt like “summarize this” and tap Send: it's pasted there and Return is pressed, so an AI like Claude Code starts on it.
- **Hold a key for more**: Hold ⌃ for Ctrl+B, Ctrl+X then Ctrl+S, or Ctrl+C; the gear for this tab's auto-approve and the AI lists; the mic for its language, the device's own mic, or a move to the row's other end. Held, the arrows and ⌫ repeat.
- **Split tabs**: Split a tab right or down, rename its panes, and tell them apart by number: 1, 2, 3, main pane first.
- **Work with AI tabs**: When an AI asks for one of your tabs, answer with Allow or Deny, and take the tab back when you want it. Resume a pane's AI session, and see how long each tab has been idle and who holds it.
- **The Mac's AI settings**: Change the Mac's AI settings and its auto-answer lists, one page per AI program. Hold the key bar's gear to turn auto-approve on or off for a tab.
- **Recent tabs, several Macs**: Hold the terminal's ✕, or tap Recent Tabs, for the tabs you opened last, grouped by Mac, window and tab, and switch to one, even on another Mac. Tap a recently closed tab to reopen it on your Mac.
- **Browser panes and links**: See the Mac's browser panes, along with its history and bookmarks. Touch and hold a link in the terminal: Open Here keeps its page on your iPhone or iPad. Pages at your Mac's localhost open there too, so you can try the site you are building on a real device.
- **iPad and iPhone Duo**: On iPad, and on the iPhone Duo's inner screen, the session list can sit beside the terminal. The app fits the Duo's cover screen too.
- **On your Mac**: A prompt typed to Claude Code from your iPhone or iPad shows the device's name in a small pill. A pane a device is connected to can be locked on the Mac, or left live on both (Settings > Remote).

## Frequently Asked Questions

### What is CRT Plus?

CRT Plus for Mac is a free retro terminal app for macOS that combines authentic CRT simulation (phosphor glow, scanlines, screen curvature) with modern features like split panes, browser, editor and simulator panes, a live Dashboard of your agents, an Orchestrator that hands out their work, Chat View for your conversations with them, per-tab profiles, session persistence, and a bundled MCP server for AI coding tools like Claude Code, Codex, Copilot CLI, Gemini CLI and Antigravity CLI. The terminal is open source; session persistence and the AI tools are free, closed-source parts included in the download. [CRT Plus for iOS](#crt-plus-for-ios) is an optional companion app for iPhone and iPad.

### Who is CRT Plus for?

Software engineers, developers and AI engineers who spend their day in a terminal, above all those who run several AI coding agents at once. It is a full terminal emulator for your shell, SSH and command-line tools, with split panes, clickable file paths with line and column, and sessions that keep running while the app is closed. The retro CRT look is the fun part: pick a glow for each project, or turn the effects off.

### Can I run several Claude Code or Codex sessions at the same time?

Yes. Each session runs in a tab or split pane of its own, and you can mix Claude Code, Codex, Copilot CLI, Gemini CLI and Antigravity CLI in one window. The Dashboard shows what each one is doing and which one is waiting for you, and an Orchestrator can split a job into tasks and give each to an agent in its own pane.

### Is CRT Plus good for AI coding and agentic workflows?

Yes. CRT Plus is designed with AI coding in mind, and lets you orchestrate your AI agents from a retro terminal. Claude Code, Codex, Copilot CLI, Gemini CLI and Antigravity CLI can open tabs and panes, hand tasks to each other and report back, and work in a browser, editor or simulator pane beside you, all where you can see them and step in. You decide in Settings how far they may go, and a different CRT profile for each tab or pane shows at a glance which agent is which.

### What is the Dashboard?

A bird's-eye view of a window: every tab and pane as a card, who opened what, what each AI tool is doing right now and which one needs you. Dots run along the lines as they talk to each other, and a card opens its terminal, Chat View, web page, file or device in a window of its own, so you can step in without leaving it.

### What does the Orchestrator do?

It hands out the work. Make a pane the Orchestrator of its tab and its AI tool splits a job into tasks, gives each one to an AI in a pane of its own, follows them and reports back to you, instead of doing the tasks itself. It follows the rules in Settings, which you can change, and you can write rule sets of your own for other kinds of work.

### What is Chat View?

The conversation with an AI tool as cards, in place of its terminal: prompts and replies with their formatting, tables, highlighted code and diagrams, what the tool is doing, and its questions to answer with a click. You can queue prompts, dictate them and drop files in. The terminal keeps running underneath, and you can switch back at any time.

### Can AI tools control my terminal without asking?

Only within limits you set. An AI tool running in a CRT Plus tab can open new tabs and panes, and read what your other tabs show. Typing into other tabs, answering questions there, closing tabs and changing profiles are each off until you turn them on in Settings > AI. CRT Plus itself may type one fixed line there to say that a message is waiting, which you can turn off. An AI you make the Orchestrator of its tab may also close panes it opened itself. Programs running outside CRT Plus can’t use these tools at all unless you allow it.

### What makes CRT Plus different from cool-retro-term?

It keeps the authentic CRT look and adds a place to work with AI agents: the Dashboard shows them all at a glance, the Orchestrator hands out the work, and Chat View turns a terminal conversation into cards. Beside them are browser, editor, and iPhone, iPad and Android simulator panes, split panes, a tab sidebar, notes, and tools that let AI agents work with your tabs. For fun there is Mother Ship 6000, a profile that prints replies slowly, with the sounds of a ship's computer. CRT Plus also adds per-tab and per-pane profiles, session persistence via a background daemon (`crt-sessiond`), clickable file paths with line:column support, Finder Services integration, drag-and-drop, dock badge notifications, and a 256-color VGA profile.

### Which versions of macOS does CRT Plus work on?

CRT Plus for Mac runs on macOS 14 Sonoma and later, including macOS 15 Sequoia and macOS 26 Tahoe. There are [separate downloads](https://crtplus.fromhelloworld.com/#download) for Apple Silicon and Intel Macs.

### Is CRT Plus free and open source?

CRT Plus for Mac is free to download and use. The terminal is open source under GPL-2.0 / GPL-3.0, with the source code on [GitHub](https://github.com/hotbit9/crt-plus). Session persistence (`crt-sessiond`), the notes and device pairing that need it, and the AI tools (the crtplus helper and its MCP server) are free, closed-source parts bundled in the DMG; a build from source has none of them. CRT Plus for iOS, the optional companion for iPhone and iPad, will be a separate one-time purchase on the App Store. See the [terms](https://crtplus.fromhelloworld.com/terms/).

### Do I need CRT Plus for iOS?

No. CRT Plus for Mac is complete on its own and never needs the iOS app. [CRT Plus for iOS](#crt-plus-for-ios) is an optional companion for people who want their Mac's sessions on iPhone or iPad.

### How can I send feedback?

Feedback is always welcome — whether it’s a bug report, a feature idea, or just a hello. For bugs and feature requests in CRT Plus for Mac, [open an issue on GitHub](https://github.com/hotbit9/crt-plus/issues). For everything else, use the [feedback link on the website](https://crtplus.fromhelloworld.com/#faq).

### What’s next?

Version 2.0 brought the Dashboard, Chat View and the Orchestrator, and CRT Plus for Mac now bundles an MCP server that lets Claude Code, Codex, Copilot CLI, Gemini CLI and Antigravity CLI work with your tabs, panes, browser, editor and simulator. What comes next is decided the way every feature so far was: by friction in my own daily workflow, and by your ideas and bug reports on [GitHub](https://github.com/hotbit9/crt-plus/issues).

## Credits
Based on [cool-retro-term](https://github.com/Swordfish90/cool-retro-term) by Filippo Scognamiglio.

## License

CRT Plus is free software, licensed under the **GNU General Public License,
version 3 or later** — see [LICENSE](LICENSE) (full text also in `gpl-3.0.txt`).

- The application (`app/`) is GPL v3 or later. It derives from cool-retro-term,
  © 2013-2021 Filippo Scognamiglio, GPL v3.
- The bundled `qmltermwidget` submodule is **GPL v2 or later** (`gpl-2.0.txt`),
  itself derived from KDE's Konsole. It is combined here under its "or any later
  version" clause, which makes the app binary as a whole GPL v3.
- The session daemon and the AI-tool helper (`crt-sessiond`, `crtplus`) are
  separate, closed-source programs and are not part of this repository. The app
  talks to `crt-sessiond` over a local socket, and so does `crtplus`. This
  repository builds and runs without them, with shells running directly in the
  app.

Copyright © 2025-2026 Alex Fabri.
