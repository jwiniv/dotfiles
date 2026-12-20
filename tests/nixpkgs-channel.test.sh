#!/usr/bin/env bash
# Behaviour tests for the nixpkgs input this flake tracks.
#
# The property under test is not which branch name appears in flake.nix. It is
# the thing the user actually feels: a routine ./rebuild.sh is served from the
# binary cache instead of compiling packages locally. So both checks ask the
# systems that really decide that, rather than reading the config as text:
#
# - channels.nixos.org, which only advances a channel pointer once Hydra has
#   built its release-critical jobs and pushed the results to cache.nixos.org.
#   A plain release branch has no channel and therefore no such guarantee;
# - cache.nixos.org, which is queried for the exact store paths this flake
#   evaluates to. A path with no substitute there is a path nix compiles.
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

dotfiles_test_parse_args "$@"

# GET a URL, printing the body, and return non-zero on any non-2xx status.
fetch() { curl -sfL --max-time 30 "$1"; }

# Ask cache.nixos.org whether it can serve a prebuilt copy of a /nix/store
# path. Returns 0 when it can (200), 1 when it says it cannot (404), and 2 when
# there was no answer to go by: curl failed, timed out, or got another status.
cache_lookup() {
  local hash code
  hash=$(basename "$1" | cut -d- -f1)
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 30 \
    "https://cache.nixos.org/$hash.narinfo") || return 2
  case $code in
    200) return 0 ;;
    404) return 1 ;;
    *) return 2 ;;
  esac
}

# --- the tracked ref must be a real, Hydra-verified channel -------------------
#
# flake.lock is the pinned, machine-consumed artifact that records which ref
# `nix flake update` follows, so it is parsed as JSON rather than scanned. What
# the check asserts is external: that channels.nixos.org publishes a revision
# for that ref. `release-26.11` does not have one - it is just a git branch
# that advances ahead of the channel's builds - which is exactly the state that
# used to send ./rebuild.sh off to compile.

test_nixpkgs_input_tracks_a_published_channel() {
  local ref rev
  if ! command -v node >/dev/null 2>&1; then
    skip "nixpkgs channel check (node not found)"
    return 0
  fi
  if ! fetch https://channels.nixos.org/ >/dev/null 2>&1; then
    skip "nixpkgs channel check (channels.nixos.org unreachable)"
    return 0
  fi

  ref=$(node -e '
    const fs = require("fs");
    const lock = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    const nixpkgs = lock.nodes[lock.nodes.root.inputs.nixpkgs];
    const ref = nixpkgs && nixpkgs.original && nixpkgs.original.ref;
    if (!ref) { console.error("flake.lock pins no nixpkgs ref"); process.exit(1); }
    process.stdout.write(ref);
  ' "$ROOT/flake.lock") || fail "could not read the tracked nixpkgs ref from flake.lock"

  rev=$(fetch "https://channels.nixos.org/$ref/git-revision") \
    || fail "nixpkgs tracks '$ref', which publishes no channel revision: a rebuild can land on a commit Hydra has not built, and nix falls back to compiling locally"

  case $rev in
    [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]*)
      : ;;
    *) fail "channel '$ref' did not publish a commit revision (got: $rev)" ;;
  esac

  pass "nixpkgs: tracked ref '$ref' is a published channel (cache-verified at $rev)"
}

# --- everything nixpkgs supplies must come prebuilt ---------------------------
#
# The point of tracking a channel is that a rebuild fetches instead of
# compiles. This evaluates the flake - nix itself, on this machine's real host
# platform - down to the store paths the configuration installs, keeps the ones
# nixpkgs defines (Home Manager's own generated derivations are config-local
# and are never in any cache), and asks cache.nixos.org for each. The
# channel cannot vouch for this alone: since 26.11 there is no Darwin-specific
# one, and `nixpkgs-26.11` waits only for a set of release-critical builds
# across all platforms, not for every package this configuration installs.

test_nixpkgs_supplied_packages_are_all_prebuilt() {
  local paths path result missing=0 unanswered=0 in_a_row=0 count=0 total
  if ! command -v nix >/dev/null 2>&1; then
    skip "binary cache coverage of the installed packages (nix not found)"
    return 0
  fi
  if ! curl -sf --max-time 30 -o /dev/null https://cache.nixos.org/nix-cache-info; then
    skip "binary cache coverage of the installed packages (cache.nixos.org unreachable)"
    return 0
  fi

  # meta.position points at the file that defines a package, so a prefix of the
  # nixpkgs source tree is what identifies a package as coming from nixpkgs.
  paths=$(nix eval --raw --no-write-lock-file --apply 'cfg:
    let
      src = toString cfg.pkgs.path;
      installed = builtins.concatMap (u: u.home.packages)
        (builtins.attrValues cfg.config.home-manager.users);
      fromNixpkgs = builtins.filter
        (p: builtins.substring 0 (builtins.stringLength src) (p.meta.position or "") == src)
        installed;
    in builtins.concatStringsSep "\n" (map (p: p.outPath) fromNixpkgs)' \
    "$ROOT#darwinConfigurations.mac" 2>/dev/null) \
    || fail "could not evaluate the installed package set from the flake"
  [ -n "$paths" ] || fail "the flake evaluated no nixpkgs-supplied packages"

  total=$(printf '%s\n' "$paths" | wc -l | tr -d ' ')
  for path in $paths; do
    count=$((count + 1))
    result=0
    cache_lookup "$path" || result=$?
    case $result in
      0) in_a_row=0 ;;
      1)
        in_a_row=0
        printf 'no substitute: %s\n' "$path" >&2
        missing=$((missing + 1))
        ;;
      *)
        printf 'no answer from the cache: %s\n' "$path" >&2
        unanswered=$((unanswered + 1))
        in_a_row=$((in_a_row + 1))
        # The cache has stopped answering: every further lookup would only
        # wait out its own timeout.
        [ "$in_a_row" -lt 3 ] || break
        ;;
    esac
  done

  [ "$missing" -eq 0 ] \
    || fail "$missing of $total nixpkgs packages have no prebuilt substitute, so ./rebuild.sh would compile them locally"
  if [ "$unanswered" -gt 0 ] || [ "$count" -lt "$total" ]; then
    skip "binary cache coverage of the installed packages (cache.nixos.org did not answer for $unanswered package(s), $((total - count)) not asked)"
    return 0
  fi

  pass "nixpkgs: all $total nixpkgs-supplied packages are prebuilt in the binary cache"
}

