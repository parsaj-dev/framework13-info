# framework13-info

Builds an offline machine-context bundle for a Framework 13 running CachyOS /
Arch with Hyprland and [end-4/dots-hyprland](https://github.com/end-4/dots-hyprland)
("illogical-impulse") — intended as ground truth to hand to an LLM, or to read
yourself when something breaks.

One self-contained script. Everything it needs is embedded in it, including the
DeepWiki scraper, so `regenerate.sh` is the only file you actually have to keep.

This repo holds **only the generator**. Its output is deliberately split in two,
because the two halves are different kinds of thing.

## Output

| what | default location | why separate |
|---|---|---|
| `end4-wiki.md`, `end4-deepwiki.md`, `hyprland-wiki.md`, `sources/` | `${XDG_CACHE_HOME:-~/.cache}/framework13-info/` | a cache of other people's documentation. Regenerable from upstream, disposable, ~40MB with the clones. Don't version it. |
| `system-info.md`, `system-config/` (+ `LEGEND.md`) | `${XDG_DATA_HOME:-~/.local/share}/framework13-info/` | a dated snapshot of *your* machine. Point this inside a git repo you keep and config drift shows up as a diff. |

### What's in them

- **`system-info.md`** — kernel/OS, DMI + BIOS, battery health and cycle count,
  fastfetch, `hyprctl` version/monitors/devices/workspaces/binds/layers/plugins,
  env vars, lscpu, meminfo, GPU, disk usage, pacman explicit/AUR + flatpak
  lists, dots-hyprland install locations.
- **`system-config/LEGEND.md`** — the entry point. Maps every copied file back
  to its real path on disk, and lists what was absent or skipped.
- **`system-config/`** — verbatim copies. `home/config/<x>` is `~/.config/<x>`,
  `home/state/<x>` is `~/.local/state/<x>`, `etc/<x>` is `/etc/<x>`. Covers the
  Hyprland tree, illogical-impulse/quickshell, theming (matugen, Kvantum,
  gtk-3/4, kdeglobals), shells and terminals (fish, kitty, foot, starship),
  fuzzel, session/portal/systemd-user units, btop/cava/mimeapps, and the
  Framework-relevant `/etc` bits (modprobe.d, udev, grub/mkinitcpio,
  logind/sleep, tlp).

Every generated file carries a provenance header — an ISO timestamp and the
number of source files it was built from. Check it before trusting a claim
sourced from one of them.

## Configuring

Both paths come from the environment:

```bash
WIKI_OUT=/tmp/w MACHINE_OUT=/tmp/m ./regenerate.sh
```

For permanent settings, copy `config.env.example` to `config.env` and edit it.
`config.env` is gitignored, so your real directory layout never ends up in the
repo.

## Running it

```bash
./regenerate.sh              # asks whether to re-fetch sources
REFRESH=1 ./regenerate.sh    # non-interactive, re-fetch from upstream
REFRESH=0 ./regenerate.sh    # non-interactive, reuse local clones
```

`REFRESH=0` is the fast path: it rebuilds the system info and config snapshot
without re-cloning the wikis.

## Automation

A systemd **user** timer runs it weekly. The units use the `%h` specifier, so
they work for any user, but they do assume this repo is at `~/tweaks/framework13-info`
— adjust `WorkingDirectory` and `ExecStart` if yours lives elsewhere.

```bash
ln -sf "$PWD"/systemd/framework13-info.{service,timer} ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now framework13-info.timer

systemctl --user list-timers framework13-info.timer
journalctl --user -u framework13-info.service -n 50
```

`Persistent=true`, so a run missed while the machine was off happens at the next
boot rather than being skipped.

## A note on what gets copied

`~/.local/state/quickshell/user/ai/chats/` is deliberately skipped — it's a
rolling transcript of AI conversations, which is content rather than
configuration, and the snapshot is meant to be committable.

**Check the snapshot before you push it anywhere public.** The copy list is
config files, and on this machine a scan turned up no credentials — but that's a
property of one machine's dotfiles, not a guarantee about yours. If you add
paths to the copy list, re-check.

## Requirements

`bash`, `git`, `python3`, and the usual Arch userland. `fastfetch`, `hyprctl`,
`pacman`, and `flatpak` are used when present and skipped when not.
