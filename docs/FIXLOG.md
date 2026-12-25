# Fix log

One entry per bug fixed: what broke, why, and the rule it teaches.

## 2026-12-24 The build could install an app with a broken signature

Symptom: `./build.sh` said "installed … (signed: …)", but the app's signature didn't verify.
Cause: the script took the first certificate listed, which can be listed and still not sign, and hid codesign's failure with `|| true`.
Fix: `build.sh` tries each certificate on a small file and uses the first that signs, stops when compiling, signing or verifying fails, and replaces the installed app only after that.
Rule: Never hide a signing failure. Verify the finished app before it replaces the one that works.

## 2026-11-23 Every game in the default bottle showed twice
CrossOver keeps `Bottles/default`, a symlink to the default bottle. The bottle scan listed it as a bottle of its own, so each game in the bottle named Steam also showed under "default". The scan now skips symlinks in the bottle folder; the sample library has the same `default` link, and `findsSteamGamesAndProgramsInBottles` failed before the fix.
Rule: when listing a folder of things, skip symlinks unless a link is a thing of its own; copy the real layout's links into the fixtures.

## 2026-11-23 Sidebar rows overlapped after a scan
With a Steam library on an unplugged drive, the Steam row's note ran over the CrossOver row, and Mac Apps sat on top of the first collection. The sidebar (an outline view under SwiftUI's List) keeps each row's height from its first layout; the cached library draws before the scan, and the note and bottles the scan adds made rows taller without a new layout. The List now takes an id made of the notes and bottles, so it lays out again when they change. The library snapshot showed the overlap before the fix and doesn't after.
Rule: a sidebar row whose height can change after it first draws (a note, a wrapped message) needs the list laid out again when that content changes; check sidebars in the first snapshot after a scan, not only after a page switch.

## 2026-11-24 Self-test failed on its second run
The check "a snapshot is saved before every change" passed once, then failed on every later run with "20 → 20". `tools/selftest.sh` cleared the store and the sample library between runs but not the snapshots folder next to the store, so snapshots piled up until the per-game limit of 20 kept the count from growing. Both scripts now remove every file a run leaves next to the store (snapshots, runner versions, the AppleGamingWiki cache), and the check compares the newest snapshot instead of counting them.
Rule: when a feature adds a file or folder next to the store, the self-test and snapshot scripts remove it at the start of a run; a check counts only what this run made.

## 2026-11-24 AppleGamingWiki said "no page" for games it has
Stardew Valley's page showed "AppleGamingWiki has no page for this game yet" though the page exists. Now and then the site answers a page request with its own "Page Not Found" web page (404, text/html) instead of the page; Hangar read every 404 as "the wiki has no such page" and kept that for a week. Now only the wiki's own answer (404 in wiki text) means no page; anything else is a failure that keeps the last good answer. "No page" is kept a day, not a week, for every web cache. A game whose page is named a little differently ("DRAGON QUEST XI S" for "Dragon Quest XI S") is found through the wiki's search, taking only a result with the same name apart from capitals and punctuation. `onlyTheWikisOwnNotFoundMeansNoPage`, `noPageIsAskedAgainTheNextDay` and `theWikisSearchFindsTheSameNameWrittenDifferently` failed before the fix; `liveAppleGamingWikiFindsPages` checks the real wiki.
Rule: a "not found" from a web service is an answer only when it comes in the service's own format; an error page is a failure, and a cached "nothing found" expires sooner than a cached answer.

## 2026-11-24 A test run turned off the real menu bar icon
Before S-026 shipped, a snapshot run turned "Show Hangar in the menu bar" off in the real app. The menu bar icon is hidden in test runs (its `isInserted` binding reads false there), and SwiftUI wrote that false back through the binding's setter into UserDefaults, which test runs share with the real app. The setter now ignores writes in a test run; the Settings snapshot showed the toggle off before the fix and on after, and `defaults read` finds no key after a snapshot and a self-test run.
Rule: test runs share the app's UserDefaults; a binding that hides something in a test run must not write its hidden state back, and any setting a test run changes is set in memory only.

## 2026-12-21 Uninstalling a game erased its playtime
A game the scan no longer found left the library with its playtime, sessions, chosen cover and settings; installed again, it started from zero. A bottle Hangar couldn't read lost all its games the same way, because only missing Steam libraries counted as out of reach. Imported games not installed yet went to Removed Games, which a scan leaves out for good, so they never appeared once installed. The library now keeps such games in `away` and gives everything back by id; unreadable bottles count as out of reach. `aGameInstalledAgainGetsItsPlaytimeCoverAndSettingsBack`, `gamesInAnUnreadableBottleStay` and `importMergesByGameID` cover it.
Rule: a scan says what is on disk, not what the person did; it may hide an entry, never delete the person's data.