# --- a cache that did not answer is not a missing build -----------------------
#
# The check above runs unmodified against a fake `nix` that evaluates to a
# fixed set of store paths and a fake `curl` that answers each narinfo request
# from a table, so every outcome cache.nixos.org can give is exercised without
# the network: a hit, a confirmed miss, an error status and a timeout.

TMP_ROOT=$(dotfiles_test_tmproot dotfiles-nixpkgs-channel)

# Run the cache-coverage check against fakes and echo the case's folder.
#   $1: one "<hash> <answer>" line per installed package, the answer being an
#       HTTP status or "timeout".
# Leaves the check's output in <case>/out and every URL curl was asked for in
# <case>/calls.log.
run_cache_check() {
  local sb
  sb=$(mktemp -d "$TMP_ROOT/case.XXXXXX") || fail "could not create a case folder"
  mkdir -p "$sb/bin"
  printf '%s\n' "$1" >"$sb/answers"
  awk '{ print "/nix/store/" $1 "-pkg" }' "$sb/answers" >"$sb/paths"

  cat >"$sb/bin/nix" <<SHIM
#!/bin/sh
cat "$sb/paths"
SHIM

  # Real curl on a timeout exits 28 and writes 000 for %{http_code}; on an
  # error status it exits 0 unless -f asked it to fail, which is exit 22.
  cat >"$sb/bin/curl" <<SHIM
#!/bin/sh
for arg; do url=\$arg; done
echo "\$url" >>"$sb/calls.log"
case \$url in
  */nix-cache-info) answer=200 ;;
  *) hash=\${url##*/}; answer=\$(sed -n "s/^\${hash%.narinfo} //p" "$sb/answers") ;;
esac
case " \$* " in *" -w "*) write=1 ;; *) write= ;; esac
if [ "\$answer" = timeout ]; then
  [ -z "\$write" ] || printf 000
  exit 28
fi
[ -z "\$write" ] || printf '%s' "\$answer"
case " \$* " in
  *" -sf"*|*" -f "*) [ "\$answer" -lt 400 ] || exit 22 ;;
esac
exit 0
SHIM
  chmod +x "$sb/bin/nix" "$sb/bin/curl"

  ( PATH="$sb/bin:$PATH"; test_nixpkgs_supplied_packages_are_all_prebuilt ) >"$sb/out" 2>&1
  printf '%s\n' "$sb"
}

test_cache_check_tells_a_miss_from_no_answer() {
  local sb out lookups

  sb=$(run_cache_check "$(printf 'hit1 200\nhit2 200')")
  out=$(cat "$sb/out")
  assert_contains "$out" "ok - nixpkgs: all 2 nixpkgs-supplied packages are prebuilt" \
    "two cache hits did not pass: $out"
  assert_not_contains "$out" "not ok" "two cache hits failed: $out"

  sb=$(run_cache_check "$(printf 'hit1 200\nmiss1 404')")
  out=$(cat "$sb/out")
  assert_contains "$out" "not ok - 1 of 2 nixpkgs packages have no prebuilt substitute" \
    "a 404 from the cache did not fail the check: $out"
  assert_contains "$out" "no substitute: /nix/store/miss1-pkg" "the missing package was not named: $out"

  for answer in 503 timeout; do
    sb=$(run_cache_check "$(printf 'hit1 200\nunknown1 %s' "$answer")")
    out=$(cat "$sb/out")
    assert_not_contains "$out" "not ok" "a cache answer of $answer was reported as a missing build: $out"
    assert_not_contains "$out" "compile" "a cache answer of $answer led to advice about compiling: $out"
    assert_contains "$out" "skip - binary cache coverage of the installed packages" \
      "a cache answer of $answer was not reported as a check that could not run: $out"
  done

  # A confirmed miss still fails when another package went unanswered.
  sb=$(run_cache_check "$(printf 'miss1 404\nunknown1 503\nhit1 200')")
  out=$(cat "$sb/out")
  assert_contains "$out" "not ok - 1 of 3 nixpkgs packages have no prebuilt substitute" \
    "a 404 was not reported when another package went unanswered: $out"

  # A cache that stops answering is not waited on once per remaining package.
  sb=$(run_cache_check "$(printf 'hit1 200\n'; for i in 1 2 3 4 5 6 7 8 9 10; do printf 'down%s timeout\n' "$i"; done)")
  out=$(cat "$sb/out")
  lookups=$(grep -c '\.narinfo$' "$sb/calls.log")
  [ "$lookups" -lt 11 ] \
    || fail "the check asked the cache for all 11 packages after it stopped answering"
  assert_contains "$out" "skip - binary cache coverage of the installed packages" \
    "a cache that stopped answering was not reported as a check that could not run: $out"

  pass "nixpkgs: the cache check fails only on a confirmed miss and skips when the cache does not answer"
}

test_cache_check_tells_a_miss_from_no_answer
test_nixpkgs_input_tracks_a_published_channel
test_nixpkgs_supplied_packages_are_all_prebuilt

test_summary
