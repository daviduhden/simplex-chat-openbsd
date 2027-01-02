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
use POSIX      ();
use Time::Piece;
use File::Temp qw(tempdir);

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
          && $key   =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/
          && $value =~ /\A[0-9][A-Za-z0-9._-]*\z/;
        die "Duplicate version key: $key\n" if exists $versions{$key};
        $versions{$key} = $value;
    }
    close $versions_file or die "close sources/versions.tsv: $!\n";
}
for my $key (
    qw(chat mq package ghc cabal-install openbsd-stable source-date-epoch haskell-openbsd))
{
    die "Missing $key in sources/versions.tsv\n" unless defined $versions{$key};
}
die "Invalid haskell-openbsd version in sources/versions.tsv\n"
  unless $versions{'haskell-openbsd'} =~ /\A[0-9]+\.[0-9]+\.[0-9]+\z/;
my $package_version = $versions{package};
my $expected_ghc    = $versions{ghc};
my $expected_cabal  = $versions{'cabal-install'};
my $stable_release  = $versions{'openbsd-stable'};

# Only an explicitly dispatched main build can become a release.
die "Dispatch from main\n"
  unless ( $ENV{GITHUB_REF_TYPE} // '' ) eq 'branch'
  && ( $ENV{GITHUB_REF_NAME} // '' ) eq 'main';
my ( $year, $month, $day, $revision ) =
  $package_version =~ /\A(\d{4})(\d{2})(\d{2})(?:p([1-9]\d*))?\z/
  or die "Invalid package revision\n";
my $date = "$year-$month-$day";
my $tag  = defined $revision ? "$date.$revision" : $date;
my $parsed = eval { Time::Piece->strptime( "$year$month$day", '%Y%m%d' ) };
die "Invalid calendar date in package version\n"
  unless $parsed && $parsed->strftime('%Y%m%d') eq "$year$month$day";

sub check_date {
    die "UTC publication day changed. Refresh versions.tsv and rebuild.\n"
      unless POSIX::strftime( '%Y-%m-%d', gmtime ) eq $date;
}
if ( @ARGV == 1 && $ARGV[0] eq '--check-tag' ) {
    check_date() if $ENV{GITHUB_ACTIONS};
    exit;
}
my $candidate   = @ARGV == 1               && $ARGV[0] eq '--check-candidate';
my $verify_only = $candidate || @ARGV == 1 && $ARGV[0] eq '--verify-only';
die "Usage: $0 [--check-tag|--check-candidate|--verify-only]\n"
  if @ARGV && !$verify_only;
check_date() unless $verify_only;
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

# Resolve a relative symlink from its archive member directory, following any
# symlink in the same archive. Return true for absolute/empty targets, loops,
# or targets that escape above the archive root.
sub symlink_escapes {
    my ( $name, $target, $symlinks ) = @_;
    return 1
      if !defined $target
      || $target eq ''
      || $target =~ m{\A/}
      || $target =~ /[\0\r]/;
    my @parts;
    my $expansions = 0;
    my $resolve = sub {
        my (@queue) = @_;
        while (@queue) {
            my $part = shift @queue;
            next if $part eq '' || $part eq '.';
            return 1 if $part eq '..' && !@parts;
            if ( $part eq '..' ) {
                pop @parts;
                next;
            }
            my $candidate = join '/', @parts, $part;
            if ( $symlinks && exists $symlinks->{$candidate} ) {
                return 1 if ++$expansions > 40;
                unshift @queue,
                  grep { length } split m{/}, $symlinks->{$candidate};
            }
            else {
                push @parts, $part;
            }
        }
        return 0;
    };
    my @parent = split m{/}, $name;
    pop @parent;
    return 1 if $resolve->(@parent);
    return $resolve->( split m{/}, $target );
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
    my ( %contents, %seen, %file_seen, %dirs, %symlink_target );
    $capture->{files}            = {} if $capture;
    $capture->{hackage_digests}  = {} if $capture;
    $capture->{download_digests} = {} if $capture;
    $capture->{loaded_bytes}     = 0  if $capture;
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
      qw(chat mq plans hackage downloads sources patches scripts tests man rc.d docs agents build-info README.md AGENTS.md SKILLS.md LICENSE);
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
            if ( $name =~ m{\Adownloads(?:/|\z)} ) {
                die "Invalid downloaded archive name in $path: $name\n"
                  if $member->is_dir
                  ? $name ne 'downloads'
                  : !$member->is_file
                  || $name !~ m{\Adownloads/[0-9a-f]{64}\z};
            }
            if ( $name =~ m{\Ahackage(?:/|\z)} ) {
                die "Unexpected Hackage member in $path: $name\n"
                  if $member->is_dir
                  ? $name !~ m{\Ahackage(?:/(?:chat|mq))?\z}
                  : !$member->is_file
                  || $name !~
                  m{\Ahackage/(?:chat|mq)/(?:SHA256SUMS|[^/]+\.tar\.gz)\z};
            }
        }
        my $bits = $member->mode;
        die "Unsafe member mode in $path: $key\n"
          unless $member->is_symlink || !( $bits & oct('07022') );
        if ( $member->is_dir ) {
            next if $name eq '';
            if ( $mode eq 'runtime' ) {
                die "Unexpected directory in $path: $name\n"
                  unless $dirs{$name};
            }
        }
        elsif ( $member->is_file ) {
            $capture->{runtime_hashes}{$name} =
              Digest::SHA::sha256_hex( $member->get_content )
              if $mode eq 'runtime';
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
                  if $name =~
                  m{\A(?:sources|patches|scripts|tests|man|rc\.d|docs|agents)/}
                  || $name eq 'README.md'
                  || $name eq 'AGENTS.md'
                  || $name eq 'SKILLS.md'
                  || $name eq 'LICENSE'
                  || $name =~
                  m{(?:\A|/)(?:LICENSE|COPYING|NOTICE)(?:\z|[._-])}i;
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
            if (   $mode eq 'source'
                && $capture
                && $name =~ m{\Ahackage/(?:chat|mq)/[^/]+\.tar\.gz\z} )
            {
                die "Hackage archive is too large in $path: $name\n"
                  if $member->size > 256 * 1024 * 1024;
                my $content = $member->get_content;
                $capture->{hackage_digests}{$name} =
                  Digest::SHA->new(256)->add($content)->hexdigest;
            }
            if (   $mode eq 'source'
                && $capture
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
            $symlink_target{$name} = $target;
        }
        else {
            die "Unsupported member type in $path: $name\n";
        }
    }
    for my $name ( sort keys %symlink_target ) {
        die "Unsafe symlink in $path: $name -> $symlink_target{$name}\n"
          if symlink_escapes( $name, $symlink_target{$name}, \%symlink_target );
    }
    die "Cannot read archive $path: " . Archive::Tar->error . "\n"
      if Archive::Tar->error;
    for my $member ( sort keys %$expected ) {
        die "Missing member in $path: $member\n" unless $file_seen{$member};
    }
    return \%contents;
}

# Match every native payload file to the already verified runtime tree.
# The two rc scripts alone are installed outside the local prefix.
sub verify_package {
    my ( $path, $expected, $arch ) = @_;
    my $pkg_arch  = $arch eq 'arm64' ? 'aarch64' : 'amd64';
    my %remaining = %$expected;
    my ( $plist, $desc );
    my $next = Archive::Tar->iter( $path, 1 ) or die "Cannot open $path\n";
    while ( my $member = $next->() ) {
        my $file = $member->full_path;
        die "Unsafe package member $file\n"
          unless $member->is_file && !( $member->mode & oct('07022') );
        if ( $file eq '+CONTENTS' && !defined $plist ) {
            $plist = $member->get_content;
            next;
        }
        next if $file eq '+DESC' && !$desc++;
        $file =~ s{^/etc/(rc\.d/(?:smp|xftp)_server)$}{$1};
        my $hash = delete $remaining{$file};
        die "Unexpected or modified payload $file in $path\n"
          unless defined $hash
          && $hash eq Digest::SHA::sha256_hex( $member->get_content );
    }
    ( my $name = basename($path) ) =~ s/\.tgz$//;
    die "Invalid package metadata for $path\n"
      unless defined $plist
      && $desc
      && !keys %remaining
      && $plist =~ /^\@name \Q$name\E$/m
      && $plist =~ /^\@arch $pkg_arch$/m
      && $plist =~ /^\@conflict simplex-openbsd-\*$/m
      && $plist !~ /^\@(?:exec|unexec|newuser|newgroup)\b/m;
}

# Keep the bundled documentation list in one place so runtime and source
# archive allowlists stay synchronized with scripts/build.pl.
my @documentation = qw(
  README.md simplex-openbsd-pkg.pub
  getting-started/installation.md getting-started/quick-start.md
  getting-started/requirements.md getting-started/upgrading.md
  administration/simplex-chat.md administration/smp-server.md
  administration/xftp-server.md administration/services.md
  administration/configuration.md administration/storage.md
  administration/backup-and-restore.md administration/troubleshooting.md
  building/overview.md building/bootstrap.md building/toolchain.md
  building/dependencies.md building/source-manifests.md building/patches.md
  building/offline-builds.md building/reproducibility.md building/packaging.md
  architecture/overview.md architecture/components.md
  architecture/openbsd-integration.md architecture/ghc-runtime.md
  architecture/privilege-separation.md architecture/ipc.md
  security/overview.md security/sandboxing.md security/pledge.md
  security/unveil.md security/privilege-matrix.md security/supply-chain.md
  security/threat-model.md
  development/contributing.md development/testing.md
  development/continuous-integration.md development/upstream-updates.md
  development/release-process.md development/release-evidence.md
  development/compatibility.md
  reference/commands.md reference/environment-variables.md
  reference/configuration-files.md reference/filesystem-layout.md
  reference/supported-platforms.md reference/smp-server.ini.example
  reference/file-server.ini.example reference/login.conf.example
);

# Exact runtime and source archive member contracts; keep these lists in sync
# with scripts/build.pl whenever artifact layout changes.
my %runtime = (
    'share/simplex/build-info.txt'               => 'read',
    'share/simplex/licenses.txt'                 => 'read',
    'share/simplex/README.md'                    => 'read',
    'share/simplex/LICENSE.simplex-chat-openbsd' => 'read',
    'share/simplex/postgresql.tsv'               => 'read',
    'share/simplex/sbom.cdx.json'                => 'read',
);
$runtime{"share/simplex/docs/$_"} = 'read' for @documentation;
my %source = (
    'README.md'                          => 'read',
    'AGENTS.md'                          => 'file',
    'SKILLS.md'                          => 'file',
    'LICENSE'                            => 'read',
    'build-info/build-info.txt'          => 'read',
    'build-info/licenses.txt'            => 'read',
    'build-info/sbom.cdx.json'           => 'read',
    'sources/bootstrap.tsv'              => 'read',
    'sources/cabal-install.openbsd.json' => 'read',
    'sources/cabal-install.tsv'          => 'read',
    'sources/ghc.tsv'                    => 'read',
    'sources/toolchain.tsv'              => 'read',
    'sources/versions.tsv'               => 'read',
    'tests/run-tests.pl'                 => 'read',
    'sources/xftp-web.lock.json'         => 'read',
    'sources/common.project'             => 'file',
    'sources/postgresql.tsv'             => 'read',
    'sources/chat.postgresql.packages'   => 'file',
    'sources/chat.postgresql.project'    => 'file',
    'sources/mq.postgresql.packages'     => 'file',
    'sources/mq.postgresql.project'      => 'file',
);
for my $program (qw(simplex-chat smp-server xftp-server)) {
    $runtime{"bin/$program"}                   = 'exe';
    $runtime{"man/man1/$program.1"}            = 'read';
    $runtime{"share/simplex/$program.ldd"}     = 'read';
    $runtime{"share/simplex/$program.version"} = 'read';
    $source{"man/$program.1"}                  = 'read';
}
$runtime{"rc.d/$_"} = 'exe-read' for qw(smp_server xftp_server);
$source{"rc.d/$_"}  = 'read'     for qw(smp_server xftp_server);
$runtime{"share/simplex/LICENSE.$_"} = 'read'
  for qw(simplex-chat simplexmq simplexmq-chat haskell-openbsd);
$source{"scripts/$_"} = 'file'
  for
  qw(build.pl prepare-sources.pl prepare-toolchain.pl PatchResult.pm GuestExport.pm publish.pl
  run-in-guest.pl build-vm.ksh package-vm.ksh check-vm.ksh upgrade-vm.ksh
  toolchain-vm.ksh toolchain-common.sh bootstrap-toolchain.sh
  build-ghc.sh build-cabal.sh build-toolchain.sh validate-toolchain.sh
  package-toolchain.sh restore-toolchain.sh check-static.sh
  check-docs.pl check-manifests.pl run-native-tests.sh build-sbom.pl
  preflight.sh build-tests.sh test-upstream.ksh test-chat-web.sh
  package-openbsd.sh sign-package.sh test-packages.sh test-chat.pl snapshot.pl);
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
    for my $path (
        qw(sources patches scripts tests man rc.d docs agents README.md AGENTS.md SKILLS.md LICENSE)
      )
    {
        my @stat = lstat "$root/$path";
        die "Missing static repository input: $root/$path\n" unless @stat;
        if ( -d _ ) {
            $walk->( "$root/$path", $path );
        }
        else {
            warn "Unexpected non-directory static root in repository: $path\n"
              unless $path eq 'README.md'
              || $path eq 'AGENTS.md'
              || $path eq 'SKILLS.md'
              || $path eq 'LICENSE';
            $walk->( "$root/$path", $path );
        }
    }
    return %files;
}

