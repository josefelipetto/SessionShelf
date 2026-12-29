# SessionShelf

> **Just because your agent is done doesn’t mean you are.** SessionShelf keeps track of what still needs your attention.

SessionShelf brings your Claude Code and Codex sessions from desktop apps and terminals into a floating shelf or a menu bar icon on your Mac. See what’s running, who’s waiting for a reply, and what’s ready for review. It reads local activity without installing hooks or changing your agent settings.

[Install](#install) · [Try it in two minutes](#try-it-in-two-minutes) · [Report a problem](https://github.com/josefelipetto/SessionShelf/issues/new) · [Português](README.pt-BR.md)

[![Right-click the running Codex session and choose Add to favorites. When the PR review arrives, a preview appears under the menu bar icon. The blue dot stays until you open the review.](docs/session-shelf.gif)](https://github.com/josefelipetto/SessionShelf/raw/refs/heads/main/docs/session-shelf.mp4)

*Fictional sessions* · [Watch favorite alerts in action (32s, MP4)](https://github.com/josefelipetto/SessionShelf/raw/refs/heads/main/docs/session-shelf.mp4) · [Screenshot](docs/expanded-en.png)

## Read now, follow up later

Codex flags a bug in PR #482. You open the review, then switch to Claude Code to answer a question. **The review stays in your queue.**

Click the **star** to keep that session at the front, even beyond the selected time range. When you’ve dealt with the bug, click **Close** to take the card off the shelf. The conversation stays open in your agent. Its next reply brings the card back with its star.

The compact shelf has three counters. An **amber question bubble** counts sessions waiting for your reply or approval. A **blue dot** counts sessions with an unread agent message. An **open teal ring** counts sessions that are running. Click a counter to see its sessions, or the stacked windows to see the queue.

<img src="docs/compact-en.png" width="211" alt="Compact shelf with separate question, unread message and running counters.">

### Keep SessionShelf in the menu bar

The **Floating Shelf** is the default. To keep your desktop clear, right-click the SessionShelf icon near the clock and choose **Presentation → Menu Bar Only**. Hover over the icon for a quick look or click it to keep the list open. Click a session to jump to its chat or terminal tab.

The stacked windows in the menu bar show the same counters across all groups. Each number counts sessions, even if several messages arrived in one conversation. Zero counts disappear.

Click the **blue dot** in the menu bar list or right-click a row or card and choose **Mark as read**. This removes the session from the active list without opening it. A new reply brings it back. To restore it sooner, turn on **Show closed sessions**, then right-click the session and choose **Reopen**.

Opening a session by clicking its title clears the blue dot and keeps the card in your queue for follow-up. Hovering keeps it unread. Questions stay pending until the agent moves on or you close the card.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/menu-counters-dark.png">
  <img src="docs/menu-counters-light.png" width="117" alt="Menu bar showing one question, one unread session and two running agents.">
</picture>

When an agent asks for a reply or approval, a brief alert appears under the icon. Click it to open that session. If the menu bar is hidden or another menu is open, the alerts wait and appear one at a time. SessionShelf skips requests you’ve already answered.

Want to see every result from a particular session? Right-click it and choose **Add to favorites**. You’ll also get a blue **Unread message** alert for new results and for any unread result already there when you star the session. Other sessions keep the blue counter without an alert. Choose **Remove from favorites** to stop these extra alerts.

You can turn alerts off in the same options menu. To bring the shelf back to its saved position, choose **Presentation → Floating Shelf**.

<img src="docs/menu-bar-en.png" width="340" alt="The menu bar list shows four fictional Claude Code and Codex sessions, each with its current status.">

## Install

The disk image includes SessionShelf for Apple silicon and Intel Macs running **macOS 14 or later**. You can install it without developer tools.

1. Download the **.dmg** from the [latest GitHub release](https://github.com/josefelipetto/SessionShelf/releases/latest) and open it in Finder.
2. Drag **SessionShelf.app** into **Applications**. If you previously used `make install`, quit SessionShelf and replace the copy in `~/Applications` instead, so your Mac has just one copy.
3. Eject the disk image and open **SessionShelf** from the folder you copied it to. Look near the top of the screen or in the menu bar. The app has no Dock icon. Start a local Claude Code or Codex session to see activity.

The app has an ad hoc signature and has not been notarized by Apple, so macOS may block it. See [Apple’s guide to opening apps safely](https://support.apple.com/102445). If the download is blocked, building from source is an alternative where your IT policy permits it.

### Build from source

You’ll need Apple’s Command Line Tools with **Swift 5.10 or later**. If needed, run `xcode-select --install` in Terminal and finish the installer. Then run the following commands to build and install SessionShelf.

```sh
git clone https://github.com/josefelipetto/SessionShelf.git
cd SessionShelf
make install
```

The installer builds the app locally and opens `~/Applications/SessionShelf.app`. The build has no third-party dependencies.

### Open at login

**Open at login** is optional. Choose **⋯ → Open at Login** in the shelf or right-click the menu bar icon. A checkmark means macOS will open SessionShelf when you sign in. If approval is required, select the item to open Login Items in System Settings. Select the checked item again to turn it off.

If macOS can’t confirm the change, click **Open Login Items** in the alert. Under **Open at Login**, use **+** to add your installed copy of **SessionShelf.app** or **−** to remove it.

## Try it in two minutes

1. Start a small task in Codex or Claude Code. Look for **Running** on the shelf. Local activity refreshes every two seconds.
2. Hover over the shelf. When the agent finishes, check the preview, then click its card. Did you land in the right conversation or terminal tab?
3. Star a session, then right-click its card to set **Priority** or choose **Edit tags…**. Click **Close** when you’re done. To bring it back yourself, choose **⋯ → Show closed sessions**, then **Reopen**.
4. Drag the six dots on the left to another spot or display. Quit and reopen SessionShelf to check that it remembers the position.

[Share feedback or report a bug](https://github.com/josefelipetto/SessionShelf/issues/new). Please include your macOS version, the agent, the desktop app or terminal you used, and what you expected to happen. Remove private messages, project paths and session IDs before sharing screenshots or logs.

## What you can do

| Goal | How |
| --- | --- |
| Find the next decision | **Reply** flags a detected question or approval. **Review** means a response is ready. **Failed** marks a turn that ended with an error. |
| Keep track of follow-ups | Starred sessions come first in every sort order and keep their live status. Click the star again to remove a favorite. |
| Organize a busy queue | Filter by Work or Personal. Right-click a card to edit tags or priority. Use **↑↓** to sort by priority, first tag, status or recent activity. |
| Arrange sessions by hand | Choose **↑↓ → Manual order**, then drag a card by its handle. Drop it on the left or right half of another card to place it before or after. The card’s right-click menu also lets you move it across a page boundary. Favorites stay first, and your order is saved on this Mac. |
| See more sessions side by side | Choose **⋯ → Sessions per Page** to show 1–12 cards in a single row. The default is four. The shelf remembers your choice and scrolls horizontally when space is tight. |
| Present your screen | Click the eye for **Private mode** to hide titles, project folders, messages and tags. Status and priority remain visible. |
| Arrange the shelf | Pin it open, drag it between displays or select **⋯ → Move to Top Center**. The menu also lets you choose a time range from eight hours to seven days. |
| Choose a language | SessionShelf follows the first supported system language. Switch instantly between English, Portuguese and Spanish under **⋯ → Language**. Messages stay in their original language. |

<details>
<summary>See twelve sessions side by side, the running filter and private mode</summary>

### Twelve sessions per page

<img src="docs/page-12-en.png" width="1200" alt="Twelve Claude Code and Codex cards on one horizontal shelf, with the selected session’s details underneath.">

### Running sessions

<img src="docs/processing-en.png" width="748" alt="The Running filter shows just the sessions that are still working.">

### Private mode

<img src="docs/private-en.png" width="748" alt="Private mode hides the conversation titles and message preview while keeping status and priority visible.">

All screenshots use fictional sessions.

</details>

### Group sessions by folder

Open **⋯ → Folder Groups…** and choose **+ Work Folder…** or **+ Personal Folder…**. You can select multiple folders, change a rule’s group or remove a rule without changing the folder itself. Click **Save** to apply the rules immediately.

Each rule covers the selected folder and its subfolders. The most specific rule wins. For example, set `~/Code` to **Work** and `~/Code/Hobbies` to **Personal**. A group you choose manually for a card takes precedence. Right-click the card and choose **Group by folder** to clear that override.

By default, sessions outside your rules are grouped by folder names such as `Personal`, `Work` and `Projects`. Turn off automatic grouping to leave those sessions **Ungrouped**.

<details>
<summary>See an example with a personal folder inside a work folder</summary>

<img src="docs/folders-en.png" width="540" alt="Folder Groups assigns Code to Work and its Hobbies subfolder to Personal.">

In private mode, the list uses numbered labels. Select **Show paths** to see the folders while editing.

</details>

## Compatibility

| Source | What happens when you click |
| --- | --- |
| Codex desktop | Validates the thread ID and sends the conversation link directly to Codex. |
| Claude Desktop, Code tab | With Accessibility access, looks for a window showing the session. If none matches, it looks for the conversation in Claude’s visible sidebar. |
| Codex CLI or Claude Code CLI | Tries to focus the matching Terminal tab or iTerm2 pane. If the match is uncertain, use **Copy resume command** in the project directory. |

To reuse an open Claude window, right-click the SessionShelf menu bar icon, choose **Allow Window Focus…** and enable **SessionShelf** in **System Settings → Privacy & Security → Accessibility**. When you click a session, SessionShelf checks window titles, identifiers and sidebar links locally. It doesn’t read messages from Claude’s interface. Codex, session tracking and alerts work without this permission.

SessionShelf sends a session link to Claude only when Claude is closed. If Claude is running, SessionShelf looks for the matching window or sidebar entry. If it can’t confirm the session, it keeps the message unread. Without Accessibility access it can bring Claude forward, but you may have to select the conversation yourself.

If window focus stops working after replacing an ad hoc build, check the Accessibility entry. On our test Mac, the switch stayed on for the previous build. Removing the old entry and adding the installed copy of SessionShelf restored access.

In iTerm2, clicking a card restores a minimized window and selects the matching tab and split pane. If macOS denies access, enable your terminal under **System Settings → Privacy & Security → Automation → SessionShelf** and click the card again. The queue works without this permission. SessionShelf never types commands or answers approvals for you.

Shared Codex servers can make tab matching ambiguous. In iTerm2, adding `thread-id` to the Codex title with `/title` can help identify the right pane. For Terminator, tmux, cmux, IDE terminals, SSH or a closed tab, use **Copy resume command** in the project directory. Check whether the session is still running before resuming it.

## Privacy and limits

SessionShelf reads local Codex and Claude Code records on your Mac. It opens SQLite databases in read-only mode, sends no telemetry and requires no extra account. Status is inferred from local events. A prompt that exists only in the agent’s UI may be missed, and a plain-text question may show up as **Review**. Remote-only tasks, custom configuration directories and general ChatGPT or Claude chats are outside the supported scope.

Local decisions, session IDs, manual group overrides, priorities, tags and hashes used to track read messages and closed revisions live in `~/Library/Application Support/SessionShelf/decisions.json`. Tags are plain text. The file contains no message bodies or project paths. SessionShelf stores folder rules, including the paths you select, alongside display and language preferences in macOS `UserDefaults` on your Mac. The Open at Login setting is managed by macOS.

## Update, troubleshoot or remove

- **Update from a disk image.** Quit SessionShelf from its menu. Download the new DMG from the [latest release](https://github.com/josefelipetto/SessionShelf/releases/latest), open it and replace the app in its current folder. Eject the image and reopen the installed app.
- **Update a source build.** Quit SessionShelf, then run `git pull --ff-only` and `make install` in your checkout.
- **Missing a session?** Check the selected group and time range. Run `make diagnose` for a local 24-hour summary without message text.
- **Run the checks** with `make test`. The tests use synthetic sessions and a simulated login service. Run `make demo` to render the screenshots in `.build/previews/`. To regenerate the videos and animated previews, install FFmpeg and run `make demo-video` on your Mac.
- **Uninstall** by turning off Open at Login, quitting SessionShelf and moving the installed app from `/Applications` or `~/Applications` to the Trash. To erase saved decisions as well, delete the SessionShelf folder under `~/Library/Application Support/`.
