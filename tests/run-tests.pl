#!/usr/bin/perl
use strict;
use warnings;
use Cwd        qw(abs_path);
use File::Path qw(make_path remove_tree);
use File::Temp qw(tempdir);
use FindBin    qw($RealBin);
use Test::More;
use JSON::PP;
use lib "$RealBin/../scripts";
use PatchResult ();
use GuestExport ();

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
    ok(
        PatchResult::is_exact(
            1, "|Report failed reads, fuzz and offset.\n$exact"
        ),
        'echoed header text does not diagnose drift'
    );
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
        ok(
            !PatchResult::is_exact( 1, "$exact$diagnostic\n" ),
            "reject diagnostic after a clean hunk: $diagnostic"
        );
    }
}

{
    my $failed = 0;
    open my $fh, '<:raw', 'sources/versions.tsv'
      or die "open versions.tsv: $!\n";
    my %keys;
    while (<$fh>) {
        chomp;
        my ( $key, $value ) = split /\t/, $_, -1;
        $failed++
          unless defined $value
          && $key   =~ /\A[A-Za-z0-9._-]+\z/
          && $value =~ /\A[0-9][0-9A-Za-z._-]*\z/;
        $keys{$key} = $value;
    }
    close $fh;
    ok( !$failed, 'versions manifest is well formed' );
    ok(
        exists $keys{ghc}
          && exists $keys{'cabal-install'}
          && exists $keys{'source-date-epoch'},
        'versions manifest has required keys'
    );
}

