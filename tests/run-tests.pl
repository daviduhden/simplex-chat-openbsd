#!/usr/bin/perl
use strict;
use warnings;
use Cwd qw(abs_path);
use File::Path qw(make_path remove_tree);
use File::Temp qw(tempdir);
use FindBin qw($RealBin);
use Test::More;
use lib "$RealBin/../scripts";
use PatchResult ();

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
    my $exact = "Hunk #1 succeeded at 7.\n";
    ok( PatchResult::is_exact( 1, $exact ), 'exact patch accepted' );
    ok( PatchResult::is_exact( 1, "|Report failed reads, fuzz and offset.\n$exact" ),
        'echoed header text does not diagnose drift' );
    ok( !PatchResult::is_exact( 0, $exact ), 'unsuccessful process rejected' );
    for my $diagnostic (
        'Hunk #2 succeeded at 28 (offset -1 lines).',
        'Hunk #2 succeeded at 30 (offset 1 line).',
        'Hunk #2 succeeded at 29 with fuzz 1.',
        'Hunk #2 FAILED at 29.',
        'Hunk #2 ignored at 29.',
        '1 out of 2 hunks failed',
        'Reversed (or previously applied) patch detected!'
      )
    {
        ok( !PatchResult::is_exact( 1, "$exact$diagnostic\n" ),
            "reject diagnostic after a clean hunk: $diagnostic" );
    }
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
    open my $fh, '<:raw', 'scripts/build-toolchain.sh'
      or die "open build-toolchain.sh: $!\n";
    my $script = do { local $/; <$fh> };
    close $fh or die "close build-toolchain.sh: $!\n";

    # Check the inputs to find, not incidental mentions elsewhere in the script.
    my ($paths) = $script =~ /^\s*find\s+([^|]+?)\s+-type f -print\s*\|/m;
    my %inputs = map { $_ => 1 } split /\s+/, ( $paths // '' );
    for my $file (qw(bootstrap-toolchain.sh prepare-toolchain.pl PatchResult.pm)) {
        ok( $inputs{"scripts/$file"}, "toolchain input inventory includes $file" );
    }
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

    my ( $manual_only, $pinned, $commented, $read_only, $no_persist,
        $timeouts, $concurrency_ok ) = ( 1, 1, 1, 1, 1, 1, 1 );
    my @problems;
    my $clean = sub {
        my ($value) = @_;
        $value =~ s/^\s+//;
        $value =~ s/\s+#.*$//;
        $value =~ s/\s+$//;
        return $value;
    };
    for my $file ( @workflows, @actions ) {
        open my $fh, '<:raw', $file or die "open $file: $!\n";
        my $source = do { local $/; <$fh> // '' };
        close $fh;
        my @lines = split /\n/, $source;
        if ( $file =~ m{\A\.github/workflows/} ) {
            my @on_lines;
            my $in_on    = 0;
            my $on_blocks = 0;
            for my $line (@lines) {
                if ( $line =~ /^(?:"on"|'on'|on):\s*(?:#.*)?$/ ) {
                    $on_blocks++;
                    $in_on = 1;
                    next;
                }
                if ( $line =~ /^(?:"on"|'on'|on):/ ) {
                    $in_on = 0;
                    $manual_only = 0;
                    push @problems, "$file uses an inline trigger declaration";
                    next;
                }
                if ($in_on) {
                    if ( $line =~ /^\S/ ) {
                        $in_on = 0;
                    }
                    elsif ( $line !~ /^\s*(?:#.*)?$/ ) {
                        push @on_lines, $line;
                    }
                }
            }
            my @event_lines = grep { /^  \S/ } @on_lines;
            unless ( $on_blocks == 1
                && @event_lines == 1
                && $event_lines[0]
                =~ /^  (?:"workflow_dispatch"|'workflow_dispatch'|workflow_dispatch):\s*(?:#.*)?$/ )
            {
                $manual_only = 0;
                push @problems,
                  "$file must use workflow_dispatch as its only trigger";
            }
            for my $line (@on_lines) {
                next
                  if $line
                  =~ /^  (?:"workflow_dispatch"|'workflow_dispatch'|workflow_dispatch):\s*(?:#.*)?$/;
                next if $line =~ /^\s{4,}\S/;
                if ( $line !~ /^\s*#/ ) {
                    $manual_only = 0;
                    push @problems, "$file has an unexpected trigger: $line";
                }
            }

            my @top_perms;
            my $in_perms    = 0;
            my $perm_blocks = 0;
            for my $line (@lines) {
                if ( $line =~ /^permissions:\s*(?:#.*)?$/ ) {
                    $perm_blocks++;
                    $in_perms = 1;
                    next;
                }
                if ( $line =~ /^permissions:/ ) {
                    $in_perms = 0;
                    $read_only = 0;
                    push @problems,
                      "$file has an invalid top-level permissions declaration";
                    next;
                }
                if ($in_perms) {
                    if ( $line =~ /^\S/ ) {
                        $in_perms = 0;
                    }
                    elsif ( $line !~ /^\s*(?:#.*)?$/ ) {
                        push @top_perms, $clean->($line);
                    }
                }
            }
            unless ( $perm_blocks == 1
                && @top_perms == 1
                && $top_perms[0] eq 'contents: read' )
            {
                $read_only = 0;
                push @problems,
                  "$file must declare exactly top-level permissions: contents: read";
            }

            my @conc_lines;
            my $in_conc    = 0;
            my $conc_blocks = 0;
            for my $line (@lines) {
                if ( $line =~ /^concurrency:\s*(?:#.*)?$/ ) {
                    $conc_blocks++;
                    $in_conc = 1;
                    next;
                }
                if ( $line =~ /^concurrency:/ ) {
                    $in_conc = 0;
                    $concurrency_ok = 0;
                    push @problems,
                      "$file has an invalid concurrency declaration";
                    next;
                }
                if ($in_conc) {
                    if ( $line =~ /^\S/ ) {
                        $in_conc = 0;
                    }
                    elsif ( $line !~ /^\s*(?:#.*)?$/ ) {
                        push @conc_lines, $clean->($line);
                    }
                }
            }
            my $conc_source = join "\n", @conc_lines;
            unless ( $conc_blocks == 1
                && $conc_source =~ /^group:\s*\S+/m
                && $conc_source =~ /^cancel-in-progress:\s*false$/m )
            {
                $concurrency_ok = 0;
                push @problems,
                  "$file must set per-ref concurrency without cancelling runs";
            }

            my %jobs;
            my $current_job;
            my $in_jobs = 0;
            for my $line (@lines) {
                if ( $line =~ /^jobs:\s*(?:#.*)?$/ ) {
                    $in_jobs = 1;
                    next;
                }
                if ($in_jobs) {
                    if ( $line =~ /^\S/ ) {
                        $in_jobs = 0;
                        next;
                    }
                    if ( $line =~ /^  (["']?)([A-Za-z0-9_-]+)\1:\s*(?:#.*)?$/ )
                    {
                        $current_job = $2;
                        $jobs{$current_job} = [] unless exists $jobs{$current_job};
                        next;
                    }
                    push @{ $jobs{$current_job} }, $line if defined $current_job;
                }
            }
            $timeouts = 0 unless %jobs;
            for my $job ( sort keys %jobs ) {
                my @job_lines = @{ $jobs{$job} };
                my $job_source = join "\n", @job_lines;
                unless ( $job_source =~ /^    timeout-minutes:\s*[1-9][0-9]*\s*$/m )
                {
                    $timeouts = 0;
                    push @problems,
                      "$file job $job lacks a positive timeout-minutes";
                }
                my @job_perms;
                my $job_perms_declared = 0;
                for my $i ( 0 .. $#job_lines ) {
                    my $jline = $job_lines[$i];
                    if ( $jline =~ /^    permissions:\s*(?:#.*)?$/ ) {
                        $job_perms_declared = 1;
                        for my $k ( $i + 1 .. $#job_lines ) {
                            next if $job_lines[$k] =~ /^\s*(?:#.*)?$/;
                            last if $job_lines[$k] =~ /^    \S/;
                            push @job_perms, $clean->($job_lines[$k]);
                        }
                    }
                    elsif ( $jline =~ /^    permissions:/ ) {
                        $job_perms_declared = 1;
                        push @job_perms, 'INVALID';
                    }
                }
                if ( $job eq 'publish' ) {
                    my @expected = sort ( 'actions: read', 'contents: write' );
                    my @actual   = sort @job_perms;
                    unless ( $job_perms_declared
                        && join( "\n", @actual ) eq join( "\n", @expected ) )
                    {
                        $read_only = 0;
                        push @problems,
                          "$file publish job must declare only actions: read and contents: write";
                    }
                }
                elsif ($job_perms_declared) {
                    $read_only = 0;
                    push @problems,
                      "$file job $job must not declare job-level permissions";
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
                if ( $rest !~ /\s#\s*v?\d+\.\d+\.\d+/ ) {
                    $commented = 0;
                    push @problems, "$file lacks a same-line version comment: $ref";
                }
            }
            if ( $line =~ /^(\s*)-\s+uses:\s*actions\/checkout\@/ ) {
                my $step_indent = length $1;
                my @step_lines  = ($line);
                for my $k ( $i + 1 .. $#lines ) {
                    my $next_line = $lines[$k];
                    next if $next_line =~ /^\s*$/;
                    if ( $next_line =~ /^(\s*)\S/
                        && length($1) <= $step_indent )
                    {
                        last;
                    }
                    push @step_lines, $next_line;
                }
                my $block = join "\n", @step_lines;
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
    ok( $read_only,
        'workflows declare minimal top-level and publish-job permissions' );
    ok( $no_persist, 'checkout steps disable credential persistence' );
    ok( $timeouts, 'every workflow job defines a positive timeout' );
    ok( $concurrency_ok, 'workflows serialize runs without cancellation' );
    diag($_) for @problems;
}

{
    open my $fh, '<:raw', 'scripts/build-vm.ksh'
      or die "open build-vm.ksh: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/\bcurl\b/, 'build VM installs curl for HTTPS downloads' );

    open $fh, '<:raw', 'scripts/build.pl' or die "open build.pl: $!\n";
    $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/for my \$tool \(qw\([^)]*\bcurl\b/,
        'build.pl requires curl before running Cabal' );
    like( $source, qr{url:\s*https://hackage\.haskell\.org/},
        'build.pl pins the Hackage repository to HTTPS' );
    like( $source, qr/http-transport:\s*curl\b/,
        'build.pl selects the curl transport for Cabal' );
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
    like( $source, qr/^version:\s*2$/m,
        'dependabot configuration uses version 2' );
    like( $source, qr/package-ecosystem:\s*"github-actions"/,
        'dependabot monitors GitHub Actions' );
    for my $directory ( '"/"', '"/.github/actions/*"' ) {
        like( $source, qr/^\s*-\s*\Q$directory\E\s*$/m,
            "dependabot monitors $directory" );
    }
    like( $source, qr/^\s+interval:\s*"weekly"\s*$/m,
        'dependabot checks for updates weekly' );
    like( $source, qr/^\s+update-types:\s*$/m,
        'dependabot groups update types' );
    unlike( $source, qr/^\s*(?:allow|ignore):/m,
        'dependabot configuration does not restrict or ignore dependencies' );

    open my $publish, '<:raw', 'scripts/publish.pl'
      or die "open publish.pl: $!\n";
    my $publish_source = do { local $/; <$publish> // '' };
    close $publish;
    unlike( $publish_source, qr/simplex-\d+\.\d+\.\d+\.\d+-openbsd/,
        'publish.pl derives the release version from sources/versions.tsv' );
    for my $doc ( sort glob 'docs/*.md' ) {
        ( my $name = $doc ) =~ s{\A.*/}{};
        like( $publish_source, qr/\b\Q$name\E\b/,
            "publish.pl allowlists bundled doc $doc" );
    }
}

done_testing();
