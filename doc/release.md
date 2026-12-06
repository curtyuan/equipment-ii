# Build and release

[VERSION](../VERSION) is the release version; at this review it is `0.2.14`.
[Makefile](../Makefile) defines packaging and
[release.yml](../.github/workflows/release.yml) defines publication. There is no
version-bump tool or installer script in the current tree.

## Build outputs

Run from repository root with the Go toolchain required by
[src/go/go.mod](../src/go/go.mod) (`go 1.26.5`):

```zsh
make build  # build/ii-go only
make        # build and package export/ii
```

Build sets `CGO_ENABLED=0 GOOS=linux GOARCH=amd64`, `-trimpath`, and linker flags
`-s -w`. This is the sole deployment platform. `make package` rebuilds and
replaces `export/ii`; it does not clean unrelated export directories.

With no local Go toolchain but an up-to-date `build/ii-go`, `make -o build
package` re-runs every packaging step against that existing binary; this stays
faithful only while `src/go` is unchanged, because nothing stamps a version into
the executable. The tag-push workflow rebuilds canonically on the runner either
way.

```text
export/ii/
  ii.plugin.zsh
  ii-go
  lib/ordinary_*.zsh
  module/*.zsh
  script/ii-tmux-popup
  help/
  payloads/
  README.md
  VERSION
  RELEASE
```

Libraries come from the explicit `PACKAGE_LIBS` list. Modules are copied from
`src/module/`. Payloads and help are copied from root directories, not another
repo or old export. `RELEASE` contains
product version, `runtime=zsh`, `combo_helper=ii-go`,
`architecture=linux-amd64`, and `payload_data=root`.

`doc/` is not copied into the release. The copied root README therefore has
repository-relative documentation/image links that are not offline package
assets. `make clean` deletes all of `build/` and `export/`; ordinary package
verification does not require that cleanup.

## Validate before publishing

Run the checks appropriate to the release from [testing.md](testing.md),
including the separate tmux matrix. Then build the package and smoke it without
loading personal config or installing an alias on an existing tmux server:

```zsh
II_CONFIG_FILE=/dev/null II_TMUX_INTEGRATION=0 zsh -fc '
  source ./export/ii/ii.plugin.zsh
  [[ "$II_ROOT" == "$PWD/export/ii" ]] || exit 1
  [[ "$II_ZSH_ROOT" == "$PWD/export/ii" ]] || exit 1
  [[ "$II_GO_BIN" == "$PWD/export/ii/ii-go" ]] || exit 1
  [[ -x "$II_GO_BIN" ]] || exit 1
  ii version
'
./export/ii/script/ii-tmux-popup --version
```

The contract harness always uses `src/zsh/ii.plugin.zsh`; changing `II_GO_BIN`
only swaps the helper. A package smoke is therefore a separate validation step.
Do not treat ignored pre-existing binaries as evidence of the current source.

## Tag workflow

After reviewing and committing a version change, create and push that specific
matching tag. The following shows the mechanics, not a request to publish:

```zsh
version=$(cat VERSION)
git tag "v$version"
git push origin "v$version"
```

GitHub Actions triggers on `v*.*.*` tag pushes. It strips the `v` and verifies
an exact match with `VERSION`, runs `make`, installs Zsh, smoke-loads the package,
checks helper executability/version, archives it and publishes a GitHub release
with generated notes. It does **not** run `make test`, the tmux matrix, `go vet`
or the Go unit suite; run these before tagging. The workflow does not explicitly
provision Go with `setup-go`, so runner toolchain availability remains a build
prerequisite.

Published assets:

```text
ii-VERSION-linux-amd64.tar.gz
ii-VERSION-linux-amd64.zip
ii-linux-amd64.tar.gz
ii-linux-amd64.zip
SHA256SUMS
```

Every archive has a top-level `ii/` directory. Stable-name assets are copies of
the versioned archives; checksums cover all four archives. Installation via a
local plugin directory or Antidote is described in the [root README](../README.md).
