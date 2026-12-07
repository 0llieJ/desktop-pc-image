#!/bin/bash
# Install one module directory. A module may contain:
#   disabled      if this file exists, the module is skipped            [optional]
#   packages.txt  RPMs to install, one per line (# comments allowed)  [required]
#   copr          COPR to install from, e.g. "duxlabs/dms"             [optional]
#   <id>.repo     third-party repo file; file name = repo id           [optional]
#   dnf-options   extra dnf5 flags for this module's install           [optional]
#   files/        copied to / (units, configs, tmpfiles)               [optional]
#   services.txt  systemd units to enable                              [optional]
#   post.sh       extra shell steps, run last                          [optional]
# Extra repos are only switched on for this module's install, so the
# final image keeps only Bazzite's own repositories enabled.
# ---------------------------------------------------------------------------------
# ┌─────────────┬────────────────────────────────────────────────┐
# │ Option      │ Effect                                         │
# ├─────────────┼────────────────────────────────────────────────┤
# │ -e          │ Exit as soon as any command fails (non-zero    │
# │             │ status).                                       │
# ├─────────────┼────────────────────────────────────────────────┤
# │ -u          │ Treat an unset variable as an error. Without   │
# │             │ an argument, $1 fails with "unbound variable". │
# ├─────────────┼────────────────────────────────────────────────┤
# │ -x          │ Print each command, prefixed with +, before it │
# │             │ runs. This gives you a trace in the CI log.    │
# ├─────────────┼────────────────────────────────────────────────┤
# │ -o pipefail │ A pipeline fails if any command in it fails,   │
# │             │ not just the last one. Without it, false |     │
# │             │ true counts as success, so -e wouldn't catch   │
# │             │ the failure.                                   │
# └─────────────┴────────────────────────────────────────────────┘
set -ouex pipefail

# Module folder passed in by build.sh, with any trailing '/' removed
dir="${1%/}"

# Skip the module if it has been switched off with a 'disabled' file
if [[ -e "$dir/disabled" ]]; then
    echo "Skipping $(basename "$dir") (disabled)"
    exit 0
fi

# Start a collapsible section in the GitHub Actions log, named after the module
echo "::group::Module $(basename "$dir")"

# Print a file without comments (whole-line or after an entry), spaces and blank lines
list() { sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$1" | grep -v '^$'; }

# Extra dnf5 flags for this module's install (starts empty)
opts=()

# COPR: add it, switch it off, then allow it for this install only
if [[ -f "$dir/copr" ]]; then
    copr="$(list "$dir/copr")"                    # e.g. duxlabs/dms
    dnf5 -y copr enable "$copr"                   # add the COPR repo
    dnf5 -y copr disable "$copr"                  # keep it off in the final image
    opts+=("--enable-repo=copr:copr.fedorainfracloud.org:${copr/\//:}")  # on for this install; / becomes :
fi

# .repo files: add each one, switch it off, then allow it for this install only
for repo in "$dir"/*.repo; do
    [[ -e "$repo" ]] || continue                  # no .repo files: skip
    id="$(basename "$repo" .repo)"                # netbird.repo -> netbird
    dnf5 config-manager addrepo --from-repofile="$repo"  # add the repo
    dnf5 config-manager setopt "$id.enabled=0"    # keep it off in the final image
    opts+=("--enable-repo=$id")                   # on for this install
done

# Optional extra dnf5 flags, e.g. --setopt=tsflags=noscripts
if [[ -f "$dir/dnf-options" ]]; then
    mapfile -t extra < <(list "$dir/dnf-options") # read flags into an array
    opts+=("${extra[@]}")                         # add them to the install flags
fi

# Read the package list and install it
mapfile -t packages < <(list "$dir/packages.txt")
dnf5 -y install "${opts[@]}" "${packages[@]}"

# Copy the module's files/ folder onto the image root
if [[ -d "$dir/files" ]]; then
    cp -avf "$dir/files/." /
fi

# Enable the module's services at boot (nothing starts during the build)
if [[ -f "$dir/services.txt" ]]; then
    mapfile -t services < <(list "$dir/services.txt")
    systemctl enable "${services[@]}"
fi

# Run the module's one-off extra steps, if any
if [[ -f "$dir/post.sh" ]]; then
    bash "$dir/post.sh"
fi

# End the collapsible log section
echo "::endgroup::"
