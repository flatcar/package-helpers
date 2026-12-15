Scripts for package update automation
=====================================

A quick start from blank state:

- assuming package-helpers repository is in `package-helpers/main` directory:
  - `PKG_AUTO="${PWD}/package-helpers/main/pkg-auto"`
- clone scripts repo and create a worktree for the new state (assuming that main is the old state):
  - `git clone https://github.com/flatcar/scripts.git scripts/main`
  - `git -C scripts/main worktree add --branch gentoo-bump ../gentoo-bump origin/buildbot/update-gentoo-submodule`
- for a faster processing either do a clone of the Gentoo repository or create a fake Gentoo repository
  - for a full clone (slow, prefer the fake clone below if you don't have a Gentoo clone yet):
    - `git clone https://github.com/flatcar-hub/gentoo.git gentoo`
  - for a fake clone:
    - `${PKG_AUTO}/gentoo_hack.sh https://github.com/flatcar-hub/gentoo.git scripts/main main gentoo-bump ./gentoo`
- prepare for generating reports (create a directory, download necessary stuff, create config):
  - `mkdir package-reports`
  - `cd package-reports`
  - `"${PKG_AUTO}/download_sdk_and_listings.sh" -s ../../scripts/main -x aux-cleanups aux`
    - call `"${PKG_AUTO}/download_sdk_and_listings.sh" -h` to get help
  - `"${PKG_AUTO}/generate_config.sh" -a aux -n gentoo-bump -o main -r reports -s ../../scripts/main -x file,wd-cleanups -g gentoo config`
    - call `"${PKG_AUTO}/generate_config.sh" -h` to get help
    - also see `${PKG_AUTO}/config_template` for some description of the config file
- generate the reports:
  - `"${PKG_AUTO}/generate_reports.sh" -w wd config`
  - if the command above fails, the `reports` directory (see the `-r reports` flag in the call to  `generate_config.sh` above) will have some reports that may contain hints as to why the failure happened
    - the `reports` directory may also contain files like `warnings` or `manual-work-needed`
    - the items in `warnings` file should be addressed and the report generation should be rerun, see below
    - the items in `manual-work-needed` are things to be done while processing the updates
- in order to rerun the report generation, stuff from previous run should be removed beforehand:
  - `source wd-cleanups`
  - `rm -rf reports`
  - `"${PKG_AUTO}/generate_reports.sh" -w wd config`
- if generating reports succeeded, you can find a summary, a changelog and package details in the `reports/updates` directory.
- when reports are not needed any more, things needs cleaning up:
  - `source wd-cleanups`
  - `rm -rf reports`
  - `source aux-cleanups`
- optionally clean other things up, like the gentoo repository, the worktree with the `gentoo-bump` branch, etc.
