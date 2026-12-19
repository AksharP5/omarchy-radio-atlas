# Radio Atlas

**Radio Atlas won the [first-ever Omarchy plugin competition](https://omarchy.org/news/2026/08/the-first-plugin-competition-winners/).**
See [DHH’s announcement on X](https://x.com/dhh/status/2093443941236388051).
It’s also featured on the [official Omarchy website](https://omarchy.org/).

Explore live radio on a rotatable globe from the Omarchy bar, and search YouTube
from the same window. Click a station signal to play it, or click a country to
browse its stations. Switch to the YouTube tab to search YouTube anonymously for
mixes and tracks. Playback runs in `mpv`—through `yt-dlp` for YouTube—with a
dedicated MPRIS bridge so `omarchy.media` provides the usual play, pause,
previous, and next controls. Radio stations and YouTube tracks can be favorited
and appear together in Favorites and Recent.

[View Radio Atlas on the Omarchy Plugin Marketplace](https://omarchyplugins.com/plugin.html?id=akshar.radio-atlas)

![Radio Atlas rotating between stations in New York and Berlin](preview.gif)

## Features

- Theme-aware YouTube tab: one anonymous `yt-dlp` search lists results longest-duration first so mixes and compilations lead; choosing a track plays it with the visible results
- YouTube results replace the globe with a large thumbnail and track details while you browse
- Favorites and Recent support both radio stations and YouTube tracks, including mixed queues; switching between pure-radio and YouTube/mixed queues restarts playback cleanly
- Kinetic drag rotation that highlights a nearby station when it settles, plus deep wheel and button zoom on a theme-aware globe
- A fast cached world view that progressively adds thousands of stations and keeps the session catalog when closed
- Country stations stay on the session globe and take priority over background signals
- Country-level map estimates when a station has no published coordinates
- Automatic country focus for the station that is actually playing
- Current station or track identity, metadata, and one-click favoriting in the player
- Cached station logos in the player and desktop media controls, plus click-to-copy track text
- Instant cached results while full-directory search and country browsing refresh from Radio Browser
- Random tuning that avoids recent stations, plus favorites and listening history
- Independent volume slider, mute, and bar-wheel volume control
- Audio output picker that routes radio to any PipeWire sink, including AirPlay speakers exposed as RAOP sinks
- Centered, floating window with normal Omarchy window-manager behavior
- Window size fits the focused display when opened, including scaled and rotated outputs
- Automatic dismissal when Omarchy starts its screensaver
- Keyboard navigation
- Persistent world and country caches with background refresh and transient retries
- Keeps your chosen station selected if its stream fails, with explicit retry or next controls

## Install

```bash
omarchy plugin add https://github.com/AksharP5/omarchy-radio-atlas.git --enable
```

Radio Atlas uses `bubblewrap`, `curl`, `iproute2`, `jq`, `mpv`, `python`,
`python-dbus`, `python-gobject`, `socat`, `coreutils`, and `util-linux`. These
packages ship with Omarchy, including `python-dbus` through `uwsm`. YouTube
search and playback also need `yt-dlp`. No browser sign-in or cookie setup is
used.
Radio Atlas provides its own MPRIS controls and disables automatic mpv script
loading for this player instance.
Search pasting uses `wl-paste` from `wl-clipboard`. Track copying uses the shell's
clipboard directly.

## Remove

Stop the independent radio player before removing the plugin:

```bash
~/.config/omarchy/plugins/akshar.radio-atlas/radio-player stop
omarchy plugin remove akshar.radio-atlas
```

Favorites, listening history, volume, and the selected audio output remain in
`~/.local/share/radio-atlas/state.json` so reinstalling restores them. Remove
`~/.local/share/radio-atlas/` manually if you also want to delete that data.

## Controls

| Input | Action |
| --- | --- |
| Drag or flick globe | Rotate; a flick coasts and highlights a nearby station |
| Wheel over globe | Zoom |
| Globe + / − buttons | Zoom |
| Click signal | Play station |
| Click country | Browse country |
| YouTube tab | Search YouTube |
| `/` | Focus search |
| Up / Down | Move through stations and tracks |
| Enter | Play selected station or track |
| Space | Play or pause |
| `R` | Tune a random station |
| `F` | Favorite selected station or track |
| `+` / `-` | Raise or lower radio volume |
| `M` | Mute or unmute |
| Speaker icon | Choose the audio output |
| Tab / Shift+Tab, then Enter or Space | Navigate and activate controls, including World / Favorites / Recent / YouTube |
| `?` | Show or hide controls |
| Escape | Dismiss the output menu, hide controls, clear search, or close |

On the bar, left click opens Radio Atlas, middle click tunes randomly, right
click stops its player or resumes the most recently played station when stopped,
and the mouse wheel adjusts radio volume. Volume changes through system media
controls are saved for the next player session too. If there is no listening history,
right click does nothing.

The window fits the focused display's logical size and reserved desktop area
each time it opens. Large displays retain the full preferred size. Close and
reopen after moving to a smaller display to fit that output. The controls help
page scrolls when needed and uses one column in narrow windows.
If window setup fails, that opening is canceled and the exit code is recorded
in the shell log. Open Radio Atlas again to retry.

Stop also cancels pending random tuning, including before playback starts.

Search accepts country names, two-letter country codes, and aliases such as
`USA` and `UK`. Recognized countries match by code while station-name and tag
searches still run. Other queries retain country-name substring matching.
The bundled country lookup also works in the instant local preview.
If any directory search request fails, cached matches remain visible with a
service-unavailable warning.
Stations with an empty resolved stream address use their original stream URL.
Search keeps native text editing and input methods. Clipboard transfers run
outside the shell and are rejected if they exceed 4 KiB or take over two seconds.
Drag-and-drop text insertion is disabled.

If a station disconnects or cannot be played, Radio Atlas keeps it selected and
shows the failure. Click the play button to retry that station, or Next/Previous
to choose another queued station. It does not automatically reconnect or switch
stations. A repeated opening clip can come from the station's stream server;
retrying may play that same clip again. Radio Browser supplies station listings,
not the audio streams.

If the player or its media-control bridge exits unexpectedly, the bar and panel
clear their playing status once session cleanup finishes. Select a station to
start playback again.

For M3U and PLS station playlists, Radio Atlas plays the first stream and keeps
Next/Previous moving between stations. Empty playlists show a playback failure
without switching stations.
Pure-radio players have a hard 1 GiB address-space limit, including remote
playlist parsing, and cannot produce core dumps. Queues containing any YouTube
track use a 4 GiB limit so yt-dlp's JavaScript runtime has room. If the player
exhausts its limit, playback stops; select a station or track to start it again.
Loading the updated plugin stops any older player that lacks these limits,
including its media-control bridge. Select a station to resume with the limits.

Panel and bar helper commands have a 60-second overall deadline. Timeout and
launch failures release pending actions, and cancellation stops their remaining
child processes. Detached cache refreshes have their own 90-second deadline;
radio playback remains independent of the window.

Fresh world and country caches load without DNS lookups.
Directory requests retry connection failures up to three times before trying
another mirror.
Country browsing picks up completed background refreshes in the open list,
preserving the selected station and ignoring updates for other countries.
The globe skips off-screen station markers when zoomed in, and player-status
updates for the same station preserve the landing highlight without repainting
the globe.
Search, world, favorites, and recent-list refreshes preserve your selected station
when it remains in the results, including its keyboard highlight. Track-title,
volume, and pause updates preserve your station-list selection.
Favoriting the playing station keeps its details even when it is outside the
visible list and playback changes before the save finishes.
Theme colors update the globe immediately. Background station expansion stops
after three consecutive attempts add no stations, including failed requests;
reopening Radio Atlas allows expansion to try again.

## YouTube

The YouTube tab keeps the same window, search field, and player, but replaces
the globe with a large thumbnail and track details. It uses one anonymous
`yt-dlp` search (`ytsearch20:`) per query:

- **Search** (type, then Enter) asks YouTube for up to 20 results with no browser
  cookies or account data, then lists them longest duration first so mixes and
  compilations appear above single tracks. Equal durations keep YouTube's order.
- **Enter on a track plays it** directly with the visible results as the queue.
  Finished tracks advance to the next track; unplayable tracks are skipped a few
  times in a row before stopping with an error rather than spinning.
- **`F` favorites the selected or playing track.** Favorites and Recent store
  radio stations and YouTube tracks side by side, and opening a mixed queue plays
  radio and YouTube rows in order.
- Escape clears the search on the first press and closes the panel on the next.

YouTube playback stays inside the sandboxed mpv session, with mpv's `yt-dlp`
integration set to `bestaudio`. A queue containing any YouTube row starts the
player with room for yt-dlp's JavaScript runtime and marks only YouTube entries
for `yt-dlp`; radio rows in a mixed queue never invoke `yt-dlp`, even when their
stream fails. Pure radio queues start with `--ytdl=no`. Switching between a
pure-radio player and a YouTube or mixed queue stops the old player session once
and starts the new one with the right address-space limit.

Search listings hide private, deleted, and unavailable titles rather than
offering tracks that cannot play. YouTube tracks use the same runtime snapshots
radio uses (`play-selection.json`, `playlist.json`, `playlist.m3u`). Nothing
about a YouTube account is stored.

## Audio outputs and AirPlay

The speaker button next to the volume slider chooses where audio plays. It lists
every PipeWire output device through `pactl`, which ships with Omarchy's
PipeWire setup. "System default" follows the desktop's current output, the
choice is saved alongside the volume in `~/.local/share/radio-atlas/state.json`,
and switching while playing takes effect immediately. Tab and Shift+Tab keep the
focused output visible as you move through a long list. After choosing an output,
Space and Enter return to playback controls.
The background device refresh keeps the same output focused when devices change
or reorder. If that focused output disappears, focus returns to the speaker button.
When a selected output disappears during playback, WirePlumber may pause the
player through MPRIS.
Radio Atlas distinguishes that automatic pause from a deliberate media-control
pause and resumes once when the same selected output returns. Playback already
paused before removal stays paused. A manual Pause, including another Pause while
already paused, cancels recovery. Unrelated outputs do not trigger it. Changing
stations or outputs, a stream failure, and Stop also cancel recovery. "System
default" does not identify the actual output, so it requires manual resume after
a device-loss pause.

External media-control Stop shows "Stopped" in Radio Atlas and clears the bar's
playing indicator. It also cancels pending tuning and saved-station playback
preparation, including when already stopped or a panel Stop is still completing.
New playback requests after Stop still work. Play or bar right-click resumes the
stopped station while keeping its queue. Next/Previous plays its neighboring
station, including after stopping paused playback.

AirPlay speakers appear in this list once PipeWire exposes them as RAOP sinks.
On Arch Linux, the RAOP modules ship in the optional `pipewire-zeroconf`
package. Install it, enable discovery, and restart the user services:

```bash
sudo pacman -S pipewire-zeroconf
mkdir -p ~/.config/pipewire/pipewire.conf.d
cp /usr/share/pipewire/pipewire.conf.avail/50-raop.conf \
  ~/.config/pipewire/pipewire.conf.d/
systemctl --user restart pipewire wireplumber
```

If you run a firewall such as ufw, allow the timing feedback AirPlay speakers
send back to the sender on UDP ports 6001-6002; without it the session connects
but the speaker stays silent:

```bash
sudo ufw allow in from 192.168.0.0/16 to any port 6001:6002 proto udp
```

PipeWire's RAOP discovery occasionally drops a sink when a device briefly
stops announcing itself over mDNS. If an AirPlay speaker disappears from the
output list, re-discover it with `systemctl --user restart pipewire wireplumber`.

PipeWire's RAOP sink streams classic AirPlay audio as uncompressed PCM.
AirPort Express, Apple TV, many AV receivers, and HomePods accept it; AirPlay 2
only features such as HomePod stereo pairs are not supported. A device that
refuses the stream simply stays silent; pick another output to recover.

## Data and privacy

Station data comes from the community-run
[Radio Browser](https://www.radio-browser.info/). Radio Atlas sends its name
and version as the HTTP user agent. Starting a station calls Radio Browser's
click-count endpoint. Favorites and history stay in
`~/.local/share/radio-atlas/state.json`.

Station metadata and stream URLs are community supplied. Labels are rendered
as plain text. Playback runs in an isolated network namespace and reaches
stations through a bounded proxy that rejects private and effectively local
destinations, including after redirects. The optional `allowFakeIp` setting
trusts the TUN proxy to check destinations hidden behind synthetic addresses;
see Troubleshooting below. Remote metadata and local JSON are
size- and record-limited before they reach the shell. Radio Atlas still connects
directly to third-party stations; HTTP streams are unencrypted. Only play
stations you trust.

YouTube search and playback requests go to YouTube through `yt-dlp`
anonymously. Radio Atlas does not read browser cookies or store account data.
YouTube track metadata saved in Favorites or Recent stays in
`~/.local/share/radio-atlas/state.json`. YouTube thumbnails come from
`i.ytimg.com` and are shown in the panel and, through the same bounded artwork
downloader as station logos, in desktop media controls.

Map geometry comes from public-domain Natural Earth data.

Station artwork is downloaded once per URL into
`~/.cache/omarchy-radio-atlas/favicons/raster-v1`, or under `XDG_CACHE_HOME` when set.
Both the player and desktop media controls use the validated local image.
Downloads check every redirect and reject private or locally routed addresses,
with the same `allowFakeIp` opt-in as playback. Downloads ignore user curl
configuration so these checks apply to every request. Artwork accepts PNG and
JPEG images up to 1 MiB and 1024 by 1024 pixels. Embedded metadata is removed,
PNG animations use their default static image, and cached images receive the
same validation. Missing or rejected artwork leaves the player text in place. Artwork downloads
run independently of the window and do not block media controls.

## Troubleshooting

Player and proxy diagnostics are written to
`$XDG_RUNTIME_DIR/omarchy-radio-atlas/mpv.log` and `proxy.log`. Proxy diagnostics
identify request, connection, and relay failures, idle timeouts, and which side
closed a connection. They omit URLs, hostnames, and raw error messages and are
capped at 200 lines per player session. Stopping and starting playback begins
a new session and replaces those logs. A connection closing is not necessarily
an error; it also happens when changing stations or stopping playback.

If a VPN or proxy uses fake-IP DNS, it can return synthetic station addresses
such as `198.18.x.x` instead of real public addresses. Radio Atlas rejects these
with `stage=connect outcome=rejected error=ProxyError status=403` because it
cannot check the destination hidden behind the mapping. Configure the DNS
setup to return real addresses for station streams, playlist entries, and
redirect targets. In mihomo/Clash, use `dns.enhanced-mode: redir-host`, or add
those hostnames to `dns.fake-ip-filter` in `blacklist` mode. Preserve existing
filter entries and check both IPv4 and IPv6 answers. See the
[mihomo DNS settings](https://wiki.metacubex.one/en/config/dns/#enhanced-mode).
Other fake-IP clients need the equivalent real-address DNS setting.

For random tuning or setups where real-address DNS is impractical, Radio Atlas
can opt in to IPv4 fake-IP addresses in `198.18.0.0/15`. Stop the player with
`~/.config/omarchy/plugins/akshar.radio-atlas/radio-player stop`, back up
`~/.local/share/radio-atlas/state.json`, and add `"allowFakeIp": true` to its
top-level object, keeping the other fields. If `XDG_DATA_HOME` is set, the file
is at `$XDG_DATA_HOME/radio-atlas/state.json`. Start playback again to apply it.
To disable it, run the same stop command, set the value to `false` or remove the
field, then start playback again.
The setting is off by default and must be a JSON boolean, not a quoted string.

Enable this only with a trusted TUN proxy. Radio Atlas cannot verify the real
destination behind a fake-IP mapping, which could lead to a private or local
service. The exception skips only the global-address check for that IPv4 range.
Other non-public addresses, IPv6 addresses embedding non-public IPv4 addresses,
and addresses routed locally are still rejected, including in mixed DNS answers
and after redirects. IPv6 fake-IP ranges are not supported; configure the DNS
client to return real public IPv6 addresses or omit its AAAA answers.

If saved state is malformed, oversized, or contains too many entries, Radio Atlas
refuses to overwrite it and reports
`~/.local/share/radio-atlas/state.json`; back up that file before repairing or
removing it.

If a Play or Favorite selection cannot be saved, Radio Atlas reports the failure
and keeps the existing playback queue and saved stations. Retry after correcting
the storage problem.
Playback uses up to 500 nearby catalog entries, reducing that window when large
station records would exceed the snapshot size limit. Favoriting saves only the
chosen station. Successful background history updates preserve failed Favorite
warnings, and loading saved stations preserves failed update warnings.

If YouTube search fails, check that `yt-dlp` is installed and on the shell's
`PATH`. The helper gives up on a single `yt-dlp` search after 45 seconds and the
panel allows 60 seconds for the search process. Search runs anonymously, so no
browser sign-in or cookie configuration is involved; any older `youtubeBrowser`
field in `state.json` is ignored.

<a href="https://www.greptile.com/?utm_source=oss_badge&amp;utm_medium=readme&amp;utm_campaign=greptile_for_open_source">
  <img src="https://www.greptile.com/badge.svg" alt="Greptile: The War on Bugs" width="100%">
</a>

## Development

The native QML tests require Qt 6.5 or newer for the globe's drag-event API.
CI runs them on Ubuntu 26.04 with Qt 6.10.
Keyboard, pointer, player layout, and zoom control tests use the real Omarchy UI
components from `/usr/share/omarchy/shell`. Set `OMARCHY_SHELL_DIR` to a checkout's
`shell` directory to test another version. CI uses a pinned checkout. UI fixtures
load the real visual components, limit Commons imports to their style dependencies,
and disable shell processes and theme-file access.
Headless Qt processes also disable the desktop platform theme and automatic
portal probes so a private test bus does not start desktop portal services.
CI also runs native history and selection-write regressions with Quickshell on Arch Linux;
that job requires its dependencies and cannot skip the test.

```bash
python3 tests/headless.test.py
python3 tests/youtube.test.py
python3 tests/audio-output.test.py --require-dependencies
qmllint -I /usr/share/omarchy/shell BarWidget.qml Globe.qml RadioAtlas.qml
```
