#!/usr/bin/perl
use strict;
use warnings;
use Archive::Tar;
use Cwd qw(abs_path);
use Digest::SHA;
use File::Basename qw(basename dirname);
use File::Spec;
use FindBin qw($RealBin);
use JSON::PP;

my $project = abs_path( dirname($RealBin) )
  // die "Cannot resolve repository root\n";
my %versions;
{
    open my $versions_file, '<:raw', "$project/sources/versions.tsv"
      or die "open sources/versions.tsv: $!\n";
    while (<$versions_file>) {
        chomp;
        my ( $key, $value, @extra ) = split /\t/, $_, -1;
        die "Invalid sources/versions.tsv record\n"
          unless !@extra
          && defined $value
          && $key =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/
          && $value =~ /\A[0-9][A-Za-z0-9._-]*\z/;
        die "Duplicate version key: $key\n" if exists $versions{$key};
        $versions{$key} = $value;
    }
    close $versions_file or die "close sources/versions.tsv: $!\n";
}
for my $key (qw(simplex ghc cabal-install openbsd-stable source-date-epoch)) {
    die "Missing $key in sources/versions.tsv\n" unless defined $versions{$key};
}
my $simplex_version = $versions{simplex};
my $expected_ghc    = $versions{ghc};
my $expected_cabal  = $versions{'cabal-install'};
my $stable_release  = $versions{'openbsd-stable'};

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
    my ( $path, $expected, $mode, $capture ) = @_;
    my ( %contents, %seen, %file_seen, %dirs );
    $capture->{files} = {} if $capture;
    $capture->{hackage_digests} = {} if $capture;
    $capture->{download_digests} = {} if $capture;
    $capture->{loaded_bytes} = 0 if $capture;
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
      qw(chat mq plans hackage downloads sources patches scripts tests man rc.d docs build-info README.md AGENTS.md LICENSE);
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
            if ( $mode eq 'source' && $capture ) {
                $capture->{files}{$name} = 1;
            }
            if ( defined $kind ) {
                die "Empty member in $path: $name\n" unless $member->size;
                die "Invalid executable mode in $path: $name\n"
                  if ( $kind eq 'exe' || $kind eq 'exe-read' )
                  && !( $bits & oct('0111') );
                $file_seen{$name} = 1;
            }
            my $load_content = defined $kind
              && ( $kind eq 'read' || $kind eq 'exe-read' );
            if ( $mode eq 'source' ) {
                $load_content = 1
                  if $name =~ m{\A(?:sources|patches|scripts|tests|man|rc\.d|docs)/}
                  || $name eq 'README.md'
                  || $name eq 'AGENTS.md'
              || $name eq 'LICENSE'
                  || $name =~ m{(?:\A|/)(?:LICENSE|COPYING|NOTICE)(?:\z|[._-])}i;
            }
            if ($load_content) {
                my $content = $member->get_content;
                die "Artifact member is too large to inspect: $name\n"
                  if length($content) > 16 * 1024 * 1024;
                if ($capture) {
                    $capture->{loaded_bytes} += length $content;
                    die "Source artifact contains too much static content\n"
                      if $capture->{loaded_bytes} > 64 * 1024 * 1024;
                }
                $contents{$name} = $content;
            }
            if ( $mode eq 'source' && $capture
                && $name =~ m{\Ahackage/(?:chat|mq)/[^/]+\.tar\.gz\z} )
            {
                die "Hackage archive is too large in $path: $name\n"
                  if $member->size > 256 * 1024 * 1024;
                my $content = $member->get_content;
                $capture->{hackage_digests}{$name} =
                  Digest::SHA->new(256)->add($content)->hexdigest;
            }
            if ( $mode eq 'source' && $capture
                && $name =~ m{\Adownloads/([0-9a-f]{64})\z} )
            {
                die "Downloaded archive is too large in $path: $name\n"
                  if $member->size > 512 * 1024 * 1024;
                my $content = $member->get_content;
                $capture->{download_digests}{$name} =
                  Digest::SHA->new(256)->add($content)->hexdigest;
            }
        }
        elsif ( $member->is_symlink && $mode eq 'source' ) {
            die "Unexpected symlink in $path: $name\n"
              if exists $expected->{$name};
            $capture->{files}{$name} = 'symlink' if $capture;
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

# Keep the bundled documentation list in one place so runtime and source
# archive allowlists stay synchronized with scripts/build.pl.
my @documentation = qw(
    architecture.md audit.md bootstrap.md native-validation.md
    openbsd-patches.md packaging.md privilege-separation.md release.md
    reproducibility.md security.md services.md toolchain.md
);

# Exact runtime and source archive member contracts; keep these lists in sync
# with scripts/build.pl whenever artifact layout changes.
my %runtime = (
    'share/simplex/build-info.txt'            => 'read',
    'share/simplex/licenses.txt'              => 'read',
    'share/simplex/README.md'                 => 'read',
    'share/simplex/LICENSE.simplex-chat-openbsd' => 'read',
    'share/simplex/postgresql.tsv'            => 'read',
    'share/simplex/sbom.cdx.json'             => 'read',
);
$runtime{"share/simplex/docs/$_"} = 'read' for @documentation;
my %source = (
    'README.md'                        => 'read',
    'AGENTS.md'                        => 'file',
    'LICENSE'                          => 'read',
    'build-info/build-info.txt'        => 'read',
    'build-info/licenses.txt'          => 'read',
    'build-info/sbom.cdx.json'         => 'read',
    'sources/bootstrap.tsv'            => 'read',
    'sources/cabal-install.openbsd.json' => 'read',
    'sources/cabal-install.tsv'        => 'read',
    'sources/ghc.tsv'                  => 'read',
    'sources/toolchain.tsv'            => 'read',
    'sources/versions.tsv'             => 'read',
    'tests/run-tests.pl'                => 'read',
    'sources/common.project'           => 'file',
    'sources/postgresql.tsv'           => 'read',
    'sources/chat.postgresql.packages' => 'file',
    'sources/chat.postgresql.project'  => 'file',
    'sources/mq.postgresql.packages'   => 'file',
    'sources/mq.postgresql.project'    => 'file',
);
for my $program (qw(simplex-chat smp-server xftp-server)) {
    $runtime{"bin/$program"}                   = 'exe';
    $runtime{"man/man1/$program.1"}            = 'read';
    $runtime{"share/simplex/$program.ldd"}     = 'read';
    $runtime{"share/simplex/$program.version"} = 'read';
    $source{"man/$program.1"}                  = 'read';
}
$runtime{"rc.d/$_"}                  = 'exe-read' for qw(smp_server xftp_server);
$source{"rc.d/$_"}                   = 'read'     for qw(smp_server xftp_server);
$runtime{"share/simplex/LICENSE.$_"} = 'read'
  for qw(simplex-chat simplexmq simplexmq-chat haskell-openbsd);
$source{"scripts/$_"} = 'file'
  for qw(build.pl prepare-sources.pl prepare-toolchain.pl PatchResult.pm publish.pl
       run-in-guest.pl build-vm.ksh check-vm.ksh upgrade-vm.ksh
       toolchain-vm.ksh toolchain-common.sh bootstrap-toolchain.sh
       build-ghc.sh build-cabal.sh build-toolchain.sh validate-toolchain.sh
       package-toolchain.sh restore-toolchain.sh check-static.sh
       check-manifests.pl run-native-tests.sh build-sbom.pl
       package-openbsd.sh);
$source{"docs/$_"} = 'read' for @documentation;
for my $profile (qw(chat mq)) {
    $source{"sources/$profile.tsv"}               = 'read';
    $source{"hackage/$profile/SHA256SUMS"}        = 'read';
    $source{"sources/$profile.packages"}          = 'file';
    $source{"sources/$profile.project"}           = 'file';
    $source{"plans/$profile.json"}                = 'read';
    $source{"$profile/main/LICENSE"}              = 'file';
    $runtime{"share/simplex/$profile.tsv"}        = 'read';
    $runtime{"share/simplex/plans/$profile.json"} = 'read';
}

# Enumerate regular files from the trusted repository checkout for the static
# source-bundle folders and files. Symlinks and unexpected entries are rejected
# so the published source bundle matches the dispatched commit.
sub repo_static_files {
    my ($root) = @_;
    my %files;
    my $walk;
    $walk = sub {
        my ( $full, $relative ) = @_;
        my @stat = lstat $full;
        die "Missing static repository input: $full\n" unless @stat;
        if ( -l _ ) {
            die "Symbolic link in static repository input: $full\n";
        }
        elsif ( -d _ ) {
            opendir my $dir, $full or die "opendir $full: $!\n";
            my @entries = sort grep { $_ ne '.' && $_ ne '..' } readdir $dir;
            closedir $dir or die "closedir $full: $!\n";
            for my $entry (@entries) {
                $walk->( "$full/$entry", "$relative/$entry" );
            }
        }
        elsif ( -f _ ) {
            $files{$relative} = $full;
        }
        else {
            die "Unsupported static repository entry: $full\n";
        }
    };
    for my $path (qw(sources patches scripts tests man rc.d docs README.md AGENTS.md LICENSE)) {
        my @stat = lstat "$root/$path";
        die "Missing static repository input: $root/$path\n" unless @stat;
        if ( -d _ ) {
            $walk->( "$root/$path", $path );
        }
        else {
            warn "Unexpected non-directory static root in repository: $path\n"
              unless $path eq 'README.md' || $path eq 'AGENTS.md' || $path eq 'LICENSE';
            $walk->( "$root/$path", $path );
        }
    }
    return %files;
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
        my $manifest_pattern = qr{\Asimplex-\Q$simplex_version\E-openbsd-([0-9]+\.[0-9]+)-\Q$channel\E-amd64-\Q$backend\E\.sha256\z};
        my @sums = grep { $_ =~ $manifest_pattern } @files;
        die "Expected one SHA-256 manifest for $label\n" unless @sums == 1;
        my ($sums)    = @sums;
        my ($release) = $sums =~ /-openbsd-([0-9]+\.[0-9]+)-/;
        die "Unexpected release for stable: $release\n"
          if $channel eq 'stable' && $release ne $stable_release;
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
        my %source_capture;
        my $runtime =
          inspect_archive( "$dir/$archives[0]", \%runtime, 'runtime' );
        my $source = inspect_archive( "$dir/$archives[1]", \%source, 'source',
            \%source_capture );
        my $build_info = $runtime->{'share/simplex/build-info.txt'};

        # The source bundle's static repository inputs must equal the trusted
        # checkout at the dispatched commit, with no extra or missing files.
        my %repo_files = repo_static_files($project);
        for my $file ( sort keys %repo_files ) {
            die "Missing static file in source archive for $label: $file\n"
              unless exists $source->{$file};
            open my $repo_in, '<:raw', $repo_files{$file}
              or die "open $repo_files{$file}: $!\n";
            my $repo_content = read_all($repo_in);
            close $repo_in or die "close $repo_files{$file}: $!\n";
            die "Static file differs from repository for $label: $file\n"
              unless $source->{$file} eq $repo_content;
        }
        for my $file ( sort keys %{ $source_capture{files} } ) {
            next
              unless $file =~ m{\A(?:sources|patches|scripts|tests|man|rc\.d|docs)/}
              || $file eq 'README.md'
              || $file eq 'AGENTS.md'
              || $file eq 'LICENSE';
            die "Unexpected static file in source archive for $label: $file\n"
              unless exists $repo_files{$file};
        }
        for my $file (
            'man/simplex-chat.1', 'man/smp-server.1', 'man/xftp-server.1',
            'rc.d/smp_server',    'rc.d/xftp_server'
          )
        {
            my $runtime_name =
              $file =~ m{\Aman/([^/]+)\z}
              ? "man/man1/$1"
              : $file;
            die "Runtime/source content mismatch for $label: $file\n"
              unless defined $runtime->{$runtime_name}
              && $runtime->{$runtime_name} eq $source->{$file};
        }

        # Metadata, docs, licenses, manifests, and plans appear in both bundles;
        # require identical copies before trusting either one.
        die "Build metadata copy mismatch for $label\n"
          unless $source->{'build-info/build-info.txt'} eq $build_info;
        my ($storage) = $build_info =~ /^Storage backend: (\S+)$/mg;
        die "Missing or invalid storage backend metadata for $label\n"
          unless defined $storage && $storage eq $backend;

        # All builds require curl for Cabal's HTTPS transport; PostgreSQL
        # artifacts also record the official client package that supplies
        # libpq on OpenBSD.
        die "Missing curl package in build metadata for $label\n"
          unless $build_info =~ /^curl-[0-9]\S*$/m;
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
        my @expected_licenses;
        for my $file ( sort keys %$source ) {
            next
              unless $file =~ m{\A(?:chat|mq)/}
              && $file =~ m{(?:\A|/)(?:LICENSE|COPYING|NOTICE)(?:\z|[._-])}i;
            my $digest = Digest::SHA->new(256)->add( $source->{$file} )
              ->hexdigest;
            push @expected_licenses, "$digest  $file";
        }
        die "License inventory disagrees with source files for $label\n"
          unless join( "\n", @expected_licenses ) . "\n" eq $licenses;
        die "README mismatch for $label\n"
          unless $source->{'README.md'} eq
          $runtime->{'share/simplex/README.md'};
        die "Repository license copy mismatch for $label\n"
          unless $source->{'LICENSE'} eq
          $runtime->{'share/simplex/LICENSE.simplex-chat-openbsd'};
        my %license_copies = (
            'share/simplex/LICENSE.simplex-chat'        => 'chat/main/LICENSE',
            'share/simplex/LICENSE.simplexmq-chat'      => 'chat/simplexmq/LICENSE',
            'share/simplex/LICENSE.simplexmq'           => 'mq/main/LICENSE',
            'share/simplex/LICENSE.haskell-openbsd'     => 'mq/haskell-openbsd/LICENSE',
        );
        for my $runtime_license ( sort keys %license_copies ) {
            my $source_license = $license_copies{$runtime_license};
            die "Runtime license copy mismatch for $label: $runtime_license\n"
              unless defined $runtime->{$runtime_license}
              && defined $source->{$source_license}
              && $runtime->{$runtime_license} eq $source->{$source_license};
        }
        for my $doc (@documentation) {
            die "$doc mismatch for $label\n"
              unless $source->{"docs/$doc"} eq
              $runtime->{"share/simplex/docs/$doc"};
        }

        # Validate the Hackage tarball checksum manifest against the actual
        # package tarballs included in the source bundle and build metadata.
        for my $profile (qw(chat mq)) {
            my $manifest = $source->{"hackage/$profile/SHA256SUMS"};
            die "Missing Hackage checksum manifest for $label/$profile\n"
              unless defined $manifest;
            my ($recorded_digest) = $build_info =~
              /^Hackage \Q$profile\E package manifest SHA256: ([0-9a-f]{64})$/m;
            my $actual_manifest_digest =
              Digest::SHA->new(256)->add($manifest)->hexdigest;
            die "Hackage checksum manifest digest mismatch for $label/$profile\n"
              unless defined $recorded_digest
              && $recorded_digest eq $actual_manifest_digest;
            my %listed;
            for my $line ( split /\n/, $manifest ) {
                next unless length $line;
                die "Invalid Hackage checksum line for $label/$profile: $line\n"
                  unless $line =~ m{\A([0-9a-f]{64})  ([^/]+\.tar\.gz)\z};
                my ( $digest, $file ) = ( $1, $2 );
                die "Duplicate Hackage tarball for $label/$profile: $file\n"
                  if exists $listed{$file};
                $listed{$file} = $digest;
                my $actual_digest =
                     $source_capture{hackage_digests}
                     {"hackage/$profile/$file"} // '';
                die "Hackage archive digest mismatch for $label/$profile/$file\n"
                  unless $actual_digest eq $digest;
            }
            my @actual =
              grep { m{\Ahackage/\Q$profile\E/[^/]+\.tar\.gz\z} }
              keys %{ $source_capture{files} };
            for my $file (@actual) {
                my $base = $file;
                $base =~ s{\Ahackage/\Q$profile\E/}{};
                die "Unlisted Hackage archive for $label/$profile: $base\n"
                  unless exists $listed{$base};
            }
            for my $file ( keys %listed ) {
                die "Missing Hackage archive for $label/$profile: $file\n"
                  unless exists $source_capture{files}
                  {"hackage/$profile/$file"};
            }
        }
        # The digest-addressed download cache retained in the source bundle
        # must equal the union of archives pinned by the base manifests and,
        # for PostgreSQL variants, the PostgreSQL overlay.
        my %expected_downloads;
        for my $manifest_name ( 'chat', 'mq', $backend eq 'postgresql' ? 'postgresql' : () ) {
            for my $line ( split /\n/, $source->{"sources/$manifest_name.tsv"} ) {
                next unless length $line;
                my ( $target, $digest ) = split /\t/, $line;
                $expected_downloads{$digest} = 1
                  if defined $digest && $digest =~ /\A[0-9a-f]{64}\z/;
            }
        }
        my %actual_downloads = map {
            my ($name) = $_ =~ m{\Adownloads/([0-9a-f]{64})\z};
            defined $name ? ( $name => 1 ) : ()
        } keys %{ $source_capture{files} };
        for my $digest ( sort keys %expected_downloads ) {
            die "Missing downloaded archive $digest in source bundle for $label\n"
              unless $actual_downloads{$digest};
            die "Downloaded archive digest mismatch for $label/$digest\n"
              unless ( $source_capture{download_digests}{"downloads/$digest"} // '' ) eq $digest;
        }
        for my $digest ( sort keys %actual_downloads ) {
            die "Unexpected downloaded archive $digest in source bundle for $label\n"
              unless $expected_downloads{$digest};
        }
        for my $file ( sort keys %{ $source_capture{files} } ) {
            die "Unexpected plan member in source bundle for $label: $file\n"
              if $file =~ m{\Aplans/}
              && $file ne 'plans/chat.json'
              && $file ne 'plans/mq.json';
            die "Unexpected top-level hackage member in source bundle for $label: $file\n"
              if $file =~ m{\Ahackage/[^/]+\z};
        }
        my ($recorded_epoch) = $build_info =~ /^Source date epoch: ([0-9]+)$/m;
        die "Missing Source date epoch metadata for $label\n"
          unless defined $recorded_epoch;
        die "Invalid Source date epoch metadata for $label\n"
          unless $recorded_epoch <= 2147483647;
        die "Missing SBOM metadata for $label\n"
          unless $build_info =~ /^SBOM: share\/simplex\/sbom\.cdx\.json$/m;
        die "SBOM copy mismatch for $label\n"
          unless $source->{'build-info/sbom.cdx.json'} eq
          $runtime->{'share/simplex/sbom.cdx.json'};
        my $sbom = eval { $json->decode( $source->{'build-info/sbom.cdx.json'} ) };
        die "Invalid SBOM JSON for $label\n" unless ref $sbom eq 'HASH';
        die "Invalid SBOM format for $label\n"
          unless ( $sbom->{bomFormat} // '' ) eq 'CycloneDX'
          && ( $sbom->{specVersion} // '' ) eq '1.4'
          && ref $sbom->{components} eq 'ARRAY'
          && @{ $sbom->{components} } > 0;
        my $sbom_component = $sbom->{metadata}{component} // {};
        die "SBOM component metadata mismatch for $label\n"
          unless ( $sbom_component->{version} // '' ) eq $simplex_version
          && ( $sbom_component->{'bom-ref'} // '' ) eq "variant:$name";
        my %sbom_props = map { ( $_->{name} // '' ) => ( $_->{value} // '' ) }
          @{ $sbom_component->{properties} // [] };
        die "SBOM backend mismatch for $label\n"
          unless ( $sbom_props{'simplex:storage-backend'} // '' ) eq $backend
          && ( $sbom_props{'simplex:artifact'} // '' ) eq $name;
        die "Temporary build path leaked into SBOM for $label\n"
          if $source->{'build-info/sbom.cdx.json'} =~ m{(?:/var/tmp|/tmp)/simplex-build-};

        # Validate dynamic linkage reports and backend-specific invariants for
        # every executable, including version reports.
        for my $program (qw(simplex-chat smp-server xftp-server)) {
            my $ldd = $runtime->{"share/simplex/$program.ldd"};
            die "Temporary build path leaked into $program.ldd for $label\n"
              if $ldd =~ m{(?:/var/tmp|/tmp)/simplex-build-};
            die "Unresolved or malformed ldd report for $program in $label\n"
              unless $ldd =~ m{^\Qbin/$program\E:\nType Open Ref GrpRef Name\n}m
              && $ldd !~ /not found|cannot load/i;
            my $has_libpq     = $ldd =~ /\blibpq\b/i;
            my $has_sqlcipher = $ldd =~ /\blibsqlcipher\b/i;
            if ( $program eq 'simplex-chat' ) {
                if ( $backend eq 'sqlite' ) {
                    die "SQLite Chat does not link SQLCipher in $label\n"
                      unless $has_sqlcipher;
                    die "SQLite Chat unexpectedly links libpq in $label\n"
                      if $has_libpq;
                }
                else {
                    die "PostgreSQL Chat does not link libpq in $label\n"
                      unless $has_libpq;
                    die "PostgreSQL Chat unexpectedly links SQLCipher in $label\n"
                      if $has_sqlcipher;
                }
            }
            else {
                die "$program does not link SQLCipher in $label\n"
                  unless $has_sqlcipher;
                if ( $backend eq 'sqlite' ) {
                    die "SQLite $program unexpectedly links libpq in $label\n"
                      if $has_libpq;
                }
                else {
                    die "PostgreSQL $program does not link libpq in $label\n"
                      unless $has_libpq;
                }
            }
            my $version_text = $runtime->{"share/simplex/$program.version"};
            die "Missing or wrong version report for $program in $label\n"
              unless defined $version_text
              && $version_text =~ /(?<![0-9.])\Q$simplex_version\E(?![0-9.])/;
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
          && $metadata{"SimpleX: $simplex_version"};
        die "Unexpected OpenBSD GHC or cabal-install package in build metadata for $label\n"
          if $build_info =~ /^(?:ghc-9\.(?:10|14)|cabal-install)-/m;
        die "Unexpected toolchain version metadata for $label\n"
          unless $build_info =~ /^GHC: \Q$expected_ghc\E$/m
          && $build_info =~ /^Cabal: \Q$expected_cabal\E$/m;
        my %commit_checks = (
            'Chat commit'           => [ chat => 'main' ],
            'Chat SimpleXMQ commit' => [ chat => 'simplexmq' ],
            'MQ commit'             => [ mq   => 'main' ],
            'Haskell OpenBSD commit' => [ mq  => 'haskell-openbsd' ],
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
