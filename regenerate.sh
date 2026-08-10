#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# framework13-info / regenerate.sh
#
# Self-contained regenerator for the Claude project context bundle:
#
#   end4-wiki.md      - end-4/dots-hyprland wiki (English Astro docs)
#   end4-deepwiki.md  - end-4/dots-hyprland DeepWiki scrape
#   hyprland-wiki.md  - hyprwm/hyprland-wiki
#   system-info.md    - live system report (hardware, packages, hyprctl, ...)
#   system-config/    - verbatim copies of the machine's Hyprland + related
#                       configs, with LEGEND.md mapping every copy back to its
#                       real path on disk
#
# Everything lives under this script's directory. Sources are cloned/scraped
# into ./sources (safe to delete; it will be rebuilt). The DeepWiki scraper
# (sources/deepwiki/script.py) is embedded in this file and re-materialised
# automatically if missing, so this script is the only file you need to keep.
#
# Usage:
#   ./regenerate.sh            # asks whether to re-fetch sources
#   REFRESH=1 ./regenerate.sh  # non-interactive, re-fetch
#   REFRESH=0 ./regenerate.sh  # non-interactive, use local copies
# ---------------------------------------------------------------------------

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

# Optional local settings. Untracked, so a checkout of this repo never carries
# anyone's real directory layout. Anything the script reads from the
# environment can be set here instead; see config.env.example.
if [ -f "$ROOT/config.env" ]; then
    # shellcheck source=/dev/null
    . "$ROOT/config.env"
fi

# Output lives outside this repo, split by what the material actually is.
#
#   WIKI_OUT     upstream docs + their clones. A cache: regenerable from the
#                internet, disposable, never versioned.
#   MACHINE_OUT  this machine's own snapshot (system-info.md, system-config/).
#                Evidence, not cache. Point this at a directory you keep under
#                version control and a config drift shows up as a diff.
#
# Defaults follow the XDG basedir spec. Override in the environment, or in
# config.env, to put the output somewhere of your own.
WIKI_OUT="${WIKI_OUT:-${XDG_CACHE_HOME:-$HOME/.cache}/framework13-info}"
MACHINE_OUT="${MACHINE_OUT:-${XDG_DATA_HOME:-$HOME/.local/share}/framework13-info}"

SRC_DIR="$WIKI_OUT/sources"
DOTS_WIKI_DIR="$SRC_DIR/dots-hyprland-wiki"
HYPR_WIKI_DIR="$SRC_DIR/hyprland-wiki"
DEEPWIKI_DIR="$SRC_DIR/deepwiki"
DEEPWIKI_SCRIPT="$DEEPWIKI_DIR/script.py"
DEEPWIKI_OUT="$DEEPWIKI_DIR/dots-hyprland-deepwiki"

OUT_DIR="$WIKI_OUT"
CFG_DIR="$MACHINE_OUT/system-config"
LEGEND="$CFG_DIR/LEGEND.md"

DOTS_REPO="https://github.com/end-4/dots-hyprland-wiki.git"
HYPR_REPO="https://github.com/hyprwm/hyprland-wiki.git"

mkdir -p "$SRC_DIR" "$DEEPWIKI_DIR" "$WIKI_OUT" "$MACHINE_OUT"

