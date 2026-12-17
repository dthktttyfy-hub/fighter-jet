# Hosting the browser version

The browser version is hosted on Cloudflare Pages, in the direct-upload project
**`nighthawk-flight`**. Nothing builds on Cloudflare: we upload a release folder that we
built and tested ourselves, so the site is exactly the files we tested.
How to build and test that folder is in [WEB.md](WEB.md).

## Where it is now

| Address | What it is |
|---|---|
| [Play the production game](https://nighthawk-flight.pages.dev/) | The public arcade release. Its [build manifest](https://nighthawk-flight.pages.dev/build.json) identifies the deployed commit. |
| [Web 1 flight preview](https://web1-review.nighthawk-flight.pages.dev/) | The earlier flight-only build, published to test touch steering. |

The review build is not a release. It is uploaded to the `web1-review` branch of the project,
which Cloudflare serves at its own address and keeps apart from the main address.

## Repeat the review upload

Do this only to put a tested build up for review. Uploading counts as a deployment, so it
needs the owner's go-ahead like any other deployment.

1. **Build and test the exact commit.** Check out the commit, then build the release folder
   and run the browser tests in [WEB.md](WEB.md). The release folder is `build/web/` unless you
   chose another with `--out`.
2. **Check the folder matches the commit.** Its `build.json` must show `"mode": "release"`,
   `"uncommitted_changes": false` and the full commit hash you tested. It must also show a
   `version` and a `built_at` time, and `python3 tools/check_build_info.py <release-folder>`
   must pass. Write the version down: it is what the owner will look for on the screen.
3. **Give Cloudflare credentials from outside the project.** Set them in the shell for this
   upload only, for example from a password manager. Never put them in a file in the
   project, a commit, an issue or a chat.
   - `CLOUDFLARE_API_TOKEN`: a token allowed to edit Cloudflare Pages
   - `CLOUDFLARE_ACCOUNT_ID`: the account that owns `nighthawk-flight`
4. **Upload** with Wrangler (Cloudflare's command-line tool, run through `npx`):

   ```sh
   npx wrangler pages deploy <release-folder> --project-name nighthawk-flight --branch web1-review --commit-hash <tested-commit>
   ```

   For example, `<release-folder>` is `build/web` and `<tested-commit>` is the full hash from
   `build.json`.
5. **Check the live site** with normal HTTPS (no "ignore certificate" options):
   - `https://web1-review.nighthawk-flight.pages.dev/build.json` shows the tested commit,
     version and build time, and the game's start screen footer shows the same version.
   - `index.wasm.gz` arrives with the same size as in the release folder. Cloudflare must
     serve it as it is, not unpacked.
   - The game loads and the jet flies, by keyboard on a computer and by touch on a phone.

   Right after a new address is first used, its certificate can take a few minutes to arrive,
   and requests fail with a TLS handshake error until it does. Wait and try again; do not
   switch certificate checks off.

Cloudflare sends `/index.html` on to `/` (a 308 redirect) and keeps anything after `?`, so
both addresses open the same page.

## Put a release on the main address

This is the normal case. It happens only after the owner approves it, and only with a commit
that is on `main` and passed its checks there.

1. **Build from a clean checkout** of that commit and test the folder, as in steps 1 and 2 above.
2. **Keep the exact files.** Copy the folder to a place outside the checkout, named after the commit,
   and write the hash of every file beside it:

   ```sh
   (cd <release-folder> && sha256sum *) > <release-folder>.sha256.txt
   ```

   Keep the folder of the release that is live now as well: uploading it again is the way back.
3. **Upload** as in steps 3 and 4 above, with `--branch` set to the project's production branch
   (`main`, unless the project's settings in Cloudflare say otherwise) instead of `web1-review`.
4. **Wait until the new files are everywhere.** For some minutes after an upload, Cloudflare can
   answer with the old file in one moment and the new one in the next, and not with all files at the
   same time. Ask for `build.json` **and** `index.pck` again and again, and go on only when both were
   the new ones ten times in a row. A test that starts earlier can load a mix of two releases and
   fail for no reason.
5. **Compare every file** on the live site with the hash file. Download with normal HTTPS and without
   unpacking, so that `index.wasm.gz` is compared as it was uploaded.
6. **Play it.** Run `mission_check`, `touch_check` and `sound_check` ([WEB.md](WEB.md)) with the live
   address instead of a folder.
