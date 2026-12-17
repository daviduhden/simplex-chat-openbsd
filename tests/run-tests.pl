#!/usr/bin/perl
use strict;
use warnings;
use Cwd qw(abs_path);
use File::Path qw(make_path remove_tree);
use File::Temp qw(tempdir);
use FindBin qw($RealBin);
use Test::More;

my $project = abs_path("$RealBin/..") // die "Cannot resolve project root\n";
chdir $project or die "chdir $project: $!\n";

sub run_command {
    my (@command) = @_;
    open my $pipe, '-|', @command or die "start $command[0]: $!\n";
    my $output = do { local $/; <$pipe> // '' };
    close $pipe;
    return ( $? == 0, $output, $? );
}

{
    my $failed = 0;
    open my $fh, '<:raw', 'sources/versions.tsv' or die "open versions.tsv: $!\n";
    my %keys;
    while (<$fh>) {
        chomp;
        my ( $key, $value ) = split /\t/, $_, -1;
        $failed++ unless defined $value && $key =~ /\A[A-Za-z0-9._-]+\z/ && $value =~ /\A[0-9][0-9A-Za-z._-]*\z/;
        $keys{$key} = $value;
    }
    close $fh;
    ok( !$failed, 'versions manifest is well formed' );
    ok( exists $keys{ghc} && exists $keys{'cabal-install'}, 'versions manifest has required keys' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    my ( $ok, $out ) = run_command(
        'perl', 'scripts/prepare-sources.pl', 'bogus', "$work/tree",
        "$work/cache", 'sqlite'
    );
    ok( !$ok, 'prepare-sources rejects an unknown profile' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path("$work/cache");
    my ( $ok, $out ) = run_command(
        'env', 'SOURCE_OFFLINE=1', 'perl', 'scripts/prepare-sources.pl',
        'chat', "$work/tree", "$work/cache", 'sqlite'
    );
    ok( !$ok, 'prepare-sources fails closed with an incomplete offline cache' );
    ok( !-e "$work/tree", 'prepare-sources removes a partial destination tree' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path("$work/cache");
    my ( $ok, $out ) = run_command(
        'env', 'SOURCE_OFFLINE=1', 'perl', 'scripts/prepare-toolchain.pl',
        "$work/tree", "$work/cache", 'stable', 'amd64'
    );
    ok( !$ok, 'prepare-toolchain fails closed with an incomplete offline cache' );
    ok( !-e "$work/tree", 'prepare-toolchain removes a partial destination tree' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    my ( $ok, $out ) = run_command(
        'env', 'GITHUB_REF_TYPE=branch', 'GITHUB_REF_NAME=main',
        'perl', 'scripts/publish.pl', '--check-tag'
    );
    ok( !$ok, 'publish --check-tag rejects a branch ref' );
    ( $ok, $out ) = run_command(
        'env', 'GITHUB_REF_TYPE=tag', 'GITHUB_REF_NAME=v1.2.3',
        'perl', 'scripts/publish.pl', '--check-tag'
    );
    ok( $ok, 'publish --check-tag accepts a safe tag ref' );
}

{
    open my $fh, '<:raw', 'scripts/build-cabal.sh' or die "open build-cabal.sh: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    my $before = index( $source, 'check_ghc_tool' );
    my $after  = index( $source, 'check_toolchain_tools', index( $source, 'built_cabal' ) );
    ok( $before >= 0 && $after > $before,
        'build-cabal validates GHC before compiling and full toolchain after installing cabal' );
}

done_testing();