# Validate the selected artifact directories produced by the build matrix:
# one per channel and backend. Any missing or unrelated entry (including
# symlinks) fails before per-variant checks.
my $key    = 'simplex-openbsd-pkg.pub';
my $public = read_all( open_file("$project/docs/$key") );
my $fingerprint =
  'a1d13b203c61bbbaefcd1d3831a10c93a4f72b5cc9b80183807aa982e0355a37';
die "Unexpected package key\n"
  unless Digest::SHA::sha256_hex($public) eq $fingerprint;
my ( @assets, %manifests, %inventories, %packages );
my $json = JSON::PP->new->canonical;

sub select_targets {
    my ( $key, @targets ) = @_;
    my $value = $ENV{$key} // 'both';
    return @targets if $value eq 'both';
    die "Invalid $key\n" unless grep { $_ eq $value } @targets;
    return ($value);
}
my @channels = select_targets( 'DIST_CHANNEL', qw(stable current) );
my @backends = select_targets( 'DIST_BACKEND', qw(sqlite postgresql) );
my @arches   = select_targets( 'DIST_ARCH',    qw(amd64 arm64) );
die "Publication requires both channels and both storage backends\n"
  unless $verify_only || ( @channels == 2 && @backends == 2 );
die "Publication requires amd64 or both architectures\n"
  unless $verify_only
  || @arches == 2
  || ( @arches == 1 && $arches[0] eq 'amd64' );
