package Dist::Zilla::GitHub::Actions;

our $VERSION = 'v1.0.2';

# ABSTRACT: Reusable GitHub Actions workflow, for Dist::Zilla based distributions

=head1 Reusable GitHub Actions workflow for Dist::Zilla based distributions

Here's a reusable workflow for C<Dist::Zilla> based distributions, which other
repositories call I<by reference> instead of copying a sample workflow into
place.

It's a two-staged build:

=over

=item 1. Use a current Perl release, to build a release tarball,

=item 2. Test that release tarball across a variety of Perl versions

=back

Sounds pretty simple, right?

I thought so too, until I started setting it up.  :)

Turned out there were a few hiccups that I'd bump into along the way, which I
needed to get ironed out.  And once I had it working, I found myself copying
it into every one of my distributions, where each copy then drifted on its own.
So now there's just the one copy, here, and everything else calls it.

=head2 Usage

Add a workflow to your distribution, such as F<.github/workflows/perl-ci.yml>,
that calls the reusable workflow:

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

Your workflow owns the triggers; a reusable workflow can't define them for its
callers.

=head2 Inputs

=over

=item since-perl (required)

The oldest Perl version to test the tarball against, e.g. C<"5.10">.  Every
C<perldocker/perl-tester> version from there up to the latest is tested.

Set it to the oldest Perl that the distribution supports.

=item recommends (default: C<"without">)

Whether the second stage installs the distribution's "recommends" dependencies:
C<"without">, C<"with">, or C<"both">.

C<"both"> runs the whole test matrix twice, once each way, which is useful for
making sure that the test suite passes even if those modules aren't installed.
Any other value fails the run.

=item apt-packages (default: empty)

Space-separated Debian packages to install in every job, for distributions
that need a system library to build or test.

=back

=head2 What it does

=over

=item C<perl-versions>

Asks L<perl-actions/perl-versions|https://github.com/perl-actions/perl-versions>
which C<perldocker/perl-tester> images exist from C<since-perl> up, for the
test matrix.

=item C<build>

In C<perldocker/perl-tester:latest>: checks out the source, installs the
missing C<Dist::Zilla> plugins and author dependencies (for my distributions,
that's my author bundle, L<Dist::Zilla::PluginBundle::Author::GTERMARS>), runs
C<dzil test --all>, then runs C<dzil build> and uploads the tarball.

=item C<test>

For each Perl version (and each C<recommends> setting) in its matching
C<perldocker/perl-tester:VERSION> image: unpacks the tarball, installs its
dependencies, then runs C<perl Makefile.PL>, C<make> and C<make test>.

=back

Every job runs to completion (C<fail-fast> is off), so one failing Perl version
doesn't hide the results of the others.

Those are installed in two passes, because C<dzil> has to load every plugin in
F<dist.ini> before it can list the author dependencies: C<dzil authordeps>
reads F<dist.ini> without loading anything, and names the missing plugins and
bundles; once they're installed, C<dzil listdeps --author> lists the rest.  So
any distribution whose plugins are on CPAN works, without naming them anywhere.

=head2 Distributions that need mod_perl

Distributions that test against a running Apache (e.g. with C<Apache::Test>)
call F<dzil-ci-modperl.yml> instead, with the same C<since-perl> and
C<recommends> inputs:

  jobs:
    ci:
      uses: bleargh45/dzil-github-actions/.github/workflows/dzil-ci-modperl.yml@v1
      with:
        since-perl: "5.22"

It runs the same two stages, with two additions in every job: it builds Apache
httpd and mod_perl from source against that job's Perl (Debian's mod_perl
package is built against the system Perl, not the one in the image), and it
runs the tests verbosely as a non-root user, as Apache refuses to start as
root.

Both workflows share their steps through composite actions in F<actions/>:
F<dzil-prepare> and F<dist-prepare> for the two stages, and F<modperl-prepare>
for the Apache and mod_perl builds.

=head2 Versioning

Callers use the C<v1> tag, which moves forward with each compatible release.
Each release also gets a fixed tag (e.g. C<v1.0.0>), for pinning or rolling
back.  A change that would break existing callers gets a new major version,
C<v2>.

=head2 Testing these workflows

This repository's own CI (F<.github/workflows/self-test.yml>) calls both
workflows by their local paths, against the small sample distribution that
lives in this repository, so each push tests exactly the workflows it
contains.

=head2 Things I learned while setting this up

=head3 Two-stage builds better replicate the final results

Sure, we could rig up a one-stage build that installs all of our dependencies
and then runs C<dzil test> across a variety of Perl versions.  But, that's
really testing "does the I<author's version> of the distribution build/test
successfully?"

