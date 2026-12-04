# Data safety answers

Verify these answers against the final merged Play manifest and release build.

- Data collected by the developer: none intentionally.
- Data shared by the developer: none intentionally.
- Network access: MangaDex and AniList APIs, image/CDN hosts, and user-selected
  reading providers in the sideload flavor only.
- Play flavor providers: MangaDex and AniList only.
- Account creation or login: no.
- Advertising or analytics: no.
- Crash reporting: no.
- User deletion request: not applicable; local data can be deleted from Settings
  or by uninstalling the app.
- Security: HTTPS endpoints; local library and reading data remain on-device.

Confirm the exact answer in Play Console after inspecting the final artifact.
