# Architecture and decision log

The app uses MVVM. SwiftUI views and their view models depend on domain types and protocols. `AppDependencies` wires the repositories, stores, and exporter through initializers. The app entry point supplies the API URL, cache intervals, and network timeouts through `AppConfiguration`.

```mermaid
flowchart TD
    subgraph App
        Deps["AppDependencies<br/>(composition root)"]
        Root[AppRoot]
        BG[BackgroundRefresh]
    end
    subgraph Presentation
        Views[SwiftUI views] --> VM["@MainActor @Observable<br/>view models"]
        VM --> Loading["PortraitLoader,<br/>load policies, CharacterChunkPlanner"]
    end
    subgraph Domain
        Proto["Entities, RepositoryError,<br/>repository protocols,<br/>cache policies"]
    end
    subgraph Data
        Repos["DefaultEpisodeRepository<br/>DefaultCharacterRepository<br/>DefaultPortraitRepository<br/>(actors)"]
        Net["Networking<br/>RickAndMortyAPI · URLSession"]
        Store["Persistence<br/>SwiftData · portrait files"]
    end

    Root --> VM
    VM -->|depends on| Proto
    Repos -.->|implements| Proto
    Repos --> Net
    Repos --> Store
    BG --> Repos
    Deps -.->|wires| Repos
```

No view holds a repository or the exporter. `CharacterScreens` creates the character list and detail view models, and the views use it to open those screens. `AppRoot` only passes the repositories and the exporter in, so a change to the character screens doesn't touch the root. The app owns one `AppRoot` and shares its repositories across windows. Each window's `EpisodeListView` keeps its own episode list view model and calls `refreshIfNeeded()` on scene activation. Background refresh is scheduled at the app level. `DefaultPortraitRepository` downloads and saves portrait bytes, and `PortraitLoader` in the presentation layer turns them into display-sized images. The view models receive the loader and the exporter as plain function types (`LoadThumbnail`, `ExportCharacter`), because each has one method and one implementation. The character list view model keeps the results per URL, so a finished portrait redraws only its own row.

