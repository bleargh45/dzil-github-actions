# Reusable GitHub Actions workflow for Dist::Zilla based distributions

Here's a reusable workflow for `Dist::Zilla` based distributions, which other
repositories call _by reference_ instead of copying a sample workflow into
place.

It's a two-staged build:

- 1. Use a current Perl release, to build a release tarball,
- 2. Test that release tarball across a variety of Perl versions

Sounds pretty simple, right?

I thought so too, until I started setting it up.  :)

Turned out there were a few hiccups that I'd bump into along the way, which I
needed to get ironed out.  And once I had it working, I found myself copying
it into every one of my distributions, where each copy then drifted on its own.
So now there's just the one copy, here, and everything else calls it.

## Usage

Add a workflow to your distribution, such as `.github/workflows/perl-ci.yml`,
that calls the reusable workflow:

```perl
---
name: CI

on:
  push:
    branches: ["*"]
  pull_request:
    branches: ["*"]
  schedule:
    - cron: "15 6 * * 0"  # Once weekly, on Sundays

jobs:
  ci:
    uses: bleargh45/dzil-github-actions/.github/workflows/dzil-ci.yml@v1
    with:
      since-perl: "5.10"
```

Your workflow owns the triggers; a reusable workflow can't define them for its
callers.

## Inputs

- since-perl (required)

    The oldest Perl version to test the tarball against, e.g. `"5.10"`.  Every
    `perldocker/perl-tester` version from there up to the latest is tested.

    Set it to the oldest Perl that the distribution supports.

- recommends (default: `"without"`)

    Whether the second stage installs the distribution's "recommends" dependencies:
    `"without"`, `"with"`, or `"both"`.

    `"both"` runs the whole test matrix twice, once each way, which is useful for
    making sure that the test suite passes even if those modules aren't installed.
    Any other value fails the run.

- apt-packages (default: empty)

    Space-separated Debian packages to install in every job, for distributions
    that need a system library to build or test.

## What it does

- `perl-versions`

    Asks [perl-actions/perl-versions](https://github.com/perl-actions/perl-versions)
    which `perldocker/perl-tester` images exist from `since-perl` up, for the
    test matrix.

- `build`

    In `perldocker/perl-tester:latest`: checks out the source, installs the
    missing `Dist::Zilla` plugins and author dependencies (for my distributions,
    that's my author bundle, [Dist::Zilla::PluginBundle::Author::GTERMARS](https://metacpan.org/pod/Dist%3A%3AZilla%3A%3APluginBundle%3A%3AAuthor%3A%3AGTERMARS)), runs
    `dzil test --all`, then runs `dzil build` and uploads the tarball.

- `test`

    For each Perl version (and each `recommends` setting) in its matching
    `perldocker/perl-tester:VERSION` image: unpacks the tarball, installs its
    dependencies, then runs `perl Makefile.PL`, `make` and `make test`.

Every job runs to completion (`fail-fast` is off), so one failing Perl version
doesn't hide the results of the others.

Those are installed in two passes, because `dzil` has to load every plugin in
`dist.ini` before it can list the author dependencies: `dzil authordeps`
reads `dist.ini` without loading anything, and names the missing plugins and
bundles; once they're installed, `dzil listdeps --author` lists the rest.  So
any distribution whose plugins are on CPAN works, without naming them anywhere.

## Distributions that need mod\_perl

Distributions that test against a running Apache (e.g. with `Apache::Test`)
call `dzil-ci-modperl.yml` instead, with the same `since-perl` and
`recommends` inputs:

```perl
jobs:
  ci:
    uses: bleargh45/dzil-github-actions/.github/workflows/dzil-ci-modperl.yml@v1
    with:
      since-perl: "5.22"
```

It runs the same two stages, with two additions in every job: it builds Apache
httpd and mod\_perl from source against that job's Perl (Debian's mod\_perl
package is built against the system Perl, not the one in the image), and it
runs the tests verbosely as a non-root user, as Apache refuses to start as
root.

Both workflows share their steps through composite actions in `actions/`:
`dzil-prepare` and `dist-prepare` for the two stages, and `modperl-prepare`
for the Apache and mod\_perl builds.

## Versioning

Callers use the `v1` tag, which moves forward with each compatible release.
Each release also gets a fixed tag (e.g. `v1.0.0`), for pinning or rolling
back.  A change that would break existing callers gets a new major version,
`v2`.

## Testing these workflows

This repository's own CI (`.github/workflows/self-test.yml`) calls both
workflows by their local paths, against the small sample distribution that
lives in this repository, so each push tests exactly the workflows it
contains.

## Things I learned while setting this up

### Two-stage builds better replicate the final results

Sure, we could rig up a one-stage build that installs all of our dependencies
and then runs `dzil test` across a variety of Perl versions.  But, that's
really testing "does the _author's version_ of the distribution build/test
successfully?"

What I really wanted, was to replicate the results of

- a) Can I build the distribution on my end, and turn that into a tarball to upload to CPAN? and,
- b) Does the tarball I upload to CPAN build/test properly for everyone else?

