#!/usr/bin/perl
use strict;
use warnings;
use File::Temp qw(tempfile);

# Host-side adapter that runs a ksh stage inside the vmactions OpenBSD guest.
#
# The GitHub job executing this script runs on the Linux runner; the "openbsd"
# helper command executes the generated temporary script in the guest. Only
# upgrade, check, build, toolchain-build, and toolchain-validate stages are
# allowed. upgrade triggers a guest reboot, check polls for the guest to return
# with the requested channel/kernel, build validates the channel/backend
# arguments, installs packages, restores the packaged private toolchain into an
# unprivileged builder account, and runs scripts/build.pl inside the guest.
# The toolchain stages build, validate, and package the private GHC and
# cabal-install without installing them outside that account's prefix.

my ( $stage, @arguments ) = @ARGV;
my %scripts = (
    upgrade              => 'upgrade-vm.ksh',
    check                => 'check-vm.ksh',
    build                => 'build-vm.ksh',
    'toolchain-build'    => 'toolchain-vm.ksh',
    'toolchain-validate' => 'toolchain-vm.ksh',
);
die "Usage: $0 upgrade|check stable|current\n"
  . "       $0 build stable|current [sqlite|postgresql|all]\n"
  . "       $0 toolchain-build|toolchain-validate stable|current amd64|arm64\n"
  unless defined $stage && exists $scripts{$stage} && @arguments;

my ( $channel, $target ) = @arguments;
die "Invalid OpenBSD channel\n"
  unless defined $channel && $channel =~ /\A(?:stable|current)\z/;

if ( $stage eq 'build' ) {
    my $backend = $target // 'sqlite';
    die "Usage: $0 build stable|current [sqlite|postgresql|all]\n"
      unless @arguments <= 2 && $backend =~ /\A(?:sqlite|postgresql|all)\z/;
    @arguments = ( $channel, $backend );
}
elsif ( $stage =~ /\Atoolchain-/ ) {
    die
"Usage: $0 toolchain-build|toolchain-validate stable|current amd64|arm64\n"
      unless @arguments == 2
      && defined $target
      && $target =~ /\A(?:amd64|arm64)\z/;
}
else {
    die "Usage: $0 upgrade|check stable|current\n" unless @arguments == 1;
}

# The temp script lives under the runner temp directory (RUNNER_TEMP), is
# deleted on exit, and is executed in the guest by the openbsd helper command.
my $temp_dir = $ENV{RUNNER_TEMP} // die "Missing RUNNER_TEMP\n";
my ( $script, $path ) = tempfile(
    'simplex-guest-XXXXXXXX',
    DIR    => $temp_dir,
    UNLINK => 1
);

# Stage, channel, backend, and architecture were validated against fixed
# enumerations above; interpolating them here cannot inject shell syntax into
# the generated script.
my ( $guest_script, $guest_arguments );
if ( $stage eq 'build' ) {
    $guest_script = $scripts{build};
    my $sha  = $ENV{GITHUB_SHA} // '';
    my $arch = $ENV{DIST_ARCH}  // "amd64";
    die "Invalid build architecture\n" unless $arch =~ /\A(?:amd64|arm64)\z/;
    my $repo = $ENV{GITHUB_REPOSITORY} // '';
    my $run  = $ENV{GITHUB_RUN_ID}     // '';
    die "Invalid build provenance\n"
      unless $sha =~ /\A[a-f0-9]{40}\z/
      && $run     =~ /\A[1-9][0-9]*\z/
      && $repo    =~ m{\A[\w.-]+/[\w.-]+\z};
    print {$script}
"export DIST_ARCH=$arch DIST_COMMIT=$sha DIST_RUN=https://github.com/$repo/actions/runs/$run\n"
      or die "write $path: $!\n";
    $guest_arguments = join ' ', @arguments;
}
elsif ( $stage eq 'toolchain-build' || $stage eq 'toolchain-validate' ) {
    $guest_script = $scripts{$stage};
    my $guest_stage = $stage eq 'toolchain-build' ? 'build' : 'validate';
    $guest_arguments = "$guest_stage $channel $target";
}
else {
    $guest_script    = $scripts{$stage};
    $guest_arguments = $channel;
}
print {$script} "exec /bin/ksh scripts/$guest_script $guest_arguments\n"
  or die "write $path: $!\n";
close $script or die "close $path: $!\n";

# After upgrade-vm.ksh schedules a reboot, the SSH/helper endpoint is briefly
# unavailable. Poll up to 36 attempts; each attempt is bounded by a 120-second
# timeout call (with a forced kill fallback) followed by a 10-second pause so
# slower emulated guests can finish workspace sync before the check runs.
# check-vm.ksh verifies the boot-time marker changed and the kernel matches the
# requested channel.
if ( $stage eq 'check' ) {
    my $last_detail = 'not started';
    for my $attempt ( 1 .. 36 ) {
        my $status = system( 'timeout', '-k', '5s', '120s', 'openbsd', $path );
        die "Cannot execute timeout for guest check: $!\n" if $status == -1;
        exit 0                                             if $status == 0;
        my $code = $status >> 8;
        my $detail =
          ( $status & 127 )
          ? 'signal ' . ( $status & 127 )
          : "exit $code";
        $last_detail = $detail;
        die "Guest check failed with non-retryable error ($detail)\n"
          if $code == 2 || $code == 126 || $code == 127;
        printf STDERR "Guest check attempt %d/36 failed (%s)\n",
          $attempt, $detail
          if $attempt < 36;
        sleep 10 if $attempt < 36;
    }
    die
"Guest did not reboot into the selected OpenBSD channel (last attempt $last_detail)\n";
}

my $status = system( 'openbsd', $path );
die "Cannot execute openbsd for guest $stage: $!\n" if $status == -1;
die "Guest $stage failed ("
  . (
    ( $status & 127 )
    ? 'signal ' . ( $status & 127 )
    : 'exit ' . ( $status >> 8 )
  )
  . ")\n"
  if $status != 0;
