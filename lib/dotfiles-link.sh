#!/usr/bin/env bash
# lib/dotfiles-link.sh - the single definition of "point ~/.dotfiles at this repo".
#
# Sourced by bootstrap.sh and rebuild.sh. Both used to carry the same bare
# `ln -sfn "$DIR" ~/.dotfiles`, which silently does the wrong thing when
# ~/.dotfiles already exists as a real directory: -n only guards against an
# existing *symlink*, so against a directory ln happily creates the link
# *inside* it and exits 0. Keeping the logic here means the two scripts cannot
# drift apart again.
#
# Must stay bash 3.2 compatible - see AGENTS.md.

# Resolve a path to its physical location, or print nothing when it is not a
# directory we can enter (a regular file, a dangling link, an unreadable dir).
dotfiles_link_resolve() {
  ( cd "$1" 2>/dev/null && pwd -P ) 2>/dev/null || true
}

# Decide what ~/.dotfiles needs, without touching anything.
# Prints one of:
#   link     - it is absent, or a symlink we should (re)point at this repo
#   already  - it IS this repo, so there is nothing to link
# Returns 1 with an explanation on stderr when ~/.dotfiles is a real path that
# is not this repo, because every step after it would build the wrong tree.
#
# $1 is the repository root, already resolved with `pwd -P`.
dotfiles_link_check() {
  local repo_root=$1
  local link_path="$HOME/.dotfiles"
  local resolved_link

  if [ -L "$link_path" ] || [ ! -e "$link_path" ]; then
    echo link
    return 0
  fi

  # A real file or directory lives there. The one benign case is the most
  # natural install of all: the repo was cloned to ~/.dotfiles itself. Compare
  # resolved paths, so a symlink anywhere in either path cannot fool the check.
  resolved_link=$(dotfiles_link_resolve "$link_path")
  if [ -n "$resolved_link" ] && [ "$resolved_link" = "$repo_root" ]; then
    echo already
    return 0
  fi

  echo "ERROR: $link_path already exists and is not a symlink." >&2
  echo "       It is not this repository, which is at:" >&2
  echo "         $repo_root" >&2
  echo "       Refusing to continue: every step after this one points at" >&2
  echo "       ~/.dotfiles and would build the wrong tree." >&2
  echo "       Move that path aside, or re-run this script from inside it." >&2
  return 1
}

# Run the switch with ~/.dotfiles pointing at $1. The subshell scopes the
# cleanup trap to the switch, so later steps cannot undo a successful build.
dotfiles_link_switch() (
  # Use the subshell's scope. On a signal Bash 3.2 can unwind function
  # locals before running the EXIT trap that needs them.
  repo_root=$1
  link_path="$HOME/.dotfiles"
  link_id=
  shift
  # Recheck after the prompts, just before changing anything.
  action=$(dotfiles_link_check "$repo_root") || exit 1
  if [ "$action" = already ]; then
    "$@"
    exit $?
  fi

  # Stage on the same filesystem for atomic renames. BSD ln -P saves the
  # symlink itself, including a relative or dangling target. mv -h replaces
  # a symlink to a directory instead of moving a file into that directory.
  stage=$(mktemp -d "$HOME/.dotfiles.XXXXXX") || exit 1
  # Even if cleanup fails, return the switch's own status.
  trap 'dotfiles_link_finish "$?" "$link_path" "$stage" "$link_id" || true' EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  ln -s "$repo_root" "$stage/new" || exit 1
  link_id=$(/usr/bin/stat -f '%d:%i' "$stage/new") || exit 1
  if [ -L "$link_path" ]; then
    /bin/ln -P "$link_path" "$stage/previous" || exit 1
  elif [ -e "$link_path" ]; then
    echo "ERROR: $link_path changed during setup. Refusing to replace it." >&2
    exit 1
  fi
  /bin/mv -fh "$stage/new" "$link_path" || exit 1
  "$@"
)

dotfiles_link_finish() {
  local status=$1 link_path=$2 stage=$3 link_id=$4
  # Compare the symlink's own device and inode. Another run may have
  # installed a different symlink to exactly the same checkout.
  if [ "$status" != 0 ] && [ -n "$link_id" ] && [ -L "$link_path" ] &&
      [ "$(/usr/bin/stat -f '%d:%i' "$link_path")" = "$link_id" ]; then
    if [ -L "$stage/previous" ]; then
      /bin/mv -fh "$stage/previous" "$link_path" || {
        echo "ERROR: could not restore ~/.dotfiles. Previous link saved at $stage/previous" >&2
        return 1
      }
    else
      rm -f "$link_path" || return 1
    fi
  fi
  rm -f "$stage/previous" "$stage/new"
  rmdir "$stage"
}
