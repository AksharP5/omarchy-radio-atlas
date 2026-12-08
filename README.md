# Radio Atlas

**Radio Atlas won the [first-ever Omarchy plugin competition](https://omarchy.org/news/2026/08/the-first-plugin-competition-winners/).**
See [DHH’s announcement on X](https://x.com/dhh/status/2093443941236388051).
It’s also featured on the [official Omarchy website](https://omarchy.org/).

Explore live radio on a rotatable globe from the Omarchy bar, and play YouTube
Music from the same window. Click a station signal to play it, or click a
country to browse its stations. Switch to the YouTube tab to search, or to
browse the playlists and liked music from the YouTube account signed in to your
browser. Playback runs in `mpv`—through `yt-dlp` for YouTube—with a dedicated
MPRIS bridge so `omarchy.media` provides the usual play, pause, previous, and
next controls.

[View Radio Atlas on the Omarchy Plugin Marketplace](https://omarchyplugins.com/plugin.html?id=akshar.radio-atlas)

![Radio Atlas showing live stations across the globe](preview.png)

## Features

- Theme-aware YouTube tab: search YouTube Music playlists, albums, and songs, or browse your signed-in account's music playlists and Liked Music; choosing a playlist or song plays on continuously
- YouTube results and playlists replace the globe with a large thumbnail and track details while you browse
- One queue per source; switching between radio and YouTube restarts playback cleanly
- Kinetic drag rotation that highlights a nearby station when it settles, plus deep wheel and button zoom on a theme-aware globe
- A fast cached world view that progressively adds thousands of stations and keeps the session catalog when closed
- Country stations stay on the session globe and take priority over background signals
- Country-level map estimates when a station has no published coordinates
- Automatic country focus for the station that is actually playing
- Current station identity, track metadata, and one-click favoriting in the player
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
Music also needs `yt-dlp` and a browser where you are signed in to YouTube.
Chrome and Chromium profiles are unlocked through the system keyring, so the
`secretstorage` Python package is needed for those browsers; Firefox needs
nothing extra.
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
| YouTube tab | Browse your music playlists, or search YouTube Music |
| Enter on a YouTube playlist or album | Play it and show its tracks; Escape goes back |
| Enter on a song in YouTube search | Play it, then its YouTube Music mix |
| H (YouTube library) | Show or hide non-music playlists |
| S (YouTube song) | Radio from the selected song |
| Shift+Enter (search box) | Radio from the search |
| `/` | Focus search |
| Up / Down | Move through stations |
| Enter | Play selected station |
| Space | Play or pause |
| `R` | Tune a random station |
| `F` | Favorite selected station |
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
The audio player has a hard 1 GiB address-space limit, including remote playlist
parsing, and cannot produce core dumps. If it exhausts that limit, playback
stops; select a station to start it again.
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

## YouTube Music

The YouTube tab keeps the same window, search field, and player, but replaces
the globe with a large thumbnail and track details. It is built for choosing
something and letting it play:

- **Enter on a playlist or album plays it** from the first track and keeps going
  through every track. Its track list stays on screen, so you can pick a later
  track to jump ahead; the rest of the playlist continues from there. Escape
  returns to where you came from (the search results or the library).
- **Enter on a single song from search plays it, then its YouTube Music mix**
  (related songs), so it does not stop after one track. If the mix cannot be
  loaded, the song plays with the visible results instead.
- **`S` starts a radio from the selected song**, in a playlist, Liked Music, or
  search results: that song, then its mix (about 40 to 50 tracks). It replaces
  the current queue.
- **Shift+Enter in the search box starts a radio from the search**: the search's
  top songs followed by the mixes of its top three songs, interleaved so one
  song whose mix wanders off-topic cannot take over (up to 60 tracks, about six
  seconds to start).
- **Search** (type, then Enter) lists playlists and albums first, then songs, all
  from YouTube Music. Searches can take around ten seconds because each
  playlist or album has to be looked up. Single-track albums are skipped, and
  song rows carry no duration or uploader.
- **The library** starts with Liked Music, then your playlists that are music.
  `yt-dlp` cannot read the YouTube Music library itself, so Radio Atlas looks at
  the first video of each playlist in your Google account and checks whether
  YouTube files it under Music. Other playlists (podcasts, shows, tutorials) stay
  hidden behind a "Show N other playlists" row, or press `H`. The verdicts are
  cached in `~/.local/share/radio-atlas/youtube-classes.json` for 30 days, so
  the first load sorts your playlists once (about half a minute for 20) and
  later loads are instant. Sorting is a heuristic, so a mixed playlist can land
  on either side; "Liked videos" and "Watch later" are always hidden.

Opening a playlist lists up to 300 tracks.

Searches run anonymously. Mixes use your signed-in browser when one is available,
because YouTube serves them unreliably to anonymous requests. Library
and playlist requests use cookies from the first browser profile that is signed in
to YouTube. Radio Atlas tries Chrome, Chromium, Brave, Vivaldi, Edge, and
Firefox profiles, remembers the one that worked in `state.json`, and prefers it
on later requests. Chrome and Chromium profiles require their login keyring to
be unlocked, normally by being signed in to the desktop session, and yt-dlp
needs the Python `secretstorage` module to read it (Arch:
`sudo pacman -S python-secretstorage`).

YouTube playback stays inside the sandboxed mpv session, with mpv's `yt-dlp`
integration set to `bestaudio`. Radio queues keep `--ytdl=no`. Switching between
a radio station and a YouTube track stops the old player session once and starts
the new one, so the two kinds of queue are never mixed. Favorites and history
remain radio-only, so they cannot start a mixed queue.

Library and playlist listings use your browser's sign-in, but playback does not
(the sandboxed mpv session never sees browser cookies). Private, deleted, and
unavailable tracks are therefore hidden from listings rather than offered and
then failing. Your YouTube library is kept in memory while the panel stays
loaded and is not fetched again on each opening; search results are fetched per
query. Playing a YouTube track writes the current queue to the same runtime
snapshots radio uses (`play-selection.json`, `playlist.json`, `playlist.m3u`);
nothing else about your YouTube account is stored.

## Audio outputs and AirPlay

The speaker button next to the volume slider chooses where radio plays. It lists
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

YouTube search and library requests go to YouTube through `yt-dlp`. For the
library, the cookies of the browser profile that works are handed to `yt-dlp`
on your machine; Radio Atlas saves only the profile name, never the cookies.
Search works without cookies. YouTube thumbnails come from `i.ytimg.com` and
are shown in the panel and, through the same bounded artwork downloader as
station logos, in desktop media controls.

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
`PATH`. If the library asks for a signed-in browser, open
`https://music.youtube.com` in Chrome, Chromium, or Firefox, sign in, and unlock
the login keyring. Chrome and Chromium cookie decryption needs the
`secretstorage` Python package; Firefox does not. The working profile is
remembered in `state.json` as `youtubeBrowser`. To make Radio Atlas try again
from scratch, stop the player, remove that field, and open the YouTube tab.
Library requests can take longer than radio requests; the helper gives up on a
single `yt-dlp` call after 45 seconds and the panel allows 4 minutes for all
browser attempts.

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
