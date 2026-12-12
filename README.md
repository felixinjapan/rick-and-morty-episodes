# Rick and Morty Episodes (iOS)

A SwiftUI app for browsing *Rick and Morty* episodes, viewing their characters, and exporting character details as a text file.

## UI map

[![Four iPhone screens show how to open Pilot, select Rick Sanchez, and export his details through the iOS share sheet.](docs/ui-map.png)](docs/ui-map.png)

## Features

- Episode list with name, air date (`dd/mm/yyyy`) and code, grouped by season and loaded page by page, with an end-of-list message once every episode is on screen.
- Tap an episode to see its characters by ID, with names and portraits as they load. Tap a character for the image, name, status, species, origin and episode count, which update from the server each time you open one.
- Export a character's details as a text file. The export button opens the iOS share sheet, and the file is written only when you pick a destination there (Save to Files, AirDrop, Mail, another app).
- Episodes, character details and portraits are saved on disk, so the list opens offline. Pull to refresh and a "last updated" timestamp on the episode list.
- Unit tests and UI tests that run on recorded API responses, without the network.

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

- **Episodes** load 12 at a time. Scroll near the bottom to load more. Page four fails once so you can tap **Retry** and continue. Pull to refresh downloads every loaded page again, so it takes a second per page.
- **Characters** load in batches. Open **Episode 1**, which has 10,000 characters, and scroll down. They load 40 at a time, one batch ahead of the rows on screen.

### Launch arguments

Set these in Xcode under **Product > Scheme > Edit Scheme > Run > Arguments**. Except for the SQL log, they work only in Debug builds. The app uses the live API unless you pass `-uiTesting`, `-paginationDemo` or `-stubEdgeCases`.

| Argument | What it does | Use with |
|---|---|---|
| `-uiTesting` | Uses recorded responses and a separate cache, without the network | |
| `-resetCache` | Clears that separate cache at launch | `-uiTesting` or `-paginationDemo` |
| `-networkUnavailable` | Makes every request fail, as if offline | `-uiTesting` |
| `-emptyCatalogue` | Returns no episodes | `-uiTesting` |
| `-delayedEpisodeFeed` | Simulates 10,000 episode pages, one second each; page four fails once | `-uiTesting` |
| `-endlessCharacters` | Gives episode 1 a list of 10,000 characters | `-uiTesting -delayedEpisodeFeed` |
| `-characterEdgeCases` | Does the same, and adds missing characters, a corrupt portrait, a long name and a batch that fails once | `-uiTesting -delayedEpisodeFeed` |
| `-paginationDemo` | Runs the **Pagination Demo** feed | |
| `-stubEdgeCases` | Mixes unusual data and errors into the recorded responses (listed in `QAEdgeCaseStubs.swift`) | |
| `-networkDelay <seconds>` | Delays every request; in the pagination demo, only character batches | live API, `-stubEdgeCases` or `-paginationDemo` |
| `-com.apple.CoreData.SQLDebug 1` | Prints the SQL that SwiftData runs to the Xcode console; `3` adds more detail. Included in the **RickAndMortyEpisodes** scheme, turned off | any |

## Architecture

The app uses MVVM with four layers: `App`, `Presentation`, `Domain` and `Data`. See [Architecture and decision log](docs/architecture.md) for the design, how refresh works, and the scope and trade-offs.
