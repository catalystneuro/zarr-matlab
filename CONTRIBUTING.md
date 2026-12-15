# Contributing to zarr-matlab

Thanks for helping! The short version: every change should keep the full test
suite green, including the zarr-python interoperability tests.

## Development setup

1. Clone and add the repo root to your MATLAB path.
2. Python side (for interop tests):
   ```bash
   python3 -m venv .venv && .venv/bin/pip install "zarr>=3.4" numpy pcodec
   ```
3. MEX codecs (zstd/blosc/fast crc32c) — optional but recommended:
   ```matlab
   run tools/build_mex.m   % needs a C compiler and libzstd / libblosc
   ```
   Set `ZARR_MATLAB_LIBS` to a prefix containing `include/` and `lib/` if your
   libraries are somewhere unusual.

## Running tests

```matlab
run tools/run_tests.m
```

This runs `tests/` with `matlab.unittest`, including `TestPythonInterop`,
which has the test tag `Interop`. Its two tests each drive a three-step round
trip (zarr-python writes → MATLAB verifies & writes → zarr-python verifies):
`bidirectional` covers the cases in `tools/interop_cases.py`, and
`zipAndConsolidated` covers `ZipStore` and consolidated metadata. They use
`$ZARR_MATLAB_PYTHON`, `.venv/bin/python` or `python3`, whichever first has
zarr ≥ 3.4, and skip cleanly if none has.

For a quick local run, leave the interop tests out. To run only them, select
the tag:

```matlab
addpath tools
run_tests(ExcludeTags="Interop")
run_tests(Tags="Interop")
```

## Design ground rules

- **Spec first**: all chunk/slice math is 0-based C-order internally
  (`+zarr/+internal/chunk_intersections.m`), converted at the public API
  boundary. Read the relevant section of the
  [Zarr v3 spec](https://zarr-specs.readthedocs.io/) before changing codecs
  or metadata handling.
- **Interop is the contract**: new dtypes/codecs/features need cases in
  `tools/interop_cases.py` + `tools/interop_matlab.m` proving both directions.
- **No Python at runtime**: Python appears only in tests/CI.
- **Compatibility**: code must run on R2023a+ (CI enforces this).

## CI

- `ci.yml` — two jobs. The platforms are Linux, Windows and macOS with the
  latest MATLAB release, plus Linux with R2023a.
  - `test` runs `run_tests(ExcludeTags="Interop")` on every platform, for
    every commit to a pull request and to `main`.
  - `interop` runs `run_tests(Tags="Interop")`. On a pull request it runs on
    Linux with the latest release, and only when the pull request is not a
    draft. On `main`, every Monday and in runs started by hand it runs on
    every platform.

  Open a pull request as a draft to get only the `test` job while you work.
  Marking it ready for review starts `interop`.
- `build-mex.yml` — builds relocatable MEX binaries on all platforms, copies
  them into `+zarr/+internal` and runs `buildtool package` with MATLAB
  R2026b or later. A run started by hand
  (`gh workflow run build-mex.yml --ref <branch>`) uploads the `.mltbx` as
  the `mltbx` artifact of the run.
- `prepare-release.yml` and `release.yml` — open the release pull request and
  create the draft release; see [Releasing](#releasing).
- Caches: `ci.yml` caches the MATLAB install, the pip packages and the
  static compression libraries. GitHub removes a cache that has not been
  restored for 7 days, and a cache saved by a pull request run can be
  restored only by that pull request. When `gh cache list` shows no caches
  for `refs/heads/main`, run `gh workflow run ci.yml --ref main` before
  opening or pushing to pull requests. They then restore `main`'s caches
  instead of each saving its own copy, about 6 GB per run against the
  repository's 10 GB cache limit.

## Releasing

1. Run the **Prepare release** workflow (`prepare-release.yml`) on `main`,
   from the Actions tab or with
   `gh workflow run prepare-release.yml --ref main -f bump=minor` (or
   `-f version=1.2.3`). It checks that the version is later than the latest
   `v*` tag, sets it in `matlab.toml` and, with today's date, in
   `CITATION.cff`, and opens the pull request `chore: release <version>` from
   the branch `release-v<version>`.
2. Review and merge the pull request. `ci.yml` starts on it after a
   maintainer selects **Approve workflows to run**, because the workflow's
   token opened it. If it is merged on a later day than it was opened, update
   `date-released` in `CITATION.cff` on its branch first.
3. The merge starts `release.yml`. It runs `build-mex.yml`, which builds the
   MEX binaries on every platform and packages `zarr-matlab-<version>.mltbx`,
   and creates a draft GitHub release with the `.mltbx`, the per-platform MEX
   archives and GitHub's generated notes.
4. Edit the notes and publish the draft. GitHub then creates the tag
   `v<version>` on the commit that was built.

`release.yml` runs for every change to `matlab.toml` or `CITATION.cff` on
`main`, and stops when the version in `matlab.toml` already has a tag or a
draft release. A release pull request written by hand therefore works too. If
the build fails, merge the fix and run
`gh workflow run release.yml --ref main`. To rebuild a draft, delete the draft
and run the same command.

`prepare-release.yml` can open the pull request only when **Allow GitHub
Actions to create and approve pull requests** is on, under Settings > Actions >
General. When it is off, the run fails after pushing the branch, and its error
message links to the page that opens the pull request by hand.

`matlab.toml` defines the package: its name `zarr` (a MATLAB identifier, as
the MATLAB Package Manager requires), its `id`, which must stay the same so
installs upgrade in place, and its release compatibility. `buildtool stage`
copies `+zarr`, `examples`, `README.md` and `LICENSE` into `build/package`;
`buildtool package` (R2026b or later) builds `release/zarr-matlab.mltbx` from
that folder.
