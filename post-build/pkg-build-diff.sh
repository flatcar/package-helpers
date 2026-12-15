#!/bin/bash
#
# Copyright (c) 2026 The Flatcar Maintainers.
# Licensed under the Apache License, Version 2.0.
#
# Generate a list of package version changes between two given releases.

set -euo pipefail
sd="$(cd "$(dirname "$0")"; pwd)"
source "${sd}/post-build.lib"

d="${PWD}"

# Fetch the http directory index for a given arch/version, then fetch all text files
#  matching "*_packages.txt".
function get_package_lists() {
  local dest="$1"
  local version="$2"
  local arch="$3"

  local channel
  channel="$(version_to_channel "${version}")"

  local url
  url="$(test_urls "https://bincache.flatcar-linux.net/images/${arch}/${version}/" \
                   "https://${channel}.release.flatcar-linux.net/${arch}-usr/${version}/")"

  echo -n "Fetching package lists for ${version} ${arch} from ${url}: "

  curl -sSL --fail "${url}/" \
    | sed -n 's,.*/\([^/"]\+_packages\.txt\)".*,\1,p' \
    > "${dest}"/packages_files_list.txt

  local f
  while read f; do
    echo -ne "\rFetching package lists for ${version} ${arch} from ${url}: $f              " 
    curl -sSL --fail "${url}/${f}" \
      > "${dest}/${f}"
  done <"${dest}"/packages_files_list.txt
  echo -e "\rFetching package lists for ${version} ${arch} from ${url}: DONE                     "
}
# --

function get_sdk_package_lists(){ 
  local dest="$1"
  local version="$2"
  local generate_script="$3"

  local sdk_ver channel
  sdk_ver="$(get_sdk_version "${version}")"
  channel="$(version_to_channel "${version}")"

  local generate=""
  for f in flatcar_sdk_packages.txt \
           flatcar_sdk_amd64_packages.txt \
           flatcar_sdk_arm64_packages.txt; do

    [[ ! -f ${dest}/${f} ]] || continue

    local docker_version="${sdk_ver//+/-}"
    local url
    url="$(test_urls "https://bincache.flatcar-linux.net/containers/${docker_version}/${f}" \
                     "https://${channel}.release.flatcar-linux.net/amd64-usr/${version}/${f}" 2>/dev/null || true)"
    [[ -n "${url}" ]] || { generate="${generate} ${f}"; continue; }
    curl -sLf -o "${dest}/${f}" "${url}"
  done

  [[ -n "${generate}" ]] || return 0

  echo "WARNING: SDK package version list(s) '${generate}' not found for '${version}'; will re-generate with the respective SDK container."
  echo "         This will take some time."
  env -C "${dest}" "${generate_script}" "${version}"
}
# --

# Map a file name to a compoent name ("base", "dev",...).
function component_from_filename() {
  fname="$1"
  case "$fname" in
    flatcar_developer_container_packages.txt) echo "dev";;
    flatcar_production_image_packages.txt)    echo "base";;
    oem-*_packages.txt)
      oem="${fname%_packages.txt}"
      echo "${oem}";;
    flatcar_sdk_packages.txt)
      echo "SDK";;
    flatcar_sdk_*_packages.txt)
      board="${fname%_packages.txt}"
      echo "${board#flatcar_sdk_}-usr";;
    flatcar-*_packages.txt)
      local sysext="${fname#flatcar-}"
      sysext="${sysext%_packages.txt}"
      echo "sysext-${sysext}";;
    *) echo "$fname";;
  esac
}
# --

# Compare 2 versions and print a scary DOWNGRADE string if old is higher than new.
function is_downgrade() {
  local old="$1"
  local new="$2"

  # sort -V orders "~" before the release, like Portage orders _alpha, _beta, _pre and _rc.
  if ! echo -e "$old\n$new" | sed 's/_\(alpha\|beta\|pre\|rc\)/~\1/g' | sort --version-sort --check=quiet; then
    echo "( DOWNGRADE !!! )"
  fi
}
# --

