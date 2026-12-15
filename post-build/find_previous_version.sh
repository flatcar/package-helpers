#!/bin/bash
#
# Copyright (c) 2026 The Flatcar Maintainers.
# Licensed under the Apache License, Version 2.0.
#
# Find previous nightly release version - or, alternatively, previous release - from a given version.

set -euo pipefail
sd="$(cd "$(dirname "$0")"; pwd)"
source "${sd}/post-build.lib"

function usage() {
  echo "USAGE: $0 [--nightly <branch>] <version>"
  echo "                     Find the previous release for <version>"
  echo "  --nightly <branch> Find previous nightly build version."
  echo "                     This requires the input version's script repo <branch>."

}
# --

function print_prev_release() {
  local chan="$1"
  local ver="$2"

  local print_version=""
  if [[ ${chan} == "main" ]] ; then
    chan="alpha"
  fi

  # If this is not a release we need to print the input version
  #  for grep to trigger.
  if ! is_release "${chan}" "${ver}"; then
    print_version="${ver}\n"
  fi

  {
    echo -en "${print_version}"
    list_releases "${chan}"
  } | sed 's/^\(alpha\|beta\|stable\|lts\)-//' \
    | sort --version-sort \
    | grep -B 1 "${ver}" \
    | head -n1
}
# --

function print_prev_nightly() {
  local chan="$1"
  local ver="${2//+/-}" # Github uses '-' tag delimiters (same as docker); Flatcar versions sometimes contain plusses
  local bran="$3"

  local major_ver="${ver%%.*}"

  local workdir
  workdir="$(mktemp -d)"
  trap "rm -rf '${workdir}'" EXIT

  local tag
  git -C "${workdir}" clone --quiet https://github.com/flatcar/scripts.git
  git -C "${workdir}/scripts" checkout --quiet "${bran}"

  tag="$(git -C "${workdir}/scripts" tag --sort='v:refname' --merged \
          | grep -vE '\-INTERMEDIATE$' \
          | grep -E "^${chan}-${major_ver}" \
          | grep -B1 "^${chan}-${ver}" \
          | head -n1 || true)"
  # If the build is untagged, best we can do is to get the latest nightly of the branch
  [[ -n "${tag}" ]] || tag="$(git -C "${workdir}/scripts" tag --sort='v:refname' --merged \
                                | grep -vE '\-INTERMEDIATE$' \
                                | grep -E "^${chan}-[0-9.]+-nightly" \
                                | tail -n1)"

  git -C "${workdir}/scripts" checkout --quiet "${tag}"
  (
    set -euo pipefail
    source "${workdir}/scripts/sdk_container/.repo/manifests/version.txt"
    # No output if we didn't actually find a prev nightly
    [[ ${FLATCAR_VERSION//+/-} == "${ver}" ]] || echo "$FLATCAR_VERSION"
  )
}
# --

version=""
nightly_branch=""
# Parse command line
while [[ $# -gt 0 ]] ; do
  case "$1" in
    --nightly) shift; nightly_branch="$1";;
    -h|--help) usage; exit 0;;
    *)  if [[ -n "${version}" ]] ; then
          echo "ERROR: Spurious positional argument '$1'."
          echo "       (Complete command line was: '${@}')"
          usage
          exit 1
        fi
        version="$1";;
  esac
  shift
done

if [[ -z "${version}" ]]; then
  echo "ERROR: I need a Flatcar build or release version."
  usage
  exit 1
fi

channel="$(version_to_channel "${version}")"

if [[ -n "${nightly_branch}" ]] ; then
  print_prev_nightly "$channel" "$version" "$nightly_branch"
else
  print_prev_release "$channel" "$version"
fi
