#!/usr/bin/perl
use strict;
use warnings;
use Digest::SHA;
use File::Basename qw(dirname);
use File::Spec;
use FindBin qw($RealBin);

# Read-only validation of repository manifests, versions, and toolchain plans.
# This catches manifest drift before downloads or native builds are started.

$ENV{LC_ALL} = 'C';
my $project = dirname($RealBin);
chdir $project or die "chdir $project: $!\n";

sub read_lines {
    my ($path) = @_;
    open my $fh, '<:raw', $path or die "open $path: $!\n";
    my @lines = <$fh>;
    close $fh or die "close $path: $!\n";
    chomp @lines;
    return @lines;
}

my %versions;
my %seen_versions;
for my $line ( read_lines('sources/versions.tsv') ) {
    die "Invalid versions.tsv line: $line\n"
      unless $line =~ /\A([A-Za-z0-9][A-Za-z0-9._-]*)\t([0-9][A-Za-z0-9._-]*)\z/;
    die "Duplicate versions.tsv key: $1\n" if $seen_versions{$1}++;
    $versions{$1} = $2;
}
for my $key (qw(simplex ghc ghc-bootstrap cabal-install openbsd-stable)) {
    die "Missing versions.tsv key: $key\n" unless defined $versions{$key};
}

my @source_files = qw(
    sources/chat.tsv
    sources/mq.tsv
    sources/postgresql.tsv
    sources/ghc.tsv
    sources/cabal-install.tsv
    sources/bootstrap.tsv
);
my %destinations;
for my $file (@source_files) {
    my %file_destinations;
    for my $line ( read_lines($file) ) {
        my ( $target, $digest, $url, @extra ) = split /\t/, $line, -1;
        die "Invalid manifest record in $file: $line\n"
          unless !@extra
          && defined $url
          && defined $target
          && $target =~ m{\A[A-Za-z0-9][A-Za-z0-9._+/\-]*\z}
          && $target !~ m{(?:^|/)\.{1,2}(?:/|$)|//|/$}
          && $digest =~ /\A[0-9a-f]{64}\z/;
        die "Duplicate destination $target in $file\n"
          if $file_destinations{$target}++;
        my $valid_url =
             $url =~ m{\Ahttps://codeload\.github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/tar\.gz/[0-9a-f]{40}\z}
          || $url =~ m{\Ahttps://downloads\.haskell\.org/ghc/[0-9]+\.[0-9]+\.[0-9]+/ghc-[0-9.]+-(?:src|testsuite)\.tar\.xz\z}
          || $url =~ m{\Ahttps://hackage\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*/(?:[A-Za-z0-9.-]+-[0-9][0-9.]*\.tar\.gz|revision/[0-9]+\.cabal)\z}
          || $url =~ m{\Ahttps://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*\.tar\.gz\z}
          || $url =~ m{\Ahttps://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*\/revision\/[0-9]+\.cabal\z};
        die "Invalid source URL in $file: $url\n" unless $valid_url;
    }
    $destinations{$file} = 1;
}

require JSON::PP;
my $json = JSON::PP->new;
for my $spec (
    [ 'sources/cabal-install.openbsd.json', 'cabal-install' ],
    [ 'sources/ghc.tsv', 'versions-only' ],
  )
{
    my ( $path, $kind ) = @$spec;
    next unless $kind eq 'cabal-install';
    open my $fh, '<:raw', $path or die "open $path: $!\n";
    local $/;
    my $plan = $json->decode(<$fh> // '');
    close $fh or die "close $path: $!\n";
    die "Invalid $path dependencies\n"
      unless ref $plan eq 'HASH' && ref $plan->{dependencies} eq 'ARRAY';
    for my $dep ( @{ $plan->{dependencies} } ) {
        die "Invalid bootstrap dependency source in $path\n"
          unless ( $dep->{source} // '' ) =~ /\A(?:hackage|local)\z/;
        die "Invalid bootstrap dependency package in $path\n"
          unless ( $dep->{package} // '' ) =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/;
        die "Invalid bootstrap dependency version in $path\n"
          unless ( $dep->{version} // '' ) =~ /\A[0-9][A-Za-z0-9._-]*\z/;
        if ( $dep->{source} eq 'hackage' ) {
            die "Invalid Hackage digest in $path\n"
              unless ( $dep->{src_sha256} // '' ) =~ /\A[0-9a-f]{64}\z/
              && ( $dep->{cabal_sha256} // '' ) =~ /\A[0-9a-f]{64}\z/;
        }
    }
}

# Verify the documented integration patch series differ only where expected;
# offset changes are legitimate when the vendored and standalone snapshots
# differ, but any other divergence must be reviewed explicitly.
my @allowed_diff = qw(patch-cabal_project patch-simplexmq_cabal);
my $diff_output = '';
{
    open my $pipe, '-|', 'diff', '-rq', 'patches/chat/simplexmq', 'patches/mq/main'
      or die "start diff: $!\n";
    local $/;
    $diff_output = <$pipe> // '';
    close $pipe;
    my $status = $? >> 8;
    die "diff failed internally (status $status)\n" if $status > 1;
}
my @diff = split /\n/, $diff_output;
for my $line (@diff) {
    next unless $line =~ m{^Files \Qpatches/chat/simplexmq/\E([^ ]+) and };
    my $name = $1;
    die "Unexpected divergence between vendored and standalone patch series: $line\n"
      unless grep { $_ eq $name } @allowed_diff;
}
for my $line (@diff) {
    next unless $line =~ m{^Only in patches/chat/simplexmq: (.+)$};
    die "Unexpected file only in vendored patch series: $1\n";
}
for my $line (@diff) {
    next unless $line =~ m{^Only in patches/mq/main: (.+)$};
    die "Unexpected file only in standalone patch series: $1\n"
      unless $1 eq 'patch-cabal_project';
}

# The configure headers are installed verbatim into both prepared trees; keep
# the Chat and MQ copies byte-identical so generated builds cannot drift.
for my $pair (
    [
        'patches/chat/network/HsNetworkConfig.h',
        'patches/mq/network/HsNetworkConfig.h'
    ],
    [
        'patches/chat/unix-time/UnixTimeConfig.h',
        'patches/mq/unix-time/UnixTimeConfig.h'
    ]
  )
{
    my ( $left, $right ) = @$pair;
    open my $left_fh, '<:raw', $left or die "open $left: $!\n";
    open my $right_fh, '<:raw', $right or die "open $right: $!\n";
    local $/;
    my $left_content  = <$left_fh>  // '';
    my $right_content = <$right_fh> // '';
    close $left_fh  or die "close $left: $!\n";
    close $right_fh or die "close $right: $!\n";
    die "Configure headers differ: $left and $right\n"
      unless $left_content eq $right_content;
}

print "Manifest and repository consistency checks passed.\n";
