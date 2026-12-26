# HYFLIX V2 handoff

26 December 2026. Branch `V2`, nothing committed yet. V1 is on `main`, for reference.

## 1. What Claude declined to add

- V1's built-in Chinese VOD sites.
- V1's torrent search.

**Why:** they offer films and shows without the rights holders' permission. It was a decision about the content, not a technical problem.

**What a person needs to do**

1. Decide where videos come from: licensed sources, the user's own media server (Jellyfin or Plex), or only links and torrents people add themselves. The last one is what the app does now.
2. Settle the rights for any source that ships with the app before building it.

## 2. What only a person can do

- [ ] **Try TorBox with a real key.** The table for keys is live, but TorBox itself has only been checked against a pretend server.
- [ ] **Try a watch party with two accounts on two devices.** See section 3.
- [ ] **Check the licence.** `libtorrent_flutter` is GPL-3.0. Shipping it affects how HYFLIX itself may be licensed and distributed.
- [ ] **Find native torrent files for Mac and iPhone.** The plugin's GitHub account is gone, so they can't be downloaded. Version 1.8.5, with its Windows and Android files, is now kept in `packages/libtorrent_flutter` (77 MB). Mac and iPhone builds will probably fail until someone builds the files from `src/` or replaces the plugin.
- [ ] **Try the emails for real:** sign-up code, welcome and password reset.
- [ ] **Set up Google sign-in.** The app side is built, and says "isn't ready yet" until this is done:
  1. In Google Cloud, create an OAuth client of type "Web application". Its redirect address is `https://gpyibgnovezzrquymbim.supabase.co/auth/v1/callback`.
  2. Put `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET` in `.env.local`.
  3. Run `node --env-file=.env.local supabase/google.mjs`.
  4. Before release, publish the consent screen, or only listed test users can sign in.
- [ ] **Apple sign-in.** Apple may require it, or something equal, on iPhone once Google sign-in is offered. Not built.
- [ ] **Decide on passwords:** the app asks for 8 characters, the server still accepts 6.

## 3. Try this first

The parts below are new and have never been run. The code passes `flutter analyze`, and tests are written for some of it but not run.

| Part | Where | How to try it |
|---|---|---|
| Library and settings saved to the account | `lib/save.dart`, `keep` and `restore` in `lib/state.dart` | Change things, close the app, open it. Then sign in on a second device |
| Watch parties | `lib/room.dart`, `lib/screens/party.dart`, `lib/screens/player.dart` | Two accounts, two devices: join by code, pause, seek, chat, next episode, end |
| Google sign-in | `google()` in `lib/account.dart`, `supabase/google.mjs` | After the Google steps above, on a computer and a phone |
| Delete account | Settings, Account. `supabase/functions/delete-account` | With an account you can lose |

How saving works: each thing (a title in My List, an episode watched, a chosen video) is its own row in the `saved` table. Devices merge rows, and the later change wins. A copy on the device covers having no connection.

How parties work: devices talk through Supabase Realtime. Only positions, presses and messages travel, never video links, because a link can hold someone's private key. So everyone chooses their own video. The host's position is sent every 5 seconds, and guests more than 3 seconds off are moved. Anyone signed in who has the code can join.

## 4. What was just built

| Part | Where | State |
|---|---|---|
| Play a magnet link or torrent file | `lib/torrent.dart`, `Direct` | Played and skipped ahead in the real Windows app |
| Play through TorBox | `lib/torrent.dart`, `TorBox` | Pretend server only |
| Download links, playlists and torrents | `lib/fetch.dart`, `Direct.save` | Files arrive in full, and a stopped torrent finished after restarting |
| Download queue, saved on disk | `lib/state.dart`, `Downloads` | Queue order tested. Reopening the app is not |
| Choose a video, or which file in a torrent | `lib/screens/choose.dart` | Tested with a pretend player |

How it fits together:

- The player asks `app.videoFor(title, episode)`. A finished download comes first, then the link or torrent the person chose.
- Torrents go through `findTorrent`, which follows the Off, Direct or TorBox setting. Off is the default.
- If the right file in a torrent isn't clear from its name, the app asks. A season torrent also covers its other episodes.
- Windows downloads go to `Videos/HYFLIX`. Other devices keep them inside the app.
- Direct mode shows the person's internet address to others sharing the file. Settings says so.

**Tests:** they haven't been run since saving, parties, Google sign-in and account deletion were added. The Windows release build is older than all of this.

## 5. Still pretend or missing

- Changing the download folder, and "Remove watched episodes".
- "Download on Wi-Fi only" is checked when a download starts, not if the phone leaves Wi-Fi halfway.
- Subtitles from the internet, and separate subtitle tracks in downloaded playlists.
- Changing the profile photo, and release builds.

Not tested: sound, full screen, phones and Mac.

## 6. Working on it

- Flutter 3.41.7. Check with `flutter analyze` and `flutter test`, and only before a push.
- Database changes: load `.env.local`, then `npx --no-install supabase db push --remote --yes`. Don't run `supabase login`, because this PC's saved login belongs to another project.
- Secrets are in `.env.local`, which git ignores. Never commit them.
- Every on-screen text needs Chinese in `lib/words.dart`, or `tx(english, chinese)` when it has a name or number.
- Known limits are marked `shortcut:` in the code.