Rules that decide when to ask again are small, pure types, so they are tested without a view model or a store. `Domain` holds only the rules about the data, and imports nothing but Foundation: `CharacterCachePolicy` (the character list's saved details expire after 30 days) and `EpisodeRefreshPolicy` (the list is stale after 12 hours). Rules that only tune how the screens load sit in `Presentation`, next to the screens that use them: `PortraitLoadPolicy` (which portraits to request, the 30-second retry delay after a failure, and how many outcomes to remember) and `CharacterChunkPlanner` (chunks of 40, one ahead). The repositories and view models call them and keep the side effects.

`APIError` is translated to `RepositoryError` in the data layer. `Presentation/Shared/ErrorMessages.swift` maps repository errors to user-facing messages. Cancellation stays silent.

## Decision log

| Decision | Rationale and trade-off |
|---|---|
| Revalidate loaded pages with their ETags | An unchanged page costs a 304 with no body, so a refresh keeps the saved list for a few small requests, which fits the background refresh budget. After a new episode, each loaded page is downloaded again once. Revisions are saved with the list, so they match the data on disk and survive a relaunch. |
| Assume new episodes are only added at the end, never inserted | A TV show airs in order, so a new episode is either the next one in the current season or the first of a new season. Both come last in the API's list, so the episodes already loaded never move to another page. A refresh can therefore replace only the changed pages and keep the rest, without checking for moved or repeated episodes. The API doesn't promise this. If it ever inserted or removed an episode, scrolling could show one twice or skip one until the next refresh. |
| Persist episodes and character details with SwiftData, and portraits as files | One database gives transactional saves, and saving the episode list writes only the rows that changed. `@Model` classes stay inside `SwiftDataStore`, which maps them to domain values, so views and view models don't use `@Query`. The database is only a cache: one that is readable but won't open, because it is damaged or can't be migrated, is replaced, so there is no migration plan. The store can't tell those from a passing failure, such as a full disk, which would also lose the cache. The trade-off is that SwiftData is slower than writing a small file, and one damaged database loses every saved record, not just one. Portraits are image bytes read by URL, so they stay as files. |
| `SwiftDataStore` is a plain actor with a new `ModelContext` per call, not `@ModelActor` | `@ModelActor` needs its container up front. Here the database opens on first use, off the main thread, and a failure to open reaches the caller, which carries on without a cache. |
| Load character details 40 at a time, one chunk ahead | The first screen fills quickly, and the next 40 follow before the user reaches them. A request holds at most 40 IDs, so the URL and response stay small. The longest episode has 65 characters, so no episode needs more than two requests. A jump loads the chunk around its destination, not the chunks in between. Later viewports wait 200 ms so a fling can skip rows. Portraits stay lazy: only rows near the viewport start a download. |
| Schedule background refresh and check freshness in the foreground | iOS decides whether the background task runs. Checking freshness on launch and return gives the app another chance to refresh while cached episodes stay visible. |
| The detail screen always asks the server; the character list uses saved details for 30 days | A new episode can change a character's status and episode count, but an episode lists only character IDs, so the app can't tell who changed. Only the detail screen shows those values, so it shows the saved copy at once and updates it, for one small request each time. On a slow connection, the old status can show briefly first. The list shows only names and portraits, which rarely change. Expiring every character when a new episode appears was also considered: it needs more state, downloads whole lists again, and misses changes that come without a new episode. |
| Pull to refresh on the episode list only | The detail screen updates itself each time it opens, so it needs no refresh gesture. After a failure, the detail screen keeps the saved details, or offers Retry if there are none. The episode's character list falls back to saved details and shows a Retry bar while any visible row has failed, so recovering details doesn't depend on scrolling. A failed portrait may be tried again after 30 seconds, but only when the user scrolls or taps Retry; no timer starts it. A failed character is requested again only on Retry, or when its row is opened. Character requests skip the iOS HTTP cache, which the API allows to answer for 90 days, so the app always gets the server's answer. |
| No use-case layer | View models call the repositories directly, and a use case would only forward those calls. Revisit if several screens need the same steps across repositories. |
| Export through the share sheet, writing the file only when a destination is picked | The export button is a `ShareLink`, so it behaves like the share control users expect and saves nothing by itself. `CharacterExportFile` is `Transferable` and writes the small text file to the temporary folder when the user chooses Save to Files, AirDrop or another app. |

## Episode refresh

Pull-to-refresh, foreground freshness checks, and the background task all call `refreshList()`. The snapshot records each loaded page's episode count and revision (the HTTP `ETag`), and `LiveRickAndMortyAPI` sends the revision in `If-None-Match` with `.reloadIgnoringLocalCacheData`, so the server answers, not the local HTTP cache, which the API allows to answer for 90 days.

```mermaid
flowchart TD
    A[For each loaded page] --> B{Response}
    B -- 304 --> C[Keep its saved episodes]
    B -- 200 --> D[Replace that page]
    B -- error --> F[Throw, save nothing]
    C --> A
    D --> H{"Now the last page?"}
    H -- no --> A
    H -- yes --> G
    A -- all checked --> G[Save, stamp refreshedAt]
```

The app assumes new episodes are only added at the end (see the [decision log](#decision-log)): on the last page until it is full, then on a new page. The loaded pages therefore always line up, and replacing the changed ones is enough. If any request fails, the list and its "last updated" time stay as they were. "Last updated" is when the server last confirmed every loaded page.

For example, with all 51 episodes loaded (pages of 20, 20 and 11):

| Server now has | Answers for pages 1, 2, 3 | List after the refresh |
|---|---|---|
| 51 episodes | 304, 304, 304 | Unchanged; only "last updated" moves |
| 52 episodes | 200, 200, 200 | 52 episodes, all loaded |
| 65 episodes | 200, 200, 200 | 60 episodes; page 4 loads on scroll and adds the last five |
| 36 episodes | 200, 200, not requested | 36 episodes; page 2 is now the last page, so page 3 is dropped |

Pages 1 and 2 are downloaded again even though their episodes are the same: every page includes the total, so a new episode is expected to change every page's ETag.

Other cases:

- **No saved list:** the refresh loads page 1.
- **A page is missing (404) though the server's list still includes it:** the refresh fails and keeps the saved list, so a passing server fault doesn't drop episodes.
- **A page saved without a revision**, such as those from the stub feeds, is downloaded again in full.
- **A page that finishes loading on scroll during a refresh** is kept. One still loading when the refresh is saved is dropped, and requested again if the list still needs it.

## Viewing a character

The character list tracks which rows are on screen with `.onAppear` and `.onDisappear`. After scrolling settles, it requests, in this order:

1. The chunks that hold the visible rows, 40 characters each.
2. The portraits of the visible rows and the two rows above and below them.
3. The next chunk.

`CharacterChunkPlanner` holds the chunk rules, and the view model runs the loads in order. A batch already sent always finishes, so its results can be reused, and a jump to another chunk can wait for that one request. The repository uses saved details first and requests only the missing or out of date ones.

The detail screen opens with the details the row already has, then replaces them with the server's answer, which also updates the row. If that fails, the details on screen stay; with none to show, it offers Retry. A row whose details are missing can still be opened, because the request needs only the ID.

```mermaid
flowchart TD
    A[Character row appears] --> B{"Saved details<br/>under 30 days old?"}
    B -- yes --> R1[Use saved details, no request]
    B -- no --> F[Fetch from API]
    D[Detail screen opens] --> F
    F -- success --> S[Save, return details]
    F -- "404 not found" --> E[Show error, or keep<br/>the details on screen]
    F -- Cancelled --> X[Propagate cancellation]
    F -- "other failure<br/>(offline, timeout, server)" --> G{Saved details?}
    G -- yes --> R2[Return saved details]
    G -- no --> E
```

For example, if Rick dies in a new episode, he shows as dead the next time he is opened, also from episode 1: the API has one current status per character, not one per episode.

`DefaultPortraitRepository` reuses a saved portrait regardless of age. If the file is missing, unreadable or damaged, it downloads and saves a replacement, and only downloads that decode as images are saved. Callers asking for the same portrait at once share one download. The character list keeps up to 128 portraits in memory; beyond that, it drops the least recently requested one outside the visible rows first.

## Concurrency map

The project uses Swift 6 with complete strict concurrency checking and explicit actor isolation. UI state lives on the main actor. Repository and store actors serialize access to their state.

```mermaid
flowchart TD
    subgraph Main["@MainActor"]
        Views[SwiftUI views]
        ListVM[EpisodeListViewModel]
        CharacterListVM[CharacterListViewModel]
        DetailVM[CharacterDetailViewModel]
        Root[AppRoot]
    end

    subgraph Actors["Actors (own their state, serialize access)"]
        EpRepo[DefaultEpisodeRepository]
        ChRepo[DefaultCharacterRepository]
        PortRepo[DefaultPortraitRepository]
        DataStore[SwiftDataStore]
        Portraits[PortraitStore]
    end

    subgraph Values["Sendable values, no shared state"]
        API["LiveRickAndMortyAPI<br/>(HTTPTransport, URLSession)"]
        Loader[PortraitLoader]
        Exporter[CharacterExporter]
        Types["Episode, EpisodeSnapshot,<br/>CharacterDetails, DTOs"]
    end

    BG["App .backgroundTask<br/>(BackgroundRefresh.perform)"]

    Views --> ListVM
    Views --> CharacterListVM
    Views --> DetailVM
    Root --> ListVM
    ListVM -- await --> EpRepo
    CharacterListVM -- "characters" --> ChRepo
    CharacterListVM -- "thumbnails" --> Loader
    DetailVM -- "character" --> CharacterListVM
    DetailVM -- "portrait" --> Loader
    DetailVM -- "on share" --> Exporter
    BG -- await --> EpRepo
    Loader -- "portrait bytes" --> PortRepo
    EpRepo --> API
    EpRepo --> DataStore
    ChRepo --> API
    ChRepo --> DataStore
    PortRepo --> API
    PortRepo --> Portraits
```

- The UI and the background task share the `DefaultEpisodeRepository` actor. Overlapping refresh calls share one request; cancelling any caller cancels it, and the next call starts a new one. The store runs one call at a time, so saves don't overlap.
- **Paging starts when the placeholder rows are created.** While a page is due, the list ends in redacted placeholder rows. `List` builds them as they near the screen, and the first one's `.task(id: page)` asks for that page. `loadNextPage()` ignores calls while a page is loading, and lets a request already sent finish when the rows scroll away. A generation counter drops results for a list that a refresh has replaced. If the new list still waits for the same page, the view model requests it again.
- **Refresh errors leave the footer alone.** A failed pull-to-refresh or stale check with rows on screen sets a separate message and the cached list stays usable. A cancelled request shows nothing.

## Background refresh

When the app enters the background, it requests a `BGAppRefreshTask` with an earliest start 12 hours later. The task refreshes the saved episode list. On launch and return, the app shows cached episodes immediately and refreshes data older than 12 hours while the list remains visible.

To simulate the task on a device, background the app, pause it in the debugger, and run this command in LLDB.

```
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"dev.felixinjapan.RickAndMortyEpisodes.refresh"]
```

## Stub data

Debug builds include saved responses for 51 episodes and 826 characters under `Resources/StubData`. Archives leave them out (`DEVELOPMENT_ASSET_PATHS`); a plain Release build still copies them, but nothing reads them outside `#if DEBUG`. UI tests launch with `-uiTesting`, which serves these responses through the real `LiveRickAndMortyAPI` parsing and uses a dedicated cache, so they run without live network access. The README lists all the [launch arguments](../README.md#launch-arguments).

`-delayedEpisodeFeed` fails page four once with HTTP 503, so the footer's Retry can be tested. `-characterEdgeCases` changes these episodes in that feed:

- **Episode 1:** 10,000 generated characters.
- **Episode 2:** no characters.
- **Episode 3:** a missing character, a corrupt portrait, a long mixed-script name, a duplicate and invalid IDs.
- **Episode 4:** a character batch that fails once.

## Scope and trade-offs

- Offline, the episode list includes the pages already loaded. Character details and portraits must have been loaded previously.
- A refresh makes one request per loaded page, so it grows with a longer catalogue.
- The app assumes episodes are never inserted or removed in the middle of the list (see the [decision log](#decision-log)).
- Saved character details can be up to 30 days old in the character list, which shows only the name and portrait. Opening the character updates them.
- Users retry failed requests manually.
- The app uses English and a fixed `dd/MM/yyyy` date format.
- Background refresh logic is unit-tested. Scheduled execution on a physical device remains unverified.
- An implementation that handles real health data would need stronger file protection, logging that excludes personal data, and certificate pinning.

## Feature locations

| Requirement | Where |
|---|---|
| Episode list (name, air date `dd/mm/yyyy`, code) and "end of list" text | `Presentation/EpisodeList` |
| Episode → names and portraits with tappable character IDs | `Presentation/CharacterList` |
| Character detail (image, name, status, species, origin, episode count) | `Presentation/CharacterDetail` |
| Export to a local file other apps can open | `Data/Export/CharacterExporter` |
| Background refresh | `App/BackgroundRefresh.swift` |
| *Extra:* persistence, pull-to-refresh, "last updated", unit and UI tests | `Data/Persistence/`, `RickAndMortyEpisodesTests/`, `RickAndMortyEpisodesUITests/` |
