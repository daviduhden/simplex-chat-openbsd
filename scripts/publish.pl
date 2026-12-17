#!/usr/bin/perl
use strict;
use warnings;
use Archive::Tar;
use Digest::SHA;
use JSON::PP;

# Verify and publish a complete set of OpenBSD build artifacts.
#
# This runs in the privileged manual release job after the build matrix uploads
# one artifact directory per channel/backend. It never trusts build output:
# checksum manifests, archive member paths/types/modes, runtime allowlist and
# source top-level-root contracts, license inventories, build metadata, commit
# pins, Cabal plans, and cross-variant manifests are validated before any GitHub
# API or release command runs. --check-tag validates only that the dispatched
# ref is a tag with a safe name, early in the workflow, without touching output
# artifacts or remote tag state.

$ENV{LC_ALL} = 'C';

my $tag = $ENV{GITHUB_REF_NAME} // '';
die
"Select an existing tag containing letters, digits, dots, underscores or hyphens.\n"
  unless ( $ENV{GITHUB_REF_TYPE} // '' ) eq 'tag'
  && $tag =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/;
exit                            if @ARGV == 1 && $ARGV[0] eq '--check-tag';
die "Usage: $0 [--check-tag]\n" if @ARGV;
my $repo            = $ENV{GITHUB_REPOSITORY} // die "Missing repository\n";
my $sha_at_dispatch = $ENV{GITHUB_SHA}        // die "Missing dispatch SHA\n";
die "Invalid repository name\n"
  unless $repo =~ m{\A[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\z};
die "Invalid dispatch SHA\n"
  unless $sha_at_dispatch =~ m{\A[0-9a-f]{40}\z};
chdir 'out' or die "chdir out: $!\n";

# Read a file handle fully; keep binary contents unchanged for comparisons.
sub read_all {
    my ($file) = @_;
    local $/;
    return <$file> // '';
}

# Run a command directly (no shell) and return stdout. Used only for the gh CLI
# calls after all artifact validation succeeds, plus API tag/release checks.
sub capture {
    my (@command) = @_;
    open my $pipe, '-|', @command or die "start $command[0]: $!\n";
    my $output = read_all($pipe);
    close $pipe or die "$command[0] failed (status $?)\n";
    return $output;
}

# Artifact inputs must be regular, non-symlink files so checksum and archive
# verification inspect exactly the bytes that will be uploaded.
sub open_file {
    my ($path) = @_;
    die "Invalid artifact file: $path\n" unless -f $path && !-l $path;
    open my $file, '<:raw', $path or die "open $path: $!\n";
    return $file;
}

# Normalize and validate an archive member name without extracting it. Empty
# names represent the archive root directory ('.'); trailing '/' is removed for
# directories. Reject absolute or traversal paths and repeated separators.
sub archive_member_name {
    my ( $path, $member ) = @_;
    my $raw = $member->full_path;
    $raw = '.' unless defined $raw;
    die "Invalid archive path in $path: $raw\n"
      if $raw =~ m{\A/} || $raw =~ m{\0};
    my $name = $raw;
    $name =~ s{\A(?:\./)+}{};
    return '' if $name eq '' || $name eq '.';
    die "Unsafe archive path in $path: $raw\n"
      if $name =~ m{\A/}
      || $name =~ m{//}
      || $name =~ m{(?:\A|/)\.{1,2}(?:/|\z)};
    $name =~ s{/\z}{} if $member->is_dir;
    die "Empty archive path in $path: $raw\n" unless length $name;
    return $name;
}

# Lexically resolve a relative symlink from its archive member directory. Return
# true for absolute/empty targets or targets that escape above the archive root.
sub symlink_escapes {
    my ( $name, $target ) = @_;
    return 1 if !defined $target || $target eq '' || $target =~ m{\A/};
    my @parts = grep { length && $_ ne '.' } split m{/}, $name;
    pop @parts;
    for my $part ( split m{/}, $target ) {
        next     if $part eq '' || $part eq '.';
        return 1 if $part eq '..' && !@parts;
        if ( $part eq '..' ) {
            pop @parts;
        }
        else {
            push @parts, $part;
        }
    }
    return 0;
}

# Read members in archive order without extracting to disk; selected allowlisted
# 'read' members are loaded into memory for comparison.
#
# $expected maps required member names to kind: 'exe' (regular executable),
# 'file' (regular non-empty), or 'read' (regular non-empty, content returned).
# Runtime archives are checked against an exact file and directory allowlist;
# source archives allow only known top-level roots and in-tree relative
# symlinks. Duplicate members, unsafe modes (setuid/setgid/sticky or
# world-writable), special files, and missing expected members are rejected.
sub inspect_archive {
    my ( $path, $expected, $mode ) = @_;
    my ( %contents, %seen, %file_seen, %dirs );
    if ( $mode eq 'runtime' ) {
        for my $file ( keys %$expected ) {
            my @parts = split m{/}, $file;
            pop @parts;
            while (@parts) {
                $dirs{ join '/', @parts } = 1;
                pop @parts;
            }
        }
    }
    my %source_roots = map { $_ => 1 }
      qw(chat mq plans hackage downloads sources patches scripts man rc.d docs build-info README.md AGENTS.md);
    local $Archive::Tar::WARN = 0;
    my $next = Archive::Tar->iter( $path, 1 )
      or die "Cannot open archive: $path\n";
    while ( my $member = $next->() ) {
        my $name = archive_member_name( $path, $member );
        my $key  = $name eq '' ? '.' : $name;
        die "Duplicate member in $path: $key\n" if $seen{$key}++;
        if ( $mode eq 'source' && $name ne '' ) {
            my ($root) = split m{/}, $name, 2;
            die "Unexpected top-level entry in $path: $name\n"
              unless $source_roots{$root};
        }
        my $bits = $member->mode;
        die "Unsafe member mode in $path: $key\n"
          unless $member->is_symlink || !( $bits & oct('07002') );
        if ( $member->is_dir ) {
            next if $name eq '';
            if ( $mode eq 'runtime' ) {
                die "Unexpected directory in $path: $name\n"
                  unless $dirs{$name};
            }
        }
        elsif ( $member->is_file ) {
            my $kind = $expected->{$name};
            die "Unexpected member in $path: $name\n"
              if $mode eq 'runtime' && !defined $kind;
            if ( defined $kind ) {
                die "Empty member in $path: $name\n" unless $member->size;
                die "Invalid executable mode in $path: $name\n"
                  if $kind eq 'exe' && !( $bits & oct('0111') );
                $file_seen{$name} = 1;
                $contents{$name}  = $member->get_content if $kind eq 'read';
            }
        }
        elsif ( $member->is_symlink && $mode eq 'source' ) {
            die "Unexpected symlink in $path: $name\n"
              if exists $expected->{$name};
            my $target = $member->linkname;
            die "Unsafe symlink in $path: $name -> " . ( $target // '' ) . "\n"
              if symlink_escapes( $name, $target );
        }
        else {
            die "Unsupported member type in $path: $name\n";
        }
    }
    die "Cannot read archive $path: " . Archive::Tar->error . "\n"
      if Archive::Tar->error;
    for my $member ( sort keys %$expected ) {
        die "Missing member in $path: $member\n" unless $file_seen{$member};
    }
    return \%contents;
}

# Exact runtime and source archive member contracts; keep these lists in sync
# with scripts/build.pl whenever artifact layout changes.
my %runtime = (
    'share/simplex/build-info.txt'            => 'read',
    'share/simplex/licenses.txt'              => 'read',
    'share/simplex/README.md'                 => 'read',
    'share/simplex/docs/audit.md'             => 'read',
    'share/simplex/docs/bootstrap.md'         => 'read',
    'share/simplex/docs/openbsd-patches.md'   => 'read',
    'share/simplex/docs/reproducibility.md'   => 'read',
    'share/simplex/docs/services.md'          => 'read',
    'share/simplex/docs/toolchain.md'         => 'read',
    'share/simplex/postgresql.tsv'            => 'read',
);
my %source = (
    'README.md'                        => 'read',
    'AGENTS.md'                        => 'file',
    'build-info/build-info.txt'        => 'read',
    'build-info/licenses.txt'          => 'read',
    'sources/bootstrap.tsv'            => 'read',
    'sources/cabal-install.openbsd.json' => 'read',
    'sources/cabal-install.tsv'        => 'read',
    'sources/ghc.tsv'                  => 'read',
    'sources/toolchain.tsv'            => 'read',
    'sources/common.project'           => 'file',
    'sources/postgresql.tsv'           => 'read',
    'sources/chat.postgresql.packages' => 'file',
    'sources/chat.postgresql.project'  => 'file',
    'sources/mq.postgresql.packages'   => 'file',
    'sources/mq.postgresql.project'    => 'file',
);
for my $program (qw(simplex-chat smp-server xftp-server)) {
    $runtime{"bin/$program"}                   = 'exe';
    $runtime{"man/man1/$program.1"}            = 'file';
    $runtime{"share/simplex/$program.ldd"}     = 'file';
    $runtime{"share/simplex/$program.version"} = 'file';
    $source{"man/$program.1"}                  = 'file';
}
$runtime{"rc.d/$_"}                  = 'exe'  for qw(smp_server xftp_server);
$source{"rc.d/$_"}                   = 'file' for qw(smp_server xftp_server);
$runtime{"share/simplex/LICENSE.$_"} = 'file'
  for qw(simplex-chat simplexmq simplexmq-chat);
$source{"scripts/$_"} = 'file'
  for qw(build.pl prepare-sources.pl prepare-toolchain.pl publish.pl
       run-in-guest.pl build-vm.ksh check-vm.ksh upgrade-vm.ksh
       toolchain-vm.ksh toolchain-common.sh bootstrap-toolchain.sh
       build-ghc.sh build-cabal.sh build-toolchain.sh validate-toolchain.sh
       package-toolchain.sh);
$source{"docs/$_"} = 'read'
  for qw(audit.md bootstrap.md openbsd-patches.md reproducibility.md services.md
       toolchain.md);
for my $profile (qw(chat mq)) {
    $source{"sources/$profile.tsv"}               = 'read';
    $source{"sources/$profile.packages"}          = 'file';
    $source{"sources/$profile.project"}           = 'file';
    $source{"plans/$profile.json"}                = 'read';
    $source{"$profile/main/LICENSE"}              = 'file';
    $runtime{"share/simplex/$profile.tsv"}        = 'read';
    $runtime{"share/simplex/plans/$profile.json"} = 'read';
}

# Validate the four expected artifact directories produced by the build matrix:
# one per channel and backend. Any missing or unrelated entry (including
# symlinks) fails before per-variant checks.
my ( @assets, %manifests );
my $json = JSON::PP->new->canonical;
my @expected_dirs =
  map {
    my $channel = $_;
    map { "simplex-openbsd-$channel-$_" } qw(sqlite postgresql)
  } qw(stable current);
my %expected_dir = map { $_ => 1 } @expected_dirs;
opendir my $out_handle, '.' or die "opendir out: $!\n";
my @out_entries =
  sort grep { $_ ne '.' && $_ ne '..' } readdir $out_handle;
closedir $out_handle or die "closedir out: $!\n";
for my $entry (@out_entries) {
    die "Unexpected entry in out: $entry\n"
      unless $expected_dir{$entry} && -d $entry && !-l $entry;
}
for my $channel (qw(stable current)) {
    for my $backend (qw(sqlite postgresql)) {
        my $label = "$channel/$backend";
        my $dir   = "simplex-openbsd-$channel-$backend";
        opendir my $directory, $dir or die "opendir $dir: $!\n";
        my @files = grep { $_ ne '.' && $_ ne '..' } readdir $directory;
        closedir $directory or die "closedir $dir: $!\n";
        die "Expected three assets for $label\n" unless @files == 3;

        # Each directory must contain exactly one variant-named checksum
        # manifest; its name also determines the two archive names.
        my @sums = grep {
/\Asimplex-7\.2\.0\.0-openbsd-([0-9]+\.[0-9]+)-\Q$channel\E-amd64-\Q$backend\E\.sha256\z/
        } @files;
        die "Expected one SHA-256 manifest for $label\n" unless @sums == 1;
        my ($sums)    = @sums;
        my ($release) = $sums =~ /-openbsd-([0-9]+\.[0-9]+)-/;
        die "Unexpected release for stable: $release\n"
          if $channel eq 'stable' && $release ne '8.0';
        ( my $name = $sums ) =~ s/\.sha256\z//;
        my @archives = ( "$name.tar.gz", "$name-source.tar.gz" );
        my $expected = '';

        # Recompute both digests and compare with the exact sha256(1) manifest
        # format written by scripts/build.pl.
        for my $archive (@archives) {
            my $digest =
              Digest::SHA->new(256)
              ->addfile( open_file("$dir/$archive") )
              ->hexdigest;
            $expected .= "SHA256 ($archive) = $digest\n";
        }
        die "Checksum mismatch for $label\n"
          unless read_all( open_file("$dir/$sums") ) eq $expected;
        my $runtime =
          inspect_archive( "$dir/$archives[0]", \%runtime, 'runtime' );
        my $source = inspect_archive( "$dir/$archives[1]", \%source, 'source' );
        my $build_info = $runtime->{'share/simplex/build-info.txt'};

        # Metadata, docs, licenses, manifests, and plans appear in both bundles;
        # require identical copies before trusting either one.
        die "Build metadata copy mismatch for $label\n"
          unless $source->{'build-info/build-info.txt'} eq $build_info;
        my ($storage) = $build_info =~ /^Storage backend: (\S+)$/mg;
        die "Missing or invalid storage backend metadata for $label\n"
          unless defined $storage && $storage eq $backend;

        # PostgreSQL artifacts must record the official client package that
        # supplies libpq on OpenBSD.
        if ( $backend eq 'postgresql' ) {
            die
              "Missing postgresql-client package in build metadata for $label\n"
              unless $build_info =~ /^postgresql-client-[0-9]\S*$/m;
        }
        my $licenses = $runtime->{'share/simplex/licenses.txt'};
        die "License inventory copy mismatch for $label\n"
          unless $source->{'build-info/licenses.txt'} eq $licenses;
        die "Empty license inventory for $label\n" unless length $licenses;
        my @license_lines = split /\n/, $licenses;

        # License lines are "<sha256>  <profile-relative path>" sorted by path;
        # reject malformed paths or unsorted inventories.
        for my $line (@license_lines) {
            die "Invalid license inventory line for $label: $line\n"
              unless $line =~
m{\A[0-9a-f]{64}  (?:chat|mq)/(?:[A-Za-z0-9._+-]+/)*[A-Za-z0-9._+-]+\z}
              && $line !~ m{(?:^|/)\.{1,2}(?:/|$)};
        }
        my @sorted_licenses =
          sort { substr( $a, 66 ) cmp substr( $b, 66 ) } @license_lines;
        die "Unsorted license inventory for $label\n"
          unless join( "\n", @sorted_licenses ) . "\n" eq $licenses;
        die "README mismatch for $label\n"
          unless $source->{'README.md'} eq
          $runtime->{'share/simplex/README.md'};
        for my $doc (qw(audit.md bootstrap.md openbsd-patches.md services.md
                     reproducibility.md toolchain.md)) {
            die "$doc mismatch for $label\n"
              unless $source->{"docs/$doc"} eq
              $runtime->{"share/simplex/docs/$doc"};
        }

        # Plans and build metadata must not leak temporary build directories.
        for my $text (
            $build_info,
            $source->{'plans/chat.json'},
            $source->{'plans/mq.json'}
          )
        {
            die "Temporary build path leaked into artifacts for $label\n"
              if $text =~ m{(?:/var/tmp|/tmp)/simplex-build-};
        }
        my %metadata = map { $_ => 1 } split /\n/, $build_info;
        die "Build metadata disagrees with archive name: $name\n"
          unless $metadata{"OpenBSD: $release $channel"}
          && $metadata{'Architecture: amd64'}
          && $metadata{'SimpleX: 7.2.0.0'};
        die "Unexpected OpenBSD GHC or cabal-install package in build metadata for $label\n"
          if $build_info =~ /^(?:ghc-9\.(?:10|14)|cabal-install)-/m;
        die "Unexpected toolchain version metadata for $label\n"
          unless $build_info =~ /^GHC: 9\.14\.2$/m
          && $build_info =~ /^Cabal: 3\.16\.1\.0$/m;
        my %commit_checks = (
            'Chat commit'           => [ chat => 'main' ],
            'Chat SimpleXMQ commit' => [ chat => 'simplexmq' ],
            'MQ commit'             => [ mq   => 'main' ],
            'Toolchain cabal-install commit' => [ 'cabal-install' => 'cabal-install' ],
        );

        # Verified build-info commit pins must match the source manifests in the
        # same archive, and manifests must be identical across all variants.
        for my $key ( sort keys %commit_checks ) {
            my ( $profile, $target ) = @{ $commit_checks{$key} };
            my ($commit) = $build_info =~ /^\Q$key\E: ([0-9a-f]{40})$/m;
            die "Missing or invalid $key in build metadata for $label\n"
              unless defined $commit;
            my ($record) = grep { /^\Q$target\E\t/ } split /\n/,
              $source->{"sources/$profile.tsv"};
            die "Missing $profile/$target in source manifest for $label\n"
              unless defined $record;
            my ($pin) = $record =~ m{/([0-9a-f]{40})\z};
            die "$key disagrees with the source manifest for $label\n"
              unless defined $pin && $pin eq $commit;
        }
        for my $check (
            [ 'Toolchain GHC source SHA256',      'ghc',           'ghc' ],
            [ 'Toolchain cabal-install source SHA256', 'cabal-install', 'cabal-install' ],
          )
        {
            my ( $key, $manifest_name, $target ) = @$check;
            my ($value) = $build_info =~ /^\Q$key\E: ([0-9a-f]{64})$/m;
            die "Missing or invalid $key in build metadata for $label\n"
              unless defined $value;
            my ($record) = grep { /^\Q$target\E\t/ } split /\n/,
              $source->{"sources/$manifest_name.tsv"};
            die "Missing $manifest_name/$target in source manifest for $label\n"
              unless defined $record;
            my ( $name, $digest ) = split /\t/, $record;
            die "$key disagrees with the source manifest for $label\n"
              unless defined $digest && $digest eq $value;
        }
        for my $profile (qw(chat mq)) {
            my $manifest = $source->{"sources/$profile.tsv"};
            die "Manifest mismatch for $label/$profile\n"
              unless $manifest eq $runtime->{"share/simplex/$profile.tsv"};
            die "Manifest mismatch across variants: $profile\n"
              if exists $manifests{$profile}
              && $manifest ne $manifests{$profile};
            $manifests{$profile} = $manifest;

            # Compare decoded plans canonically so JSON formatting differences
            # are ignored while package resolution differences are not.
            my $plan = $json->decode( $source->{"plans/$profile.json"} );
            my $packaged_plan =
              $json->decode( $runtime->{"share/simplex/plans/$profile.json"} );
            die "Cabal plan mismatch for $label/$profile\n"
              unless ref $plan eq 'HASH'
              && $json->encode($plan) eq $json->encode($packaged_plan);
        }
        my $pg_manifest = $source->{'sources/postgresql.tsv'};
        die "Empty PostgreSQL manifest for $label\n" unless length $pg_manifest;
        die "PostgreSQL manifest mismatch for $label\n"
          unless $pg_manifest eq $runtime->{'share/simplex/postgresql.tsv'};
        die "PostgreSQL manifest mismatch across variants\n"
          if exists $manifests{postgresql}
          && $pg_manifest ne $manifests{postgresql};
        $manifests{postgresql} = $pg_manifest;
        push @assets, map { "$dir/$_" } $sums, @archives;
    }
}

# Peel annotated tags and verify the tag still refers to the dispatched commit.
# The API tag object may point through several annotated tag objects before the
# final commit; bound the loop to avoid following a malformed chain forever.
my $ref =
  $json->decode( capture( 'gh', 'api', "repos/$repo/git/ref/tags/$tag" ) )
  ->{object};
for ( 1 .. 10 ) {
    last unless $ref->{type} eq 'tag';
    my $sha = $ref->{sha};
    $ref = $json->decode( capture( 'gh', 'api', "repos/$repo/git/tags/$sha" ) )
      ->{object};
}
die "Tag $tag does not refer to the dispatched commit\n"
  unless $ref->{type} eq 'commit' && $ref->{sha} eq $sha_at_dispatch;

# Refuse to overwrite an existing release; then upload all validated assets in
# one command with the tag verification still enforced by gh.
my $releases = capture(
    'gh',         'api',
    '--paginate', "repos/$repo/releases",
    '--jq',       '.[].tag_name'
);
die "A release already exists for $tag\n"
  if grep { $_ eq $tag } split /\n/, $releases;

exec 'gh', 'release', 'create', '--repo', $repo, '--verify-tag',
  '--title', "SimpleX for OpenBSD $tag",
  '--notes',
'Native SQLite and PostgreSQL binaries and corresponding source bundles for OpenBSD. See each archive for build and linkage details.',
  '--', $tag, @assets;
die "exec gh: $!\n";
