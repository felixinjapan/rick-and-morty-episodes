# Rick and Morty Episodes (iOS)

A SwiftUI app for browsing *Rick and Morty* episodes, viewing their characters, and exporting character details as a text file.

## UI map

[![Four iPhone screens show how to open Pilot, select Rick Sanchez, and export his details through the iOS share sheet.](docs/ui-map.png)](docs/ui-map.png)

## Run and test

Requires Xcode 26 or later and iOS 17 or later. Open `RickAndMortyEpisodes.xcodeproj` and run the `RickAndMortyEpisodes` scheme. Run tests in Debug so the app can use the bundled stub data.

```sh
xcodebuild test -project RickAndMortyEpisodes.xcodeproj -scheme RickAndMortyEpisodes \
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17'
```

### Lint

Every build runs [SwiftLint](https://github.com/realm/SwiftLint) with the rules in `.swiftlint.yml`, adapted from Firefox for iOS. It's optional: without it (`brew install swiftlint`), the build skips that step. To fix what can be fixed automatically, run:

```sh
swiftlint --fix
```

### Check pagination with stub data

In Xcode, select **Pagination Demo** and press Run. It uses generated episodes and characters, and resets its separate demo cache on every run. Each episode page takes one second and each batch of characters three. To change the character delay, edit `-networkDelay 3` in the scheme's launch arguments.

- **Episodes** load 12 at a time. Scroll near the bottom to load more. Page four fails once so you can tap **Retry** and continue.
- **Characters** load in batches. Open **Episode 1**, which has 10,000 characters, and scroll down. They load 40 at a time, one batch ahead of the rows on screen.

## Features

- Episode list with name, air date (`dd/mm/yyyy`) and code, grouped by season and loaded page by page, with an end-of-list message once every episode is on screen.
- Tap an episode to see its characters by ID, with names and portraits as they load. Tap a character for the image, name, status, species, origin and episode count.
- Export a character's details as a text file. The export button opens the iOS share sheet, and the file is written only when you pick a destination there (Save to Files, AirDrop, Mail, another app).
- Episodes, character details and portraits are saved on disk, so the list opens offline. Pull to refresh and a "last updated" timestamp on the episode list.
- Unit tests and UI tests that run on recorded API responses, without the network.

## Refresh

Pull to refresh, the stale check on launch and the background task all refresh the same way. The app saves each page's `ETag` with the episode list and sends it back in `If-None-Match`:

- **304 Not Modified:** the page's saved episodes stay.
- **Changed page, same total:** only that page is replaced.
- **Different total:** the list restarts from page 1, because episodes moved between pages.
- **Any request fails:** nothing is saved, so the list and its "last updated" time stay.

"Last updated" is when the server last confirmed every loaded page. Episode requests skip the iOS HTTP cache, which the API allows to answer for 90 days without asking the server.

## Background refresh

The app asks iOS for a `BGAppRefreshTask` when it goes to the background. The task refreshes the saved episode list. On launch and when the app returns, it shows the cached list immediately and refreshes it without blocking the screen if the data is more than 12 hours old. iOS decides whether and when a scheduled task runs.

## Architecture

MVVM with plain folders: `Presentation` (views, view models and portrait loading), `Domain` (entities, protocols and cache rules), `Data` (API client, repositories, a SwiftData store and the portrait files) and `App` (composition root). Views hold only view models; repositories are reached through protocols. There is no use-case layer, because each screen calls one repository method. See the [architecture and decision log](docs/architecture.md) for the dependency map, concurrency model and trade-offs.

## Known limitations

- Offline, the list shows the pages already loaded, and character details and portraits must have been opened before.
- A refresh sends one request per loaded page, at most three for the current 51 episodes. Unchanged pages get a 304 reply and keep their saved episodes. If the episode total changes, the list restarts from page 1.
- Scheduled background refresh is unit-tested but not verified on a physical device.
- English only, with a fixed `dd/MM/yyyy` air date format.