log()  { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  ! %s\033[0m\n' "$*"; }

# ---------------------------------------------------------------------------
# 0. Re-materialise the embedded DeepWiki scraper if it is missing
# ---------------------------------------------------------------------------
write_deepwiki_script() {
    cat > "$DEEPWIKI_SCRIPT" <<'PYEOF'
#!/usr/bin/env python3
"""
Download an entire DeepWiki as markdown files.

deepwiki.com blocks server-side requests, so this script must be run
on your own machine (not a cloud server).

Usage:
    pip install requests beautifulsoup4
    python script.py --owner end-4 --repo dots-hyprland --out ./wiki
"""

import argparse
import re
import sys
import time
from pathlib import Path

try:
    import requests
    from bs4 import BeautifulSoup
except ImportError:
    print("Missing dependencies. Run:  pip install requests beautifulsoup4")
    sys.exit(1)


BASE = "https://deepwiki.com"

# Mimic a real browser as closely as possible
HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        "AppleWebKit/537.36 (KHTML, like Gecko) "
        "Chrome/124.0.0.0 Safari/537.36"
    ),
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8",
    "Accept-Language": "en-US,en;q=0.9",
    "Accept-Encoding": "gzip, deflate, br",
    "Connection": "keep-alive",
    "Upgrade-Insecure-Requests": "1",
    "Sec-Fetch-Dest": "document",
    "Sec-Fetch-Mode": "navigate",
    "Sec-Fetch-Site": "none",
    "Sec-Fetch-User": "?1",
}

# All known pages for end-4/dots-hyprland (from the sidebar)
# If scraping the sidebar fails, we fall back to this hardcoded list.
KNOWN_PAGES = [
    ("1-overview",                          "Overview"),
    ("2-installation-and-setup",            "Installation & Setup"),
    ("2.1-quick-start-guide",               "Quick Start Guide"),
    ("2.2-setup-script-and-subcommands",    "Setup Script & Subcommands"),
    ("2.3-file-deployment-system",          "File Deployment System"),
    ("2.4-distribution-specific-installation", "Distribution-Specific Installation"),
    ("2.4.1-arch-linux",                    "Arch Linux"),
    ("2.4.2-nix-and-home-manager",          "Nix & Home Manager"),
    ("2.4.3-gentoo-and-other-distributions","Gentoo & Other Distributions"),
    ("2.5-dependency-management",           "Dependency Management"),
    ("3-quickshell-ui-system",              "Quickshell UI System"),
    ("3.2-configuration-system",            "Configuration System"),
    ("3.3-state-persistence",               "State Persistence"),
    ("3.4-panel-families-overview",         "Panel Families Overview"),
    ("3.5-ii-panel-family",                 "ii Panel Family"),
    ("3.6-waffle-panel-family",             "Waffle Panel Family"),
    ("3.6.1-looks-system-and-theming",      "Looks System & Theming"),
    ("3.6.2-notification-system",           "Notification System"),
    ("3.8-ui-widgets-and-components",       "UI Widgets & Components"),
    ("3.9-settings-application",            "Settings Application"),
    ("3.10-background-widgets",             "Background Widgets"),
    ("3.11-region-selection-system",        "Region Selection System"),
    ("4-hyprland-configuration",            "Hyprland Configuration"),
    ("4.1-window-rules-and-layer-rules",    "Window Rules & Layer Rules"),
    ("4.2-keybindings",                     "Keybindings"),
    ("4.4-hyprland-quickshell-integration", "Hyprland-Quickshell Integration"),
    ("5.1-screen-recording",                "Screen Recording"),
    ("6-development-and-debugging",         "Development & Debugging"),
    ("6.1-diagnostic-tool",                 "Diagnostic Tool"),
    ("6.2-virtual-monitor-system",          "Virtual Monitor System"),
    ("6.3-experimental-merge-workflow",     "Experimental Merge Workflow"),
    ("6.4-dependency-checking",             "Dependency Checking"),
    ("6.5-shared-utility-library",          "Shared Utility Library"),
    ("7-package-management-and-cicd",       "Package Management & CI/CD"),
    ("7.1-arch-linux-packages",             "Arch Linux Packages"),
    ("7.2-nix-flake-and-derivations",       "Nix Flake & Derivations"),
    ("7.3-gentoo-ebuilds",                  "Gentoo Ebuilds"),
    ("7.4-fedora-support",                  "Fedora Support"),
    ("7.5-cicd-and-update-notifications",   "CI/CD & Update Notifications"),
    ("8-maintenance-and-troubleshooting",   "Maintenance & Troubleshooting"),
    ("8.1-updates-and-reinstallation",      "Updates & Reinstallation"),
    ("8.2-uninstallation-and-cleanup",      "Uninstallation & Cleanup"),
    ("8.3-state-management",                "State Management"),
    ("9-branding-and-assets",               "Branding & Assets"),
    ("10-glossary",                         "Glossary"),
]


def fetch(session, url):
    r = session.get(url, headers=HEADERS, timeout=30)
    r.raise_for_status()
    return BeautifulSoup(r.text, "html.parser")


def get_page_list_from_sidebar(soup, owner, repo):
    prefix = f"/{owner}/{repo}/"
    pages = []
    seen = set()
    for a in soup.find_all("a", href=True):
        href = a["href"]
        if href.startswith(prefix) and href not in seen:
            slug = href[len(prefix):]
            if slug and "/" not in slug:
                seen.add(href)
                pages.append({
                    "url": BASE + href,
                    "slug": slug,
                    "title": a.get_text(strip=True) or slug,
                })
    return pages


def extract_markdown(soup, title):
    lines = [f"# {title}\n"]

    article = (
        soup.find("article")
        or soup.find("main")
        or soup.find(id=re.compile(r"content|main|article", re.I))
        or soup.find(class_=re.compile(r"content|prose|markdown|article", re.I))
    )
    if not article:
        h1 = soup.find("h1")
        article = h1.parent if h1 else soup.body
    if not article:
        return "\n".join(lines) + "\n*(no content found)*\n"

    seen_text = set()
    for tag in article.find_all(
        ["h1", "h2", "h3", "h4", "h5", "h6",
         "p", "li", "pre", "table", "hr", "blockquote"]
    ):
        name = tag.name
        text = tag.get_text(separator=" ", strip=True)
        if text in seen_text and name == "p":
            continue
        seen_text.add(text)

        if name in ("h1", "h2", "h3", "h4", "h5", "h6"):
            level = int(name[1])
            lines.append(f"\n{'#' * level} {text}\n")
        elif name == "p":
            if text:
                lines.append(f"{text}\n")
        elif name == "li":
            if text:
                lines.append(f"- {text}")
        elif name == "pre":
            lines.append(f"\n```\n{tag.get_text()}\n```\n")
        elif name == "blockquote":
            for bline in text.splitlines():
                lines.append(f"> {bline}")
            lines.append("")
        elif name == "hr":
            lines.append("\n---\n")
        elif name == "table":
            rows = tag.find_all("tr")
            for i, row in enumerate(rows):
                cells = [td.get_text(strip=True) for td in row.find_all(["th", "td"])]
                lines.append("| " + " | ".join(cells) + " |")
                if i == 0:
                    lines.append("| " + " | ".join(["---"] * len(cells)) + " |")
            lines.append("")

    return "\n".join(lines)


def safe_filename(slug):
    return re.sub(r'[^\w\-.]', '_', slug).strip('_') or "page"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--owner", default="end-4")
    parser.add_argument("--repo",  default="dots-hyprland")
    parser.add_argument("--out",   default=None)
    parser.add_argument("--delay", type=float, default=2.0)
    args = parser.parse_args()

    out_dir = Path(args.out) if args.out else Path(f"{args.repo}-deepwiki")
    out_dir.mkdir(parents=True, exist_ok=True)

    print(f"\n{'='*60}")
    print(f"  DeepWiki scraper  -  {args.owner}/{args.repo}")
    print(f"  Output : {out_dir.resolve()}")
    print(f"{'='*60}\n")

    session = requests.Session()
    root_url = f"{BASE}/{args.owner}/{args.repo}"

    # Try to get the page list dynamically; fall back to hardcoded list
    pages = []
    print(f"  Fetching root page to discover sidebar links ...")
    try:
        soup = fetch(session, root_url)
        pages = get_page_list_from_sidebar(soup, args.owner, args.repo)
        print(f"  Found {len(pages)} pages in sidebar.\n")
    except requests.HTTPError as e:
        if e.response.status_code == 403:
            print(f"  Server returned 403 (bot protection). Using hardcoded page list.\n")
        else:
            print(f"  HTTP error: {e}. Using hardcoded page list.\n")
    except Exception as e:
        print(f"  Error: {e}. Using hardcoded page list.\n")

    if not pages:
        pages = [
            {
                "url": f"{BASE}/{args.owner}/{args.repo}/{slug}",
                "slug": slug,
                "title": title,
            }
            for slug, title in KNOWN_PAGES
        ]
        print(f"  Using {len(pages)} hardcoded pages.\n")

    # Download each page
    saved = []
    for i, page in enumerate(pages, 1):
        print(f"  [{i:02d}/{len(pages)}] {page['title']}")
        try:
            psoup = fetch(session, page["url"])
            h1 = psoup.find("h1")
            title = h1.get_text(strip=True) if h1 else page["title"]
            content = extract_markdown(psoup, title)
            fname = f"{i:02d}_{safe_filename(page['slug'])}.md"
            fpath = out_dir / fname
            fpath.write_text(content, encoding="utf-8")
            print(f"         -> {fname}  ({len(content):,} chars)")
            saved.append((page, fpath))
        except Exception as e:
            print(f"         FAILED: {e}")
            saved.append((page, None))

        if i < len(pages):
            time.sleep(args.delay)

    # Write index
    ok = sum(1 for _, f in saved if f)
    index = [
        f"# DeepWiki - {args.owner}/{args.repo}\n",
        f"Downloaded {ok} of {len(pages)} pages.\n\n## Pages\n",
    ]
    for i, (page, fpath) in enumerate(saved, 1):
        if fpath:
            index.append(f"{i}. [{page['title']}]({fpath.name})")
        else:
            index.append(f"{i}. ~~{page['title']}~~ *(failed)*")
    (out_dir / "INDEX.md").write_text("\n".join(index), encoding="utf-8")

    print(f"\n{'='*60}")
    print(f"  Done! {ok}/{len(pages)} pages saved to: {out_dir.resolve()}")
    print(f"  Open INDEX.md to navigate.")
    print(f"{'='*60}\n")


if __name__ == "__main__":
    main()
PYEOF
    chmod +x "$DEEPWIKI_SCRIPT"
}

