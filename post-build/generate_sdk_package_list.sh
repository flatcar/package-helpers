#!/bin/bash
#
# Copyright (c) 2026 The Flatcar Maintainers.
# Licensed under the Apache License, Version 2.0.
#
# Command line tool to (re)generate the list of SDK packages for a given release version.
# Useful for backfilling SDK package lists for releases that did not publish these lists.

set -euo pipefail
sd="$(cd "$(dirname "$0")"; pwd)"
d="${PWD}"

# Map a version pattern to a channel name.
function version_to_channel() {
  local version="$1"
  case "$version" in
    *.0.*) echo "alpha";;
    *.1.*) echo "beta";;
    *.2.*) echo "stable";;
    *) echo "lts";;
  esac
}
# --

function run_subshell() {
  local wd="$1"; shift
  (
    set -euo pipefail
    cd "${wd}"
    "${@}"
  )
}
# --

function check_add_pkg_generator() {
  local wd="$1"
  local url="https://raw.githubusercontent.com/flatcar/scripts/refs/heads/main/list_sdk_packages"

  if ! [[ -f ${wd}/list_sdk_packages ]] ; then
    echo "list_sdk_packages not found. Downloading from latest main."
    echo
    curl -sSLf -o "${wd}/list_sdk_packages" "${url}"
    chmod 755 "${wd}/list_sdk_packages"
  fi
}
# --

# Parse command line
if [[ "$#" -ne 1 ]]; then
  echo "ERROR: I need a Flatcar release version."
  echo "Usage: $0 <flatcar-release>"
  exit 1
fi

rel="$1"

workdir="${d}/sdk-packages-${rel}"
scripts_dir="${workdir}/scripts"
rm -rf -- "${workdir}"
mkdir -p "${workdir}"

channel="$(version_to_channel "${rel}")"
echo "  #####  Cloning scripts and checking out '${rel}' (channel '${channel}')"
echo
git -C "${workdir}" clone https://github.com/flatcar/scripts.git "${scripts_dir}"
co="$(git -C "${scripts_dir}" tag | grep -E "${rel//+/-}\$")"
git -C "${scripts_dir}" checkout "${co}"
check_add_pkg_generator "${scripts_dir}"

container_name="sdk-pkgver-gen-${co}"
docker container rm --force "${container_name}"

echo "  #####  Initialising SDK container"
echo
env -C "${scripts_dir}" ./run_sdk_container -n "${container_name}" true

echo "  #####  Generating package lists"
echo
env -C "${scripts_dir}" ./run_sdk_container -n "${container_name}" bash -c './list_sdk_packages > flatcar_sdk_packages.txt'
env -C  "${scripts_dir}" ./run_sdk_container -n "${container_name}" bash -c './list_sdk_packages --board=amd64-usr > flatcar_sdk_amd64_packages.txt'
env -C "${scripts_dir}" ./run_sdk_container -n "${container_name}" bash -c './list_sdk_packages --board=arm64-usr > flatcar_sdk_arm64_packages.txt'
mv "${scripts_dir}"/flatcar_sdk*_packages.txt "${d}"
rm -rf -- "${workdir}"
docker container rm "${container_name}"
echo "  #####  Done"
echo
ls -1 flatcar_sdk*_packages.txt