{
    my $work = tempdir( CLEANUP => 1 );
    my ( $ok, $out ) = run_command(
        'perl',        'scripts/prepare-sources.pl',
        'bogus',       "$work/tree",
        "$work/cache", 'sqlite'
    );
    ok( !$ok, 'prepare-sources rejects an unknown profile' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path("$work/cache");
    my ( $ok, $out ) = run_command(
        'env',         'SOURCE_OFFLINE=1',
        'perl',        'scripts/prepare-sources.pl',
        'chat',        "$work/tree",
        "$work/cache", 'sqlite'
    );
    ok( !$ok, 'prepare-sources fails closed with an incomplete offline cache' );
    ok( !-e "$work/tree",
        'prepare-sources removes a partial destination tree' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path("$work/cache");
    my ( $ok, $out ) = run_command(
        'env',        'SOURCE_OFFLINE=1',
        'perl',       'scripts/prepare-toolchain.pl',
        "$work/tree", "$work/cache",
        'stable',     'amd64'
    );
    ok( !$ok,
        'prepare-toolchain fails closed with an incomplete offline cache' );
    ok( !-e "$work/tree",
        'prepare-toolchain removes a partial destination tree' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    my ( $ok, $out ) = run_command(
        'env',                    'GITHUB_ACTIONS=',
        'GITHUB_REF_TYPE=branch', 'GITHUB_REF_NAME=main',
        'perl',                   'scripts/publish.pl',
        '--check-tag'
    );
    ok( $ok, 'publish --check-tag accepts main with a frozen package date' );
    ( $ok, $out ) = run_command(
        'env',                    'GITHUB_REF_TYPE=tag',
        'GITHUB_REF_NAME=v1.2.3', 'perl',
        'scripts/publish.pl',     '--check-tag'
    );
    ok( !$ok, 'publish --check-tag rejects tag dispatch' );
    ( $ok, $out ) = run_command(
        'env',                     'GITHUB_REF_TYPE=branch',
        'GITHUB_REF_NAME=release', 'perl',
        'scripts/publish.pl',      '--check-tag'
    );
    ok( !$ok, 'publish rejects branches other than main' );
}

{
    open my $fh, '<:raw', 'scripts/build-toolchain.sh'
      or die "open build-toolchain.sh: $!\n";
    my $script = do { local $/; <$fh> };
    close $fh or die "close build-toolchain.sh: $!\n";

    # Check the inputs to find, not incidental mentions elsewhere in the script.
    my ($paths) = $script =~ /^\s*find\s+([^>|]+?)\s+-type f -print\b/m;
    my %inputs = map { $_ => 1 } split /\s+/, ( $paths // '' );
    for my $file (
        qw(bootstrap-toolchain.sh prepare-toolchain.pl PatchResult.pm GuestExport.pm
        restore-toolchain.sh)
      )
    {
        ok( $inputs{"scripts/$file"},
            "toolchain input inventory includes $file" );
    }

    my $mkdir_pos = index( $script, 'mkdir -p "$TOOLCHAIN_WORKDIR"' );
    my $mktemp_pos =
      index( $script, 'mktemp "$TOOLCHAIN_WORKDIR/toolchain-meta' );
    ok(
        $mkdir_pos >= 0 && $mktemp_pos > $mkdir_pos,
'build-toolchain creates the work directory before its metadata temp file'
    );
}

{
    open my $vf, '<:raw', 'sources/versions.tsv'
      or die "open versions.tsv: $!\n";
    my ($stable) = map { /^openbsd-stable\t(\S+)\s*$/ ? $1 : () } <$vf>;
    close $vf or die "close versions.tsv: $!\n";
    ok( defined $stable, 'versions manifest defines openbsd-stable' );
    for my $file (
        '.github/workflows/toolchain.yml',
        '.github/workflows/native-release.yml',
        '.github/actions/build-toolchain/action.yml'
      )
    {
        open my $fh, '<:raw', $file or die "open $file: $!\n";
        my $text = do { local $/; <$fh> // '' };
        close $fh or die "close $file: $!\n";
        like(
            $text,
            qr/\brelease:\s*"\Q$stable\E"/,
            "$file VM release matches sources/versions.tsv openbsd-stable"
        );
    }
}

{
    open my $fh, '<:raw', 'scripts/build-cabal.sh'
      or die "open build-cabal.sh: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    my $before = index( $source, 'check_ghc_tool' );
    my $after  = index( $source, 'check_toolchain_tools',
        index( $source, 'built_cabal' ) );
    ok(
        $before >= 0 && $after > $before,
'build-cabal validates GHC before compiling and full toolchain after installing cabal'
    );
}

{
    my @workflows =
      sort glob '.github/workflows/*.yml .github/workflows/*.yaml';
    my @actions =
      sort glob '.github/actions/*/action.yml .github/actions/*/action.yaml';
    ok( @workflows > 0, 'workflow files are present' );

    my (
        $manual_only, $pinned,   $commented, $read_only,
        $no_persist,  $timeouts, $concurrency_ok
    ) = ( 1, 1, 1, 1, 1, 1, 1 );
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
            my $in_on     = 0;
            my $on_blocks = 0;
            for my $line (@lines) {
                if ( $line =~ /^(?:"on"|'on'|on):\s*(?:#.*)?$/ ) {
                    $on_blocks++;
                    $in_on = 1;
                    next;
                }
                if ( $line =~ /^(?:"on"|'on'|on):/ ) {
                    $in_on       = 0;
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
                && $event_lines[0] =~
/^  (?:"workflow_dispatch"|'workflow_dispatch'|workflow_dispatch):\s*(?:#.*)?$/
              )
            {
                $manual_only = 0;
                push @problems,
                  "$file must use workflow_dispatch as its only trigger";
            }
            for my $line (@on_lines) {
                next
                  if $line =~
/^  (?:"workflow_dispatch"|'workflow_dispatch'|workflow_dispatch):\s*(?:#.*)?$/;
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
                    $in_perms  = 0;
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
            my $in_conc     = 0;
            my $conc_blocks = 0;
            for my $line (@lines) {
                if ( $line =~ /^concurrency:\s*(?:#.*)?$/ ) {
                    $conc_blocks++;
                    $in_conc = 1;
                    next;
                }
                if ( $line =~ /^concurrency:/ ) {
                    $in_conc        = 0;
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
                        $jobs{$current_job} = []
                          unless exists $jobs{$current_job};
                        next;
                    }
                    push @{ $jobs{$current_job} }, $line
                      if defined $current_job;
                }
            }
            $timeouts = 0 unless %jobs;
            for my $job ( sort keys %jobs ) {
                my @job_lines  = @{ $jobs{$job} };
                my $job_source = join "\n", @job_lines;
                unless (
                    $job_source =~ /^    timeout-minutes:\s*[1-9][0-9]*\s*$/m )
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
                            push @job_perms, $clean->( $job_lines[$k] );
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
                elsif ($job =~ /\A(?:build(?:-arm64)?|upstream)\z/
                    && $file =~ /native-release\.yml$/ )
                {
                    my @actual = sort @job_perms;
                    unless (
                        join( ',', @actual ) eq 'actions: read,contents: read' )
                    {
                        $read_only = 0;
                        push @problems,
                          "$file $job must only read contents and artifacts";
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
                    push @problems,
                      "$file has an unpinned action reference: $ref";
                }
                if ( $rest !~ /\s#\s*v?\d+\.\d+\.\d+/ ) {
                    $commented = 0;
                    push @problems,
                      "$file lacks a same-line version comment: $ref";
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
    ok( $no_persist,     'checkout steps disable credential persistence' );
    ok( $timeouts,       'every workflow job defines a positive timeout' );
    ok( $concurrency_ok, 'workflows serialize runs without cancellation' );
    diag($_) for @problems;
}

{
    my @build = GuestExport::plan( 'build', '8.0', 'amd64', 'stable', 'sqlite' );
    is( scalar @build, 3, 'one backend exports three files' );
    my ($variant) = $build[0][0] =~ m{\Aout/([^/]+)/};
    like( $variant, qr/\Asimplex-[0-9]{8}(?:p[1-9][0-9]*)?-openbsd-8\.0-stable-amd64-sqlite\z/,
        'build variant uses the pinned version and guest target' );
    is_deeply(
        [ map { $_->[1] } @build ],
        [ "$variant.tar.gz", "$variant-source.tar.gz", "$variant.sha256" ],
        'single backend flattens the expected archive pair and manifest'
    );
    my @multi = GuestExport::plan( 'build', '8.0', 'arm64', 'current', 'all' );
    is( scalar @multi, 6, 'all mode exports both variants' );
    for my $asset (@multi) {
        is( $asset->[0], "out/$asset->[1]", 'all mode preserves variant paths' );
    }
    my @pkg = GuestExport::plan( 'package', '8.0', 'amd64', $variant );
    is( scalar @pkg, 2, 'packaging exports only the package and manifest' );
    like( $pkg[0][1], qr/-obsd80-stable-amd64-sqlite\.tgz\z/, 'package target' );
    my @tools = GuestExport::plan( 'toolchain', '8.0', 'arm64', 'current' );
    is( scalar @tools, 2, 'toolchain export has a separate manifest' );
    is( $tools[1][1], "$tools[0][1].sha256", 'toolchain manifest name' );
    ok( !eval { GuestExport::plan( 'package', '8.0', 'arm64', $variant ); 1 },
        'packaging rejects a different guest architecture' );

    my $home = tempdir( CLEANUP => 1 );
    mkdir "$home/out" or die "mkdir fixture: $!\n";
    open my $src, '>:raw', "$home/out/sample" or die "open fixture: $!\n";
    print {$src} "sample\0asset" or die "write fixture: $!\n";
    close $src or die "close fixture: $!\n";
    ok( eval { GuestExport::check_inventory( $home, ['out/sample'] ); 1 },
        'accepts the exact guest inventory' );
    my $copy = sub {
        my ($file) = @_;
        open my $out, '>:raw', "$home/result" or die "open result: $!\n";
        return eval { GuestExport::copy_asset( $home, $file, $out ); 1 };
    };
    ok( $copy->('out/sample'), 'copies a regular builder asset' );
    open my $result, '<:raw', "$home/result" or die "read result: $!\n";
    is( scalar <$result>, "sample\0asset", 'export preserves binary content' );
    close $result or die "close result: $!\n";
    symlink 'sample', "$home/out/alias" or die "link fixture: $!\n";
    symlink 'out', "$home/alias" or die "link directory: $!\n";
    ok( !eval { GuestExport::check_inventory( $home, ['out/sample'] ); 1 },
        'rejects additional guest outputs' );
    ok( !$copy->('out/alias'), 'rejects a linked asset' );
    ok( !$copy->('alias/sample'), 'rejects a linked directory' );
    link "$home/out/sample", "$home/out/duplicate" or die "hard link: $!\n";
    ok( !$copy->('out/duplicate'), 'rejects a multiply linked asset' );
}

{
    open my $fh, '<:raw', 'scripts/build-vm.ksh'
      or die "open build-vm.ksh: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/\bcurl\b/, 'build VM installs curl for HTTPS downloads' );
    like( $source, qr/gtar--/, 'build VM installs gtar for release archives' );

    open $fh, '<:raw', 'scripts/build.pl' or die "open build.pl: $!\n";
    $source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $source,
        qr/for my \$tool \(qw\([^)]*\bcurl\b/,
        'build.pl requires curl before running Cabal'
    );
    like(
        $source,
        qr/for my \$tool \(qw\([^)]*\bgtar\b/,
        'build.pl requires gtar for release archives'
    );
    like( $source, qr/--format=gnu/,
        'build.pl writes GNU-format release archives' );
    like( $source, qr/normalize_modes/,
        'build.pl normalizes archive permissions' );
    like(
        $source,
        qr{url:\s*https://hackage\.haskell\.org/},
        'build.pl pins the Hackage repository to HTTPS'
    );
    like( $source, qr/http-transport:\s*curl\b/,
        'build.pl selects the curl transport for Cabal' );
    unlike( $source, qr/\$file !~ \/index\//,
        'build.pl does not drop every Hackage archive whose name contains index' );
    like( $source, qr/!\~\s+\/\\A\(\?:0\[0-9\]-\)\?index\\\.tar\\\.gz\\z\//,
        'build.pl excludes only cabal index cache archives' );
}

{
    ok( -f '.github/SECURITY.md', 'security policy is present' );
    ok(
        -f '.github/VULNERABILITY_REPORT.yml',
        'private vulnerability report form is present'
    );
    ok(
        -f '.github/ISSUE_TEMPLATE/config.yml',
        'issue template configuration is present'
    );
    for my $file ( '.github/SECURITY.md', '.github/ISSUE_TEMPLATE/config.yml' )
    {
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
    like(
        $source,
        qr/package-ecosystem:\s*"github-actions"/,
        'dependabot monitors GitHub Actions'
    );
    for my $directory ( '"/"', '"/.github/actions/*"' ) {
        like(
            $source,
            qr/^\s*-\s*\Q$directory\E\s*$/m,
            "dependabot monitors $directory"
        );
    }
    like(
        $source,
        qr/^\s+interval:\s*"weekly"\s*$/m,
        'dependabot checks for updates weekly'
    );
    like( $source, qr/^\s+update-types:\s*$/m,
        'dependabot groups update types' );
    unlike( $source, qr/^\s*(?:allow|ignore):/m,
        'dependabot configuration does not restrict or ignore dependencies' );

    open my $publish, '<:raw', 'scripts/publish.pl'
      or die "open publish.pl: $!\n";
    my $publish_source = do { local $/; <$publish> // '' };
    close $publish;
    unlike(
        $publish_source,
        qr/simplex-\d+\.\d+\.\d+\.\d+-openbsd/,
        'publish.pl derives the release version from sources/versions.tsv'
    );

    for my $doc ( sort glob 'docs/*.md docs/*/*.md' ) {
        ( my $name = $doc ) =~ s{\Adocs/}{};
        like( $publish_source, qr/\Q$name\E/,
            "publish.pl allowlists bundled doc $doc" );
    }
}

# Extended regression checks for hardening, SBOM, packaging metadata, and
# sandbox policy invariants.
{
    ok( -f 'LICENSE', 'repository license is present' );
    open my $lic, '<:raw', 'LICENSE' or die "open LICENSE: $!\n";
    my $license_text = do { local $/; <$lic> // '' };
    close $lic;
    like(
        $license_text,
        qr/Redistributions of source code must retain the above copyright/,
        'repository license contains the BSD 3-Clause source clause'
    );
    like(
        $license_text,
        qr/Redistributions in binary form must reproduce/,
        'repository license contains the BSD 3-Clause binary clause'
    );
    like(
        $license_text,
        qr/Neither the name of the copyright holder/,
        'repository license contains the BSD 3-Clause endorsement clause'
    );
}

{
    for my $profile ( 'chat/simplexmq', 'mq/main' ) {
        open my $fh, '<:raw',
          "patches/$profile/patch-src_Simplex_FileTransfer_Server_Main_hs"
          or die "open FileTransfer patch: $!\n";
        my $patch = do { local $/; <$fh> // '' };
        close $fh;
        like(
            $patch,
            qr/#if defined\(dbServerPostgres\)/,
            "$profile guards PostgreSQL sandbox in XFTP server"
        );
        like(
            $patch,
            qr/#else\s*\n\+\s*postgresSandboxPaths _ = pure \(\[\], \[\]\)/,
            "$profile provides SQLite fallback for XFTP sandbox"
        );
        open $fh, '<:raw',
          "patches/$profile/patch-src_Simplex_Messaging_Server_CLI_hs"
          or die "open CLI patch: $!\n";
        $patch = do { local $/; <$fh> // '' };
        close $fh;
        like(
            $patch,
            qr/#if defined\(openbsd_HOST_OS\)/,
            "$profile guards pledge and unveil FFI to OpenBSD"
        );
        like(
            $patch,
            qr/validPorts = .*all validPort/,
            "$profile validates PostgreSQL ports before socket unveil"
        );
        like(
            $patch,
            qr/validSocketHost host =/,
            "$profile validates PostgreSQL Unix socket hosts"
        );
        like(
            $patch,
            qr/any isControl host/,
            "$profile rejects control characters in Unix socket hosts"
        );
        like( $patch, qr/parseUnquoted/,
            "$profile parses libpq unquoted connection escapes" );
        like(
            $patch,
            qr/readCreateProcessWithExitCode/,
            "$profile checks openssl command exit status"
        );
        like(
            $patch,
            qr/all \(`elem` \("rwc" :: String\)\)/,
            "$profile restricts unveil permissions to rwc"
        );
        unlike(
            $patch,
            qr/all \(`elem` \("rwcx" :: String\)\)/,
            "$profile rejects execute permission in unveil rules"
        );
        like(
            $patch,
            qr/import qualified System\.OpenBSD as OpenBSD/,
            "$profile uses haskell-openbsd typed pledge and unveil bindings"
        );
        unlike(
            $patch,
            qr/foreign import ccall unsafe "pledge"/,
            "$profile removed raw pledge FFI declarations"
        );
        unlike( $patch, qr/"sendfd"/,
            "$profile does not grant sendfd to server sandboxes" );
        like( $patch, qr/"recvfd"/,
            "$profile allows recvfd for bounded file-worker IPC" );
        like( $patch, qr/OpenBSD\.isSetugid/,
            "$profile rejects set-ID execution before sandboxing" );
        like(
            $patch,
            qr/prepareServerDirectories serverPaths dbPaths = do\n\+\s+rejectSetugid/,
            "$profile rejects set-ID execution before creating directories"
        );
        like( $patch, qr/validateRuleIsolation/,
            "$profile rejects writable overlap with read-only paths" );
        like( $patch, qr/splitPathComponents/,
            "$profile rejects parent components in sandbox paths" );
        unlike( $patch, qr/splitPathComponents path =/,
            "$profile avoids shadowing the outer sandbox path" );
        like(
            $patch,
            qr/basePromises = \[Stdio, Rpath, Wpath, Cpath, Inet, Dns\]/,
            "$profile defines the least-privilege base promise set"
        );
        unlike(
            $patch,
            qr/basePromises = \[[^\]]*\b(?:Exec|Error|Proc|Id|Chown|ProtExec)\b/,
            "$profile omits forbidden promises from the base set"
        );
        like( $patch, qr/"unix" -> pure Unix/,
            "$profile accepts unix as an extra sandbox promise" );
        like( $patch, qr/"recvfd" -> pure Recvfd/,
            "$profile accepts recvfd as an extra sandbox promise" );

        open $fh, '<:raw',
          "patches/$profile/patch-src_Simplex_FileTransfer_Server_Main_hs"
          or die "open XFTP Main patch: $!\n";
        my $main_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $main_patch, qr/privsepEnabled/,
            "$profile wires opt-in XFTP privilege separation" );
        like( $main_patch, qr/startFileWorker/,
            "$profile starts the pledged file worker before sandboxing" );
        like(
            $main_patch,
            qr/\[\(fileStorePath, "rwc"\) \| not privsep\]/,
"$profile withholds the file store from the network process in privsep mode"
        );
        like(
            $main_patch,
            qr/runFileWorker fd root/,
            "$profile intercepts the private worker entry point"
        );
        like( $main_patch, qr/validateStoreIsolation/,
            "$profile rejects file-store overlap with other unveiled paths" );
        like( $main_patch, qr/configPaths/,
            "$profile reveals exact configuration files instead of the directory" );
        like( $main_patch, qr/\["unix", "recvfd"\]/,
            "$profile grants only unix and recvfd to the split parent" );
        unlike( $main_patch, qr/\["unix", "sendfd", "recvfd"\]/,
            "$profile does not grant sendfd to the split parent" );
        like( $main_patch, qr/runAction `finally` when privsep stopFileWorker/,
            "$profile stops and reaps the worker on server exit" );
        like( $main_patch, qr/runPrivsepWorkerIfRequested/,
            "$profile dispatches the worker before server initialization" );

        open $fh, '<:raw',
          "patches/$profile/patch-apps_xftp-server_Main_hs"
          or die "open XFTP app patch: $!\n";
        my $app_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $app_patch, qr/runPrivsepWorkerIfRequested/,
            "$profile dispatches the worker before global logging" );

        open $fh, '<:raw',
          "patches/$profile/patch-src_Simplex_Messaging_Server_Main_hs"
          or die "open SMP Main patch: $!\n";
        my $smp_main_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $smp_main_patch, qr/configPaths/,
            "$profile reveals exact SMP configuration files" );
        like( $smp_main_patch, qr/lookupEnv "SSL_CERT_FILE"/,
            "$profile handles SSL_CERT_FILE for the NAMES trust store" );
        like( $smp_main_patch, qr/lookupEnv "SSL_CERT_DIR"/,
            "$profile handles SSL_CERT_DIR for the NAMES trust store" );
        like( $smp_main_patch, qr/sandboxServerWith dbPromises/,
            "$profile applies the SMP sandbox with database promises" );
        unlike( $smp_main_patch, qr/nonEmpty \(Just value\)|splitDirs value =/,
            "$profile avoids shadowing the imported value helper" );
        like(
            $smp_main_patch,
            qr/postgresSandbox connstr/,
            "$profile derives PostgreSQL sandbox paths before startup"
        );
        unlike(
            $smp_main_patch,
            qr/^\+.*\b(?:Exec|Error|Proc|ProtExec)\b/m,
            "$profile omits forbidden promises from SMP Main"
        );

        open $fh, '<:raw',
          "patches/$profile/patch-src_Simplex_Messaging_Server_hs"
          or die "open SMP Server patch: $!\n";
        my $smp_server_patch = do { local $/; <$fh> // '' };
        close $fh;
        like(
            $smp_server_patch,
            qr/installHandler sigTERM stopHandler Nothing/,
            "$profile handles SIGTERM for orderly SMP shutdown"
        );

        open $fh, '<:raw',
          "patches/$profile/patch-src_Simplex_FileTransfer_Server_hs"
          or die "open XFTP Server patch: $!\n";
        my $xftp_server_patch = do { local $/; <$fh> // '' };
        close $fh;
        like(
            $xftp_server_patch,
            qr/installHandler sigTERM stopHandler Nothing/,
            "$profile handles SIGTERM in XFTP server"
        );

        open $fh, '<:raw',
          "patches/$profile/patch-src_Simplex_FileTransfer_Transport_hs"
          or die "open XFTP Transport patch: $!\n";
        my $transport_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $transport_patch, qr/Privsep\.withStorageFile/,
            "$profile routes XFTP chunk writes through storage wrapper" );
        like(
            $transport_patch,
            qr/E\.evaluate \(LC\.sha256Hash bytes\)/,
            "$profile forces chunk digest before closing the handle"
        );

        open $fh, '<:raw',
          "patches/$profile/patch-src_Simplex_FileTransfer_Server_hs"
          or die "open XFTP Server patch: $!\n";
        my $server_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $server_patch, qr/Privsep\.withStorageFile/,
            "$profile streams XFTP files through storage wrapper" );
        like(
            $server_patch,
            qr/Privsep\.storageFileExists/,
            "$profile checks XFTP storage existence through wrapper"
        );
        like(
            $server_patch,
            qr/Privsep\.removeStorageFile/,
            "$profile removes XFTP storage files through wrapper"
        );

        open $fh, '<:raw',
"patches/$profile/patch-add_src_Simplex_FileTransfer_Server_Privsep_hs"
          or die "open XFTP Privsep patch: $!\n";
        my $privsep_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $privsep_patch, qr/SIMPLEX_PRIVSEP/,
            "$profile provides explicit experimental privsep opt-in" );
        like( $privsep_patch, qr/privsepEnabled,/,
            "$profile exports the privsep opt-in helper" );

        for my $file (
            qw(patch-src_Simplex_Messaging_Server_CLI_hs patch-src_Simplex_FileTransfer_Server_Main_hs)
          )
        {
            open my $h, '<:raw', "patches/$profile/$file"
              or die "open $file: $!";
            my $patch = do { local $/; <$h> };
            unlike( $patch, qr/^\+.*\\$/m,
                "no CPP line continuations in $file" );
        }
        like(
            $privsep_patch,
            qr/handshake `onException` cleanupAfterSpawn/,
            'worker handshake preserves cleanup on failure'
        );
        like( $privsep_patch, qr/failed to reap worker process/,
            'worker reaping fails closed if the helper cannot be reaped' );
        unlike( $privsep_patch, qr/signalProcess|sigKILL/,
            'worker reaping does not require the proc promise' );
        for my $func (qw(storageFileExists removeStorageFile)) {
            like(
                $privsep_patch,
                qr/\Q$func\E :: MonadIO m => FilePath -> m /,
                "$func supports both IO and server ReaderT callers"
            );
        }
        like(
            $privsep_patch,
            qr/kind == frameHello/,
            "$profile matches worker handshake frame by value"
        );
        like(
            $privsep_patch,
            qr/kind == frameOpenWrite/,
            "$profile matches worker open frame by value"
        );
        like( $privsep_patch, qr/Ipc\.unlinkAt/,
            "$profile removes worker entries relative to opened parent" );
        like( $privsep_patch, qr/Ipc\.spawnPledged/,
            "$profile spawns the worker with native per-child exec promises" );
        like( $privsep_patch, qr/OpenBSD\.unveilAndLock/,
            "$profile locks worker unveil rules" );
        like( $privsep_patch, qr/eLOOP, eNOTDIR/,
            "$profile treats symlink and non-directory paths as missing exists targets" );
        like( $privsep_patch, qr/setFileMode checked 0o700/,
            "$profile creates a fresh store root with mode 0700" );
        like(
            $privsep_patch,
            qr/workerInitialPromises =\n\+\s*\[Stdio, Rpath, Wpath, Cpath, Unix, Sendfd, Unveil, ProtExec\]/,
            "$profile defines the worker exec-ceiling promise set"
        );
        like(
            $privsep_patch,
            qr/workerFinalPromises =\n\+\s*\[Stdio, Rpath, Wpath, Cpath, Unix, Sendfd\]/,
            "$profile defines the least-privilege worker final promise set"
        );
        unlike(
            $privsep_patch,
            qr/workerFinalPromises =\n\+\s*\[[^\]]*\b(?:Exec|Error|Proc|Id|Chown|ProtExec|Recvfd)\b/s,
            "$profile omits forbidden and recvfd promises from the worker"
        );
        like(
            $privsep_patch,
            qr/storageWorker :: IO \(Maybe FileWorker\)/,
            "$profile has an explicit no-fallback storage mode"
        );
        like(
            $privsep_patch,
            qr/file worker is required but unavailable/,
            "$profile fails closed when split mode has no worker"
        );
        like(
            $privsep_patch,
            qr/Ipc\.spawnPledgedWithEnv/,
            "$profile supplies a filtered worker environment"
        );
        like(
            $privsep_patch,
            qr/validateRootPermissions/,
            "$profile validates store root ownership and permissions"
        );
        like(
            $privsep_patch,
            qr/validateWorkerRoot _ =/,
            "$profile defines fail-closed non-OpenBSD root validation"
        );
        like(
            $privsep_patch,
            qr/Refusing to run a file worker/,
            "$profile rejects set-ID worker execution"
        );
        like(
            $privsep_patch,
            qr/OpenBSD\.setProcessTitle "file-worker"/,
            "$profile omits the program prefix from the worker title"
        );
        like(
            $privsep_patch,
            qr/workerRequest :: FileWorker -> Ipc\.IpcMessage -> \(Ipc\.IpcMessage -> IO a\) -> IO a/,
            "$profile handles worker replies under the caller mask"
        );
        like(
            $privsep_patch,
            qr/Right reply -> do\n\+\s+putMVar fwLock True\n\+\s+handleReply reply/,
            "$profile keeps descriptor transfer masked"
        );
        like(
            $privsep_patch,
            qr/storageFileExists .*MonadIO m/,
            "$profile keeps the storage wrapper polymorphic"
        );
        like(
            $privsep_patch,
            qr/workerProtocolFailure/,
            "$profile invalidates the worker on protocol errors"
        );
        like(
            $privsep_patch,
            qr/peerClosed e/,
            "$profile distinguishes clean EOF from protocol failure"
        );
        like(
            $privsep_patch,
            qr/\["LC_ALL", "LC_CTYPE", "LANG", "TZ"\]/,
            "$profile passes only required locale environment variables"
        );
        like(
            $privsep_patch,
            qr/Ipc\.setCloseOnExec ipcFd True/,
            "$profile marks the worker IPC descriptor close-on-exec"
        );
        like(
            $privsep_patch,
            qr/Errno c == ePIPE/,
            "$profile treats only clean boundary EOF as a normal peer close"
        );
        like(
            $privsep_patch,
            qr/setUserIDMode/,
            "$profile rejects set-ID bits on the store root"
        );


        like(
            $privsep_patch,
            qr/nofollow = True/,
            "$profile opens worker descriptors with O_NOFOLLOW"
        );
        like( $privsep_patch, qr/openFdAt/,
            "$profile resolves worker files relative to the root descriptor" );
        like(
            $privsep_patch,
            qr/\{-# LANGUAGE NamedFieldPuns #-\}/,
            "$profile declares NamedFieldPuns for worker records"
        );
    }
    for my $profile (qw(chat mq)) {
        open my $fh, '<:raw', "patches/$profile/network/HsNetworkConfig.h"
          or die "open network config: $!\n";
        my $header = do { local $/; <$fh> // '' };
        close $fh;
        like(
            $header,
            qr/^#define HAVE_DECL_SO_PEERCRED 0$/m,
            "$profile network config marks SO_PEERCRED unavailable"
        );
    }
}

{
    for my $profile (qw(chat mq)) {
        my $base =
          $profile eq 'chat'
          ? 'patches/chat/haskell-openbsd'
          : 'patches/mq/haskell-openbsd';
        ok( -d $base, "$profile haskell-openbsd patch group exists" );
        for my $name (
            qw(patch-add_cbits_ipc_c patch-add_src_System_OpenBSD_Ipc_hs
            patch-internal_initgroups_header patch-openbsd_cabal
            patch-system_openbsd_hs patch-test_Spec_hs)
          )
        {
            ok( -f "$base/$name", "$profile includes $name" );
        }
        open my $fh, '<:raw', "$base/patch-add_cbits_ipc_c"
          or die "open $base/patch-add_cbits_ipc_c: $!\n";
        my $c_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $c_patch, qr/MSG_NOSIGNAL/,
            "$profile IPC sendmsg suppresses SIGPIPE without SO_NOSIGPIPE" );
        like( $c_patch, qr/hs_ipc_spawn_pledged/,
            "$profile provides native pledge-constrained fork/exec helper" );
        like(
            $c_patch,
            qr/pledge\(NULL, exec_promises\)/,
            "$profile applies explicit per-child exec promises"
        );
        like( $c_patch, qr/SCM_RIGHTS/,
            "$profile passes descriptors with SCM_RIGHTS" );
        like( $c_patch, qr/closefrom/,
            "$profile closes unrelated descriptors before worker exec" );
        like( $c_patch, qr/MSG_CMSG_CLOEXEC/,
            "$profile sets CLOEXEC atomically on received descriptors" );
        like( $c_patch, qr/SOCK_CLOEXEC/,
            "$profile creates the socket pair close-on-exec" );
        like( $c_patch, qr/hs_ipc_unlink_at/,
            "$profile provides unlinkat relative to an opened directory" );
        like( $c_patch, qr/ipc_wait_ready/,
            "$profile enforces a total frame deadline" );
        like( $c_patch, qr/sigprocmask\(SIG_BLOCK/,
            "$profile blocks signals around the native fork" );
        like( $c_patch, qr/MSG_DONTWAIT/,
            "$profile uses nonblocking I/O after poll for frame deadlines" );
        like( $c_patch, qr/avail - CMSG_LEN\(0\)/,
            "$profile closes visible descriptors from truncated ancillary data" );
        like( $c_patch, qr/waitpid\(pid/,
            "$profile reaps a failed spawn child" );
        like( $c_patch, qr/ipc_child_fail/,
            "$profile reports spawn failures through a close-on-exec pipe" );
        unlike( $c_patch, qr/recv\(sock, payload/,
            "$profile validates ancillary data on every receive chunk" );
        like(
            $c_patch,
            qr/errno = got_header == 0 \? EPIPE : EPROTO/,
            "$profile distinguishes clean boundary EOF from truncated frames"
        );
        like(
            $c_patch,
            qr/pipe2\(pfd, O_CLOEXEC\)/,
            "$profile creates the spawn error pipe close-on-exec atomically"
        );
        like(
            $c_patch,
            qr/fcntl\(pfd\[1\], F_DUPFD, 5\)/,
            "$profile relocates the error-pipe write end away from stdio"
        );
        like(
            $c_patch,
            qr/total < \(ssize_t\)sizeof\(err_code\)/,
            "$profile distinguishes short spawn error-pipe reads"
        );
        like(
            $c_patch,
            qr/\(void\)kill\(pid, SIGKILL\)/,
            "$profile kills a failed spawn child before reaping"
        );
        open $fh, '<:raw', "$base/patch-add_src_System_OpenBSD_Ipc_hs"
          or die "open $base/patch-add_src_System_OpenBSD_Ipc_hs: $!\n";
        my $h_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $h_patch, qr/maxIpcPayload/,
            "$profile bounds IPC payload length" );
        like( $h_patch, qr/spawnPledged/,
            "$profile exposes typed spawn helper" );
        like( $h_patch, qr/spawnPledgedWithEnv/,
            "$profile snapshots the worker environment explicitly" );
        like( $h_patch, qr/uninterruptibleMask_/,
            "$profile masks descriptor ownership during receive" );
        open $fh, '<:raw', "$base/patch-openbsd_cabal"
          or die "open $base/patch-openbsd_cabal: $!\n";
        my $cabal_patch = do { local $/; <$fh> // '' };
        close $fh;
        like( $cabal_patch, qr/System\.OpenBSD\.Ipc/,
            "$profile exposes IPC module in openbsd.cabal" );
        like(
            $cabal_patch,
            qr/GHC == 9\.14/,
            "$profile records GHC 9.14 compatibility target"
        );
        open $fh, '<:raw', "$base/patch-internal_initgroups_header"
          or die "open $base/patch-internal_initgroups_header: $!\n";
        my $header_patch = do { local $/; <$fh> // '' };
        close $fh;
        like(
            $header_patch,
            qr/"unistd\.h initgroups"/,
            "$profile fixes initgroups FFI header annotation"
        );
    }
}

{
    open my $fh, '<:raw', 'scripts/build.pl' or die "open build.pl: $!\n";
    my $build_source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $build_source,
        qr/Haskell OpenBSD commit/,
        'build.pl records the haskell-openbsd commit pin in build metadata'
    );
    like(
        $build_source,
        qr/Haskell OpenBSD source SHA256/,
        'build.pl records the haskell-openbsd source digest'
    );
    like(
        $build_source,
        qr/Cabal index state/,
        'build.pl records the pinned Cabal index state'
    );
    like( $build_source, qr/mq\/haskell-openbsd/,
        'build.pl ships the haskell-openbsd runtime license notice' );
    like(
        $build_source,
        qr/read_all\(\s*open_read\(\s*"\$source\/\$profile\/haskell-openbsd\/openbsd\.cabal"\s*\)\s*\)/s,
        'build.pl reads haskell-openbsd cabal metadata'
    );
    like(
        $build_source,
        qr/read_all\(\s*open_read\(\s*"\$project\/sources\/common\.project"\s*\)\s*\)/s,
        'build.pl reads common project metadata'
    );
    like( $build_source, qr/SIMPLEX_SOURCE_CACHE/,
        'build.pl supports an offline source-archive cache' );
    like(
        $build_source,
        qr/SQLite variant must link SQLCipher/,
        'build.pl requires SQLCipher linkage for SQLite Chat'
    );
    like(
        $build_source,
        qr/must link SQLCipher/,
        'build.pl requires SQLCipher linkage for server variants'
    );
    open $fh, '<:raw', 'scripts/publish.pl' or die "open publish.pl: $!\n";
    my $publish_source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $publish_source,
        qr/Haskell OpenBSD commit/,
        'publish.pl verifies the haskell-openbsd commit pin'
    );
    like(
        $publish_source,
        qr/ho_pins\{chat\}/,
        'publish.pl cross-checks both haskell-openbsd manifest pins'
    );
    like(
        $publish_source,
        qr/source_index_state/,
        'publish.pl verifies the Cabal index state against the source bundle'
    );
    like( $publish_source, qr/haskell-openbsd/,
        'publish.pl allowlists the haskell-openbsd runtime license' );
    like( $publish_source, qr/license_copies/,
        'publish.pl verifies runtime license contents against source' );
    like(
        $publish_source,
        qr/does not link SQLCipher/,
        'publish.pl requires SQLCipher linkage where expected'
    );
    open $fh, '<:raw', 'scripts/validate-toolchain.sh'
      or die "open validate-toolchain.sh: $!\n";
    my $validate_source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $validate_source,
        qr/default-language: GHC2024/,
        'toolchain smoke test exercises GHC2024'
    );
    like( $validate_source, qr/-std=c23/,
        'toolchain smoke test exercises C23' );
    for my $script ( 'scripts/build-ghc.sh', 'scripts/build-cabal.sh' ) {
        open $fh, '<:raw', $script or die "open $script: $!\n";
        my $build_source = do { local $/; <$fh> // '' };
        close $fh;
        like( $build_source, qr/build_home="\$TOOLCHAIN_WORKDIR\/home"/,
            "$script isolates build HOME under the toolchain workdir" );
        like( $build_source, qr/HOME=\$build_home/,
            "$script exports the isolated build HOME" );
    }
    open $fh, '<:raw', 'scripts/run-native-tests.sh'
      or die "open run-native-tests.sh: $!\n";
    my $native_source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $native_source,
        qr/--privsep-file-worker 0/,
        'native smoke test exercises the private worker dispatch'
    );
    like(
        $native_source,
        qr/^\h*124\h*\|\h*137\h*\|\h*143\h*\)\s*die "xftp-server timed out/m,
        'native smoke test distinguishes timeout from worker rejection'
    );
    like(
        $native_source,
        qr/Error: invalid private file worker descriptor\./,
        'native smoke test checks the invalid worker diagnostic'
    );
    like(
        $native_source,
        qr/probe_output=\$\(timeout -k 5s 10s/,
        'native smoke test captures the invalid worker diagnostic'
    );
    open $fh, '<:raw', 'docs/security/privilege-matrix.md'
      or die "open privilege-matrix.md: $!\n";
    my $privsep_doc = do { local $/; <$fh> // '' };
    close $fh;
    open $fh, '<:raw', 'sources/mq.tsv'
      or die "open sources/mq.tsv: $!\n";
    my $mq_manifest = do { local $/; <$fh> // '' };
    close $fh;
    my ($haskell_openbsd_digest, $haskell_openbsd_commit) = $mq_manifest =~
/^haskell-openbsd\t([0-9a-f]{64})\t\S+\/([0-9a-f]{40})$/m;
    like(
        $privsep_doc,
        defined $haskell_openbsd_commit
          ? qr/\Q$haskell_openbsd_commit\E/
          : qr/^$/,
        'privilege-matrix doc records the pinned haskell-openbsd commit'
    );
    like(
        $privsep_doc,
        defined $haskell_openbsd_digest
          ? qr/\Q$haskell_openbsd_digest\E/
          : qr/^$/,
        'privilege-matrix doc records the pinned haskell-openbsd digest'
    );
    open $fh, '<:raw', 'man/xftp-server.1' or die "open xftp man: $!\n";
    my $xftp_man = do { local $/; <$fh> // '' };
    close $fh;
    like( $xftp_man, qr/^\.It Ev SIMPLEX_PRIVSEP$/m,
        'xftp manual documents the privsep environment variable' );
    open $fh, '<:raw', 'sources/common.project' or die "open common.project: $!\n";
    my $common_project = do { local $/; <$fh> // '' };
    close $fh;
    like( $common_project, qr/^index-state:\s*\d{4}-/m,
        'shared Cabal project pins the Hackage index state' );
    open $fh, '<:raw', 'scripts/test-chat.pl' or die "open test-chat.pl: $!\n";
    my $test_chat = do { local $/; <$fh> // '' };
    close $fh;
    like( $test_chat, qr/split-sent\.bin/,
        'lifecycle chat driver uploads a file through the split worker' );
    open $fh, '<:raw', 'scripts/test-packages.sh'
      or die "open test-packages.sh: $!\n";
    my $test_packages = do { local $/; <$fh> // '' };
    close $fh;
    like( $test_packages, qr/\+RTS', '-N2', '-RTS'/,
        'lifecycle direct worker probe exercises two RTS capabilities' );
    like( $test_packages, qr/\+RTS -N2 -RTS start/,
        'lifecycle split parent exercises two RTS capabilities' );
    like( $test_packages, qr/waitpid\(\$pid, 0\) == \$pid && \$\? != 0/,
        'lifecycle worker protocol failure requires a nonzero exit' );
    like( $test_packages, qr/waitpid\(\$pid, 0\) == \$pid && \$\? == 0/,
        'lifecycle worker clean EOF requires a zero exit' );
    like( $test_packages, qr/XFTP worker EOF checks passed/,
        'lifecycle exercises clean EOF and truncated worker frames' );
    like( $test_packages, qr/server = base ",inet,dns"/,
        'lifecycle expects the base network promise set' );
    like( $test_packages, qr/server = server ",recvfd"/,
        'lifecycle expects recvfd only on the split parent' );
    like( $test_packages, qr/worker = base ",unix,sendfd"/,
        'lifecycle expects only unix and sendfd on the worker' );
    unlike( $test_packages, qr/sendfd,recvfd/,
        'lifecycle no longer expects sendfd or recvfd on both roles' );
    like( $test_packages, qr/file-store root is not owned by the service user/,
        'lifecycle probes store root ownership rejection' );
    like(
        $test_packages,
        qr/file-store root must not grant group, other or set-ID permissions/,
        'lifecycle probes store mode and set-ID rejection'
    );
    like( $privsep_doc, qr/SIMPLEX_PRIVSEP/,
        'privilege-matrix doc documents the experimental opt-in' );
    unlike(
        $privsep_doc,
        qr/not added to the pinned source set/,
        'privilege-matrix doc no longer claims haskell-openbsd is absent'
    );
}

{
    my $work      = tempdir( CLEANUP => 1 );
    my $chat_plan = "$work/chat.json";
    my $mq_plan   = "$work/mq.json";
    for my $spec ( [ $chat_plan, 'simplex-chat' ], [ $mq_plan, 'simplexmq' ] ) {
        open my $fh, '>:raw', $spec->[0] or die "open $spec->[0]: $!\n";
        print {$fh} '{"install-plan":[{"pkg-name":"'
          . $spec->[1]
          . '","pkg-version":"7.2.0.0"}]}';
        close $fh;
    }
    my $out = "$work/sbom.cdx.json";
    my ( $ok, $stdout ) = run_command(
        'env',
        'SOURCE_DATE_EPOCH=1797292800',
        'perl',
        'scripts/build-sbom.pl',
        $out,
        'sqlite',
        'simplex-7.2.0.0-openbsd-8.0-stable-amd64-sqlite',
        $chat_plan,
        $mq_plan
    );
    ok( $ok,     'build-sbom generates an SBOM from resolved plans' );
    ok( -f $out, 'build-sbom writes the requested output file' );
    if ( -f $out ) {
        my @sbom_stat = stat $out;
        is( $sbom_stat[2] & oct(7777),
            oct(644), 'build-sbom writes metadata with readable permissions' );
        open my $fh, '<:raw', $out or die "open $out: $!\n";
        my $content = do { local $/; <$fh> // '' };
        close $fh;
        my $doc = JSON::PP->new->decode($content);
        is( $doc->{bomFormat}, 'CycloneDX', 'SBOM declares CycloneDX format' );
        is( $doc->{specVersion}, '1.4',     'SBOM uses CycloneDX 1.4' );
        ok(
            (
                ref $doc->{components} eq 'ARRAY'
                  && @{ $doc->{components} } > 0
            ),
            'SBOM records components'
        );
        ok(
            (
                grep { ( $_->{name} // '' ) eq 'simplex-chat' }
                  @{ $doc->{components} || [] }
            ),
            'SBOM includes a resolved plan component'
        );
        my %props = map { ( $_->{name} // '' ) => ( $_->{value} // '' ) }
          @{ $doc->{metadata}{component}{properties} || [] };
        is( $props{'simplex:storage-backend'},
            'sqlite', 'SBOM records the selected storage backend' );
    }
}

{
    open my $fh, '<:raw', 'scripts/build.pl' or die "open build.pl: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/SIMPLEX_CABAL_CACHE/,
        'build.pl supports a prepopulated offline Cabal cache' );
    like(
        $source,
        qr/\$ENV\{SOURCE_OFFLINE\}\s*=\s*\$offline_build/,
        'build.pl propagates SIMPLEX_OFFLINE to source preparation'
    );
    like( $source, qr/assert_backend_linkage/,
        'build.pl checks backend linkage invariants' );
    like( $source, qr/build-sbom\.pl/,
        'build.pl generates an SBOM for each variant' );
    like( $source, qr/normalize_mtimes/,
        'build.pl normalizes archive timestamps' );
}

{
    open my $fh, '<:raw', 'scripts/publish.pl' or die "open publish.pl: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/sbom\.cdx\.json/, 'publish.pl validates the SBOM copy' );
    like( $source, qr/has_sqlcipher/,
        'publish.pl checks SQLCipher linkage invariants' );
    like( $source, qr/expected_downloads/,
        'publish.pl validates the source download cache' );
    like( $source, qr/build-sbom\.pl/,
        'publish.pl allows build-sbom.pl in source bundles' );
    like( $source, qr/package-openbsd\.sh/,
        'publish.pl allows package-openbsd.sh in source bundles' );
    like(
        $source,
        qr/Publication requires amd64 or both architectures/,
        'publish.pl limits publication to amd64 or both architectures'
    );
    like(
        $source,
        qr/\$r->\{platform\} !~ \/\(\?:QEMU\|emulat\)\/i/,
        'publish.pl rejects emulated arm64 validation reports'
    );
    like(
        $source,
        qr/metadata\\t\$name\\t\$digest/,
        'publish.pl records metadata digests in SOURCES.tsv'
    );
    like(
        $source,
        qr/This publication includes amd64 packages only/,
        'publish.pl explains amd64-only publication limits'
    );
    like(
        $source,
        qr/Invalid calendar date in package version/,
        'publish.pl rejects impossible calendar dates'
    );
    like(
        $source,
        qr/capture\( 'git', '-C', \$project, 'tag', '--list' \)/,
        'publish.pl selects the previous dated tag for rebuild checks'
    );
    like(
        $source,
        qr/haskell-openbsd \$versions\{'haskell-openbsd'\} at commit/,
        'publish.pl records the haskell-openbsd pin in release notes'
    );
}

{
    open my $fh, '<:raw', '.github/workflows/native-release.yml'
      or die "open native-release.yml: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $source,
qr/channel:.*fromJSON\(inputs\.channel == 'both' && '\["stable","current"\]'/,
        'native release workflow covers both OpenBSD channels'
    );
    like(
        $source,
qr/backend:.*fromJSON\(inputs\.backend == 'both' && '\["sqlite","postgresql"\]'/,
        'native release workflow covers both storage backends'
    );
    my ($signer) = $source =~ /^  sign:\n(.*?)^  test-signed:/ms;
    like(
        $signer,
        qr/environment: package-signing/,
        'signing uses a dedicated environment'
    );
    unlike( $signer, qr/openbsd-vm|github\.token/,
        'signer has no VM or explicit GitHub token' );
    like(
        $signer,
        qr/--check-candidate.*secrets\.SIGNIFY_PACKAGE_KEY.*sign-package\.sh/s,
        'candidate validation precedes signing'
    );
    is( scalar( () = $source =~ /secrets\.SIGNIFY_PACKAGE_KEY/g ),
        1, 'secret used once' );
    like(
        $source,
        qr/^  prepare-toolchain-arm64:\n.*?needs: validate-amd64/ms,
        'arm64 toolchain requires amd64 validation'
    );
    like(
        $source,
        qr/apt-get install -y ksh mandoc shellcheck/,
        'native release preflight installs the static linters'
    );
    like(
        $source,
        qr/go install github\.com\/rhysd\/actionlint\/cmd\/actionlint\@v1\.7\.12/,
        'native release preflight installs pinned actionlint'
    );
    like(
        $source,
        qr/STRICT_TOOLS: "1"/,
        'native release preflight runs strict static validation'
    );

    for my $arch (qw(amd64 arm64)) {
        my $suffix = $arch eq 'amd64' ? '' : '-arm64';
        like(
            $source,
qr/^  validate-$arch:\n.*?needs: \[prepare-toolchain$suffix, build$suffix, sign$suffix, test-signed$suffix, upstream$suffix\]/ms,
            "$arch requires all build and test jobs"
        );
    }
    like(
        $source,
        qr/^  publish:\n.*?needs: \[validate-amd64, validate-arm64\]/ms,
        'publication declares both architecture gates'
    );
    like(
        $source,
        qr/if: inputs\.publish && inputs\.architectures != 'amd64'/,
        'preflight rejects emulated arm64 publication'
    );
    like(
        $source,
        qr/^  publish:\n.*?needs\.validate-amd64\.result == 'success'.*?inputs\.architectures == 'amd64'/ms,
        'publication accepts a complete amd64 matrix without arm64'
    );
    like(
        $source,
        qr/^      architectures:\n.*?options: \[amd64, both\]\n\s+default: amd64/ms,
        'native release workflow defaults to amd64 publication'
    );
    like(
        $source,
        qr/^  prepare-toolchain-arm64:\n.*?if: inputs\.architectures == 'both'/ms,
        'arm64 toolchain is opt-in'
    );
    like(
        $source,
        qr/^  upstream:\n.*?permissions:\n\s+contents: read\n\s+actions: read/ms,
        'upstream suites may read a verified diagnostic toolchain'
    );
    like(
        $source,
        qr/^    steps: &upstream_steps\n\s+- uses: actions\/checkout@[0-9a-f]{40}.*?\n\s+with:\n\s+persist-credentials: false\n\s+ref: \$\{\{ github\.sha \}\}\n\s+fetch-depth: 0/ms,
        'upstream suites fetch full history for diagnostic ancestry checks'
    );
    is(
        scalar( () = $source =~ /run-id: \$\{\{ inputs\.diagnostic_toolchain \|\| github\.run_id \}\}/g ),
        2,
        'build and upstream jobs reuse the verified diagnostic toolchain artifact'
    );
    is( scalar( () = $source =~ /uses: actions\/upload-artifact/g ),
        7, 'native release uploads candidate, signed, report and validation artifacts' );
    is( scalar( () = $source =~ /^\s+overwrite: true$/mg ),
        7, 'native release artifacts can be overwritten when rerunning failed jobs' );
    is( scalar( () = $source =~ /name: Pin QEMU vCPU threads to runner CPUs/g ),
        3, 'native release pins QEMU vCPU threads in build, lifecycle and upstream jobs' );
    is( scalar( () = $source =~ /sh scripts\/setup-qemu-pin\.sh/g ),
        3, 'native release installs the QEMU pin wrapper before amd64 guest boots' );
    open my $afh, '<:raw', '.github/actions/build-toolchain/action.yml'
      or die "open build-toolchain action: $!\n";
    my $action = do { local $/; <$afh> // '' };
    close $afh;
    like( $action, qr/name: Pin QEMU vCPU threads to runner CPUs/,
        'toolchain builds pin QEMU vCPU threads before booting amd64 guests' );
    like( $action, qr/DIST_ARCH: \$\{\{ inputs\.arch \}\}/,
        'toolchain action passes its architecture to the QEMU pin wrapper' );
}

{
    open my $fh, '<:raw', '.github/workflows/toolchain.yml'
      or die "open toolchain.yml: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $source,
        qr/apt-get install -y ksh mandoc shellcheck/,
        'toolchain static job installs the static linters'
    );
    like(
        $source,
        qr/STRICT_TOOLS: "1"/,
        'toolchain static job runs strict static validation'
    );
    like(
        $source,
        qr/name: Pin QEMU vCPU threads to runner CPUs.*?DIST_ARCH: amd64.*?sh scripts\/setup-qemu-pin\.sh/ms,
        'standalone toolchain validation pins QEMU vCPU threads'
    );
}

{
    open my $fh, '<:raw', 'scripts/setup-qemu-pin.sh'
      or die "open setup-qemu-pin.sh: $!\n";
    my $setup = do { local $/; <$fh> // '' };
    close $fh;
    like( $setup, qr/arm64\) exit 0 ;;/,
        'QEMU pin wrapper is installed only for amd64 guests' );
    like( $setup, qr/cat >"\$dir\/qemu-system-x86_64"/,
        'QEMU pin setup writes the qemu-system-x86_64 wrapper' );
    like( $setup, qr/scripts\/qemu-cpu-pin\.py/,
        'QEMU wrapper calls the thread pinning helper' );
    like( $setup, qr/printf '%s\\n' "\$dir" >>"\$GITHUB_PATH"/,
        'QEMU pin setup prepends the wrapper directory to PATH' );
    open $fh, '<:raw', 'scripts/qemu-cpu-pin.py'
      or die "open qemu-cpu-pin.py: $!\n";
    my $pin = do { local $/; <$fh> // '' };
    close $fh;
    like( $pin, qr/sched_setaffinity/,
        'QEMU pin helper sets CPU affinity' );
    like( $pin, qr/VCPU_THREAD = re\.compile\(r"\^CPU\\s\+\(\\d\+\)\/"\)/,
        'QEMU pin helper identifies QEMU vCPU threads' );
    like( $pin, qr/PR_SET_PDEATHSIG/,
        'QEMU pin helper terminates QEMU if the wrapper dies' );
    like( $pin, qr/index % len\(cpus\)/,
        'QEMU pin helper assigns each vCPU thread a fixed runner CPU' );
}

{
    open my $fh, '<:raw', 'scripts/check-static.sh'
      or die "open check-static.sh: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/scripts\/\*\.pm/, 'static checks compile Perl modules' );
    like( $source, qr/rc\.d\/\*/,       'static checks cover rc.d scripts' );
    like(
        $source,
        qr/mandoc -T lint/,
        'static checks lint manual pages with mandoc'
    );
}

{
    open my $fh, '<:raw', 'scripts/test-chat-web.sh'
      or die "open test-chat-web.sh: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $source,
        qr/^\s*cp -R\b[^\n]*\bmock\b[^\n]*"\$stage\/"/m,
        'chat web fixture copies the mock server directory into the stage'
    );
}

{
    for
      my $man ( 'man/simplex-chat.1', 'man/smp-server.1', 'man/xftp-server.1' )
    {
        ok( -f $man, "manual page exists: $man" );
    }
    open my $fh, '<:raw', 'man/simplex-chat.1'
      or die "open simplex-chat.1: $!\n";
    my $chat_man = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $chat_man,
        qr/Fl -create-schema/,
        'Chat manual documents --create-schema'
    );
    like(
        $chat_man,
        qr/Fl y \| Fl -yes-migrate/,
        'Chat manual documents --yes-migrate'
    );
    for my $man ( 'man/smp-server.1', 'man/xftp-server.1' ) {
        open $fh, '<:raw', $man or die "open $man: $!\n";
        my $text = do { local $/; <$fh> // '' };
        close $fh;
        like(
            $text,
            qr/Fl -confirm-migrations/,
            "$man documents --confirm-migrations"
        );
    }
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path( "$work/bin", "$work/artifact", "$work/src/bin" );
    open my $fake, '>:raw', "$work/bin/sha256" or die "open fake sha256: $!\n";
    print {$fake} "#!/bin/sh\nexit 0\n";
    close $fake;
    chmod 0755, "$work/bin/sha256" or die "chmod fake sha256: $!\n";
    open my $file, '>:raw', "$work/src/bin/hello" or die "open hello: $!\n";
    print {$file} "payload\n";
    close $file;
    symlink 'hello', "$work/src/bin/hello-link"
      or die "symlink hello-link: $!\n";
    make_path("$work/src/share/simplex-toolchain");
    open my $marker, '>:raw', "$work/src/share/simplex-toolchain/validated.info"
      or die "open archived marker: $!\n";
    print {$marker} "archived validation marker\n";
    close $marker;
    my $archive = "$work/artifact/toolchain-openbsd-test.tar.gz";
    my $tar_ok = system( 'tar', '-czf', $archive, '-C', "$work/src", '.' ) == 0;
    ok( $tar_ok, 'test creates a safe synthetic toolchain archive' );

    if ($tar_ok) {
        open my $manifest, '>:raw', "$archive.sha256"
          or die "open synthetic manifest: $!\n";
        print {$manifest} "SHA256 (toolchain-openbsd-test.tar.gz) = test\n";
        close $manifest;
        my $prefix = "$work/prefix";
        my ( $ok, $stdout ) =
          run_command( 'env', "PATH=$work/bin:$ENV{PATH}",
            'sh',             'scripts/restore-toolchain.sh',
            "$work/artifact", $prefix );
        ok( $ok,
            'restore-toolchain accepts a safe archive with a valid manifest' );
        ok( -f "$prefix/bin/hello",
            'restore-toolchain installs extracted files' );
        ok( !-e "$prefix/share/simplex-toolchain/validated.info",
            'restore-toolchain removes archived validation markers' );
    }
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path( "$work/bin", "$work/artifact", "$work/src/bin" );
    open my $fake, '>:raw', "$work/bin/sha256" or die "open fake sha256: $!\n";
    print {$fake} "#!/bin/sh\nexit 0\n";
    close $fake;
    chmod 0755, "$work/bin/sha256" or die "chmod fake sha256: $!\n";
    open my $file, '>:raw', "$work/src/bin/hello" or die "open hello: $!\n";
    print {$file} "payload\n";
    close $file;
    my $archive = "$work/artifact/toolchain-openbsd-test.tar.gz";
    my $tar_ok =
      system( 'tar', '-czf', $archive, '-C', "$work/src", './bin/hello',
        './bin/hello' ) == 0;
    ok( $tar_ok, 'test creates a duplicate-member synthetic toolchain archive' );
    if ($tar_ok) {
        open my $manifest, '>:raw', "$archive.sha256"
          or die "open synthetic manifest: $!\n";
        print {$manifest} "SHA256 (toolchain-openbsd-test.tar.gz) = test\n";
        close $manifest;
        my ( $ok, $stdout ) = run_command(
            'env',            "PATH=$work/bin:$ENV{PATH}",
            'sh',             'scripts/restore-toolchain.sh',
            "$work/artifact", "$work/prefix"
        );
        ok( !$ok, 'restore-toolchain rejects duplicate archive members' );
        ok( !-e "$work/prefix",
            'restore-toolchain leaves no prefix after rejecting duplicates' );
    }
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path( "$work/bin", "$work/artifact", "$work/src/bin" );
    open my $fake, '>:raw', "$work/bin/sha256" or die "open fake sha256: $!\n";
    print {$fake} "#!/bin/sh\nexit 0\n";
    close $fake;
    chmod 0755, "$work/bin/sha256" or die "chmod fake sha256: $!\n";
    my $file_path = "$work/src/bin/world-writable";
    open my $file, '>:raw', $file_path or die "open $file_path: $!\n";
    print {$file} "payload\n";
    close $file;
    chmod 0777, $file_path or die "chmod $file_path: $!\n";
    my $archive = "$work/artifact/toolchain-openbsd-test.tar.gz";
    my $tar_ok = system( 'tar', '-czf', $archive, '-C', "$work/src", '.' ) == 0;

    if ($tar_ok) {
        open my $manifest, '>:raw', "$archive.sha256"
          or die "open synthetic manifest: $!\n";
        print {$manifest} "SHA256 (toolchain-openbsd-test.tar.gz) = test\n";
        close $manifest;
        my ( $ok, $stdout ) = run_command(
            'env',            "PATH=$work/bin:$ENV{PATH}",
            'sh',             'scripts/restore-toolchain.sh',
            "$work/artifact", "$work/prefix"
        );
        ok( !$ok, 'restore-toolchain rejects a world-writable archive member' );
        ok( !-e "$work/prefix",
            'restore-toolchain leaves no prefix after rejection' );
    }
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path( "$work/bin", "$work/artifact", "$work/src/sub" );
    open my $fake, '>:raw', "$work/bin/sha256" or die "open fake sha256: $!\n";
    print {$fake} "#!/bin/sh\nexit 0\n";
    close $fake;
    chmod 0755, "$work/bin/sha256" or die "chmod fake sha256: $!\n";
    symlink '..', "$work/src/sub/y" or die "symlink sub/y: $!\n";
    symlink 'sub/y/..', "$work/src/x" or die "symlink x: $!\n";
    my $archive = "$work/artifact/toolchain-openbsd-test.tar.gz";
    my $tar_ok = system( 'tar', '-czf', $archive, '-C', "$work/src", '.' ) == 0;
    ok( $tar_ok, 'test creates a synthetic symlink-chain archive' );
    if ($tar_ok) {
        open my $manifest, '>:raw', "$archive.sha256"
          or die "open synthetic manifest: $!\n";
        print {$manifest} "SHA256 (toolchain-openbsd-test.tar.gz) = test\n";
        close $manifest;
        my ( $ok, $stdout ) = run_command(
            'env',            "PATH=$work/bin:$ENV{PATH}",
            'sh',             'scripts/restore-toolchain.sh',
            "$work/artifact", "$work/prefix"
        );
        ok( !$ok,
            'restore-toolchain rejects a symlink chain escaping the archive root'
        );
        ok( !-e "$work/prefix",
            'restore-toolchain leaves no prefix after rejecting a symlink chain'
        );
    }
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path( "$work/bin", "$work/artifact", "$work/src/bin" );
    open my $fake, '>:raw', "$work/bin/sha256" or die "open fake sha256: $!\n";
    print {$fake} "#!/bin/sh\nexit 0\n";
    close $fake;
    chmod 0755, "$work/bin/sha256" or die "chmod fake sha256: $!\n";
    my $file_path = "$work/src/bin/group-writable";
    open my $file, '>:raw', $file_path or die "open $file_path: $!\n";
    print {$file} "payload\n";
    close $file;
    chmod 0664, $file_path or die "chmod $file_path: $!\n";
    my $archive = "$work/artifact/toolchain-openbsd-test.tar.gz";
    my $tar_ok = system( 'tar', '-czf', $archive, '-C', "$work/src", '.' ) == 0;
    if ($tar_ok) {
        open my $manifest, '>:raw', "$archive.sha256"
          or die "open synthetic manifest: $!\n";
        print {$manifest} "SHA256 (toolchain-openbsd-test.tar.gz) = test\n";
        close $manifest;
        my ( $ok, $stdout ) = run_command(
            'env',            "PATH=$work/bin:$ENV{PATH}",
            'sh',             'scripts/restore-toolchain.sh',
            "$work/artifact", "$work/prefix"
        );
        ok( !$ok, 'restore-toolchain rejects a group-writable archive member' );
        ok( !-e "$work/prefix",
            'restore-toolchain leaves no prefix after rejecting group-write' );
    }
}

{
    open my $fh, '<:raw', 'scripts/restore-toolchain.sh'
      or die "open restore-toolchain.sh: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/Duplicate toolchain archive member/,
        'restore-toolchain rejects duplicate archive members' );
    like( $source, qr/Archive metadata line count does not match members/,
        'restore-toolchain rejects mismatched archive metadata counts' );
    like( $source,
        qr/rm -f "\$staging\/root\/share\/simplex-toolchain\/validated\.info"/,
        'restore-toolchain clears archived validation markers before installation'
    );
    open $fh, '<:raw', 'scripts/validate-toolchain.sh'
      or die "open validate-toolchain.sh: $!\n";
    $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/rm -f "\$marker" "\$marker_tmp"/,
        'validate-toolchain removes stale markers before revalidation' );
    like( $source, qr/libdir_real=\$\(cd -- "\$libdir" && pwd -P\)/,
        'validate-toolchain canonicalizes the resolved GHC libdir' );
    like( $source, qr/"\$prefix_real"\/\*/,
        'validate-toolchain compares canonical libdir paths' );
    open $fh, '<:raw', 'scripts/toolchain-common.sh'
      or die "open toolchain-common.sh: $!\n";
    $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/share\/simplex-toolchain\/validated\.info/,
        'toolchain digest excludes only the validation marker' );
    like(
        $source,
        qr/require_openbsd_user\(\)\s*\{[^}]*toolchain_private_workdir "\$TOOLCHAIN_WORKDIR"/,
        'toolchain entry points require a private work directory'
    );
    unlike( $source, qr/return unless \$rel =~ m\{\\A\(\?:/,
        'toolchain digest covers the complete installed prefix' );
}

{
    my $root = abs_path( tempdir( CLEANUP => 1 ) );
    my $work = "$root/work";
    my $check = sub {
        my ($path) = @_;
        my ($ok)   = run_command(
            'env', 'script_dir=' . "$project/scripts",
            'sh',  '-c',
            '. "$script_dir/toolchain-common.sh"; toolchain_private_workdir "$1"',
            'sh', $path
        );
        return $ok;
    };
    ok( $check->($work), 'creates private toolchain scratch storage' );
    is( ( stat $work )[2] & 07777, 0700, 'work directory is owner-only' );
    ok( $check->($work), 'subsequent build stages reuse the private directory' );
    chmod 0755, $work or die "chmod work directory: $!\n";
    ok( !$check->($work), 'rejects a shared work directory' );
    chmod 0700, $work or die "chmod work directory: $!\n";
    symlink $work, "$root/alias" or die "create work alias: $!\n";
    ok( !$check->("$root/alias"), 'rejects a linked work directory' );
    my $shared = "$root/shared";
    mkdir $shared, 0700 or die "mkdir work parent: $!\n";
    chmod 0770, $shared or die "chmod work parent: $!\n";
    ok( !$check->("$shared/work"), 'rejects an unprotected writable parent' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    make_path( "$work/prefix/bin", "$work/prefix/lib",
        "$work/prefix/share/simplex-toolchain" );
    my $write = sub {
        my ( $path, $content ) = @_;
        open my $fh, '>:raw', $path or die "open $path: $!\n";
        print {$fh} $content;
        close $fh;
    };
    $write->( "$work/prefix/bin/ghc",      "compiler\n" );
    $write->( "$work/prefix/lib/settings", "settings\n" );
    $write->( "$work/prefix/lib/libHSrts.a", "runtime\n" );
    $write->(
        "$work/prefix/share/simplex-toolchain/validated.info",
        "marker\n"
    );
    my $digest = sub {
        my ( $ok, $out ) = run_command(
            'env', 'script_dir=' . "$project/scripts",
            'sh',  '-c',
            '. "$script_dir/toolchain-common.sh"; toolchain_runtime_digest "$1"',
            'sh', "$work/prefix"
        );
        die "toolchain_runtime_digest failed: $out\n" unless $ok;
        return $out;
    };
    my $first = $digest->();
    $write->(
        "$work/prefix/share/simplex-toolchain/validated.info",
        "different marker\n"
    );
    is( $digest->(), $first,
        'toolchain digest ignores the validation marker content' );
    $write->( "$work/prefix/lib/libHSrts.a", "tampered runtime\n" );
    isnt( $digest->(), $first,
        'toolchain digest detects changed compiler runtime archives' );
    $write->( "$work/prefix/lib/libHSrts.a", "runtime\n" );
    $write->( "$work/prefix/lib/unexpected", "extra\n" );
    isnt( $digest->(), $first,
        'toolchain digest detects unexpected files in the prefix' );
}

{
    my $valid = tempdir( CLEANUP => 1 );
    my ($copy_ok) = run_command( 'cp', '-R', $project, "$valid/repo" );
    ok( $copy_ok, 'test copies repository for manifest regression checks' );
    if ($copy_ok) {
        remove_tree("$valid/repo/.git");
        my ( $ok, $out ) =
          run_command( 'perl', "$valid/repo/scripts/check-manifests.pl" );
        ok( $ok, 'check-manifests accepts an unmodified repository copy' );

        my $bootstrap_path = "$valid/repo/sources/bootstrap.tsv";
        open my $bootstrap_in, '<:raw', $bootstrap_path
          or die "open $bootstrap_path: $!\n";
        my $bootstrap = do { local $/; <$bootstrap_in> // '' };
        close $bootstrap_in or die "close $bootstrap_path: $!\n";
        my $broken = $bootstrap;
        $broken =~ s/^hadrian\/Cabal\.cabal\t[^\n]*\n//m
          or die "hadrian/Cabal.cabal record not found\n";
        open my $bootstrap_out, '>:raw', $bootstrap_path
          or die "open $bootstrap_path: $!\n";
        print {$bootstrap_out} $broken
          or die "write $bootstrap_path: $!\n";
        close $bootstrap_out or die "close $bootstrap_path: $!\n";
        ( $ok, $out ) =
          run_command( 'perl', "$valid/repo/scripts/check-manifests.pl" );
        ok( !$ok, 'check-manifests rejects unpaired bootstrap records' );
        open $bootstrap_out, '>:raw', $bootstrap_path
          or die "open $bootstrap_path: $!\n";
        print {$bootstrap_out} $bootstrap
          or die "write $bootstrap_path: $!\n";
        close $bootstrap_out or die "close $bootstrap_path: $!\n";

        open my $fh, '>>:raw', "$valid/repo/sources/chat.packages"
          or die "append chat.packages: $!\n";
        print {$fh} "postgresql-libpq/postgresql-libpq.cabal\n";
        close $fh;
        ( $ok, $out ) =
          run_command( 'perl', "$valid/repo/scripts/check-manifests.pl" );
        ok( !$ok,
            'check-manifests rejects a PostgreSQL package in a SQLite list' );

        my $mq_project_path = "$valid/repo/sources/mq.project";
        open my $mq_in, '<:raw', $mq_project_path
          or die "open $mq_project_path: $!\n";
        my $mq_project = do { local $/; <$mq_in> // '' };
        close $mq_in or die "close $mq_project_path: $!\n";
        $mq_project =~ s/^\s*flags:.*-server_postgres.*\n//m
          or die "mq.project flags line not found\n";
        open my $mq_out, '>:raw', $mq_project_path
          or die "open $mq_project_path: $!\n";
        print {$mq_out} $mq_project or die "write $mq_project_path: $!\n";
        close $mq_out or die "close $mq_project_path: $!\n";
        ( $ok, $out ) =
          run_command( 'perl', "$valid/repo/scripts/check-manifests.pl" );
        ok( !$ok,
            'check-manifests ignores comments when checking project storage flags'
        );
    }
}

{
    my $work = tempdir( CLEANUP => 1 );
    my ($copy_ok) = run_command( 'cp', '-R', $project, "$work/repo" );
    if ($copy_ok) {
        remove_tree("$work/repo/.git");
        open my $fh, '>>:raw',
          "$work/repo/patches/chat/simplexmq/patch-simplexmq_cabal"
          or die "append patch: $!\n";
        print {$fh} "\n# unexpected content drift\n";
        close $fh;
        my ( $ok, $out ) =
          run_command( 'perl', "$work/repo/scripts/check-manifests.pl" );
        ok( !$ok, 'check-manifests rejects patch-series content drift' );
    }
}

{
    my $work = tempdir( CLEANUP => 1 );
    my ($copy_ok) = run_command( 'cp', '-R', $project, "$work/repo" );
    if ($copy_ok) {
        remove_tree("$work/repo/.git");
        my $versions_path = "$work/repo/sources/versions.tsv";
        open my $in, '<:raw', $versions_path
          or die "open $versions_path: $!\n";
        my $versions = do { local $/; <$in> // '' };
        close $in or die "close $versions_path: $!\n";
        $versions =~
          s/^source-date-epoch\t[0-9]+$/source-date-epoch\t9999999999/m
          or die "source-date-epoch record not found\n";
        open my $out, '>:raw', $versions_path
          or die "open $versions_path: $!\n";
        print {$out} $versions or die "write $versions_path: $!\n";
        close $out             or die "close $versions_path: $!\n";
        my ( $ok, $log ) =
          run_command( 'perl', "$work/repo/scripts/check-manifests.pl" );
        ok( !$ok, 'check-manifests rejects an out-of-range source-date-epoch' );
    }
}

{
    my $work = tempdir( CLEANUP => 1 );
    my ($copy_ok) = run_command( 'cp', '-R', $project, "$work/repo" );
    if ($copy_ok) {
        remove_tree("$work/repo/.git");
        open my $fh, '>>:raw', "$work/repo/sources/chat.tsv"
          or die "append chat.tsv: $!\n";
        print {$fh}
"aeson\t953476e998402e4f00d73edcdd2b1f38fda7a11aa2c1d1a26d56f5d86e2638d9\thttps://codeload.github.com/simplex-chat/aeson/tar.gz/ffd6c0d89ab02b06991d8157724ba95885a72b34\n";
        close $fh;
        my ( $ok, $out ) =
          run_command( 'perl', "$work/repo/scripts/check-manifests.pl" );
        ok( !$ok, 'check-manifests rejects duplicate manifest destinations' );
    }
}

{
    open my $fh, '<:raw', 'scripts/publish.pl' or die "open publish.pl: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    if ( $source =~ /my \@documentation = qw\((.*?)\);/s ) {
        my @docs = grep { length } split /\s+/, $1;
        ok( @docs > 0,
            'publish.pl defines the bundled documentation allowlist' );
        for my $doc (@docs) {
            ok( -f "docs/$doc",
                "documented allowlist entry exists: docs/$doc" );
        }
    }
    else {
        fail('publish.pl documentation allowlist is parseable');
    }
    ok(
        -f 'scripts/package-openbsd.sh',
        'OpenBSD pkg_create helper is present'
    );
    open my $pkg_fh, '<:raw', 'scripts/package-openbsd.sh'
      or die "open package-openbsd.sh: $!\n";
    my $pkg_source = do { local $/; <$pkg_fh> // '' };
    close $pkg_fh;
    like( $pkg_source, qr/validate_runtime_archive/,
        'package helper validates runtime archive paths and modes' );
    like( $pkg_source, qr/\$pkgname\.tgz/,
        'package helper passes a .tgz package name to pkg_create' );
    like( $pkg_source, qr/simplex-openbsd-/,
        'package helper uses a valid OpenBSD package name stem' );
    ok( -f 'scripts/build-sbom.pl', 'SBOM generator is present' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    my $log  = "$work/build.log";
    my ( $ok, $out ) =
      run_command( 'sh', '-c',
        'SIMPLEX_OFFLINE=1 perl scripts/build.pl stable "$1" >"$2" 2>&1',
        'sh', "$work/out", $log );
    ok( !$ok, 'build.pl rejects offline mode without a Cabal cache' );
    my $message = -f $log
      ? do {
        open my $fh, '<:raw', $log or die "open $log: $!\n";
        local $/;
        <$fh> // '';
      }
      : '';
    like( $message, qr/SIMPLEX_CABAL_CACHE/,
        'build.pl offline failure explains SIMPLEX_CABAL_CACHE' );
}

{
    my $work        = tempdir( CLEANUP => 1 );
    my $cabal_cache = "$work/cabal-cache";
    mkdir $cabal_cache or die "mkdir $cabal_cache: $!\n";
    my $log = "$work/build.log";
    my ( $ok, $out ) = run_command(
        'sh',
        '-c',
'SIMPLEX_OFFLINE=1 SIMPLEX_CABAL_CACHE="$1" perl scripts/build.pl stable "$2" >"$3" 2>&1',
        'sh',
        $cabal_cache,
        "$work/out",
        $log
    );
    ok( !$ok, 'build.pl offline mode requires a source archive cache' );
    open my $fh, '<:raw', $log or die "open $log: $!\n";
    my $message = do { local $/; <$fh> // '' };
    close $fh;
    like( $message, qr/SIMPLEX_SOURCE_CACHE/,
        'build.pl offline failure explains SIMPLEX_SOURCE_CACHE' );
}

{
    my $work = tempdir( CLEANUP => 1 );
    my ($copy_ok) = run_command( 'cp', '-R', $project, "$work/repo" );
    if ($copy_ok) {
        remove_tree("$work/repo/.git");
        my $read_text = sub {
            my ($path) = @_;
            open my $fh, '<:raw', $path or die "open $path: $!\n";
            my $text = do { local $/; <$fh> // '' };
            close $fh or die "close $path: $!\n";
            return $text;
        };
        my $write_text = sub {
            my ( $path, $text ) = @_;
            open my $fh, '>:raw', $path or die "open $path: $!\n";
            print {$fh} $text or die "write $path: $!\n";
            close $fh or die "close $path: $!\n";
        };
        my $check = sub {
            return
              run_command( 'perl', "$work/repo/scripts/check-manifests.pl" );
        };
        my @cases = (
            [
                'rejects an undated Cabal index-state',
                'sources/common.project',
                sub {
                    my ($text) = @_;
                    $text =~ s/^index-state:\s*\S+$/index-state: yesterday/m
                      or die "index-state not found\n";
                    return $text;
                },
            ],
            [
                'rejects a mismatched openbsd Cabal constraint',
                'patches/mq/main/patch-simplexmq_cabal',
                sub {
                    my ($text) = @_;
                    $text =~ s/openbsd ==3\.0\.\*/openbsd ==2.0.*/
                      or die "openbsd constraint not found\n";
                    return $text;
                },
            ],
            [
                'rejects a haskell-openbsd digest conflict',
                'sources/mq.tsv',
                sub {
                    my ($text) = @_;
                    $text =~ s/^(haskell-openbsd\t)[0-9a-f]{64}/${1}0000000000000000000000000000000000000000000000000000000000000000/m
                      or die "haskell-openbsd record not found\n";
                    return $text;
                },
            ],
            [
                'rejects an invalid haskell-openbsd version',
                'sources/versions.tsv',
                sub {
                    my ($text) = @_;
                    $text =~ s/^haskell-openbsd\t\S+$/haskell-openbsd\t3.0/m
                      or die "haskell-openbsd version not found\n";
                    return $text;
                },
            ],
            [
                'rejects a missing haskell-openbsd pin',
                'sources/chat.tsv',
                sub {
                    my ($text) = @_;
                    $text =~ s/^haskell-openbsd\t[^\n]*\n//m
                      or die "haskell-openbsd pin not found\n";
                    return $text;
                },
            ],
            [
                'rejects a missing main record',
                'sources/chat.tsv',
                sub {
                    my ($text) = @_;
                    $text =~ s/^main\t[^\n]*\n//m
                      or die "main record not found\n";
                    return $text;
                },
            ],
        );
        for my $case (@cases) {
            my ( $label, $rel, $mutate ) = @$case;
            my $path   = "$work/repo/$rel";
            my $before = $read_text->($path);
            $write_text->( $path, $mutate->($before) );
            my ( $ok, $out ) = $check->();
            ok( !$ok, "check-manifests $label" );
            $write_text->( $path, $before );
        }
    }
    else {
        fail('copy repository for manifest mutation tests');
    }
}


{
    my $work = tempdir( CLEANUP => 1 );
    my ($copy_ok) = run_command( 'cp', '-R', $project, "$work/repo" );
    if ($copy_ok) {
        remove_tree("$work/repo/.git");
        my $read_text = sub {
            open my $fh, '<:raw', $_[0] or die "open $_[0]: $!\n";
            my $text = do { local $/; <$fh> // '' };
            close $fh or die "close $_[0]: $!\n";
            return $text;
        };
        my $write_text = sub {
            open my $fh, '>:raw', $_[0] or die "open $_[0]: $!\n";
            print {$fh} $_[1] or die "write $_[0]: $!\n";
            close $fh or die "close $_[0]: $!\n";
        };
        my $check = sub {
            return run_command( 'perl', "$work/repo/scripts/check-docs.pl" );
        };
        my ( $pass, $out ) = $check->();
        ok( $pass, 'check-docs accepts repository documentation' )
          or diag($out);
        my @cases = (
            [
                'rejects a broken relative link',
                sub {
                    my ($text) = @_;
                    return "$text\n[missing](getting-started/missing.md)\n";
                },
                'docs/README.md',
            ],
            [
                'rejects an unknown heading anchor',
                sub {
                    my ($text) = @_;
                    return "$text\n[anchor](getting-started/quick-start.md#missing-section)\n";
                },
                'docs/README.md',
            ],
            [
                'rejects an unknown same-page anchor',
                sub {
                    my ($text) = @_;
                    return "$text\n[same](#missing-local-anchor)\n";
                },
                'docs/README.md',
            ],
            [
                'rejects links escaping the installed docs tree',
                sub {
                    my ($text) = @_;
                    return "$text\n[outside](../CHANGELOG.md)\n";
                },
                'docs/README.md',
            ],
            [
                'rejects stale current versions',
                sub {
                    my ($text) = @_;
                    $text =~ s/7\.2\.0\.1/9.9.9/g or die "version not found\n";
                    return $text;
                },
                'README.md',
            ],
            [
                'rejects agent instructions in human docs',
                sub {
                    my ($text) = @_;
                    return "$text\nRead AGENTS.md before editing.\n";
                },
                'docs/README.md',
            ],
            [
                'rejects agent links in human docs',
                sub {
                    my ($text) = @_;
                    return "$text\n[internal](../agents/README.md)\n";
                },
                'docs/README.md',
            ],
            [
                'rejects missing required skill sections',
                sub {
                    my ($text) = @_;
                    $text =~ s/^## Checks\n.*?(?=^## )//ms
                      or die "skill section not found\n";
                    return $text;
                },
                '.agents/skills/simplex-docs/SKILL.md',
            ],
            [
                'rejects policy marker drift',
                sub {
                    my ($text) = @_;
                    $text =~ s/Validate amd64 first/Validate elsewhere/
                      or die "policy marker not found\n";
                    return $text;
                },
                'AGENTS.md',
            ],
        );
        for my $case (@cases) {
            my ( $label, $mutate, $rel ) = @$case;
            my $path   = "$work/repo/$rel";
            my $before = $read_text->($path);
            $write_text->( $path, $mutate->($before) );
            my ( $ok, $log ) = $check->();
            ok( !$ok, "check-docs $label" );
            $write_text->( $path, $before );
        }
        my $orphan = "$work/repo/docs/getting-started/orphan.md";
        $write_text->( $orphan, "# Orphan\n" );
        my ( $orphan_ok, $orphan_log ) = $check->();
        ok( !$orphan_ok, 'check-docs rejects unlisted documentation pages' );
        unlink $orphan or die "unlink $orphan: $!\n";
    }
    else {
        fail('copy repository for documentation checker tests');
    }
}

{
    open my $fh, '<:raw', 'scripts/check-manifests.pl'
      or die "open check-manifests.pl: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like(
        $source,
        qr/for my \$file \(\@source_files\)/,
        'check-manifests validates every source manifest'
    );
    unlike(
        $source,
        qr/\@source_files\[ 0 \.\. 5 \]/,
        'check-manifests does not hard-code a manifest slice'
    );
    like(
        $source,
        qr/my %shared_group_files = \(/,
        'check-manifests enumerates every required mirrored dependency group'
    );
    like(
        $source,
        qr/Unexpected chat\/\$group patch files/,
        'check-manifests rejects missing or extra mirrored patch files'
    );
    like(
        $source,
        qr/Shared \$group patch differs between profiles/,
        'check-manifests rejects mirrored dependency patch drift'
    );
    open $fh, '<:raw', 'scripts/prepare-sources.pl'
      or die "open prepare-sources.pl: $!\n";
    $source = do { local $/; <$fh> // '' };
    close $fh;
    ok(
        index(
            $source,
            'https://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*/revision/[0-9]+\.cabal\z'
          ) >= 0,
        'prepare-sources enforces package-version Cabal revision URLs'
    );
}

{
    open my $fh, '<:raw', 'scripts/test-upstream.ksh'
      or die "open test-upstream.ksh: $!\n";
    my $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/max_connections=3000/,
        'test-upstream sizes Chat PostgreSQL connections like upstream CI' );
    like( $source, qr/max_connections=500/,
        'test-upstream sizes MQ PostgreSQL connections like upstream CI' );
    like( $source, qr/-c fsync=off/,
        'test-upstream disables fsync for the disposable PostgreSQL cluster' );
    like( $source, qr/kern\.seminfo\.semmns=8192/,
        'test-upstream raises SysV semaphore limits for PostgreSQL' );
    like( $source, qr/usermod -L postgresql _postgresql/,
        'test-upstream assigns the PostgreSQL login class to its service user' );
    like( $source, qr/kern\.maxfiles=32768/,
        'test-upstream raises the file limit for PostgreSQL connections' );
    like( $source, qr/:openfiles-cur=4096:/,
        'test-upstream raises open files for builders and PostgreSQL' );
    like( $source, qr{cat > /etc/login\.conf\.d/pbuild},
        'test-upstream writes the pbuild login-class fragment' );
    unlike( $source, qr/cap_mkdb \/etc\/login\.conf\.d\//,
        'test-upstream leaves login-class fragments uncompiled for tc resolution' );
    like( $source, qr/ulimit -n.*4096/,
        'test-upstream verifies the active open-file limit' );
    like( $source, qr/sysctl kern\.somaxconn=1024/,
        'test-upstream raises the listen backlog for the proxy stress test' );
    like( $source, qr/sysctl -n kern\.somaxconn/,
        'test-upstream verifies the active listen backlog' );
    like( $source, qr/PostgreSQL test cluster log tail/,
        'test-upstream prints the PostgreSQL log on failure' );
    like( $source, qr/PostgreSQL test cluster failed to start/,
        'test-upstream prints the PostgreSQL log on startup failure' );
    like( $source, qr/swapctl -a \/var\/swap/,
        'test-upstream adds disposable guest swap for PostgreSQL suites' );
    like( $source, qr/df -k \/var \| awk/,
        'test-upstream checks free space on the PostgreSQL data filesystem' );
    like( $source, qr/-c full_page_writes=off/,
        'test-upstream disables full-page writes on the disposable cluster' );
    like( $source, qr/-c wal_level=minimal/,
        'test-upstream minimizes WAL generation for PostgreSQL tests' );
    like( $source, qr/-c max_wal_senders=0/,
        'test-upstream disables WAL senders for PostgreSQL tests' );
    like( $source, qr/-c checkpoint_timeout=30min/,
        'test-upstream reduces PostgreSQL checkpoint frequency' );
    like( $source, qr/-c autovacuum=off/,
        'test-upstream disables autovacuum on the disposable cluster' );
    like( $source, qr/\[guest diag %s\]/,
        'test-upstream emits periodic guest resource diagnostics' );
    like( $source, qr/printf '%s\\n' 'Guest diagnostics:'/,
        'test-upstream emits guest diagnostics after PostgreSQL failure' );
    like( $source, qr#scripts/pkg-add-retry\.sh "\$@" dos2unix curl gtar--#,
        'test-upstream retries transient package install failures' );
    open $fh, '<:raw', 'scripts/upgrade-vm.ksh'
      or die "open upgrade-vm.ksh: $!\n";
    $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/syspatch failed with status \$status after \$attempt attempts/,
        'upgrade-vm retries transient syspatch failures before failing' );
    like( $source, qr/sysupgrade failed with status \$status after \$attempt attempts/,
        'upgrade-vm retries transient sysupgrade failures before failing' );
    open $fh, '<:raw', 'scripts/pkg-add-retry.sh'
      or die "open pkg-add-retry.sh: $!\n";
    $source = do { local $/; <$fh> // '' };
    close $fh;
    like( $source, qr/pkg_add failed with status \$status after \$attempt attempts/,
        'pkg-add-retry fails closed after three attempts' );
    like( $source, qr/pkg_info -e 'partial-\*'/,
        'pkg-add-retry removes recorded partial packages before retrying' );
    for my $script (
        'scripts/toolchain-vm.ksh', 'scripts/build-vm.ksh', 'scripts/test-packages.sh'
      )
    {
        open my $sfh, '<:raw', $script or die "open $script: $!\n";
        my $text = do { local $/; <$sfh> // '' };
        close $sfh;
        like( $text, qr#/bin/ksh scripts/pkg-add-retry\.sh "\$@"#,
            "$script retries transient package install failures" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_RSLVTests_hs',
        'patches/chat/simplexmq/patch-tests_RSLVTests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/withResolverServerDelayed 10000/,
            "$patch widens the resolver concurrency timing window" );
        like( $text, qr/resolverTimeoutMs = 5000/,
            "$patch keeps resolver lookups in flight during the cap check" );
        like( $text, qr/rs <- tPut h \$ L\.fromList \$ map transmission \[1 \.\. n\]/,
            "$patch batches all RSLV transmissions in one protocol block" );
        unlike( $text, qr/^\+.*forM_/m,
            "$patch removes per-RSLV writes that serialize on socket backpressure" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_NamesResolverServer_hs',
        'patches/chat/simplexmq/patch-tests_NamesResolverServer_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/pathInfo req \/= \["health"\]/,
            "$patch keeps the resolver health probe responsive" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_XFTPAgent_hs',
        'patches/chat/simplexmq/patch-tests_XFTPAgent_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/sndFilePaths :: \(HasCallStack, HasTestEnv\)/,
            "$patch threads HasTestEnv into sndFilePaths" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_XFTPServerTests_hs',
        'patches/chat/simplexmq/patch-tests_XFTPServerTests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/testPausedFileChunkUpload :: HasTestEnv =>/,
            "$patch threads HasTestEnv into testPausedFileChunkUpload" );
    }
    for my $patch (
        'patches/chat/main/patch-tests_PostgresSchemaDump_hs',
        'patches/mq/main/patch-tests_PostgresSchemaDump_hs',
        'patches/chat/simplexmq/patch-tests_PostgresSchemaDump_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/s\/ CONSTRAINT \[A-Za-z0-9_\]\*_not_null NOT NULL\/ NOT NULL\//,
            "$patch normalizes PostgreSQL 18 generated NOT NULL constraint names" );
        if ( $patch =~ m{/mq/main/|/simplexmq/} ) {
            like( $text, qr{/\^SET transaction_timeout = 0;\$/d},
                "$patch strips PostgreSQL 18 transaction_timeout headers" );
        }
        else {
            unlike( $text, qr/transaction_timeout/,
                "$patch keeps Chat PostgreSQL transaction_timeout headers" );
        }
        like( $text, qr/bracket \(pure st\) closeDBStore/,
            "$patch closes the PostgreSQL verification store" );
        like( $text, qr/getSchema testSchemaPath/,
            "$patch verifies PostgreSQL dumps in a temporary file" );
        unlike( $text, qr/^\+.*getSchema srcSchemaPath/m,
            "$patch does not overwrite the PostgreSQL schema fixture" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_AgentTests_SchemaDump_hs',
        'patches/chat/simplexmq/patch-tests_AgentTests_SchemaDump_hs',
        'patches/chat/main/patch-tests_SchemaDump_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/normalizeSchema = go Normal Nothing False/,
            "$patch canonicalizes SQLite schema whitespace" );
        like( $text,
            qr/go Normal prev gap \('-':'-':cs\) = go LineComment prev True cs/,
            "$patch ignores SQL line comments without altering quoted text" );
        like( $text, qr/go BlockComment prev gap/,
            "$patch ignores SQL block comments without altering quoted text" );
        like( $text, qr/go SingleQuote _ _ \('\\'':'\\'':cs\)/,
            "$patch preserves doubled single quotes in schema literals" );
        like( $text, qr/isWord c = isAlphaNum c \|\| c == '_' \|\| c == '\$'/,
            "$patch preserves token boundaries while removing formatting" );
        like( $text, qr/^\+\s+void \$ readCreateProcess \(shell \$ "sqlite3 " <> dbPath <> " '\.schema' > "/m,
            "$patch reads raw SQLite .schema output" );
        unlike( $text, qr/^\+.*\.schema --indent/m,
            "$patch does not request .schema --indent formatting" );
        like( $text, qr/getSchema (?:testDB|dbFilePath) testSchema/,
            "$patch verifies SQLite dumps in a temporary file" );
        like( $text, qr/closeDBStore st' >> removeFile (?:testDB|dbFilePath)/,
            "$patch removes the SQLite verification database on failure" );
        unlike( $text, qr/^\+.*getSchema (?:testDB|dbFilePath) (?:appSchema|srcSchemaPath)/m,
            "$patch does not overwrite the SQLite schema fixture" );
    }
    {
        my $patch =
          'patches/chat/main/patch-src_Simplex_Chat_Store_SQLite_Migrations_chat_schema_sql';
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        my $added = () = $text =~ /^\+CREATE TABLE "/mg;
        is( $added, 5,
            "$patch removes IF NOT EXISTS from the five recreated tables" );
        unlike( $text, qr/^\+.*prev_dh_priv_key.*STRICT/m,
            "$patch preserves the SQL comment and closing-parenthesis layout" );
    }
    {
        my $patch = 'patches/chat/main/patch-tests_Test_hs';
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/import System\.Info \(os\)/,
            "$patch keeps the platform guard import" );
        like( $text,
            qr/seq.* if os == "linux" then describe "Save query plans" saveQueryPlans else pure \(\)/,
            "$patch omits query plan fixtures on OpenBSD without pending items" );
        unlike( $text, qr/^\+.*xdescribe/m,
            "$patch does not mark query plan fixtures pending on OpenBSD" );
        unlike( $text, qr/^-.*System\.Info \(os\)/m,
            "$patch keeps the upstream platform guard import" );
        like( $text, qr/describe "Store service schema dump"/,
            "$patch runs store service schema comparison on OpenBSD" );
        like( $text, qr/lookupEnv "SIMPLEX_TEST_OUTPUT"/,
            "$patch keeps opt-in terminal traces" );
    }
    {
        my $patch = 'patches/chat/main/patch-tests_MobileTests_hs';
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/withFilePath path \$ \\p -> c_open p o_RDONLY 0/,
            "$patch opens test image descriptors without GHC file locking" );
        unlike( $text, qr/^\+.*FD\.openFile/m,
            "$patch removes the locked low-level FD.openFile path" );
    }
    {
        my $patch = 'patches/chat/main/patch-tests_RemoteTests_hs';
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        my $count = () = $text =~ /addr=127\.0\.0\.1 iface=/g;
        is( $count, 5,
            "$patch binds every local remote-session test host to loopback" );
        like( $text,
            qr{/start remote host 1 multicast=on addr=127\.0\.0\.1 iface=},
            "$patch keeps multicast before the address option" );
        like( $text, qr/1\. Mobile \(connected\) \[lo0 127\.0\.0\.1\]/,
            "$patch expects the bound loopback address while connected" );
        like( $text, qr/1\. Mobile \[lo0 127\.0\.0\.1\]/,
            "$patch expects the bound loopback address while stored" );
    }
    {
        my $patch = 'patches/chat/main/patch-tests_ChatClient_hs';
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/tryPutTMVar started False/,
            "$patch avoids blocking on a filled server-start signal" );
        like( $text,
            qr/isAsync e = case \(E\.fromException e :: Maybe E\.AsyncException\)/,
            "$patch rethrows asynchronous server cancellation" );
        like( $text, qr/waitStopped stopped/,
            "$patch waits for the server thread to finish stopping" );
        like( $text, qr/import UnliftIO \(catchAny\)/,
            "$patch imports catchAny from unliftio for server startup" );
        like( $text, qr/\`catchAny\` handleStartError started startError/,
            "$patch catches server startup exceptions with catchAny" );
        like( $text, qr/dbPoolSize = 4/,
            "$patch bounds Chat PostgreSQL test connection pools" );
        like( $text, qr/\+\s+poolSize = 4,/,
            "$patch bounds Chat PostgreSQL schema-dump connection pools" );
        like( $text,
            qr/disposeTestChatController ChatController \{smpAgent, chatStore\}/,
            "$patch adds a helper that closes both service stores" );
    }
    for my $patch (
        'patches/chat/main/patch-tests_Bots_DirectoryTests_hs',
        'patches/chat/main/patch-tests_Bots_StoreService_BotTests_hs',
        'patches/chat/main/patch-tests_Bots_StoreService_GroupIntegrationTests_hs',
        'patches/chat/main/patch-tests_Bots_BroadcastTests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/disposeTestChatController/,
            "$patch closes both service stores on cleanup" );
        unlike( $text, qr/^\+.*disposeAgentClient/m,
            "$patch replaces agent-only cleanup with full store cleanup" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_SMPClient_hs',
        'patches/chat/simplexmq/patch-tests_SMPClient_hs',
        'patches/mq/main/patch-tests_NtfClient_hs',
        'patches/chat/simplexmq/patch-tests_NtfClient_hs',
        'patches/mq/main/patch-tests_XFTPClient_hs',
        'patches/chat/simplexmq/patch-tests_XFTPClient_hs',
        'patches/mq/main/patch-tests_AgentTests_FunctionalAPITests_hs',
        'patches/chat/simplexmq/patch-tests_AgentTests_FunctionalAPITests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/\+\s+poolSize = 4,/,
            "$patch bounds MQ PostgreSQL test connection pools" );
    }
    for my $patch (
        'patches/mq/main/patch-src_Simplex_Messaging_Transport_KeepAlive_hs',
        'patches/chat/simplexmq/patch-src_Simplex_Messaging_Transport_KeepAlive_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text,
            qr/\+#if !defined\(openbsd_HOST_OS\)\n import Foreign\.C \(CInt \(\.\.\)\)\n\+#endif/,
            "$patch avoids an unused Foreign.C import on OpenBSD" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_AgentTests_FunctionalAPITests_hs',
        'patches/chat/simplexmq/patch-tests_AgentTests_FunctionalAPITests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        unlike( $text, qr/^\+restartAgent[AB] ::/m,
            "$patch removes unused restart agent helpers" );
    }
    for my $patch (
        'patches/mq/main/patch-src_Simplex_Messaging_Agent_Store_SQLite_Common_hs',
        'patches/chat/simplexmq/patch-src_Simplex_Messaging_Agent_Store_SQLite_Common_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/-- Roll back partial work before a uniqueness retry/,
            "$patch uses real nested savepoints for uniqueness retries" );
        like( $text,
            qr/withSavepoint DB\.Connection \{conn\} _ = E\.try \. SQL\.withSavepoint conn/,
            "$patch rolls back partial writes before a uniqueness retry" );
        unlike( $text, qr/useConnection/,
            "$patch leaves withConnection able to inspect closed-store caches" );
    }
    for my $patch (
        'patches/mq/main/patch-src_Simplex_Messaging_Agent_Store_SQLite_hs',
        'patches/chat/simplexmq/patch-src_Simplex_Messaging_Agent_Store_SQLite_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/closeDBStore DBStore \{dbConnection, dbClosed\} = mask_ \$/,
            "$patch serializes store close with connection users" );
        like( $text, qr/modifyMVarMasked_ dbConnection/,
            "$patch serializes store reopen and rechecks closed state" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_XFTPServerTests_hs',
        'patches/chat/simplexmq/patch-tests_XFTPServerTests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/unless \(written > 0\)/,
            "$patch waits for the first flushed upload bytes" );
        like( $text, qr/\+          flush\n\+          timeout 5000000 waitForFirstBlock/,
            "$patch flushes the first block before waiting for the server" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_CLITests_hs',
        'patches/chat/simplexmq/patch-tests_CLITests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/testDir <> "\/files"/,
            "$patch isolates XFTP test storage from configuration paths" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_RemoteControl_hs',
        'patches/chat/simplexmq/patch-tests_RemoteControl_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/let preferred = Just \(RCCtrlAddress "127\.0\.0\.1" ""\)/,
            "$patch prefers loopback for local XRCP tests" );
        like( $text, qr/connectRCHost drg hp' \(J\.String "app"\) False preferred Nothing/,
            "$patch keeps the host-certificate test on loopback" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_ReportsTests_hs',
        'patches/chat/simplexmq/patch-tests_ReportsTests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/webhookTimeout = 1000000/,
            "$patch bounds the receiver-down webhook timeout" );
        like( $text, qr/timeout 5000000 \$ request/,
            "$patch gives large report forms a wider response bound" );
    }
    {
        my $patch = 'patches/chat/main/patch-tests_ChatTests_Profiles_hs';
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        unlike( $text, qr/\\"ttl\\": \\"20\\"/,
            "$patch restores the short timed-message TTL" );
        like( $text, qr/threadDelay 2000000/,
            "$patch retains the persistent-server retry delays" );
    }
    for my $patch (
        'patches/mq/main/patch-tests_AgentTests_FunctionalAPITests_hs',
        'patches/chat/simplexmq/patch-tests_AgentTests_FunctionalAPITests_hs'
      )
    {
        open my $pf, '<:raw', $patch or die "open $patch: $!\n";
        my $text = do { local $/; <$pf> // '' };
        close $pf;
        like( $text, qr/Postgres\.closeDBStore st/,
            "$patch closes temporary PostgreSQL admin stores" );
    }
}

done_testing();
