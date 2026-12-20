#!/usr/bin/env bash
# Install a published zip: the latest real release (default), a named release, or the rolling
# `testing` prerelease. Behind `just install`.
# Usage: install-remote.sh [VERSION] [--testing] [--dry-run] [help]
# Anonymous: plain curl against github.com (no gh, no login, no API, no rate limit).
# Environment: UUID (required), GNOME_EXTENSIONS_DIR, RELEASE_REPO, CURL (the curl command, for tests),
# RETRY_WAIT (seconds between download attempts, default 3).
set -uo pipefail

repo=${RELEASE_REPO:-redcodeworks/gnome-shell-extension-desktop-nav}
curl=${CURL:-curl}
base=https://github.com/$repo
uuid=${UUID:?UUID is not set}
extdir=${GNOME_EXTENSIONS_DIR:-$HOME/.local/share/gnome-shell/extensions}
wait_s=${RETRY_WAIT:-3}
here=$(cd "$(dirname "$0")" && pwd)

usage() {
    cat <<USAGE
Usage: just install [VERSION] [--testing] [--dry-run]

Downloads a build of $repo, verifies its .sha256 file and unpacks it into
  $extdir/$uuid

  (no argument)  the latest release (the newest one that is not a prerelease)
  VERSION        that release, for example 0.1.1 or v0.1.1
  --testing      the latest testing build (the rolling 'testing' prerelease);
                 cannot be combined with VERSION
  --dry-run      download and verify into a temp directory, install nothing
  help           this text

Other route: just install-local builds the working tree instead of downloading.
Undo: just uninstall.   Needs: curl, unzip, jq (no GitHub account or gh).
USAGE
}

version= testing=0 dry=0
for a in "$@"; do
    case $a in
        help|--help|-h) usage; exit 0 ;;
        --dry-run) dry=1 ;;
        --testing) testing=1 ;;
        -*) echo "error: unknown option $a" >&2; usage >&2; exit 1 ;;
        *) [ -z "$version" ] || { echo "error: only one VERSION allowed" >&2; usage >&2; exit 1; }; version=$a ;;
    esac
done
if [ "$testing" = 1 ] && [ -n "$version" ]; then
    echo "error: --testing cannot be combined with a VERSION" >&2; usage >&2; exit 1
fi
if [ -n "$version" ] && ! [[ $version =~ ^v?[0-9A-Za-z.]+$ ]]; then
    echo "error: bad version '$version'" >&2; usage >&2; exit 1
fi
if [[ $version =~ \.rc[0-9]+$ ]]; then
    echo "error: $version is a testing build (release candidate), not a release; use: just install --testing" >&2; exit 1
fi

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

for tool in "$curl" unzip jq sha256sum; do
    command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool is not installed (needed: curl, unzip, jq)" >&2; exit 1; }
done

# fetch URL DEST OKCODES [-L]: up to 3 attempts. Returns 0 on success, 2 on HTTP 404 (no such release or
# asset), 1 on anything else (DNS, timeout, 5xx, ...); $reason says what failed, $redirect the Location.
reason= redirect=
fetch() {
    local url=$1 dest=$2 ok=$3 follow=${4:-} i out crc code
    for i in 1 2 3; do
        out=$("$curl" -sS ${follow:+"$follow"} --connect-timeout 15 --max-time 300 -o "$dest" \
              -w '%{http_code} %{redirect_url}' "$url" 2> "$tmp/err"); crc=$?
        code=${out%% *}; redirect=${out#* }
        if [ $crc = 0 ]; then
            [[ $code =~ ^($ok)$ ]] && return 0
            [ "$code" = 404 ] && return 2
            reason="HTTP $code from $url"
        else
            reason="curl failed (exit $crc): $(tr '\n' ' ' < "$tmp/err")"
        fi
        echo "attempt $i of 3 failed: $reason" >&2
        [ "$i" = 3 ] || sleep "$wait_s"
    done
    return 1
}

if [ "$testing" = 1 ]; then
    tag=testing
elif [ -n "$version" ]; then
    tag=v${version#v}
else
    # /releases/latest redirects to .../releases/tag/<newest non-prerelease, non-draft>; with no such
    # release it redirects to .../releases (or answers 404)
    fetch "$base/releases/latest" /dev/null '30[1237]'; rc=$?
    if [ $rc = 0 ] && [[ $redirect != */releases/tag/* ]]; then rc=2; fi
    if [ $rc = 2 ]; then
        echo "There is no release of $repo yet." >&2
        echo "Try the latest testing build: just install --testing" >&2
        echo "or build the working tree:    just install-local" >&2
        exit 1
    fi
    [ $rc = 0 ] || { echo "error: could not look up the latest release of $repo ($reason); re-run: just install" >&2; exit 1; }
    tag=${redirect##*/releases/tag/}; tag=${tag%%[?#/]*}
    [[ $tag =~ ^[0-9A-Za-z._-]+$ ]] || { echo "error: unexpected release tag '$tag' in the redirect" >&2; exit 1; }
fi

# asset names follow the release workflow: <uuid>.shell-extension.zip and <that>.sha256
name=$uuid.shell-extension.zip
for f in "$name" "$name.sha256"; do
    fetch "$base/releases/download/$tag/$f" "$tmp/$f" 200 -L; rc=$?
    if [ $rc = 2 ]; then
        if [ "$tag" = testing ]; then
            echo "error: there is no testing build yet (it is published after a push to the testing branch passes CI)" >&2
        else
            echo "error: release $tag of $repo, or its file $f, not found" >&2
        fi
        exit 1
    fi
    [ $rc = 0 ] || { echo "error: could not download $f of $tag from $repo ($reason); re-run: just install ${version:+$version }${testing:+--testing}" >&2; exit 1; }
done

zip=$tmp/$name
( cd "$tmp" && sha256sum -c "$name.sha256" >/dev/null 2>&1 ) || { echo "error: checksum mismatch, nothing installed" >&2; exit 1; }
sum=$(sha256sum "$zip" | cut -d' ' -f1)

new=$(unzip -p "$zip" metadata.json | jq -r '.["version-name"] // "?"')
cur= cursum=
[ -f "$extdir/$uuid/metadata.json" ] && cur=$(jq -r '.["version-name"] // "?"' "$extdir/$uuid/metadata.json")
[ -f "$extdir/.$uuid.zip-sha256" ] && cursum=$(cat "$extdir/.$uuid.zip-sha256")

if [ "$dry" = 1 ]; then
    echo "dry run: $tag verified (version-name $new, checksum ok, ${cur:+installed: $cur, }would unpack to $extdir/$uuid); nothing installed"
    exit 0
fi
if [ "$cur" = "$new" ] && [ "$cursum" = "$sum" ]; then
    echo "already installed: $tag, version $new, same zip in $extdir/$uuid (nothing to do)"
    exit 0
fi
"$here/install-zip.sh" "$zip" "$extdir" "$uuid" || exit 1
echo "Installed $tag, version $new (undo: just uninstall)"
