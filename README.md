# spotify-liked

Press F3 on a Mac to add the current Spotify song to Liked Songs. When Spotify isn't open, F3 works as normal.

## Setup

You need macOS, the Xcode Command Line Tools (`xcode-select --install`) and Spotify Premium (Spotify only gives developer apps to Premium accounts).

1. Create an app at https://developer.spotify.com/dashboard
   - Redirect URI: `http://127.0.0.1:8898/callback`
   - API: Web API
   - Copy the Client ID.
2. Install:
   ```sh
   git clone https://github.com/IzieStratt/spotify-liked
   cd spotify-liked
   make install
   ```
3. Log in:
   ```sh
   ~/.local/bin/spotify-liked login YOUR_CLIENT_ID
   ```

It starts automatically when you log in to your Mac. No Accessibility permission is needed.

## Uninstall

```sh
make uninstall
```

## Notes

- While Spotify is open, the top-row F3 (Mission Control) key acts as a plain F3. This uses `hidutil` and replaces any other `hidutil` key mappings you have.
- Your login is stored in `~/Library/Application Support/spotify-liked/token.json`.
- Logs go to `/tmp/spotify-liked.log`.