if [ ! -f "$DEEPWIKI_SCRIPT" ]; then
    log "Restoring embedded DeepWiki scraper -> $DEEPWIKI_SCRIPT"
    write_deepwiki_script
fi

# ---------------------------------------------------------------------------
# Ask whether to refresh sources before regenerating the bundles.
# Default: yes. Override non-interactively with REFRESH=1 or REFRESH=0.
# ---------------------------------------------------------------------------
if [ -n "${REFRESH:-}" ]; then
    case "$REFRESH" in
        1|y|Y|yes|YES|true) REFRESH_SOURCES=1 ;;
        *)                  REFRESH_SOURCES=0 ;;
    esac
elif [ -t 0 ] || [ -r /dev/tty ]; then
    printf 'Re-fetch the two wikis and re-run the DeepWiki scrape? [Y/n] '
    read -r _ans </dev/tty || _ans=""
    case "$_ans" in
        n|N|no|NO) REFRESH_SOURCES=0 ;;
        *)         REFRESH_SOURCES=1 ;;
    esac
else
    REFRESH_SOURCES=1
fi

# ---------------------------------------------------------------------------
# 1. Refresh the cloned wikis (pull if present, otherwise clone)
# ---------------------------------------------------------------------------
refresh_repo() {
    local dir="$1" url="$2"
    if [ -d "$dir/.git" ]; then
        log "Updating $(basename "$dir")"
        git -C "$dir" fetch --depth=1 origin
        local branch
        branch="$(git -C "$dir" symbolic-ref --short HEAD 2>/dev/null || echo main)"
        git -C "$dir" reset --hard "origin/$branch"
    else
        log "Cloning $(basename "$dir")"
        rm -rf "$dir"
        git clone --depth=1 "$url" "$dir"
    fi
}

