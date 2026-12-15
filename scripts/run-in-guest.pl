#!/usr/bin/perl
use strict;
use warnings;
use File::Temp qw(tempfile);

# Host-side adapter that runs a ksh stage inside the vmactions OpenBSD guest.
#
# The GitHub job executing this script runs on the Linux runner; the "openbsd"
# helper command executes the generated temporary script in the guest. Only
# upgrade, check, and build stages are allowed. upgrade triggers a guest reboot,
# check polls for the guest to return with the requested channel/kernel, and
# build validates the channel/backend arguments, installs packages, drops to an
# unprivileged builder account, and runs scripts/build.pl inside the guest.

my ( $stage, $channel, $backend ) = @ARGV;
my %scripts = (
    upgrade => 'upgrade-vm.ksh',
    check   => 'check-vm.ksh',
    build   => 'build-vm.ksh',
);
die "Usage: $0 upgrade|check stable|current\n"
  . "       $0 build stable|current [sqlite|postgresql|all]\n"
  unless exists $scripts{$stage}
  && defined $channel
  && $channel =~ /\A(?:stable|current)\z/;

# Build accepts an optional backend (default sqlite); upgrade/check take exactly
# two arguments. Reject malformed input before creating a guest script.
if ( $stage eq 'build' ) {
    $backend //= 'sqlite';
    die "Usage: $0 build stable|current [sqlite|postgresql|all]\n"
      unless @ARGV <= 3 && $backend =~ /\A(?:sqlite|postgresql|all)\z/;
}
else {
    die "Usage: $0 upgrade|check stable|current\n" unless @ARGV == 2;
}

# The temp script lives under the runner temp directory (RUNNER_TEMP), is
# deleted on exit, and is executed in the guest by the openbsd helper command.
my $temp_dir = $ENV{RUNNER_TEMP} // die "Missing RUNNER_TEMP\n";
my ( $script, $path ) = tempfile(
    'simplex-guest-XXXXXXXX',
    DIR    => $temp_dir,
    UNLINK => 1
);

# Stage, channel, and backend were validated against fixed enumerations above;
# interpolating them here cannot inject shell syntax into the generated script.
my $arguments = $stage eq 'build' ? "$channel $backend" : $channel;
print {$script} "exec /bin/ksh scripts/$scripts{$stage} $arguments\n"
  or die "write $path: $!\n";
close $script or die "close $path: $!\n";

# After upgrade-vm.ksh schedules a reboot, the SSH/helper endpoint is briefly
# unavailable. Poll up to 36 attempts; each attempt is bounded by a 20-second
# timeout call and followed by a 10-second pause (about 18 minutes worst case).
# check-vm.ksh verifies the boot-time marker changed and the kernel matches the
# requested channel.
if ( $stage eq 'check' ) {
    for my $attempt ( 1 .. 36 ) {
        exit 0   if system( 'timeout', '20s', 'openbsd', $path ) == 0;
        sleep 10 if $attempt < 36;
    }
    die "Guest did not reboot into the selected OpenBSD channel\n";
}

system( 'openbsd', $path ) == 0 or die "Guest $stage failed (status $?)\n";
