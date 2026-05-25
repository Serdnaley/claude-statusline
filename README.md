# claude-statusline

A self-updating status line for [Claude Code](https://claude.com/claude-code).

![Opus 1M default state](previews/1-opus-1m.png)

- **Model + effort indicator** — model name turns **bold red** unless you're on **Opus
  with 1M context**, so you always notice when you've slipped to a smaller model.
- **Working directory + git branch.**
- **Context window** as a 10-segment progress bar (green → yellow → red).
- **Session cost + duration.**
- **Second line:** account name, 5-hour and 7-day usage limits with reset countdowns.

See [DEMO.md](DEMO.md) for screenshots of every state (non-default model, yellow/red
context bars, high rate-limit usage).

## ⚠️ Disclaimer

This is a **personal tool**, published openly only so I can pin my own setup to a public
URL. It is not maintained as a product, has no tests beyond eyeballing the previews,
and the install script edits `~/.claude/settings.json` on your machine.

**You should fork it before using it.** Reasons:

- The one-liner pipes a remote shell script straight into `sh`. The script is signed
  (see below), but a fork lets you audit it once and pin it to *your* repo.
- Self-updates land on your machine automatically. A fork lets you control what
  "latest" means.
- The Opus-1M highlight, the threshold values, the JSON fields the script reads — all
  reflect my workflow, not yours.

To fork safely, after cloning:

1. Generate your own ed25519 keypair (`ssh-keygen -t ed25519 -f signing-key -N ''`)
   and upload the private half to your 1Password as a Document item; note its UUID.
2. Update `CLAUDE_STATUSLINE_OP_DOC_UUID` (or the `OP_DOC_UUID` default in
   `release.sh`) to point at your item; update `_SL_RAW`, `_SL_SIG_RAW` in
   `statusline.sh` and `REPO_RAW` in `install.sh` to point at your fork.
3. Run `./release.sh setup` to patch the embedded pubkey constants from your
   `signing-key.pub`. Delete the local private key copy when you're done.
4. Run `./release.sh` to sign and commit `statusline.sh.sig`,
   `statusline.sh.sha256`, and `signing-key.pub`.
5. Update the clone URL in this README.

**No warranty, no responsibility.** This is provided as-is. If running it does
something you didn't expect — corrupts a settings file, displays the wrong thing,
breaks your shell prompt — that's on you to recover from.

## Signature verification

Every published copy of `statusline.sh` is signed with an ed25519 key whose **public
half is committed to this repo** as [`signing-key.pub`](signing-key.pub) and
**embedded as a constant** in `statusline.sh` and `install.sh`.

- **At install time**, `install.sh` downloads `statusline.sh.sig` next to the script,
  builds a one-line `allowed_signers` file from the embedded pubkey, and runs
  `ssh-keygen -Y verify` before touching anything on disk. Verification failure aborts
  the install. Set `CLAUDE_STATUSLINE_INSECURE=1` to bypass — only do this if you've
  audited the script another way.
- **At self-update time**, the running script fetches the new `statusline.sh` and
  `statusline.sh.sig`, verifies against its **own** embedded pubkey (not a freshly
  downloaded one), and silently skips the swap on any failure. A compromised upstream
  cannot replace your local copy without my private key.
- **Manual verification:**

  ```sh
  curl -fsSL https://raw.githubusercontent.com/Serdnaley/claude-statusline/main/statusline.sh     -o statusline.sh
  curl -fsSL https://raw.githubusercontent.com/Serdnaley/claude-statusline/main/statusline.sh.sig -o statusline.sh.sig
  curl -fsSL https://raw.githubusercontent.com/Serdnaley/claude-statusline/main/signing-key.pub   -o signing-key.pub

  printf 'claude-statusline-publisher namespaces="claude-statusline" %s\n' \
    "$(awk '{print $1, $2}' signing-key.pub)" > allowed_signers

  ssh-keygen -Y verify -f allowed_signers \
    -I claude-statusline-publisher -n claude-statusline \
    -s statusline.sh.sig < statusline.sh

  shasum -a 256 -c <(curl -fsSL https://raw.githubusercontent.com/Serdnaley/claude-statusline/main/statusline.sh.sha256)
  ```

The current SHA-256 fingerprint of the signing key (eyeball this on every install if
you're paranoid):

```
SHA256:EAD+LpYg9A4luol3h3MiH3eCI7WhoO6wzPGkSmWEJrM
```

The private key never touches disk on the maintainer's machine. It lives in
1Password (Personal vault, Document item) and is streamed from `op document get`
into a private `ssh-agent` process during signing, then discarded.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/Serdnaley/claude-statusline/main/install.sh | sh
```

That writes `~/.claude/statusline.sh`, patches `~/.claude/settings.json` to point at it
(backing up the existing file as `settings.json.bak`), and you're done — restart Claude
Code and the status line appears.

Requires `jq` and `curl` (preinstalled on most systems; `brew install jq` on macOS).

## Auto-updates

The script checks GitHub once every 24 hours, in the background, on whatever invocation
happens to cross the interval. The fetched file replaces the local copy atomically and
takes effect on the next render — there's no cron job, no LaunchAgent, no extra moving
parts.

Disable updates per-shell:

```sh
export CLAUDE_STATUSLINE_NO_UPDATE=1
```

Force a check now:

```sh
rm -f /tmp/.claude-statusline-update
```

## Customize

The Opus-1M highlight rule is hardcoded — if you want a different default model, fork
and edit this block in `statusline.sh`:

```sh
if echo "$_MODEL_LOWER" | grep -qi "opus" && echo "$_MODEL_LOWER" | grep -qi "1m"; then
  MODEL_COLOR="$DIM"
else
  MODEL_COLOR="$BOLD_RED"
fi
```

## Manual install

If you don't want to pipe `curl` to `sh`:

```sh
git clone https://github.com/Serdnaley/claude-statusline.git
cp claude-statusline/statusline.sh ~/.claude/statusline.sh
chmod +x ~/.claude/statusline.sh
```

Then add to `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "bash /Users/YOU/.claude/statusline.sh"
  }
}
```

## Uninstall

```sh
rm ~/.claude/statusline.sh /tmp/.claude-statusline-update
mv ~/.claude/settings.json.bak ~/.claude/settings.json   # if you used the installer
```

## Regenerating the screenshots

The PNGs in [DEMO.md](DEMO.md) are rendered from the live script with realistic JSON
payloads, so they update automatically when the script's rendering changes. Run:

```sh
pip install pillow
./previews/generate.sh
```

`previews/generate.sh` pipes a handful of fixture inputs through `statusline.sh` and
calls `previews/render.py` to convert the ANSI escape stream into a terminal-styled
PNG.