if [ "$REFRESH_SOURCES" = 1 ]; then
    refresh_repo "$DOTS_WIKI_DIR" "$DOTS_REPO"
    refresh_repo "$HYPR_WIKI_DIR" "$HYPR_REPO"

    log "Re-downloading DeepWiki pages for end-4/dots-hyprland"
    rm -rf "$DEEPWIKI_OUT"
    ( cd "$DEEPWIKI_DIR" && python3 "$DEEPWIKI_SCRIPT" \
        --owner end-4 --repo dots-hyprland --out "$DEEPWIKI_OUT" )
else
    log "Skipping source refresh (using existing local copies)"
    # Clone anything that is missing entirely - otherwise the bundles below fail.
    [ -d "$DOTS_WIKI_DIR" ] || refresh_repo "$DOTS_WIKI_DIR" "$DOTS_REPO"
    [ -d "$HYPR_WIKI_DIR" ] || refresh_repo "$HYPR_WIKI_DIR" "$HYPR_REPO"
    if [ ! -d "$DEEPWIKI_OUT" ]; then
        log "DeepWiki output missing - scraping it now"
        ( cd "$DEEPWIKI_DIR" && python3 "$DEEPWIKI_SCRIPT" \
            --owner end-4 --repo dots-hyprland --out "$DEEPWIKI_OUT" )
    fi
fi

# ---------------------------------------------------------------------------
# 2. Generate the 3 wiki bundles
# ---------------------------------------------------------------------------

# Concatenate a sorted list of files into a single markdown bundle.
# Each file gets a header naming its source path (relative to $ROOT).
bundle_files() {
    local out="$1" title="$2"; shift 2
    {
        printf '# %s\n\n' "$title"
        printf '_Generated: %s_\n\n' "$(date -Iseconds)"
        printf '_Source files: %d_\n\n' "$#"
        printf -- '---\n\n'
        for f in "$@"; do
            local rel="${f#$ROOT/}"
            printf '\n\n<!-- ============================================ -->\n'
            printf '## File: `%s`\n\n' "$rel"
            cat "$f"
            printf '\n'
        done
    } > "$out"
    printf '  -> %s  (%s)\n' "$out" "$(du -h "$out" | cut -f1)"
}

