# Deploying Ghouls of Svalbard for testers

You do steps 1-3 once. After that, every update is `.\deploy.ps1 -Version 0.1.x`.

## 1. Cloud saves (Supabase), about 5 minutes

1. Create a free account at supabase.com and a new project (any name, pick a region near you, choose a database password and keep it somewhere safe).
2. **Authentication -> Sign In / Providers -> Email**: keep Email enabled, turn **Confirm email OFF**, save. (Players sign in with a username; the game makes up an email address behind the scenes, so no mail is ever sent.)
3. **SQL Editor -> New query**: paste the contents of `supabase/schema.sql` and press Run. This creates the `saves` table where each player can only read and write their own row.
4. **Project Settings -> API Keys**: copy the **Publishable key** (`sb_publishable_...`). **Project Settings -> Data API** (or the project's Connect panel): copy the **Project URL**.
5. Paste both into `scripts/cloud_config.gd` (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`). Never put the secret key in the game.

Leave those two values empty and the game simply runs offline with local saves.

## 2. A private itch.io page

1. Create an itch.io account (or use yours) and **Upload new project**: title "Ghouls of Svalbard", kind "Downloadable", pricing "No payments".
2. Under **Visibility & access** choose **Restricted** and set a page password. Save. Note the page URL, e.g. `https://yourname.itch.io/ghouls-of-svalbard`.
3. Install **butler** (itch.io's upload tool) from https://itchio.itch.io/butler: unzip it to a permanent folder, e.g. `C:\butler`. Then run `C:\butler\butler.exe login` once; it opens the browser to authorize. `deploy.ps1` finds butler in `C:\butler`, your Downloads folder, or the itch app's copy, so PATH is optional. To type plain `butler` anywhere, add the folder to PATH (`[Environment]::SetEnvironmentVariable("Path", $env:Path + ";C:\butler", "User")`) and open a NEW terminal.
4. Open `deploy.ps1` and set `$ItchTarget` to `yourname/ghouls-of-svalbard:windows`.

## 3. Godot export templates

In the Godot editor: **Editor -> Manage Export Templates -> Download and Install** (4.8). The Windows preset is already in `export_presets.cfg`. If `godot` isn't on your PATH, pass `-Godot "C:\path\to\Godot_v4.8-stable_win64.exe"`.

## Publishing (first time and every update)

```powershell
cd C:\Users\OTS\Documents\30-days-of-night
.\deploy.ps1 -Version 0.1.0
```

It stamps the version on the title screen, exports `build/windows/GhoulsOfSvalbard.exe`, and pushes it with butler. butler only uploads what changed.

## What your sister does

1. Open the page link you send her and enter the page password.
2. Easiest: install the **itch app** (itch.io/app), sign in, open the page from it and click Install. The app downloads updates automatically when you push.
   Or click Download, unzip, run `GhoulsOfSvalbard.exe` (she re-downloads for updates).
3. On the title screen: **Create account** with a username and password, then New game. Her progress saves to the cloud at the start of every day, so she can sign in on another PC and Continue.

Windows may show "Windows protected your PC" for an unsigned game: **More info -> Run anyway**.

## Adding the remaining days later

Build the day, bump the version, run `.\deploy.ps1 -Version 0.2.0`. Saves carry over: a player's highest unlocked day and survivors are stored in their account.