# Read a given packages file (e.g. for base OS, sysext, OEMs) of both old and new version, compare
#  all packages' versions, and write
#  - new packages (that have been added to the component, i.e. not present in old, present in new version)
#  - removed packages (that have been removed; opposite of added)
#  - updated packages (version change; prefixed with a scary DOWNGRADE string if new is lower than old)
function generate_component_diff() {
  local workdir="$1"
  local packages_file="$2"
  local old_dir="$3"
  local new_dir="$4"
  local list_removed_components="${5:-true}"
  local exclude_list="${6:-}"

  local component
  component="$(component_from_filename "$packages_file")"

  local updates_out="${workdir}/${component}-updated.txt"
  local added_out="${workdir}/${component}-added.txt"
  local removed_out="${workdir}/${component}-removed.txt"

  rm -f "${updates_out}" "${added_out}" "${removed_out}"
  touch "${updates_out}" "${added_out}" "${removed_out}"

  declare -A exclude_packages
  if [[ -f "${exclude_list}" ]] ; then
    local pkg
    while read -r pkg; do
      exclude_packages["${pkg}"]="true"
    done < <(sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^[[:space:]]*$/d' "${exclude_list}")
  fi

  # Read all package versions from new build; exclude packages in the exclude list (if any)
  declare -A new_pv
  local line
  if [[ ! -f "${new_dir}/${packages_file}" ]]; then
    # component was removed (e.g. dropped OEM, dropped sysext)
    $list_removed_components || return 0
    echo "${component}: removed." >> "${removed_out}"
  else
    while read -ra line; do
      [[ -n "${line[*]}" ]] || continue
      [[ -z "${exclude_packages["${line[0]}"]:-}" ]] || continue
      new_pv["${line[0]}"]="${line[1]}"
    done < <(sed -n 's/^\(.*\)-\([0-9][0-9a-z._-]*\)::\(portage-stable\|gentoo\|coreos-overlay\|crossdev\).*/\1  \2/p' "${new_dir}/${packages_file}")
  fi

  # Read all package versions from old build; exclude packages in the exclude list (if any)
  declare -A old_pv
  if [[ ! -f "${old_dir}/${packages_file}" ]]; then
    # component was added (e.g. new OEM, new sysext)
    echo "${component}: added." >> "${added_out}"
  else
    while read -ra line; do
      [[ -n "${line[*]}" ]] || continue
      [[ -z "${exclude_packages["${line[0]}"]:-}" ]] || continue
      old_pv["${line[0]}"]="${line[1]}"
    done < <(sed -n 's/^\(.*\)-\([0-9][0-9a-z._-]*\)::\(portage-stable\|gentoo\|coreos-overlay\|crossdev\).*/\1  \2/p' "${old_dir}/${packages_file}")
  fi

  # Compare package versions
  for p in "${!new_pv[@]}"; do
    local new_v="${new_pv[$p]}"
    local old_v="${old_pv[$p]:-}"
    if [[ -z "${old_v}" ]] ; then
      # No old version: package was added
      echo "$p ${new_v}" >> "${added_out}"
      continue
    fi
    if [[ "$old_v" != "$new_v" ]] ; then
      # package was updated (or, scary!, downgraded!)
      local downgrade
      downgrade="$(is_downgrade "${old_v}" "${new_v}")"
      echo "$p ${old_v} ==> ${new_v}${downgrade:+ ${downgrade}}" >> "${updates_out}"
    fi
  done

  # No new version: package was removed
  for p in "${!old_pv[@]}"; do
    if [[ -z "${new_pv[$p]:-}" ]]; then
      echo "$p" >> "${removed_out}"
    fi
  done
}
# --

# Read *all* package changes report of a given class (added, removed, updated) and generate
#  a summary report, merging package updates that went to multiple components.
function summarise_package_changes() {
  local wd="$1"
  local filepat="$2"

  local line
  declare -A cmps
  while read -ra line; do
    [[ -n "${line[*]}" ]] || continue
    cmps["${line[*]}"]="$(grep --files-with-match --fixed-strings --line-regexp "${line[*]}" "${wd}/"*-"${filepat}".txt \
                                | sed "s,.*/\\(.*\\)-${filepat}.txt,\\1," \
                                | tr '\n' ',' \
                                | sed 's/,$//')"
  done < <(cat "${wd}/"*-"${filepat}".txt)
  
  for p in "${!cmps[@]}"; do
    echo "${p} (${cmps[$p]})"
  done
}
# --

function generate_diffs_and_reports() {
  local workdir="$1"
  local olddir="$2"
  local newdir="$3"
  local list_removed_components="${4:-true}"
  local exclude_list="${5:-}"

  mkdir -p "${workdir}"

  for file in $( (ls -1 "${olddir}"; ls -1 "${newdir}") | sort -u); do
    generate_component_diff "${workdir}" "${file}" "${olddir}" "${newdir}" "${list_removed_components}" "${exclude_list}"
  done

  summarise_package_changes "${workdir}" "updated" | sort -k1 > "${workdir}/updated.txt"
  summarise_package_changes "${workdir}" "added" | sort -k1 > "${workdir}/added.txt"
  summarise_package_changes "${workdir}" "removed" | sort -k1 > "${workdir}/removed.txt"
}
# --

print_if_nonempty() {
  local section="$1"
  local f="$2"
  local size

  size="$(stat --format='%s' "${f}")"
  [[ ${size} -gt 0 ]] || return 0
  
  echo "* ${section}"
  cat "${f}" | sed 's/^/  * /'
}
## -

# Parse command line
if [[ "$#" -ne 2 ]]; then
  echo "ERROR: I need 2 versions to compare."
  echo "Usage: $0 <old-version> <new-version>"
  exit 1
fi

old="$1"
new="$2"
topdir="${d}/${old}-vs-${new}"
rm -rf -- "${topdir}"
mkdir -p "${topdir}"

# Fetch package lists
for v in "$old" "$new"; do
  for a in amd64 arm64; do
    dest="${topdir}/${v}-${a}"
    mkdir -p "${dest}"
    get_package_lists "${dest}" "$v" "$a"
  done

 dest="${topdir}/${v}-sdk"
  mkdir -p "${dest}"
  get_sdk_package_lists "${dest}" "${v}" "${sd}/generate_sdk_package_list.sh"
done

# Generate diffs and reports for all old -> new changes
for a in arm64 amd64 sdk; do
  generate_diffs_and_reports "${topdir}/${a}-diffs" "${topdir}/${old}-${a}" "${topdir}/${new}-${a}"
done
# Now generate diffs between amd64 and arm64 of the new version
exclude_list="${sd}/pkg-build-diff_exclude-AMD64vsARM64.list"
generate_diffs_and_reports "${topdir}/amd64-to-arm64-diffs" "${topdir}/${new}-amd64" "${topdir}/${new}-arm64" "false" "${exclude_list}"

out="${d}/changes-report-${old}-vs-${new}.md"
# Print reports
{
  echo
  echo "### Package changes for AMD64 from $old to $new"
  print_if_nonempty "removed" "${topdir}/amd64-diffs/removed.txt"
  print_if_nonempty "added" "${topdir}/amd64-diffs/added.txt"
  print_if_nonempty "updated" "${topdir}/amd64-diffs/updated.txt"

  tmp_out="${topdir}/amd64-to-arm64-diffs/tmp_report.txt"
  rm -f "${tmp_out}"
  print_if_nonempty "removed" "${topdir}/amd64-to-arm64-diffs/removed.txt" >>"${tmp_out}"
  print_if_nonempty "added" "${topdir}/amd64-to-arm64-diffs/added.txt" >>"${tmp_out}"
  print_if_nonempty "updated" "${topdir}/amd64-to-arm64-diffs/updated.txt" | sed 's/==>/in AMD64; in ARM64 it is:/' >>"${tmp_out}"
  [[ "$(stat --format='%s' "${tmp_out}")" == 0 ]] || {
    echo
    echo "### **WARNING**: Package differences between AMD64 and ARM64 in $new"
    echo "**NOTE**: There should be no package version differences between ARM64 and AMD64. Please investigate the list below."
    cat "${tmp_out}"
  }

  echo
  echo "### SDK Package changes between $old and $new"
  print_if_nonempty "removed" "${topdir}/sdk-diffs/removed.txt"
  print_if_nonempty "added" "${topdir}/sdk-diffs/added.txt"
  print_if_nonempty "updated" "${topdir}/sdk-diffs/updated.txt"
} | tee "${out}"