log "Generating end4-wiki.md (English Astro docs)"
mapfile -t DOTS_FILES < <(
    find "$DOTS_WIKI_DIR/src/content/docs/en" -type f \( -name '*.md' -o -name '*.mdx' \) | sort
)
bundle_files "$OUT_DIR/end4-wiki.md" \
    "end-4 / dots-hyprland Wiki (English)" \
    "${DOTS_FILES[@]}"

log "Generating end4-deepwiki.md"
mapfile -t DW_FILES < <(
    find "$DEEPWIKI_OUT" -maxdepth 1 -type f -name '*.md' ! -name 'INDEX.md' | sort
)
bundle_files "$OUT_DIR/end4-deepwiki.md" \
    "end-4 / dots-hyprland DeepWiki" \
    "${DW_FILES[@]}"

log "Generating hyprland-wiki.md"
mapfile -t HYPR_FILES < <(
    find "$HYPR_WIKI_DIR/content" -type f -name '*.md' | sort
)
bundle_files "$OUT_DIR/hyprland-wiki.md" \
    "Hyprland Wiki" \
    "${HYPR_FILES[@]}"

# ---------------------------------------------------------------------------
# 3. System info
# ---------------------------------------------------------------------------
log "Generating system-info.md"
SYSINFO="$MACHINE_OUT/system-info.md"

# Run a command if it exists, capture output (or note "not installed").
section() {
    local title="$1"; shift
    printf '\n## %s\n\n' "$title"
    if command -v "$1" >/dev/null 2>&1; then
        printf '`$ %s`\n\n```\n' "$*"
        "$@" 2>&1 || true
        printf '```\n'
    else
        printf '_(%s not installed)_\n' "$1"
    fi
}

