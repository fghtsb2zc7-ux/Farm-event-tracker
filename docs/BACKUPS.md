# Backups: an encrypted copy of the whole Mac mini, every night

About 10 minutes, once. After that the Mac mini backs itself up every night to the **ServerBackup** drive, and texts you only if something goes wrong.

**What it does**
- Every night at 3:45 am, copies the Farm Log, Rough Cut Dezigns Orders, the App Hub (once it's set up) and `~/ServerData` (data for services added later) to the ServerBackup drive.
- Then copies the rest of the Mac: your home folder, apps, settings, and what's stored inside Docker.
- Only changes are copied, so each night takes seconds and very little space.
- Everything on the drive is encrypted. Without the password, nobody can read it, including you, so keep a copy of the password off the Mac (step 2).
- Keeps a copy from each of the last 14 days, 8 weeks and 12 months, and clears out older ones.
- Every Sunday, reads back a sample of the backup to make sure it's healthy.
- Texts you if a backup fails, if the drive isn't plugged in, or if the drive is over 80% full (texts work once the watchdog's alerts are set up, see [APP-HUB-SETUP.md](APP-HUB-SETUP.md)).

The backup uses [restic](https://restic.net), a free, open-source backup program.

**How it fits with the other backups**

| Backup | What | Where | When |
|---|---|---|---|
| PocketBase's own | Each app's database, as a zip | Inside each app's folder, e.g. `~/FarmLog/pb_data/backups` (on the Mac's own disk) | 3:00 am farm, 3:15 am shop, kept 14 days |
| This one (restic) | Each app's whole data folder, including those zips | ServerBackup drive, encrypted | 3:45 am, kept up to a year |
| The rest of the Mac (restic) | Home folder, apps, settings and Docker's data | ServerBackup drive, encrypted | Right after the apps' data, kept up to a year |
| Second copy (restic) | The newest of the two above, the password vault, and two one-off archives | **SecondBackup** drive, encrypted with the same password | Last, every night. Keeps 7 days, 4 weeks and 3 months |

Time Machine was turned off in December 2026, and its backups were deleted. The nightly backup covers the same files.

**What isn't in it**
- **Files that are only in iCloud.** If macOS has moved a file to iCloud to save space, there's nothing on the Mac to copy. The log says how many were skipped. To include one, right-click it in Finder and choose **Download Now**.
- Movies, shows and music in `~/ServerData/media`, caches, the Trash, and Docker's images (they can be downloaded or built again).
- A few files only macOS itself can read, such as Wi-Fi and Bluetooth records. The log lists them.

**Both drives sit next to the Mac.** The second one covers you if the ServerBackup drive breaks, but not for theft, fire or a power surge. It's also smaller, so older history is only on ServerBackup.

3:45 am is after the apps' own zips are made, so the backup always holds a fresh, consistent copy, and it finishes before the nightly update restarts the apps at 4:10.

---

## 1. Set it up

If Claude set this up for you, skip to step 2.

You need the backup drive plugged in, with a volume named **ServerBackup**. In **Terminal**:

```bash
brew install restic
mkdir -p ~/ServerData/secrets ~/ServerData/dumps && chmod 700 ~/ServerData/secrets
(umask 077; openssl rand -base64 33 | tr -d '\n' > ~/ServerData/secrets/restic-password)
restic init --repo /Volumes/ServerBackup/restic --password-file ~/ServerData/secrets/restic-password
cd ~/Farm-event-tracker
bash homeserver/backup/backup.sh
bash homeserver/backup/enable-backup.sh
```

Then let the nightly job read the whole Mac: **System Settings → Privacy & Security → Full Disk Access**, click **+**, press **Cmd+Shift+G**, type `/bin/bash`, add it and switch it on. Without this, only the apps' data and Docker's data are backed up, and you get a text about it.

## 2. Save the password somewhere safe (important)

