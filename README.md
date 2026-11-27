<p align="center"><img src="assets/icon.png" width="128" alt="SquawkBox icon"></p>

<h1 align="center">SquawkBox</h1>
<p align="center"><b>Flight tracker + live ATC radio, built for iPhone Duo.</b></p>

<p align="center">
  <a href="https://intradeus.github.io/http-protocol-redirector?r=altstore%3A%2F%2Fsource%3Furl%3Dhttps%3A%2F%2Fraw.githubusercontent.com%2Fwesternpluto%2FSquawkBox%2Fmain%2Faltstore-source.json"><img src="https://img.shields.io/badge/Add%20to-AltStore-1BB0A8?style=for-the-badge&logo=data:image/svg%2bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI+PHBhdGggZmlsbD0id2hpdGUiIGQ9Ik0xMiAyIDIgMjJoMjBMMTIgMnoiLz48L3N2Zz4=" alt="Add to AltStore"></a>
  <a href="https://intradeus.github.io/http-protocol-redirector?r=sidestore%3A%2F%2Fsource%3Furl%3Dhttps%3A%2F%2Fraw.githubusercontent.com%2Fwesternpluto%2FSquawkBox%2Fmain%2Faltstore-source.json"><img src="https://img.shields.io/badge/Add%20to-SideStore-6E4BF2?style=for-the-badge" alt="Add to SideStore"></a>
  <a href="../../actions/workflows/build.yml"><img src="https://github.com/westernpluto/SquawkBox/actions/workflows/build.yml/badge.svg" alt="Build status"></a>
</p>

<p align="center">Source URL (paste into AltStore → Sources → +):<br>
<code>https://raw.githubusercontent.com/westernpluto/SquawkBox/main/altstore-source.json</code></p>

---

## What it does

- **Track any flight**, including regional flights flown under a mainline number, by flight number (`UA1`, `BAW117`), registration (`N12345`) or ICAO hex (`~a1b2c3`), or pick one flying overhead.
- **Live map** with the aircraft, its flown track and the planned great-circle route; altitude, speed, heading, vertical rate, squawk, and an emergency banner for 7500/7600/7700.
- **Hear the controllers working the flight.** SquawkBox works out the phase of flight (taxi, departure, en route, arrival, final, landed) and suggests the facilities most likely talking to it: Delivery, Ground, Tower, Departure, Center, Approach.
- **Auto-tune** follows the flight on the radio, switching feeds as the phase changes.
- **Multi-feed mixer:** play several feeds at once (e.g. Tower + Approach) with per-feed volume and mute, in the background, with Lock Screen controls.
- **Feed discovery:** finds LiveATC feeds for any airport, and you can add any Icecast/Shoutcast stream (your own SDR feed included) and tie it to an airport.

## Built for iPhone Duo

This follows Apple's [Preparing your app for iPhone Duo](https://developer.apple.com/documentation/technologyoverviews/preparing-your-app-for-iphone-duo):

| Guideline | How SquawkBox handles it |
|---|---|
| Resize on the inner and outer displays | One resizable `WindowGroup` with multiple scenes and every orientation. Layout uses container size and size classes, never the device idiom or screen size. |
| Build with the latest Xcode | CI builds on the `xcode-27` runner with the newest Xcode 27, so the app extends under the status bar and camera. |
| Arrangement views | **Flights:** `ArrangementView` with the `.split` style (map + flight panel), so each half stays on its own side of the fold. **Live View:** the `.overlay` style, with controls over the map on a flat display and map and controls on separate sides when folded. |
| Vertical bars | All bars come from `NavigationStack`/`TabView` `.toolbar`. Each item has a title and an icon. `topBarPinnedTrailing` for the main action, `cancellationAction` for Close, `visibilityPriority` and `axisBehavior` to choose what stays visible, and `ToolbarOverflowMenu` for rarely used actions. |
| Sheets | `presentationPlacement(.leading/.trailing)` so the map stays visible behind sheets on the inner display. |
| Full-screen UI | Live View uses `toolbarVerticalBehavior(.disabled)`, as Apple recommends for video-player-style screens. |
| Reserved regions | The floating map controls read `reservedRegions(kind: .occlusion, options: .includeInactive)` and `.division` to stay clear of the cameras and the fold, and use `toolbarVerticalEdge` to sit on the side away from the vertical bar. The Radio mixer and directory split at the fold using the `.division` region. Grids use even column counts. |
| Hero images | Aircraft photos use `backgroundExtensionEffect()` to extend under a vertical bar. |
| Testing | CI builds for the simulator, boots the **iPhone Duo** simulator, launches the app and saves a screenshot with each build. |

Requires iOS 27.1 or later, the first release with the iPhone Duo APIs. It also runs on every other iPhone and iPad on iOS 27.1.

## Install

1. Tap **Add to AltStore** (or SideStore) above, or add the source URL manually.
2. Install **SquawkBox** from the source. AltStore re-signs the unsigned IPA with your Apple ID.

Each push to `main` builds a new IPA, publishes a GitHub Release, and updates [`altstore-source.json`](altstore-source.json).

## Build it yourself

```sh
brew install xcodegen
xcodegen generate
open SquawkBox.xcodeproj   # Xcode 27.1 or later
```

## Data sources and credits

- **Airline-accurate schedules (recommended):** add a free personal [FlightAware AeroAPI](https://www.flightaware.com/aeroapi/portal/) key in Settings → Airline Schedules. SquawkBox then gets each flight's real route, times, status, and the exact aircraft (tail number and ATC callsign). This matters for regional flights: UA3575, for example, is flown by Republic as RPA3575. Typical personal use fits FlightAware's free monthly allowance.
- Without a key: live positions from [adsb.lol](https://adsb.lol) (ODbL), routes and aircraft from the crowd-sourced [adsbdb.com](https://www.adsbdb.com). That route data can be out of date; you can correct a route in the app.
- Airport database: [OurAirports](https://ourairports.com) (public domain).
- ATC audio: [LiveATC.net](https://www.liveatc.net) and its volunteer feeders. Feed availability changes; streams are for personal, non-commercial listening.
- Not for navigation or operational use.
