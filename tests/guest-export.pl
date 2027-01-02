#!/usr/bin/perl
# Run only in a disposable OpenBSD guest with a newly created build account.
use strict;
use warnings;
use FindBin qw($RealBin);
use lib "$RealBin/../scripts";
use GuestExport ();

die "Expected a disposable OpenBSD guest\n" unless $^O eq 'openbsd' && $> == 0;
my ( $uid, $gid, $home ) = ( getpwnam 'simplexbuild' )[ 2, 3, 7 ];
die "Missing fixture account\n"
  unless $uid && $gid && $home eq '/home/simplexbuild';
my @target = qw(build 8.0 amd64 stable sqlite);
my @files  = GuestExport::plan(@target);
my ($variant) = $files[0][0] =~ m{\Aout/([^/]+)/};
die "Invalid fixture plan\n" unless $variant && @files == 3;
mkdir 'out', 0700 or die "mkdir out: $!\n";

sub child {
    my ($work) = @_;
    my $pid = fork // die "fork: $!\n";
    if ( !$pid ) {
        $work->();
        exit 0;
    }
    die "Guest operation failed\n" unless waitpid( $pid, 0 ) == $pid && $? == 0;
}

child(
    sub {
        GuestExport::drop_privileges( $uid, $gid );
        chdir $home or die "chdir: $!\n";
        mkdir 'out', 0700 or die "mkdir builder output: $!\n";
        mkdir "out/$variant", 0700 or die "mkdir variant: $!\n";
        for my $asset (@files) {
            open my $fh, '>:raw', $asset->[0] or die "create fixture: $!\n";
            print {$fh} "guest\0$asset->[1]" or die "write fixture: $!\n";
            close $fh or die "close fixture: $!\n";
        }
    }
);

child(
    sub {
        GuestExport::run(@target);
        die "Export retained privileges\n" unless $< == $uid && $> == $uid;
    }
);
for my $asset (@files) {
    open my $fh, '<:raw', "out/$asset->[1]" or die "open export: $!\n";
    die "Invalid export owner\n" unless ( stat $fh )[4] == 0;
    local $/;
    die "Export mismatch\n" unless ( <$fh> // '' ) eq "guest\0$asset->[1]";
    close $fh or die "close export: $!\n";
}
print "OpenBSD guest export passed\n";
