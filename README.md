# spotify-liked

F4 likes the current song in Spotify. macOS only.

## Install

Make an app at https://developer.spotify.com/dashboard with redirect URI `http://127.0.0.1:8898/callback`, then:

```sh
git clone https://github.com/IzieStratt/spotify-liked
cd spotify-liked
make install
~/.local/bin/spotify-liked login <client id>
```

Use another key with `make install KEY=F6` (F1 to F12). `make uninstall` to remove.

Add `PLAY=1` to make F8 (play/pause) always go to Spotify, opening it if it's closed, instead of Apple Music.

While Spotify is open (or always, with `PLAY=1`) this replaces any other `hidutil` key remapping you have.