{
    printf '# System Info\n\n'
    printf '_Generated: %s_\n' "$(date -Iseconds)"
    printf '_Host: %s  User: %s_\n' "$(hostname)" "$USER"

    printf '\n## Kernel / OS\n\n```\n'
    uname -a
    printf '```\n'
    if [ -r /etc/os-release ]; then
        printf '\n### /etc/os-release\n\n```\n'
        cat /etc/os-release
        printf '```\n'
    fi

    printf '\n## Machine / firmware (Framework 13)\n\n```\n'
    for f in product_name product_version sys_vendor board_name bios_version bios_date; do
        [ -r "/sys/class/dmi/id/$f" ] && printf '%-16s %s\n' "$f:" "$(cat "/sys/class/dmi/id/$f")"
    done
    printf '```\n'

    printf '\n## Battery / power\n\n```\n'
    for b in /sys/class/power_supply/*/; do
        [ -r "$b/uevent" ] || continue
        printf -- '--- %s\n' "$b"
        grep -E 'POWER_SUPPLY_(NAME|TYPE|STATUS|CAPACITY|CYCLE_COUNT|ENERGY_FULL|ENERGY_FULL_DESIGN|MANUFACTURER|MODEL_NAME)=' "$b/uevent" || true
    done
    printf '```\n'

    section "fastfetch"   fastfetch --pipe --logo none
    section "Hyprland version" hyprctl version
    section "Hyprland monitors" hyprctl monitors
    section "Hyprland devices"  hyprctl devices
    section "Hyprland workspaces" hyprctl workspaces
    section "Hyprland active workspace rules" hyprctl workspacerules
    section "Hyprland binds (excerpt)" hyprctl binds
    section "Hyprland layers" hyprctl layers
    section "Hyprland plugins" hyprctl plugin list

    printf '\n## Environment (selected)\n\n```\n'
    env | grep -E '^(XDG_|HYPR|WAYLAND|QT_|GTK_|GDK_|MOZ_|EDITOR|SHELL|TERM|LANG|LC_)' | sort || true
    printf '```\n'

    printf '\n## CPU / Memory\n\n'
    if command -v lscpu >/dev/null; then
        printf '### lscpu\n\n```\n'; lscpu; printf '```\n'
    fi
    printf '\n### /proc/meminfo (head)\n\n```\n'
    head -n 5 /proc/meminfo
    printf '```\n'

    printf '\n## GPU (lspci)\n\n```\n'
    lspci 2>/dev/null | grep -Ei 'vga|3d|display' || echo "(lspci unavailable)"
    printf '```\n'

    section "Disk usage" df -hT -x tmpfs -x devtmpfs

    # Package managers - user uses paru (AUR helper, pacman DB) + flatpak
    printf '\n## Installed packages\n\n'
    if command -v pacman >/dev/null; then
        printf '### pacman/paru - relevant (filtered)\n\n```\n'
        pacman -Qq 2>/dev/null \
          | grep -Ei '^(hyprland|hypr|xdg-desktop-portal|wayland|wlroots|quickshell|ags|swww|wofi|rofi|fuzzel|dunst|mako|swaync|waybar|kitty|foot|alacritty|fish|zsh|bash|pipewire|wireplumber|sddm|greetd|tuigreet|fastfetch|neofetch|nvidia|mesa|vulkan)' \
          || true
        printf '```\n'
        printf '\n### pacman/paru - AUR / foreign packages (`pacman -Qmq`)\n\n```\n'
        pacman -Qmq 2>/dev/null || true
        printf '```\n'
        printf '\n### pacman/paru - explicitly installed (`pacman -Qeq`)\n\n```\n'
        pacman -Qeq 2>/dev/null || true
        printf '```\n'
    fi
    if command -v flatpak >/dev/null; then
        printf '\n### flatpak apps\n\n```\n'
        flatpak list --app --columns=application,version,branch,origin 2>/dev/null || true
        printf '```\n'
        printf '\n### flatpak runtimes\n\n```\n'
        flatpak list --runtime --columns=application,version,branch,origin 2>/dev/null || true
        printf '```\n'
    fi
    if ! command -v pacman >/dev/null && ! command -v flatpak >/dev/null; then
        printf '_(no supported package manager found)_\n'
    fi

    printf '\n## Hyprland config files (paths only)\n\n```\n'
    if [ -d "$HOME/.config/hypr" ]; then
        find "$HOME/.config/hypr" -maxdepth 3 -type f | sort
    else
        echo "(no ~/.config/hypr directory)"
    fi
    printf '```\n'
    printf '\n_Full contents of these files are copied under `system-config/` - see `system-config/LEGEND.md`._\n'

    printf '\n## dots-hyprland install location (if present)\n\n```\n'
    for p in "$HOME/.config/quickshell" "$HOME/.config/ags" "$HOME/.local/state/quickshell"; do
        [ -e "$p" ] && echo "exists: $p" || echo "missing: $p"
    done
    printf '```\n'
} > "$SYSINFO"

printf '  -> %s  (%s)\n' "$SYSINFO" "$(du -h "$SYSINFO" | cut -f1)"

# ---------------------------------------------------------------------------
# 4. system-config/ - verbatim config copies + LEGEND.md
# ---------------------------------------------------------------------------
log "Generating system-config/ (config copies + legend)"

rm -rf "$CFG_DIR"
mkdir -p "$CFG_DIR"

MAX_BYTES=$((512 * 1024))          # skip anything larger than this
SKIPPED_LOG="$(mktemp)"
trap 'rm -f "$SKIPPED_LOG"' EXIT

# Filenames that may hold credentials - never copied.
SECRET_RE='(^|/)(\.git-credentials|.*\.(key|pem|p12|pfx|gpg|kdbx)|.*(secret|token|password|credential|api[-_]?key).*)$'

# copy_tree <source dir> <dest subdir> [find-extra-args...]
# Copies regular files preserving relative layout, skipping secrets,
# binaries and oversized files. Records everything in the legend.
copy_tree() {
    local src="$1" dest="$2"; shift 2
    if [ ! -d "$src" ]; then
        printf '| _(missing)_ | `%s` | not present on this system |\n' "$src" >> "$LEGEND.rows"
        return
    fi
    local count=0 skipped=0 f rel out
    while IFS= read -r -d '' f; do
        rel="${f#$src/}"
        if printf '%s' "$rel" | grep -Eqi "$SECRET_RE"; then
            printf '  secret-skip: %s\n' "$f" >> "$SKIPPED_LOG"; skipped=$((skipped+1)); continue
        fi
        if [ "$(stat -c %s "$f" 2>/dev/null || echo 0)" -gt "$MAX_BYTES" ]; then
            printf '  too-large:   %s\n' "$f" >> "$SKIPPED_LOG"; skipped=$((skipped+1)); continue
        fi
        if ! grep -Iq . "$f" 2>/dev/null; then
            printf '  binary-skip: %s\n' "$f" >> "$SKIPPED_LOG"; skipped=$((skipped+1)); continue
        fi
        out="$CFG_DIR/$dest/$rel"
        mkdir -p "$(dirname "$out")"
        cp -f "$f" "$out" 2>/dev/null || { skipped=$((skipped+1)); continue; }
        count=$((count+1))
    done < <(find "$src" -type f \
        -not -path '*/.git/*' -not -path '*/.venv/*' -not -path '*/venv/*' \
        -not -path '*/site-packages/*' -not -path '*/node_modules/*' \
        -not -path '*/__pycache__/*' -not -path '*/.cache/*' \
        -not -name '*.svg' -not -name '*.qml' \
        "$@" -print0 2>/dev/null)
    printf '| `system-config/%s/` | `%s` | %d file(s) copied%s |\n' \
        "$dest" "$src" "$count" \
        "$( [ "$skipped" -gt 0 ] && printf ', %d skipped (binary/large/secret)' "$skipped" )" \
        >> "$LEGEND.rows"
    printf '  %-34s %3d files\n' "$dest" "$count"
}

# copy_file <source file> <dest relative path>
copy_file() {
    local src="$1" dest="$2"
    if [ ! -f "$src" ] || [ ! -r "$src" ]; then
        printf '| _(missing)_ | `%s` | not present / not readable |\n' "$src" >> "$LEGEND.rows"
        return
    fi
    mkdir -p "$(dirname "$CFG_DIR/$dest")"
    if cp -f "$src" "$CFG_DIR/$dest" 2>/dev/null; then
        printf '| `system-config/%s` | `%s` | |\n' "$dest" "$src" >> "$LEGEND.rows"
    else
        printf '| _(unreadable)_ | `%s` | copy failed (permissions?) |\n' "$src" >> "$LEGEND.rows"
    fi
}

: > "$LEGEND.rows"

# --- Hyprland + compositor ------------------------------------------------
copy_tree "$HOME/.config/hypr"               "home/config/hypr"

# --- dots-hyprland (illogical-impulse / quickshell) -----------------------
copy_tree "$HOME/.config/illogical-impulse"  "home/config/illogical-impulse"
# Quickshell is mostly upstream QML (thousands of files); copy only the
# config-shaped files and record the full tree separately.
copy_tree "$HOME/.config/quickshell"         "home/config/quickshell" \
    \( -name '*.json' -o -name '*.conf' -o -name '*.toml' -o -name '*.ini' -o -name '*.txt' \)
if [ -d "$HOME/.config/quickshell" ]; then
    ( cd "$HOME/.config/quickshell" && find . -type f | sort ) \
        > "$CFG_DIR/home/config/quickshell/FULL-FILE-LIST.txt"
    printf '| `system-config/home/config/quickshell/FULL-FILE-LIST.txt` | `%s` | file listing only (QML/assets not copied) |\n' \
        "$HOME/.config/quickshell" >> "$LEGEND.rows"
fi
copy_tree "$HOME/.local/state/quickshell"    "home/state/quickshell" \
    \( -name '*.json' -o -name '*.conf' -o -name '*.txt' -o -name '*.ini' \)
# The AI chat transcripts under state/ are conversation content, not config,
# and this snapshot is committed to a git repo. Drop them.
rm -rf "$CFG_DIR/home/state/quickshell/user/ai/chats"

# --- theming / colors -----------------------------------------------------
copy_tree "$HOME/.config/matugen"            "home/config/matugen"
copy_tree "$HOME/.config/Kvantum"            "home/config/Kvantum"
copy_tree "$HOME/.config/gtk-3.0"            "home/config/gtk-3.0"
copy_tree "$HOME/.config/gtk-4.0"            "home/config/gtk-4.0"
copy_file "$HOME/.config/kdeglobals"         "home/config/kdeglobals"
copy_file "$HOME/.gtkrc-2.0"                 "home/gtkrc-2.0"
copy_tree "$HOME/.config/kde-material-you-colors" "home/config/kde-material-you-colors"

# --- terminals / shell ----------------------------------------------------
copy_tree "$HOME/.config/fish"               "home/config/fish"
copy_tree "$HOME/.config/kitty"              "home/config/kitty"
copy_tree "$HOME/.config/foot"               "home/config/foot"
copy_file "$HOME/.config/starship.toml"      "home/config/starship.toml"
copy_file "$HOME/.bashrc"                    "home/bashrc"
copy_file "$HOME/.bash_profile"              "home/bash_profile"
copy_file "$HOME/.zshrc"                     "home/zshrc"
copy_file "$HOME/.profile"                   "home/profile"

# --- launchers / bars / notifications -------------------------------------
copy_tree "$HOME/.config/fuzzel"             "home/config/fuzzel"
copy_tree "$HOME/.config/rofi"               "home/config/rofi"
copy_tree "$HOME/.config/wofi"               "home/config/wofi"
copy_tree "$HOME/.config/waybar"             "home/config/waybar"
copy_tree "$HOME/.config/swaync"             "home/config/swaync"
copy_tree "$HOME/.config/dunst"              "home/config/dunst"
copy_tree "$HOME/.config/mako"               "home/config/mako"

# --- misc desktop / session -----------------------------------------------
copy_tree "$HOME/.config/uwsm"               "home/config/uwsm"
copy_tree "$HOME/.config/environment.d"      "home/config/environment.d"
copy_tree "$HOME/.config/systemd/user"       "home/config/systemd-user"
copy_tree "$HOME/.config/xdg-desktop-portal" "home/config/xdg-desktop-portal"
copy_tree "$HOME/.config/wireplumber"        "home/config/wireplumber"
copy_tree "$HOME/.config/btop"               "home/config/btop"
copy_tree "$HOME/.config/cava"               "home/config/cava"
copy_tree "$HOME/.config/autostart"          "home/config/autostart"
copy_file "$HOME/.config/mimeapps.list"      "home/config/mimeapps.list"
copy_file "$HOME/.config/user-dirs.dirs"     "home/config/user-dirs.dirs"

# --- system-level bits that matter on a Framework 13 ----------------------
copy_file "/etc/environment"                 "etc/environment"
copy_file "/etc/default/grub"                "etc/default-grub"
copy_file "/etc/mkinitcpio.conf"             "etc/mkinitcpio.conf"
copy_file "/etc/systemd/logind.conf"         "etc/systemd-logind.conf"
copy_file "/etc/systemd/sleep.conf"          "etc/systemd-sleep.conf"
copy_file "/etc/tlp.conf"                    "etc/tlp.conf"
copy_tree "/etc/modprobe.d"                  "etc/modprobe.d"
copy_tree "/etc/udev/rules.d"                "etc/udev-rules.d"
copy_tree "/etc/X11/xorg.conf.d"             "etc/X11-xorg.conf.d"
copy_tree "/etc/sddm.conf.d"                 "etc/sddm.conf.d"
copy_tree "/etc/greetd"                      "etc/greetd"

# --- legend ---------------------------------------------------------------
{
    printf '# system-config - path legend\n\n'
    printf '_Generated: %s_\n' "$(date -Iseconds)"
    printf '_Host: %s  User: %s  HOME: %s_\n\n' "$(hostname)" "$USER" "$HOME"
    printf 'Every file under `system-config/` is a verbatim copy of a file on this\n'
    printf 'machine. The table below maps each copy back to where it actually lives.\n'
    printf 'To restore, copy the file back to the path in the "Real path" column.\n\n'
    printf 'Rules used when copying: binary files, files larger than %s KiB, and\n' "$((MAX_BYTES / 1024))"
    printf 'anything whose name looks credential-bearing (key/token/secret/password)\n'
    printf 'are skipped. Also excluded: `.git`, `.venv`/`site-packages`, `node_modules`,\n'
    printf '`__pycache__`, `.cache`, and `*.svg` / `*.qml` assets.\n\n'
    printf '| Copy location | Real path | Notes |\n'
    printf '| --- | --- | --- |\n'
    cat "$LEGEND.rows"
    printf '\n## Full file index\n\n```\n'
    ( cd "$CFG_DIR" && find . -type f ! -name 'LEGEND.md' | sort | sed 's|^\./||' )
    printf '```\n'
    if [ -s "$SKIPPED_LOG" ]; then
        printf '\n## Skipped files\n\n```\n'
        cat "$SKIPPED_LOG"
        printf '```\n'
    fi
} > "$LEGEND"
rm -f "$LEGEND.rows"

printf '  -> %s  (%s total)\n' "$CFG_DIR" "$(du -sh "$CFG_DIR" | cut -f1)"

log "Done."
printf '  wikis (cache)   : %s\n' "$WIKI_OUT"
printf '  machine snapshot: %s\n' "$MACHINE_OUT"