Using a two-stage build does just that; we do the initial build just like it
would be performed by the Author, and then we carry forwards the distribution
tarball into the second stage where we can test it against a matrix of different
Perl versions.

### Be aware... `actions/checkout` does not always use `git`

If `git` v2.18 or later is not installed, `actions/checkout` (v2 and later)
instead uses the GitHub REST API to download your source, and you won't get a
`.git/` directory.

The `perldocker/perl-tester:*` images include `git`, so this workflow gets a
real `git` checkout.  **If** you need a `.git/` directory for any of your
tests and you run them in some other container, make sure that it has `git`
installed before the checkout step.

### Use `perldocker/perl-tester` images for both builds

The first build runs in `perldocker/perl-tester:latest`, and the second build
runs each Perl version in the test matrix in its matching
`perldocker/perl-tester:VERSION` image.

The `perldocker/perl-tester:*` images _already_ have `Dist::Zilla` and a
bunch of other testing related modules installed, and that helps save a **ton**
of time during your build.

### Let `perl-actions/perl-versions` build the test matrix

My copied workflows each had a hard-coded list of Perl versions, which had to
be edited every time a new Perl was released, and which drifted apart.  Asking
[perl-actions/perl-versions](https://github.com/perl-actions/perl-versions)
for every `perl-tester` version from a minimum upwards means a new Perl joins
the matrix on its own.

### Use `cpm` during the first build

Going on the presumption that you are using an Author Bundle of one sort or
another, you likely only have a _single_ distribution that you need to install
as Author Dependencies (but that it may then in turn depend on a whole bunch of
other stuff).

[atoomic](https://github.com/atoomic) has provided with a series of
[perl-actions](https://github.com/perl-actions) that we can use during our
GitHub Actions workflows (this workflow uses two of them), and the
`perldocker/perl-tester` images come with
[cpm](https://metacpan.org/release/App-cpm) already installed.

`cpm` will install all of our dependencies in parallel, which will keep the
time down on this initial build.

### Use `cpanm --installdeps .` during the second build

[cpanm](https://metacpan.org/release/App-cpanminus) (via
[perl-actions/install-with-cpanm](https://github.com/perl-actions/install-with-cpanm))
installs the dependencies straight from the distribution's own metadata, the
same way that a CPAN client would for anyone else installing it.  Thus, no
need to include a `cpanfile` in the distribution tarball (you **did** use
`[MetaJSON]` in your `dist.ini` to make sure that you generated a
`META.json` file, didn't you?)

Further, doing this install as `cpanm --installdeps .` will ensure that you're
installing _just_ the dependencies and not your module itself.

### Dump info on which version of Perl is being used

While I might be asking for a `perldocker/perl-tester:5.14` container to run
the tests in, that doesn't help much with figuring out what _minor_ version of
Perl is running.  Nor does it help indicate what patches (if any) are in use,
or what settings were used to compile Perl.

Thus, having a step that simply runs `perl -V` is useful.  While you may
never need that info, the **one** time that you do, it will be worth having.

For the same reason, the first build also runs `dzil --version`, so that you
can tell which release of `Dist::Zilla` built the tarball.

### Archive the install logs when a build fails

If a job fails, it uploads its dependency install logs as an artifact, so that
you can see what went wrong: the `cpm` build logs from the first build, and
the `cpanm` build logs from the second.

Artifact names have to be unique within a run, so each test job names its log
after its own Perl version (and `recommends` setting); otherwise only the
first failing job's log would be kept.

### A reusable workflow can't take extra steps

A caller can't add steps to a reusable workflow's jobs, so anything that varies
between distributions has to be an input.  That's why there are so few of
them, and why each one exists only because one of my distributions needed it.

# Author

Graham TerMarsch (cpan@howlingfrog.com)

# See Also

- [Dist::Zilla](https://metacpan.org/pod/Dist%3A%3AZilla)
- [perldocker/perl-tester](https://github.com/Perl/docker-perl-tester)
- [perl-actions/perl-versions](https://github.com/perl-actions/perl-versions)
- [perl-actions/install-with-cpanm](https://github.com/perl-actions/install-with-cpanm)
- [Reusing workflows](https://docs.github.com/en/actions/how-tos/reuse-automations/reuse-workflows)