The password is in `~/ServerData/secrets/restic-password` on the Mac mini. If the Mac dies, that file goes with it, and the backup can't be opened. Show it with:

```bash
cat ~/ServerData/secrets/restic-password; echo
```

Copy it into a password manager, or write it down and keep it somewhere safe. Never put it in GitHub or a text message.

## 3. Check it's working

```bash
bash homeserver/backup/enable-backup.sh --status
```

It shows whether the nightly backup is on and the last few backups. Each night should end with a line like `Done. ServerBackup drive is 3% full.`

---

## Getting something back

All of these use the backup on the ServerBackup drive. First tell restic where it is (paste this into Terminal once per window):

```bash
export RESTIC_REPOSITORY=/Volumes/ServerBackup/restic RESTIC_PASSWORD_FILE=~/ServerData/secrets/restic-password
```

1. **See the backups:**
   `restic snapshots`
   The tag says what each one holds: `nightly` is the apps' data, `mac` is the rest of the Mac, and `vault` is the password vault. `from-time-machine-2026-12-11` and `old-windows-drive` are one-off archives that are never cleared out. Always give the tag with `latest`, as below, or you may get the wrong kind.
2. **Get an app's files back into a separate folder, without touching the live app:**
   `restic restore latest --tag nightly --target ~/Desktop/restored --include ~/ShopLog/pb_data`
   Use a snapshot's ID instead of `latest` for an older night. The files land in `~/Desktop/restored/Users/…`.
3. **Get anything else back** (documents, settings, an app) into a separate folder. Put the file or folder you want at the end:
   `restic restore latest:$HOME/AppHub/mac-snapshot --tag mac --target ~/Desktop/restored --include ~/Documents`
4. **Put an app's data back** (only if the live data is lost or broken):
   1. Stop the app: `sudo launchctl bootout system /Library/LaunchDaemons/ca.roughcutdezigns.orders.plist` (the Farm Log is `ca.fehrgrownfarms.farmlog`).
   2. Rename the broken folder instead of deleting it: `mv ~/ShopLog/pb_data ~/ShopLog/pb_data-broken`
   3. Restore it in place: `restic restore latest --tag nightly --target / --include ~/ShopLog/pb_data`
   4. Start the app again: `bash scripts/mac/setup.sh shop` (it keeps the restored data).

   Or, to go back to one of PocketBase's own nightly zips instead, use the app's admin dashboard: **Settings → Backups**.

If the Mac mini itself is lost: set up a new Mac with [MAC-MINI-SETUP.md](MAC-MINI-SETUP.md), install restic, plug in the drive, save the password into `~/ServerData/secrets/restic-password`, and use step 4 above for each app and step 3 for everything else. This backup can't rebuild a whole Mac in one go the way Time Machine could.

**If the ServerBackup drive breaks,** use the second copy: put `/Volumes/SecondBackup/restic` in the `export` line above instead, and everything else is the same.

## When the drive gets full

You'll get a text at 80%. The backup has the whole 500 GB drive. When it fills:

1. Buy a bigger external drive: **at least 4 TB**, so there's room for photos and other services later.
2. Ask Claude to move the backup to it (or format it as APFS with a **ServerBackup** volume, copy `/Volumes/ServerBackup/restic` across with Finder, and unplug the old drive).

## Day-to-day

| To… | Do this |
|---|---|
| See whether backups are running | `bash homeserver/backup/enable-backup.sh --status` |
| Back up right now | `bash homeserver/backup/backup.sh` |
| Update the second copy right now | `bash homeserver/backup/second-copy.sh` |
| Read the full history | `~/AppHub/logs/backup.log` |
| Get a file back | See **Getting something back** above |
| Turn the nightly backup off | `bash homeserver/backup/enable-backup.sh --off` (turn it on again by running it without `--off`) |
| Unplug the drive | Eject **ServerBackup** or **SecondBackup** in Finder first. A night without the drive is skipped, and you get a text. |