my @expected_dirs;
for my $arch (@arches) {
    for my $channel (@channels) {
        push @expected_dirs,
          map { "simplex-openbsd-$arch-$channel-$_" } @backends;
    }
}
my %expected_dir = map { $_ => 1 } @expected_dirs;
opendir my $out_handle, '.' or die "opendir out: $!\n";
my @out_entries =
  sort grep { $_ ne '.' && $_ ne '..' } readdir $out_handle;
closedir $out_handle or die "closedir out: $!\n";
for my $entry (@out_entries) {
    die "Unexpected entry in out: $entry\n"
      unless $expected_dir{$entry} && -d $entry && !-l $entry;
}
for my $arch (@arches) {
    for my $channel (@channels) {
        for my $backend (@backends) {
            my $label = "$arch/$channel/$backend";
            my $dir   = "simplex-openbsd-$arch-$channel-$backend";
            opendir my $directory, $dir or die "opendir $dir: $!\n";
            my @files = grep { $_ ne '.' && $_ ne '..' } readdir $directory;
            closedir $directory or die "closedir $dir: $!\n";
            die "Expected five assets for $label\n" unless @files == 5;

            # Each directory must contain exactly one variant-named checksum
            # manifest; its name also determines the two archive names.
            my $manifest_pattern =
qr{\Asimplex-\Q$package_version\E-openbsd-([0-9]+\.[0-9]+)-\Q$channel\E-$arch-\Q$backend\E\.sha256\z};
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
            my ( %source_capture, %payload );
            my $runtime =
              inspect_archive( "$dir/$archives[0]", \%runtime, 'runtime',
                \%payload );
            my $source =
              inspect_archive( "$dir/$archives[1]", \%source, 'source',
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
                  unless $file =~
                  m{\A(?:sources|patches|scripts|tests|man|rc\.d|docs|agents)/}
                  || $file eq 'README.md'
                  || $file eq 'AGENTS.md'
                  || $file eq 'SKILLS.md'
                  || $file eq 'LICENSE';
                die
                  "Unexpected static file in source archive for $label: $file\n"
                  unless exists $repo_files{$file};
            }
            for my $file (
                'man/simplex-chat.1', 'man/smp-server.1',
                'man/xftp-server.1',  'rc.d/smp_server',
                'rc.d/xftp_server'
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
                  && $file =~
                  m{(?:\A|/)(?:LICENSE|COPYING|NOTICE)(?:\z|[._-])}i;
                my $digest =
                  Digest::SHA->new(256)->add( $source->{$file} )->hexdigest;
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
                'share/simplex/LICENSE.simplex-chat'   => 'chat/main/LICENSE',
                'share/simplex/LICENSE.simplexmq-chat' =>
                  'chat/simplexmq/LICENSE',
                'share/simplex/LICENSE.simplexmq'       => 'mq/main/LICENSE',
                'share/simplex/LICENSE.haskell-openbsd' =>
                  'mq/haskell-openbsd/LICENSE',
            );
            for my $runtime_license ( sort keys %license_copies ) {
                my $source_license = $license_copies{$runtime_license};
                die
                  "Runtime license copy mismatch for $label: $runtime_license\n"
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
                die
"Hackage checksum manifest digest mismatch for $label/$profile\n"
                  unless defined $recorded_digest
                  && $recorded_digest eq $actual_manifest_digest;
                my %listed;
                for my $line ( split /\n/, $manifest ) {
                    next unless length $line;
                    die
"Invalid Hackage checksum line for $label/$profile: $line\n"
                      unless $line =~ m{\A([0-9a-f]{64})  ([^/]+\.tar\.gz)\z};
                    my ( $digest, $file ) = ( $1, $2 );
                    die "Duplicate Hackage tarball for $label/$profile: $file\n"
                      if exists $listed{$file};
                    $listed{$file} = $digest;
                    my $actual_digest =
                      $source_capture{hackage_digests}{"hackage/$profile/$file"}
                      // '';
                    die
"Hackage archive digest mismatch for $label/$profile/$file\n"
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
                      unless
                      exists $source_capture{files}{"hackage/$profile/$file"};
                }
            }

            # The digest-addressed download cache retained in the source bundle
            # must equal the union of archives pinned by the base manifests and,
            # for PostgreSQL variants, the PostgreSQL overlay.
            my %expected_downloads;
            for my $manifest_name ( 'chat', 'mq',
                $backend eq 'postgresql' ? 'postgresql' : () )
            {
                for my $line ( split /\n/,
                    $source->{"sources/$manifest_name.tsv"} )
                {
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
                die
"Missing downloaded archive $digest in source bundle for $label\n"
                  unless $actual_downloads{$digest};
                die "Downloaded archive digest mismatch for $label/$digest\n"
                  unless (
                    $source_capture{download_digests}{"downloads/$digest"}
                    // '' ) eq $digest;
            }
            for my $digest ( sort keys %actual_downloads ) {
                die
"Unexpected downloaded archive $digest in source bundle for $label\n"
                  unless $expected_downloads{$digest};
            }
            for my $file ( sort keys %{ $source_capture{files} } ) {
                die
                  "Unexpected plan member in source bundle for $label: $file\n"
                  if $file =~ m{\Aplans/}
                  && $file ne 'plans/chat.json'
                  && $file ne 'plans/mq.json';
                die
"Unexpected top-level hackage member in source bundle for $label: $file\n"
                  if $file =~ m{\Ahackage/[^/]+\z};
            }
            my ($recorded_epoch) =
              $build_info =~ /^Source date epoch: ([0-9]+)$/m;
            die "Missing Source date epoch metadata for $label\n"
              unless defined $recorded_epoch;
            die "Invalid Source date epoch metadata for $label\n"
              unless $recorded_epoch <= 2147483647;
            die "Missing SBOM metadata for $label\n"
              unless $build_info =~ /^SBOM: share\/simplex\/sbom\.cdx\.json$/m;
            die "SBOM copy mismatch for $label\n"
              unless $source->{'build-info/sbom.cdx.json'} eq
              $runtime->{'share/simplex/sbom.cdx.json'};
            my $sbom =
              eval { $json->decode( $source->{'build-info/sbom.cdx.json'} ) };
            die "Invalid SBOM JSON for $label\n" unless ref $sbom eq 'HASH';
            die "Invalid SBOM format for $label\n"
              unless ( $sbom->{bomFormat} // '' ) eq 'CycloneDX'
              && ( $sbom->{specVersion} // '' ) eq '1.4'
              && ref $sbom->{components} eq 'ARRAY'
              && @{ $sbom->{components} } > 0;
            my $sbom_component = $sbom->{metadata}{component} // {};
            die "SBOM component metadata mismatch for $label\n"
              unless ( $sbom_component->{version} // '' ) eq $package_version
              && ( $sbom_component->{'bom-ref'} // '' ) eq "variant:$name";
            my %sbom_props =
              map { ( $_->{name} // '' ) => ( $_->{value} // '' ) }
              @{ $sbom_component->{properties} // [] };
            die "SBOM backend mismatch for $label\n"
              unless ( $sbom_props{'simplex:storage-backend'} // '' ) eq
              $backend
              && ( $sbom_props{'simplex:artifact'} // '' ) eq $name;
            die "Temporary build path leaked into SBOM for $label\n"
              if $source->{'build-info/sbom.cdx.json'} =~
              m{(?:/var/tmp|/tmp)/simplex-build-};

          # Validate dynamic linkage reports and backend-specific invariants for
          # every executable, including version reports.
            for my $program (qw(simplex-chat smp-server xftp-server)) {
                my $ldd = $runtime->{"share/simplex/$program.ldd"};
                die "Temporary build path leaked into $program.ldd for $label\n"
                  if $ldd =~ m{(?:/var/tmp|/tmp)/simplex-build-};
                die
                  "Unresolved or malformed ldd report for $program in $label\n"
                  unless $ldd =~
                  m{^\Qbin/$program\E:\nType Open Ref GrpRef Name\n}m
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
                        die
"PostgreSQL Chat unexpectedly links SQLCipher in $label\n"
                          if $has_sqlcipher;
                    }
                }
                else {
                    die "$program does not link SQLCipher in $label\n"
                      unless $has_sqlcipher;
                    if ( $backend eq 'sqlite' ) {
                        die
                          "SQLite $program unexpectedly links libpq in $label\n"
                          if $has_libpq;
                    }
                    else {
                        die
                          "PostgreSQL $program does not link libpq in $label\n"
                          unless $has_libpq;
                    }
                }
                my $upstream =
                  $versions{ $program eq 'simplex-chat' ? 'chat' : 'mq' };
                my $version_text = $runtime->{"share/simplex/$program.version"};
                die "Missing or wrong version report for $program in $label\n"
                  unless defined $version_text
                  && $version_text =~ /(?<![0-9.])\Q$upstream\E(?![0-9.])/;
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
              && $metadata{"Architecture: $arch"}
              && $metadata{"Package: $package_version"}
              && $metadata{"Chat version: $versions{chat}"}
              && $metadata{"MQ version: $versions{mq}"}
              && $metadata{"Distribution commit: $sha_at_dispatch"}
              && $metadata{
"Workflow: https://github.com/$repo/actions/runs/$ENV{GITHUB_RUN_ID}"
              };
            die
"Unexpected OpenBSD GHC or cabal-install package in build metadata for $label\n"
              if $build_info =~ /^(?:ghc-9\.(?:10|14)|cabal-install)-/m;
            die "Unexpected toolchain version metadata for $label\n"
              unless $build_info =~ /^GHC: \Q$expected_ghc\E$/m
              && $build_info =~ /^Cabal: \Q$expected_cabal\E$/m;
            my %commit_checks = (
                'Chat commit'            => [ chat => 'main' ],
                'Chat SimpleXMQ commit'  => [ chat => 'simplexmq' ],
                'MQ commit'              => [ mq   => 'main' ],
                'Haskell OpenBSD commit' => [ mq   => 'haskell-openbsd' ],
                'Toolchain cabal-install commit' =>
                  [ 'cabal-install' => 'cabal-install' ],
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
            my %ho_pins;
            for my $profile (qw(chat mq)) {
                my ($record) = grep { /^haskell-openbsd\t/ } split /\n/,
                  $source->{"sources/$profile.tsv"};
                die "Missing haskell-openbsd in $profile manifest for $label\n"
                  unless defined $record;
                my ( $dest, $digest, $url ) = split /\t/, $record;
                my ($pin) = $url =~ m{/([0-9a-f]{40})\z};
                die "Invalid haskell-openbsd pin in $profile manifest for $label\n"
                  unless defined $pin
                  && defined $digest
                  && $digest =~ /\A[0-9a-f]{64}\z/;
                $ho_pins{$profile} = [ $digest, $pin ];
            }
            die "haskell-openbsd pin differs between chat and mq for $label\n"
              unless $ho_pins{chat}[0] eq $ho_pins{mq}[0]
              && $ho_pins{chat}[1] eq $ho_pins{mq}[1];
            my ($ho_version) =
              $build_info =~ /^Haskell OpenBSD version: (\S+)$/m;
            my ($versions_text) = $source->{'sources/versions.tsv'};
            my ($manifest_ho_version) =
              $versions_text =~ /^haskell-openbsd\t(\S+)$/m;
            die "Missing or invalid haskell-openbsd version metadata for $label\n"
              unless defined $ho_version
              && defined $manifest_ho_version
              && $ho_version eq $manifest_ho_version
              && $ho_version eq $versions{'haskell-openbsd'};
            my ($ho_digest) =
              $build_info =~ /^Haskell OpenBSD source SHA256: ([0-9a-f]{64})$/m;
            die "Missing or invalid Haskell OpenBSD source digest for $label\n"
              unless defined $ho_digest && $ho_digest eq $ho_pins{mq}[0];
            my ($cabal_index_state) =
              $build_info =~ /^Cabal index state: (\S+)$/m;
            my ($source_index_state) =
              ( $source->{'sources/common.project'} // '' ) =~
              /^index-state:\s*(\S+)\s*$/m;
            die "Missing or inconsistent Cabal index state for $label\n"
              unless defined $cabal_index_state
              && defined $source_index_state
              && $cabal_index_state eq $source_index_state;
            for my $check (
                [ 'Toolchain GHC source SHA256', 'ghc', 'ghc' ],
                [
                    'Toolchain cabal-install source SHA256', 'cabal-install',
                    'cabal-install'
                ],
              )
            {
                my ( $key, $manifest_name, $target ) = @$check;
                my ($value) = $build_info =~ /^\Q$key\E: ([0-9a-f]{64})$/m;
                die "Missing or invalid $key in build metadata for $label\n"
                  unless defined $value;
                my ($record) = grep { /^\Q$target\E\t/ } split /\n/,
                  $source->{"sources/$manifest_name.tsv"};
                die
"Missing $manifest_name/$target in source manifest for $label\n"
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
                  $json->decode(
                    $runtime->{"share/simplex/plans/$profile.json"} );
                die "Cabal plan mismatch for $label/$profile\n"
                  unless ref $plan eq 'HASH'
                  && $json->encode($plan) eq $json->encode($packaged_plan);
            }
            my $pg_manifest = $source->{'sources/postgresql.tsv'};
            die "Empty PostgreSQL manifest for $label\n"
              unless length $pg_manifest;
            die "PostgreSQL manifest mismatch for $label\n"
              unless $pg_manifest eq $runtime->{'share/simplex/postgresql.tsv'};
            die "PostgreSQL manifest mismatch across variants\n"
              if exists $manifests{postgresql}
              && $pg_manifest ne $manifests{postgresql};
            $manifests{postgresql} = $pg_manifest;
            ( my $os = $release ) =~ s/\.//;
            my $pkg =
"simplex-openbsd-$package_version-obsd$os-$channel-$arch-$backend.tgz";
            my $digest =
              Digest::SHA->new(256)
              ->addfile( open_file("$dir/$pkg") )
              ->hexdigest;
            die "Bad package checksum for $label\n"
              unless read_all( open_file("$dir/$pkg.sha256") ) eq
              "SHA256 ($pkg) = $digest\n";
            die "Wrong bundled key for $label\n"
              unless $runtime->{"share/simplex/docs/$key"} eq $public;

            unless ($candidate) {
                my $tool = $^O eq 'openbsd' ? 'signify' : 'signify-openbsd';
                open my $stream, '-|', $tool, '-Vz', '-p',
                  "$project/docs/$key", '-x', "$dir/$pkg"
                  or die "Cannot start $tool: $!\n";
                while ( read( $stream, my $buffer, 65536 ) ) { }
                close $stream or die "Bad signature for $label\n";
            }
            $packages{"$arch/$channel/$backend"} = "$pkg $digest";
            verify_package( "$dir/$pkg", $payload{runtime_hashes}, $arch );
            $inventories{"$name.BUILDINFO"} = $build_info;
            $inventories{"$name.cdx.json"} =
              $runtime->{'share/simplex/sbom.cdx.json'};
            push @assets, map { "$dir/$_" } $pkg, "$pkg.sha256", $sums,
              @archives;
        }
    }

}
exit if $candidate;

# Compute aggregate manifests after every package and archive passes.
sub write_asset {
    my ( $path, $content ) = @_;
    open my $fh, '>:raw', $path or die "$path: $!\n";
    print {$fh} $content or die "$path: $!\n";
    close $fh            or die "$path: $!\n";
    push @assets, $path;
}
unless ($verify_only) {
    for my $arch (@arches) {
        my $file = "validation-$arch.json";
        my $data = read_all( open_file("$project/validation/$file") );
        my $rows = $json->decode($data);
        my %seen;
        for my $r (@$rows) {
            die "Invalid validation report for $arch\n"
              unless $r->{arch} eq $arch
              && $r->{commit} eq $sha_at_dispatch
              && $r->{run} eq $ENV{GITHUB_RUN_ID}
              && $r->{passed} > 0
              && $r->{passed} == $r->{discovered}
              && $r->{passed} == $r->{executed}
              && !( grep { !defined $r->{$_} || $r->{$_} != 0 }
                qw(missing skipped pending failed exit) )
              && $r->{channel} =~ /\A(stable|current)\z/
              && $r->{backend} =~ /\A(sqlite|postgresql)\z/
              && $r->{suite}   =~ /\A(chat|mq|openbsd|lifecycle)\z/
              && defined $r->{platform}
              && $r->{platform} ne ''
              && ( $arch ne 'arm64'
                || $r->{platform} !~ /(?:QEMU|emulat)/i )
              && ( $r->{suite} ne 'lifecycle'
                || "$r->{package} $r->{sha256}" eq
                $packages{"$arch/$r->{channel}/$r->{backend}"} )
              && !$seen{ join '/', @$r{qw(channel backend suite)} }++;
        }
        die "Incomplete report for $arch\n" unless keys(%seen) == 16;
        write_asset( $file, $data );
    }
}
write_asset( $key, $public );
write_asset( $_,   $inventories{$_} ) for sort keys %inventories;
my %pins;
my $sources = '';
for my $profile (qw(chat mq postgresql ghc cabal-install bootstrap)) {
    my $rows = read_all( open_file("$project/sources/$profile.tsv") );
    $sources .= join '', map { "$profile\t$_\n" } split /\n/, $rows;
    ( $pins{$profile} ) = $rows =~ m{^main\t\w+\t.+/([a-f0-9]{40})$}m
      if $profile eq 'chat' || $profile eq 'mq';
}
my ($ho_commit) =
  $manifests{chat} =~
  m{^haskell-openbsd\t[0-9a-f]{64}\t\S+/([0-9a-f]{40})$}m;
die "Missing haskell-openbsd pin for release notes\n" unless defined $ho_commit;
for my $name (
    qw(versions.tsv toolchain.tsv cabal-install.openbsd.json common.project
    xftp-web.lock.json)
  )
{
    my $content = read_all( open_file("$project/sources/$name") );
    my $digest = Digest::SHA::sha256_hex($content);
    $sources .= "metadata\t$name\t$digest\n";
}
write_asset( 'SOURCES.tsv', $sources );
my @packages = sort map { basename($_) } grep { /\.tgz\z/ } @assets;
write_asset( 'PACKAGES', join( '', map { "$_\n" } @packages ) );
my $table = join '', map {
    my ( $os, $ch, $cpu, $be ) =
      /-obsd(\d+)-(stable|current)-(amd64|arm64)-(\w+)\.tgz$/;
    $os =~ s/(\d)$/.$1/;
    "| $os $ch | $cpu | $be | `$_` |\n"
} @packages;
my $arch_note =
  @arches == 1
  ? "This publication includes amd64 packages only. It does not include arm64 packages, and amd64 results do not establish arm64 compatibility. Emulated arm64 output is never published."
  : "This publication includes amd64 and arm64 packages. arm64 packages are included only when non-emulated native validation reports are present; hosted QEMU emulation is not publishable.";
my $notes = <<"NOTES";
This independent project builds the SimpleX Chat terminal client, SMP and XFTP servers for OpenBSD outside the Ports tree. These packages are published by this project and are not affiliated with, sponsored by, or endorsed by the SimpleX Chat/SimpleXMQ developers or the OpenBSD project.

The date tag and package version identify this project's rolling distribution of frozen upstream `master` snapshots, not an upstream release or an OpenBSD release. Package version **$package_version** uses SimpleX Chat $versions{chat} at commit `$pins{chat}` ([source](https://github.com/simplex-chat/simplex-chat/commit/$pins{chat})), SimpleXMQ $versions{mq} at commit `$pins{mq}` ([source](https://github.com/simplex-chat/simplexmq/commit/$pins{mq})) and haskell-openbsd $versions{'haskell-openbsd'} at commit `$ho_commit` ([source](https://github.com/daviduhden/haskell-openbsd/commit/$ho_commit)), with GHC $expected_ghc and cabal-install $expected_cabal. Chat's upstream `cabal.project` still names an older SimpleXMQ tag; this distribution intentionally pairs the vendored and standalone MQ snapshots recorded above, as documented in the source manifest record. Each dated tag is an immutable snapshot of this repository; later `main` changes do not alter these artifacts.

$arch_note

| OpenBSD | CPU | Storage | Native package |
| --- | --- | --- | --- |
$table
SQLite uses SQLCipher for Chat and memory or log storage for servers.
PostgreSQL requires libpq, uses PostgreSQL for Chat and adds optional
server database storage. Install one variant at a time. Compare the kernel
and library reports before installing on current. Snapshot ABIs can change.

## Installation and verification

Download SHA256, SHA512, your **signify-signed** package and `$key`. Confirm the public key fingerprint independently. Installing the key trusts all packages it signs system-wide. The embedded signify signature covers each native package `.tgz`; the aggregate SHA256 and SHA512 manifests cover every release asset except themselves, including each native package. See [installation and key trust](https://github.com/$repo/blob/$tag/docs/getting-started/installation.md). Replace PACKAGE.tgz below and stop on any error.

```sh
set -e
sha256 -C SHA256 PACKAGE.tgz
sha512 -C SHA512 PACKAGE.tgz
test "\$(sha256 -q $key)" = $fingerprint
signify -Vz -p $key -x PACKAGE.tgz >/dev/null
if test -e /etc/signify/$key; then
    cmp $key /etc/signify/$key
else
    doas install -o root -g wheel -m 644 $key /etc/signify/
fi
doas pkg_add ./PACKAGE.tgz
pkg_info simplex-openbsd
```

## Services and configuration

Packages install `simplex-chat`, `smp-server`, `xftp-server`, their manual pages, both `rc.d` service scripts and documentation under `/usr/local/share/simplex`. Chat runs as the invoking user and has no server pledge/unveil policy. Initialize the `_simplexsmp` and `_simplexxftp` accounts, configuration under `/etc/simplex` and state under `/var/simplex` following the [services guide](https://github.com/$repo/blob/$tag/docs/administration/services.md). Back up keys, databases, logs and file stores before changes. Server startup paths apply `pledge(2)` and `unveil(2)` to exact configuration and credential files; the experimental XFTP file-store worker remains opt-in through `SIMPLEX_PRIVSEP=1` and is disabled by default.

## Upgrading and removal

Download the new package and matching checksum manifests, verify the signature as above, stop the services, back up configuration and data, then upgrade with `pkg_add -r ./PACKAGE.tgz` and restart the services. Stop services before removing the installed package with `pkg_delete simplex-openbsd`; removal preserves profiles, configuration, databases and file stores. Restore matching package, configuration, databases, store logs and file stores together when rolling back.

## Assets and validation

`PACKAGES` lists native package filenames. `SOURCES.tsv` records the frozen upstream manifests and metadata digests. Each variant has a `.BUILDINFO` file, a CycloneDX `.cdx.json` inventory, and runtime and source archives; source archives include verified downloads and build inputs. `validation-amd64.json` and, when included, `validation-arm64.json` record exact counts, kernels and package digests for the lifecycle, openbsd, Chat and MQ suites. See the [native validation run](https://github.com/$repo/actions/runs/$ENV{GITHUB_RUN_ID}) and [release evidence](https://github.com/$repo/blob/$tag/docs/development/release-evidence.md). Static analysis alone does not establish runtime, sandbox or package behavior.

## Limitations

- These packages are built from frozen master snapshots. Internal versions remain those declared by upstream and can repeat across distributions.
- Only the platforms listed in the package table are provided. arm64 packages require non-emulated native validation and are not published from hosted QEMU runs. The XFTP split file-store worker remains experimental and opt-in through `SIMPLEX_PRIVSEP=1`; the default service uses direct storage.
- OpenBSD-current packages target the snapshot recorded in `BUILDINFO`. A newer current kernel or shared-library set can change the ABI.
- SMP PostgreSQL migration `20261225_operator_reports` changes report tables; back up databases before upgrading. New report records in store logs are not readable by older binaries.
- Bit-for-bit binary reproducibility has not been established. Source bundles pin inputs and record resolved plans and linkage. The embedded signify signature covers each native package `.tgz`; aggregate checksum manifests, runtime/source archives and reports are not covered by that embedded signature.
NOTES
write_asset( 'INSTALL.md', $notes );
my %checks;
for my $bits ( 256, 512 ) {
    my $lines = '';
    for my $asset ( sort @assets ) {
        my $name = basename($asset);
        my $hash =
          Digest::SHA->new($bits)->addfile( open_file($asset) )->hexdigest;
        $lines .= "SHA$bits ($name) = $hash\n";
    }
    $checks{"SHA$bits"} = $lines;
}
write_asset( $_, $checks{$_} ) for sort keys %checks;

if ($verify_only) {
    print "Verified all selected artifacts for $sha_at_dispatch.\n";
    exit;
}

sub api {
    return $json->decode( capture( 'gh', 'api', "repos/$repo/" . shift, @_ ) );
}
my $run = api("actions/runs/$ENV{GITHUB_RUN_ID}");
die "Unexpected workflow revision\n"
  unless $run->{event} eq 'workflow_dispatch'
  && ( $run->{path} // '' ) eq '.github/workflows/native-release.yml'
  && $run->{head_branch} eq 'main'
  && $run->{head_sha} eq $sha_at_dispatch
  && capture( 'git', 'rev-parse', 'HEAD' ) eq "$sha_at_dispatch\n";
my $jobs   = api("actions/runs/$ENV{GITHUB_RUN_ID}/jobs?per_page=100");
my %passed = map { $_->{name} => $_ }
  grep {
    ( $_->{conclusion} // '' ) eq 'success'
      && $_->{head_sha} eq $sha_at_dispatch
  } @{ $jobs->{jobs} };
for my $arch (@arches) {
    die "Missing architecture validation for $arch\n"
      unless $passed{"Validate $arch reports"};
    for my $channel (@channels) {
        die "Missing compiler validation for $channel\n"
          unless grep {
                 $_->{name} eq 'Build and package private toolchain in OpenBSD'
              && $_->{conclusion} eq 'success'
          } @{ $passed{"$arch Build private toolchain on OpenBSD $channel"}
              {steps} // [] };
        for my $backend (@backends) {
            die "Missing package signing for $channel/$backend\n"
              unless $passed{"$arch Sign on $channel ($backend)"};
            die "Missing native validation for $channel/$backend\n"
              unless grep {
                $_->{name} eq 'Test installation, services and loopback clients'
                  && $_->{conclusion} eq 'success'
              } @{
                $passed{
                    "$arch Test signed package on OpenBSD $channel ($backend)"}
                  {steps} // []
              };
        }
    }
}
my $releases = capture(
    'gh',         'api',
    '--paginate', "repos/$repo/releases",
    '--jq',       '.[].tag_name'
);
die "Release already exists\n" if grep { $_ eq $tag } split /\n/, $releases;
unless ( ( $ENV{DIST_REBUILD} // '' ) eq 'true' ) {
    my @dated_tags = grep { /\A\d{4}-\d{2}-\d{2}(?:\.\d+)?\z/ } split /\n/,
      capture( 'git', '-C', $project, 'tag', '--list' );
    my @ordered = sort {
        my ( $ad, $ar ) = split /\./, $a, 2;
        my ( $bd, $br ) = split /\./, $b, 2;
        $bd cmp $ad || ( $br // 0 ) <=> ( $ar // 0 );
    } grep { $_ ne $tag } @dated_tags;
    my ($previous) = @ordered;
    if ( defined $previous ) {
        my $changes = capture(
            'git',            '-C',
            $project,         'diff',
            '--name-only',    "refs/tags/$previous",
            $sha_at_dispatch, '--',
            'sources',        'scripts',
            'patches',        'man',
            'rc.d',           'docs',
            'agents',         'tests',
            '.github/workflows',
            '.github/ci',     '.github/actions',
            'README.md',      'AGENTS.md',
            'SKILLS.md',      'LICENSE',
            ':(exclude)sources/versions.tsv'
        );
        my $old =
          capture( 'git', 'show', "refs/tags/$previous:sources/versions.tsv" );
        my $new = read_all( open_file("$project/sources/versions.tsv") );
        s/^package\t.*\n//mg for ( $old, $new );
        die "No build inputs changed. Explicit rebuild required.\n"
          unless length($changes) || $old ne $new;
    }
}
my $tags = api("git/matching-refs/tags/$date");
for (@$tags) {
    next unless $_->{ref} =~ m{^refs/tags/\Q$date\E(?:\.(\d+))?$};
    die "Revision already used or superseded\n"
      if ( $1 // 0 ) >= ( $revision // 0 );
}
check_date();
my $title  = "SimpleX Chat & SimpleXMQ for OpenBSD — $tag";
my $commit = api("git/commits/$sha_at_dispatch");
my $author = $commit->{author};
my $object = api(
    'git/tags',                       '-f',
    "tag=$tag",                       '-f',
    "message=$title",                 '-f',
    "object=$sha_at_dispatch",        '-f',
    'type=commit',                    '-f',
    "tagger[name]=$author->{name}",   '-f',
    "tagger[email]=$author->{email}", '-f',
    'tagger[date]=' . POSIX::strftime( '%Y-%m-%dT%H:%M:%SZ', gmtime )
);
api( 'git/refs', '-f', "ref=refs/tags/$tag", '-f', "sha=$object->{sha}" );

sub verify_tag {
    my $ref = api("git/ref/tags/$tag")->{object};
    die "Wrong annotated tag\n"
      unless $ref->{type} eq 'tag' && $ref->{sha} eq $object->{sha};
    my $target = api("git/tags/$ref->{sha}")->{object};
    die "Wrong tag target\n"
      unless $target->{type} eq 'commit' && $target->{sha} eq $sha_at_dispatch;
}
verify_tag();
my @gh = ( 'gh', 'release' );
capture(
    @gh,    'create',       $tag,         '--repo',
    $repo,  '--verify-tag', '--draft',    '--title',
    $title, '--notes-file', 'INSTALL.md', @assets
);
my $dest = tempdir( CLEANUP => 1 );
capture( @gh, 'download', $tag, '--repo', $repo, '--dir', $dest );
my $draft = $json->decode(
    capture( @gh, 'view', $tag, '--repo', $repo, '--json', 'assets,isDraft' ) );
my @expected_asset_names = sort map { basename($_) } @assets;
my @draft_asset_names = sort map { $_->{name} } @{ $draft->{assets} // [] };
die "Unexpected draft\n"
  unless $draft->{isDraft}
  && @draft_asset_names == @expected_asset_names
  && join( "\n", @draft_asset_names ) eq join( "\n", @expected_asset_names );
my %sizes = map { $_->{name} => $_->{size} } @{ $draft->{assets} };

for my $asset (@assets) {
    my $name = basename($asset);
    die "Wrong upload size for $name\n"
      unless $sizes{$name} && $sizes{$name} == -s $asset;
    die "Wrong downloaded content for $name\n"
      unless Digest::SHA->new(512)->addfile( open_file($asset) )->hexdigest eq
      Digest::SHA->new(512)->addfile( open_file("$dest/$name") )->hexdigest;
}
verify_tag();
check_date();
capture( @gh, 'edit', $tag, '--repo', $repo, '--draft=false', '--latest' );
my $published = api("releases/tags/$tag");
my @published_asset_names = sort map { $_->{name} } @{ $published->{assets} // [] };
die "Publication incomplete\n"
  if $published->{draft}
  || @published_asset_names != @expected_asset_names
  || join( "\n", @published_asset_names ) ne
  join( "\n", @expected_asset_names );
print "$published->{html_url}\n";
