# Post-build scripts

## `pkg-build-diff.sh`

- [`pkg-build-diff.sh`](pkg-build-diff.sh) Takes 2 parameters `<version1>` and `<version2>`, prints a markdown-formatted package version diff.
    Releases must reside on either bincache or the release server.
  - The report is printed to `stdout` as well as written to a file `changes-report-<version1>-vs-<version2>.md`.
  - This is based on the `..._packages.txt` build artefacts (currently OS image, OEMs, and system dependent sysexts).
  - Only packages with version changes are printed; a scary **DOWNGRADE!!!** warning is printed when a package has a lower version in `<version2>`.
  - Also, a version diff between AMD64 and ARM64 versions is printed.
    This section is optional and will include a Warning if any differences were found (because there should not be any).
   - Packages listed in an exclusion list, [`pkg-build-diff_exclude-AMD64vsARM64.list`](pkg-build-diff_exclude-AMD64vsARM64.list), will be ignored in this report.
      The list can be used to explicitly ignore architecture specific packages like e.g. `sys-firmware/intel-microcode`.
  - Lastly, a version diff of the SDK container package versions is printed.
    If no SDK package version information is found for a given version, call `generate_sdk_package_list.sh` to re-generate the package version files.
    `generate_sdk_package_list,sh` is expected to reside in the same directory as `pkg-build-diff.sh`.
  - **TODO**
    - Add support for '<version..>` being a local directory instead of a version number.

## `generate_sdk_package_list.sh`

- [`generate_sdk_package_list.sh`](generate_sdk_package_list.sh) Takes one argument `<version>`, re-generates the SDK and board package lists.
  - The tool will clone scripts, check out `<version>` and run `list_sdk_packages` to re-generate the SDK package lists.
  - If `list_sdk_packages` is not present for `<version>`, it will download the latest `main` branch version of that script.

## `find_previous_version.sh`

- [`find_previous_version.sh`](find_previous_version.sh) Takes one argument `<version>`, finds the previous release version for that input version.
  - The tool will guess the channel from the input version and list release tags in the remote scripts directory to find the previous release.
  - Alternatively, the previous nightly build can be queried via the `--nightly <branch>` option.
    - We need the input release's (maintenance or PR) branch to get the correct nightly tag.
    - That option will clone `scripts` repo locally and try to match input version and nightly tags.
    - **NOTE** that nightly tags are garbage-collected regularly, so this command might return nothing when no tag was found.
