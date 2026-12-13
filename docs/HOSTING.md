# Hosting the browser version

The browser version is hosted on Cloudflare Pages, in the direct-upload project
**`nighthawk-flight`**. Nothing builds on Cloudflare: we upload a release folder that we
built and tested ourselves, so the site is exactly the files we tested.
How to build and test that folder is in [WEB.md](WEB.md).

## Where it is now

| Address | What it is |
|---|---|
| <https://web1-review.nighthawk-flight.pages.dev> | **Review build**, for testing Web 1 before it is merged. Built from commit `d694cea`, which combines PRs #17, #18 and #19. It can be replaced by a newer review upload at any time. |
| `https://nighthawk-flight.pages.dev` | The main (public) address. It has no release yet; see [Going public](#going-public). |

The review build is not a release. It is uploaded to the `web1-review` branch of the project,
which Cloudflare serves at its own address and keeps apart from the main address.

## Repeat the review upload

Do this only to put a tested build up for review. Uploading counts as a deployment, so it
needs the owner's go-ahead like any other deployment.

1. **Build and test the exact commit.** Check out the commit, then build the release folder
   and run the browser tests in [WEB.md](WEB.md). The release folder is `build/web/` unless you
   chose another with `--out`.
2. **Check the folder matches the commit.** Its `build.json` must show `"mode": "release"`,
   `"uncommitted_changes": false` and the full commit hash you tested.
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
   - `https://web1-review.nighthawk-flight.pages.dev/build.json` shows the tested commit.
   - `index.wasm.gz` arrives with the same size as in the release folder. Cloudflare must
     serve it as it is, not unpacked.
   - The game loads and the jet flies, by keyboard on a computer and by touch on a phone.

   Right after a new address is first used, its certificate can take a few minutes to arrive,
   and requests fail with a TLS handshake error until it does. Wait and try again; do not
   switch certificate checks off.

Cloudflare sends `/index.html` on to `/` (a 308 redirect) and keeps anything after `?`, so
both addresses open the same page.

## Going public

Putting a build on the main address happens only after the owner approves it, and only
after Web 1 is merged to `main`. Then build and test the merged `main` commit as above and
upload it with `--branch` set to the project's production branch (`main`, unless the
project's settings in Cloudflare say otherwise) instead of `web1-review`.