What I really wanted, was to replicate the results of

=over

=item a) Can I build the distribution on my end, and turn that into a tarball to upload to CPAN? and,

=item b) Does the tarball I upload to CPAN build/test properly for everyone else?

=back

Using a two-stage build does just that; we do the initial build just like it
would be performed by the Author, and then we carry forwards the distribution
tarball into the second stage where we can test it against a matrix of different
Perl versions.

=head3 Be aware... C<actions/checkout> does not always use C<git>

If C<git> v2.18 or later is not installed, C<actions/checkout> (v2 and later)
instead uses the GitHub REST API to download your source, and you won't get a
F<.git/> directory.

The C<perldocker/perl-tester:*> images include C<git>, so this workflow gets a
real C<git> checkout.  B<If> you need a F<.git/> directory for any of your
tests and you run them in some other container, make sure that it has C<git>
installed before the checkout step.

=head3 Use C<perldocker/perl-tester> images for both builds

The first build runs in C<perldocker/perl-tester:latest>, and the second build
runs each Perl version in the test matrix in its matching
C<perldocker/perl-tester:VERSION> image.

The C<perldocker/perl-tester:*> images I<already> have C<Dist::Zilla> and a
bunch of other testing related modules installed, and that helps save a B<ton>
of time during your build.

=head3 Let C<perl-actions/perl-versions> build the test matrix

My copied workflows each had a hard-coded list of Perl versions, which had to
be edited every time a new Perl was released, and which drifted apart.  Asking
L<perl-actions/perl-versions|https://github.com/perl-actions/perl-versions>
for every C<perl-tester> version from a minimum upwards means a new Perl joins
the matrix on its own.

=head3 Use C<cpm> during the first build

Going on the presumption that you are using an Author Bundle of one sort or
another, you likely only have a I<single> distribution that you need to install
as Author Dependencies (but that it may then in turn depend on a whole bunch of
other stuff).

L<atoomic|https://github.com/atoomic> has provided with a series of
L<perl-actions|https://github.com/perl-actions> that we can use during our
GitHub Actions workflows (this workflow uses two of them), and the
C<perldocker/perl-tester> images come with
L<cpm|https://metacpan.org/release/App-cpm> already installed.

C<cpm> will install all of our dependencies in parallel, which will keep the
time down on this initial build.

=head3 Use C<cpanm --installdeps .> during the second build

L<cpanm|https://metacpan.org/release/App-cpanminus> (via
L<perl-actions/install-with-cpanm|https://github.com/perl-actions/install-with-cpanm>)
installs the dependencies straight from the distribution's own metadata, the
same way that a CPAN client would for anyone else installing it.  Thus, no
need to include a F<cpanfile> in the distribution tarball (you B<did> use
C<[MetaJSON]> in your F<dist.ini> to make sure that you generated a
F<META.json> file, didn't you?)

Further, doing this install as C<cpanm --installdeps .> will ensure that you're
installing I<just> the dependencies and not your module itself.

=head3 Dump info on which version of Perl is being used

While I might be asking for a C<perldocker/perl-tester:5.14> container to run
the tests in, that doesn't help much with figuring out what I<minor> version of
Perl is running.  Nor does it help indicate what patches (if any) are in use,
or what settings were used to compile Perl.

Thus, having a step that simply runs C<perl -V> is useful.  While you may
never need that info, the B<one> time that you do, it will be worth having.

For the same reason, the first build also runs C<dzil --version>, so that you
can tell which release of C<Dist::Zilla> built the tarball.

=head3 Archive the install logs when a build fails

If a job fails, it uploads its dependency install logs as an artifact, so that
you can see what went wrong: the C<cpm> build logs from the first build, and
the C<cpanm> build logs from the second.

Artifact names have to be unique within a run, so each test job names its log
after its own Perl version (and C<recommends> setting); otherwise only the
first failing job's log would be kept.

=head3 A reusable workflow can't take extra steps

A caller can't add steps to a reusable workflow's jobs, so anything that varies
between distributions has to be an input.  That's why there are so few of
them, and why each one exists only because one of my distributions needed it.

=head1 Author

Graham TerMarsch (cpan@howlingfrog.com)

=head1 See Also

=over

=item L<Dist::Zilla>

=item L<perldocker/perl-tester|https://github.com/Perl/docker-perl-tester>

=item L<perl-actions/perl-versions|https://github.com/perl-actions/perl-versions>

=item L<perl-actions/install-with-cpanm|https://github.com/perl-actions/install-with-cpanm>

=item L<Reusing workflows|https://docs.github.com/en/actions/how-tos/reuse-automations/reuse-workflows>

=back

=cut