## 2026-12-21 A night asleep counted as playtime
A session's length was the time between two dates, so a Mac put to sleep with a game open added the whole night. Quitting Hangar during a game lost the session altogether. Sessions now use the Mac's uptime, which stands still during sleep, and quitting counts the games still running. `timeAsleepIsntPlaytime` covers it.
Rule: measure how long something ran with a clock that stops during sleep; keep dates for when it happened.

## 2026-12-21 The hint bar could name the wrong button on a Switch pad
Couch mode showed the bottom button as Play on every controller. On a Switch or 8BitDo pad that button is B, while Hangar read GameController's A, which can be the one on the right. Buttons and hints now both come from ControllerKit's `ButtonLayout` and `ControllerButton.inputs(of:)`, so A plays on every pad and the bar says so. The self-test checks the hints; no Switch pad was at hand to try.
Rule: what a screen says a button does and what the app reads come from the same mapping.

## 2026-12-22 Offline, every game had "no page"
Without a connection, a game page said "AppleGamingWiki has no page for this game yet" and "PCGamingWiki has no page for this game yet", and said so until Hangar was restarted. The web cache gave nil both for "the site has nothing" and "the site couldn't be reached", and the model kept that nil for the session. `WebAnswer` now tells them apart; an unreachable wiki shows "Hangar couldn't reach AppleGamingWiki." with Try Again, and the next visit asks again. `aWikiThatCantBeReachedIsNotAMissingPage` covers it.
Rule: a lookup that can fail returns its failure; nil means only "there is none".

## 2026-12-22 Open Steam did nothing when it couldn't start
Open Steam, on a game page and on the Health page, dropped both a missing CrossOver and a failed start with `try?`. It now shows an alert with the reason and writes it to the log.
Rule: an action the person clicked never ends in `try?`; it works, or it says why.

## 2026-12-22 Restoring the oldest backup deleted it
Hangar copies the current saves before a restore, then keeps the last ten copies. With ten already there, that copy pushed out the oldest, which was the one being restored: the restore failed, the backup was gone, and only the log said so. Settings snapshots did the same past twenty. The backup or snapshot going back is now kept while room is made. `restoringTheOldestBackupKeepsIt` and `restoringTheOldestSnapshotKeepsIt` cover it.
Rule: a cleanup that runs in the middle of an action never removes what the action is using.

## 2026-12-22 Backups made in the same second changed places
A backup's date is saved to the second, and the list sorted by it, so backups made within one second came back in any order: "the oldest" could be a newer one, and the cleanup could remove the wrong one. The list now sorts by folder name, which has the milliseconds. The self-test failed three of four runs in a row before the fix; `backupsInTheSameSecondKeepTheirOrder` covers it.
Rule: sort by the most precise time there is; a self-test that fails now and then has found something.

## 2026-12-22 A restore went on without a copy of the current saves
When the copy made before a restore failed (a full disk), Hangar logged it and replaced the saves anyway. It now stops, changes nothing and says why. It also copies every save the backup replaces, even one PCGamingWiki doesn't list, and gets all files ready before it replaces the first. `aRestoreMissingAFileChangesNoSave` and the self-test cover it. Settings and recipes stop the same way without their snapshot.
Rule: when a safety copy is promised, the change waits for it; no copy, no change.

## 2026-12-22 A registry that couldn't be read was replaced by an empty one
Changing High Resolution Mode or applying a recipe read `user.reg` with `try?` and started a new registry when that failed, then wrote it over the old one. A snapshot noted such a file as missing, so restoring it deleted the file. A new registry is now made only when the bottle has none; otherwise nothing is written. `aRegistryThatCantBeReadIsNeverReplaced` and `aSnapshotDoesntNoteAnUnreadableFileAsMissing` cover it.
Rule: "can't read it" is not "it isn't there"; never write over a file that failed to read.

## 2026-12-22 Settings changed while Steam was open didn't stay
Hangar locked a bottle's settings only while one of its games ran. With Steam still open, Wine's server kept the old registry in memory and could write it over the change. Hangar now asks whether the server holds its lock file, in the bottle's `.wineserver` or in `/tmp/.wine-<user>`, and locks the settings, recipes and snapshots until everything in the bottle quits. `aBottleIsOpenWhileWinesServerHoldsItsLock` covers it with a sample lock; not yet tried with CrossOver itself.
Rule: before changing files another program owns, ask whether that program is running, not only whether we started something.

## 2026-12-22 A failed restore, recipe or settings change said nothing
Each wrote its reason only in the log. They now show an alert, over the sheet when one is open, and the Back Up Saves shortcut gives the error instead of "the saves haven't changed".
