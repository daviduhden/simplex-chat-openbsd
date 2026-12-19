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

{
    my @workflows = sort glob '.github/workflows/*.yml .github/workflows/*.yaml';
    my @actions   = sort glob '.github/actions/*/action.yml .github/actions/*/action.yaml';
    ok( @workflows > 0, 'workflow files are present' );

    my ( $manual_only, $pinned, $commented, $read_only, $no_persist, $timeouts ) =
      ( 1, 1, 1, 1, 1, 1 );
    my @problems;
    for my $file ( @workflows, @actions ) {
        open my $fh, '<:raw', $file or die "open $file: $!\n";
        my $source = do { local $/; <$fh> // '' };
        close $fh;
        my @lines = split /\n/, $source;
        if ( $file =~ m{\A\.github/workflows/} ) {
            $manual_only = 0 unless $source =~ /^  workflow_dispatch:/m;
            $read_only = 0 unless $source =~ /^permissions:\n  contents: read\n/m;
            $timeouts = 0
              unless $source =~ /^    timeout-minutes:\s*[1-9][0-9]*\s*$/m;
            for my $line (@lines) {
                next if $line =~ /^\s*#/;
                if ( $line
                    =~ /^  (?:push|pull_request|pull_request_target|schedule|workflow_run|release|repository_dispatch|issues|issue_comment|workflow_call):/
                  )
                {
                    $manual_only = 0;
                    push @problems, "$file has an automatic trigger: $line";
                }
            }
        }
        for my $i ( 0 .. $#lines ) {
            my $line = $lines[$i];
            if ( $line =~ /^(\s*(?:-\s+)?uses:\s*)(\S+)(.*)$/ ) {
                my ( $ref, $rest ) = ( $2, $3 );
                next if $ref =~ m{\A\./};
                if ( $ref !~ /\@[0-9a-f]{40}\z/ ) {
                    $pinned = 0;
                    push @problems, "$file has an unpinned action reference: $ref";
                }
                if ( $rest !~ /\s#\s*v?\d/ ) {
                    $commented = 0;
                    push @problems, "$file lacks a same-line version comment: $ref";
                }
            }
            if ( $line =~ /uses:\s*actions\/checkout\@/ ) {
                my $end   = $i + 6 > $#lines ? $#lines : $i + 6;
                my $block = join "\n", @lines[ $i .. $end ];
                if ( $block !~ /^\s+persist-credentials:\s*false\s*$/m ) {
                    $no_persist = 0;
                    push @problems,
                      "$file checkout does not disable credential persistence";
                }
            }
        }
    }
    ok( $manual_only, 'workflows use only workflow_dispatch triggers' );
    ok( $pinned, 'external action references are pinned to full commit SHAs' );
    ok( $commented,
        'external action references have same-line version comments' );
    ok( $read_only, 'workflows declare top-level read-only permissions' );
    ok( $no_persist, 'checkout steps disable credential persistence' );
    ok( $timeouts, 'workflows define job timeouts' );
    diag($_) for @problems;
}

{
    ok( -f '.github/SECURITY.md', 'security policy is present' );
    ok( -f '.github/VULNERABILITY_REPORT.yml',
        'private vulnerability report form is present' );
    ok( -f '.github/ISSUE_TEMPLATE/config.yml',
        'issue template configuration is present' );
    for my $file ( '.github/SECURITY.md', '.github/ISSUE_TEMPLATE/config.yml' ) {
        open my $fh, '<:raw', $file or die "open $file: $!\n";
        my $source = do { local $/; <$fh> // '' };
        close $fh;
        like(
            $source,
            qr{https://github\.com/daviduhden/simplex-chat-openbsd/security/advisories/new},
            "$file links to private vulnerability reporting"
        );
    }
    open my $dep, '<:raw', '.github/dependabot.yml'
      or die "open dependabot.yml: $!\n";
    my $source = do { local $/; <$dep> // '' };
    close $dep;
    like( $source, qr/^version:\s*2$/m, 'dependabot configuration uses version 2' );
    like( $source, qr/package-ecosystem:\s*"github-actions"/,
        'dependabot monitors GitHub Actions' );
    unlike( $source, qr/^\s*ignore:/m,
        'dependabot configuration does not ignore dependencies' );
}

done_testing();
