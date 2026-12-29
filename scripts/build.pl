#!/usr/bin/perl
use strict;
use warnings;
use Cwd qw(abs_path getcwd);
use Digest::SHA;
use File::Basename qw(basename dirname);
use File::Copy     qw(copy);
use File::Find     qw(find);
use File::Path     qw(make_path remove_tree);
use FindBin        qw($RealBin);
use POSIX          ();

# Build native OpenBSD release artifacts for one channel and backend.
#
# The script must run as an unprivileged user on the OpenBSD target (8.0-stable
# or -current, amd64 or arm64). It prepares isolated Chat and SimpleXMQ source
# trees, builds every profile with a separate Cabal store, verifies versions and
# dynamic linkage, and publishes a backend-suffixed variant directory containing
# runtime and source tarballs plus a SHA-256 manifest. The default backend is
# SQLite so "build.pl stable out" keeps the original two-argument interface.

my ( $channel, $output, $selected_backend ) = @ARGV;
$selected_backend //= 'sqlite';
die "Usage: $0 stable|current OUTPUT_DIRECTORY [sqlite|postgresql|all]\n"
  unless @ARGV >= 2
  && @ARGV <= 3
  && $channel =~ /\A(?:stable|current)\z/
  && length $output
  && $selected_backend =~ /\A(?:sqlite|postgresql|all)\z/;
my @backends =
  $selected_backend eq 'all' ? qw(sqlite postgresql) : ($selected_backend);
my $jobs = $ENV{BUILD_JOBS} // 2;
die "BUILD_JOBS must be an integer from 1 to 99\n"
  unless $jobs =~ /\A[1-9][0-9]?\z/;
my $toolchain_prefix = $ENV{TOOLCHAIN_PREFIX} // "$ENV{HOME}/simplex-toolchain";
die "TOOLCHAIN_PREFIX must be an absolute path\n"
  unless $toolchain_prefix =~ m{\A/} && $toolchain_prefix ne '/';
umask 022;
$ENV{PATH} =
  "$toolchain_prefix/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin";
$ENV{LC_ALL} = 'en_US.UTF-8';
$ENV{TZ}     = 'UTC';

# Run a command directly without a shell and abort on a non-zero status.
sub run {
    my (@command) = @_;
    system { $command[0] } @command;
    die "$command[0] failed (status $?)\n" if $?;
}

# Capture stdout and strip its trailing newline. stderr and failure status are
# handled by the child or caller; this is used for short metadata commands.
sub capture {
    my (@command) = @_;
    open my $pipe, '-|', @command or die "start $command[0]: $!\n";
    my $value = do { local $/; <$pipe> // '' };
    close $pipe or die "$command[0] failed (status $?)\n";
    chomp $value;
    return $value;
}

# Open inputs in binary mode so digests and copied archives are byte-exact.
sub open_read {
    my ($path) = @_;
    open my $file, '<:raw', $path or die "open $path: $!\n";
    return $file;
}

# Read a binary file handle fully; callers use this when parsing metadata.
sub read_all {
    my ($file) = @_;
    local $/;
    return <$file> // '';
}

# Write generated metadata or checksums in binary mode and fail on any error.
sub write_file {
    my ( $path, $contents ) = @_;
    open my $file, '>:raw', $path or die "open $path: $!\n";
    print {$file} $contents or die "write $path: $!\n";
    close $file             or die "close $path: $!\n";
}

# Bind artifacts to the requested OpenBSD target and channel. The build itself
# must remain unprivileged so build products and temporary files are never owned
# by root; release publication later expects regular, readable artifacts.
my $project = dirname($RealBin);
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
my $version           = $versions{package};
my $expected_ghc      = $versions{ghc};
my $expected_cabal    = $versions{'cabal-install'};
my $stable_release    = $versions{'openbsd-stable'};
my $source_date_epoch = $ENV{SOURCE_DATE_EPOCH}
  // $versions{'source-date-epoch'};
die "SOURCE_DATE_EPOCH must be a non-negative decimal integer\n"
  unless $source_date_epoch =~ /\A[0-9]+\z/ && $source_date_epoch <= 2147483647;
my $offline_build = $ENV{SIMPLEX_OFFLINE} // 0;
die "SIMPLEX_OFFLINE must be 0 or 1\n" unless $offline_build =~ /\A[01]\z/;
my $cabal_cache = $ENV{SIMPLEX_CABAL_CACHE};

if ($offline_build) {
    die
"SIMPLEX_OFFLINE=1 requires SIMPLEX_CABAL_CACHE to name a prepopulated Cabal directory\n"
      unless defined $cabal_cache && length $cabal_cache;
    die "SIMPLEX_CABAL_CACHE must not be a symbolic link: $cabal_cache\n"
      if -l $cabal_cache;
    my $resolved_cache = abs_path($cabal_cache);
    die "Missing SIMPLEX_CABAL_CACHE directory: $cabal_cache\n"
      unless defined $resolved_cache && -d $resolved_cache;
    $cabal_cache = $resolved_cache;
}
my $source_cache = $ENV{SIMPLEX_SOURCE_CACHE};
if ($offline_build) {
    if ( !defined $source_cache || !length $source_cache ) {
        $source_cache = "$project/downloads" if -d "$project/downloads";
    }
    die
"SIMPLEX_OFFLINE=1 requires SIMPLEX_SOURCE_CACHE to name a prepopulated source-archive directory\n"
      unless defined $source_cache && length $source_cache;
    die "SIMPLEX_SOURCE_CACHE must not be a symbolic link: $source_cache\n"
      if -l $source_cache;
    my $resolved_source_cache = abs_path($source_cache);
    die "Missing SIMPLEX_SOURCE_CACHE directory: $source_cache\n"
      unless defined $resolved_source_cache && -d $resolved_source_cache;
    $source_cache = $resolved_source_cache;
}
$ENV{SOURCE_OFFLINE} = $offline_build ? 1 : 0;

die "OpenBSD is required\n"                   unless $^O eq 'openbsd';
die "Run the build as an unprivileged user\n" unless $< != 0 && $> != 0;
my $arch = capture('machine');
die "Unsupported architecture: $arch\n" unless $arch =~ /\A(?:amd64|arm64)\z/;
my $release = capture( 'uname', '-r' );
die "Invalid OpenBSD release: $release\n"
  unless $release =~ /\A[0-9]+\.[0-9]+\z/;
my $kernel        = capture( 'sysctl', '-n', 'kern.version' );
my ($kernel_line) = split /\n/, $kernel, 2;

if ( $channel eq 'current' ) {
    die "A current kernel is required\n"
      unless $kernel_line =~ /\AOpenBSD \S+-current /;
}
else {
    die "An OpenBSD $stable_release release or stable kernel is required\n"
      unless $release eq $stable_release
      && $kernel_line =~ /\AOpenBSD \Q$stable_release\E(?:-stable)? /;
}

# Resolve a required tool from the scrubbed PATH set at startup so a
# user-controlled PATH cannot select different tools.
sub find_tool {
    my ($tool) = @_;
    for my $directory ( split /:/, $ENV{PATH} ) {
        next unless length $directory;
        my $path = "$directory/$tool";
        return $path if -f $path && -x $path;
    }
    die "Missing tool: $tool\n";
}

for my $tool (qw(ghc cabal pkg-config dos2unix curl ftp gtar)) {
    find_tool($tool);
}

# GHC and cabal-install must come from the project-built private toolchain, not
# from OpenBSD packages or any other installation. Verify both the resolved
# executable directory and the exact versions.
my $toolchain_bin = abs_path("$toolchain_prefix/bin")
  // die
  "Cannot resolve private toolchain bin directory: $toolchain_prefix/bin\n";
for my $tool (qw(ghc cabal)) {
    my $found = abs_path( find_tool($tool) )
      // die "Cannot resolve $tool executable\n";
    die
"Tool $tool is not from the private toolchain prefix ($toolchain_bin): $found\n"
      unless dirname($found) eq $toolchain_bin;
}
my $toolchain_ghc_version = capture( 'ghc', '--numeric-version' );
die
"Private toolchain GHC $expected_ghc is required, found $toolchain_ghc_version\n"
  unless $toolchain_ghc_version eq $expected_ghc;
my $toolchain_cabal_version = capture( 'cabal', '--numeric-version' );
die
"Private toolchain cabal-install $expected_cabal is required, found $toolchain_cabal_version\n"
  unless $toolchain_cabal_version eq $expected_cabal;
my $toolchain_libdir = abs_path( capture( 'ghc', '--print-libdir' ) // '' )
  // die "Cannot resolve the private GHC library directory\n";
my $toolchain_prefix_real = abs_path($toolchain_prefix)
  // die "Cannot resolve private toolchain prefix: $toolchain_prefix\n";
die
"GHC library directory is outside the private toolchain prefix: $toolchain_libdir\n"
  unless index( $toolchain_libdir . '/', $toolchain_prefix_real . '/' ) == 0;

# PostgreSQL builds link the libpq from the official postgresql-client package
# through libpq's pkg-config provider; fail early if its metadata is absent.
for my $backend (@backends) {
    die "Missing postgresql-client libpq.pc for the PostgreSQL build\n"
      if $backend eq 'postgresql'
      && !-f '/usr/local/lib/pkgconfig/libpq.pc';
}

make_path($output);
$output = abs_path($output) // die "Cannot resolve output directory: $output\n";

# Enforce the storage-backend linkage contract before packaging binaries.
sub assert_backend_linkage {
    my ( $program, $linkage, $backend ) = @_;
    my $has_libpq     = $linkage =~ /\blibpq\b/i;
    my $has_sqlcipher = $linkage =~ /\blibsqlcipher\b/i;
    if ( $program eq 'simplex-chat' ) {
        if ( $backend eq 'sqlite' ) {
            die "$program in the SQLite variant must link SQLCipher\n"
              unless $has_sqlcipher;
            die "$program in the SQLite variant must not link libpq\n"
              if $has_libpq;
        }
        else {
            die "$program in the PostgreSQL variant must link libpq\n"
              unless $has_libpq;
            die "$program in the PostgreSQL variant must not link SQLCipher\n"
              if $has_sqlcipher;
        }
    }
    else {
        die "$program must link SQLCipher\n" unless $has_sqlcipher;
        if ( $backend eq 'sqlite' ) {
            die "$program in the SQLite variant must not link libpq\n"
              if $has_libpq;
        }
        else {
            die "$program in the PostgreSQL variant must link libpq\n"
              unless $has_libpq;
        }
    }
}

# Normalize permissions on all non-symlink tree entries so release archives
# do not inherit the builder's umask or an inconsistent checkout mode.
sub normalize_modes {
    my ($root) = @_;
    my $count = 0;
    find(
        {
            no_chdir => 1,
            wanted   => sub {
                my $path = $File::Find::name;
                return if -l $path;
                my @stat = lstat $path
                  or die "Cannot lstat $path: $!\n";
                my $mode =
                  -d _
                  ? 0755
                  : ( ( $stat[2] & oct('0111') ) ? 0755 : 0644 );
                chmod $mode, $path or die "chmod $path: $!\n";
                $count++;
            }
        },
        $root
    );
    die "No files found under $root\n" unless $count;
}

# Set all non-symlink tree timestamps to the selected deterministic epoch
# before tar creates a release archive.
sub normalize_mtimes {
    my ( $root, $epoch ) = @_;
    my $count = 0;
    find(
        {
            no_chdir => 1,
            wanted   => sub {
                my $path = $File::Find::name;
                return if -l $path;
                utime $epoch, $epoch, $path
                  or die "utime $path: $!\n";
                $count++;
            }
        },
        $root
    );
    die "No files found under $root\n" unless $count;
}

# Build a sorted SHA-256 inventory of license and notice files in a prepared
# source tree. Paths are relative to the tree root and prefixed by the profile
# label; publish.pl enforces this exact line format and ordering.
sub license_inventory {
    my ( $root, $label ) = @_;
    my @entries;
    find(
        {
            no_chdir => 1,
            wanted   => sub {
                my $path = $File::Find::name;
                return unless -f $path && !-l $path;
                my ($name) = $path =~ m{([^/]+)\z};
                return
                  unless $name =~ /\A(?:LICENSE|COPYING|NOTICE)(?:\z|[._-])/i;
                my $relative = substr( $path, length($root) + 1 );
                push @entries, [ "$label/$relative", $path ];
            }
        },
        $root
    );
    my @lines;
    for my $entry ( sort { $a->[0] cmp $b->[0] } @entries ) {
        my ( $relative, $path ) = @$entry;
        my $digest =
          Digest::SHA->new(256)->addfile( open_read($path) )->hexdigest;
        push @lines, "$digest  $relative";
    }
    return @lines;
}

# Read the full upstream commit recorded for a manifest destination. build-info
# records these pins and publish.pl checks them against the bundled manifests.
sub source_pin {
    my ( $profile, $target ) = @_;
    open my $manifest, '<:raw', "$project/sources/$profile.tsv"
      or die "open sources/$profile.tsv: $!\n";
    while (<$manifest>) {
        chomp;
        my ( $name, $digest, $url ) = split /\t/;
        next unless defined $name && $name eq $target;
        my ($commit) = $url =~ m{/([0-9a-f]{40})\z};
        die "Source $profile/$target is not pinned to a full commit\n"
          unless defined $commit;
        return $commit;
    }
    die "Missing $profile/$target in sources/$profile.tsv\n";
}

# Read the pinned SHA-256 digest for a manifest destination so build metadata
# records the exact toolchain inputs used to produce the binaries.
sub source_digest {
    my ( $profile, $target ) = @_;
    open my $manifest, '<:raw', "$project/sources/$profile.tsv"
      or die "open sources/$profile.tsv: $!\n";
    while (<$manifest>) {
        chomp;
        my ( $name, $digest, $url ) = split /\t/;
        next unless defined $name && $name eq $target;
        die "Invalid digest for $profile/$target\n"
          unless defined $digest && $digest =~ /\A[0-9a-f]{64}\z/;
        return $digest;
    }
    die "Missing $profile/$target in sources/$profile.tsv\n";
}

# Track temporary trees and output lock directories so die() and signals still
# clean up partially built variants. Helper children exit with POSIX::_exit so
# they do not run END and remove the parent's work tree.
my ( @cleanup_work, @cleanup_locks );

END {
    local $?;

    # A failed build may have left the current directory inside the work tree;
    # leave it before recursive cleanup so remove_tree does not abort.
    chdir '/';
    remove_tree($_) for grep { defined } @cleanup_work;
    remove_tree($_) for grep { defined } @cleanup_locks;
}
$SIG{$_} = sub { die "Interrupted\n" }
  for qw(HUP INT TERM);

sub file_digest {
    my ($path) = @_;
    return Digest::SHA->new(256)->addfile( open_read($path) )->hexdigest;
}

my %hackage_manifests;
my $cwd = getcwd() // die "Cannot resolve build directory: $!\n";

# Each backend is an independent variant. Chat selects SQLite or PostgreSQL at
# compile time, so mixing outputs or Cabal stores between backends is forbidden.
for my $backend (@backends) {
    local $ENV{SOURCE_DATE_EPOCH} = $source_date_epoch;
    my $name = "simplex-$version-openbsd-$release-$channel-$arch-$backend";
    my $destination = "$output/$name";
    my $lock        = "$output/.$name.lock";

    # The lock also holds the staging directory. Keeping it beside the final
    # destination lets the final rename happen on one output filesystem.
    mkdir $lock or die "Output is locked ($lock): $!\n";
    push @cleanup_locks, $lock;
    die "Output already exists: $destination\n"
      if -e $destination || -l $destination;

    my $work = capture( 'mktemp', '-d', '/var/tmp/simplex-build-XXXXXXXXXX' );
    $work = abs_path($work) // die "Cannot resolve work directory: $work\n";
    push @cleanup_work, $work;

    my $runtime  = "$work/runtime";
    my $source   = "$work/source";
    my $metadata = "$runtime/share/simplex";

    # Drop host Cabal, GHC, pkg-config, loader, and XDG overrides so only the
    # selected OpenBSD packages and the isolated work tree affect the build.
    delete @ENV{
        qw(CABAL_CONFIG CABAL_DIR CABAL_STORE_DIR CABAL_BUILDDIR CABAL_PROJECT
          GHC_ENVIRONMENT GHC_PACKAGE_PATH GHC_TOP_DIR GHC_CHARENC
          CC CXX CFLAGS CXXFLAGS CPPFLAGS LDFLAGS CPATH LIBRARY_PATH
          PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
          LD_PRELOAD LD_LIBRARY_PATH XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME)
    };

    # Official OpenBSD packages install libpq.pc under /usr/local/lib/pkgconfig;
    # PostgreSQL builds use libpq through the pkg-config provider package.
    $ENV{PKG_CONFIG_PATH} = '/usr/local/lib/pkgconfig'
      if $backend eq 'postgresql';
    $ENV{TMPDIR} = "$work/tmp";
    $ENV{HOME}   = "$work/home";
    make_path( "$runtime/bin", "$runtime/man/man1", $metadata, "$runtime/rc.d",
        "$source/plans", "$source/hackage", $ENV{TMPDIR}, $ENV{HOME} );
    if ($offline_build) {
        make_path("$work/downloads");
        my %required_digests;
        for my $manifest_name ( 'chat', 'mq',
            $backend eq 'postgresql' ? 'postgresql' : () )
        {
            open my $manifest, '<:raw', "$project/sources/$manifest_name.tsv"
              or die "open sources/$manifest_name.tsv: $!\n";
            while (<$manifest>) {
                chomp;
                my ( $target, $digest ) = split /\t/;
                $required_digests{$digest} = 1
                  if defined $digest && $digest =~ /\A[0-9a-f]{64}\z/;
            }
            close $manifest or die "close sources/$manifest_name.tsv: $!\n";
        }
        for my $digest ( sort keys %required_digests ) {
            my $path = "$source_cache/$digest";
            die "Missing or unsafe source cache entry: $path\n"
              if -l $path || !-f $path;
            copy( $path, "$work/downloads/$digest" )
              or die "copy $path: $!\n";
        }
    }

    # Build Chat and SimpleXMQ separately from fresh prepared trees. Their
    # generated cabal.project.local files and Cabal stores stay per profile.
    for my $profile (qw(chat mq)) {
        my ( $package, @programs ) =
          $profile eq 'chat'
          ? ( 'simplex-chat', 'simplex-chat' )
          : ( 'simplexmq', 'smp-server', 'xftp-server' );
        my $tree = "$work/$profile";
        run( $^X, "$project/scripts/prepare-sources.pl",
            $profile, $tree, "$work/downloads", $backend );
        my $manifest = open_read("$tree/main/$package.cabal");
        my ($actual_version) = map { /^version:\s*(\S+)/i } <$manifest>;

        my $version = $versions{$profile};
        die "Unexpected version of $package (expected $version)\n"
          unless defined $actual_version && $actual_version eq $version;
        run( 'cp', '-R', $tree, "$source/$profile" );

        # Keep one Cabal directory per profile and backend. The local scope
        # restores the environment before the next profile starts.
        local $ENV{CABAL_DIR} = "$work/cabal-$profile-$backend";
        if ($offline_build) {
            run( 'cp', '-R', $cabal_cache, $ENV{CABAL_DIR} );
        }
        else {
            make_path( $ENV{CABAL_DIR} );
        }

        # The private cabal-install is built without a TLS-capable built-in
        # transport. Pin the secure Hackage repository and select the OpenBSD
        # curl package explicitly so index and tarball downloads use HTTPS.
        write_file( "$ENV{CABAL_DIR}/config",
                "-- Isolated SimpleX build configuration.\n"
              . "repository hackage.haskell.org\n"
              . "  url: https://hackage.haskell.org/\n"
              . "http-transport: curl\n" );
        chdir "$tree/main" or die "chdir $tree/main: $!\n";
        if ($offline_build) {
            run( 'cabal', 'v2-build', '--offline', "-j$jobs",
                map { "exe:$_" } @programs );
        }
        else {
            run( 'cabal', 'update' );
            run( 'cabal', 'v2-build', "-j$jobs", map { "exe:$_" } @programs );
        }
        my @binaries =
          map { [ $_, capture( 'cabal', 'list-bin', "exe:$_" ) ] } @programs;
        for my $entry (@binaries) {
            my ( $program, $location ) = @$entry;
            my $binary = "$runtime/bin/$program";

            # Move the linked executable rather than copying it so the small
            # guest disk only stores one copy at a time.
            rename $location, $binary
              or die "move $location to $binary: $!\n";
            chmod 0755, $binary or die "chmod $binary: $!\n";
            run( 'install', '-m', '644', "$project/man/$program.1",
                "$runtime/man/man1/$program.1" );

            # Reject unresolved or temporary-tree libraries before packaging.
            # OpenBSD ldd labels the input, prints a table header, then rows
            # with ASLR addresses; the executable's own row names the staged
            # temporary path, while every dependency must resolve outside it.
            my @raw_linkage = split /\n/, capture( 'ldd', $binary );
            my ($unresolved) =
              grep { /not found|cannot load/i } @raw_linkage;
            die "Unresolved library for $program: $unresolved\n"
              if defined $unresolved;
            my @linkage;
            for my $line (@raw_linkage) {
                next if $line =~ /\A\s*\z/;
                next if $line =~ /\A\s*Start\s+End\s+/;
                next if $line =~ /\A[^:\s]+:\z/;
                my $row = $line;
                $row =~ s/^\s*(?:0x)?[[:xdigit:]]+\s+(?:0x)?[[:xdigit:]]+\s+//;
                if ( $row =~ /\Aexe\s+\d+\s+\d+\s+\d+\s+/ ) {
                    $row =~ s{(?<=\s)\S+\z}{bin/$program};
                    push @linkage, $row;
                    next;
                }
                die
"A library for $program comes from the temporary build tree: $row\n"
                  if index( $row, "$work/" ) >= 0;
                push @linkage, $row;
            }
            die "Missing linkage report for $program\n" unless @linkage;
            my $linkage_report = "bin/$program:\nType Open Ref GrpRef Name\n"
              . join( "\n", @linkage ) . "\n";
            assert_backend_linkage( $program, $linkage_report, $backend );
            write_file( "$metadata/$program.ldd", $linkage_report );

            # Execute the packaged binary directly (no shell) and require it to
            # report the expected release version.
            my $version_stderr = "$work/$program.version.stderr";
            my $pid = open my $stream, '-|';
            die "fork $program: $!\n" unless defined $pid;
            if ( $pid == 0 ) {
                open STDERR, '>', $version_stderr or POSIX::_exit(126);
                exec {$binary} $binary, '--version' or POSIX::_exit(127);
            }
            my $reported = do { local $/; <$stream> // '' };
            my $closed   = close $stream;
            my $status   = $?;
            my $stderr   = '';
            if ( -f $version_stderr ) {
                open my $err, '<:raw', $version_stderr
                  or die "open $version_stderr: $!\n";
                $stderr = do { local $/; <$err> // '' };
                close $err or die "close $version_stderr: $!\n";
            }
            unlink $version_stderr;
            die "$program --version failed (status $status): $stderr\n"
              unless $closed;
            die "Unexpected version reported by $program: $reported $stderr\n"
              unless $reported =~ /(?<![0-9.])\Q$version\E(?![0-9.])/;
            die "Missing verified MQ commit in $program version report\n"
              if $profile eq 'mq'
              && index( $reported, source_pin( 'mq', 'main' ) ) < 0;
            write_file( "$metadata/$program.version",
                $reported =~ /\n\z/ ? $reported : "$reported\n" );
        }
        {
            local $/;

            # Preserve the resolved plan but rewrite the temporary work root to
            # "." so release artifacts never leak local build paths.
            my $plan_file = open_read('dist-newstyle/cache/plan.json');
            my $plan      = <$plan_file>;
            die "Missing Cabal plan for $profile\n" unless defined $plan;
            $plan =~ s{\Q$work\E}{.}g;
            write_file( "$source/plans/$profile.json", $plan );
        }

        # The compiled outputs are no longer needed once binaries and plan are
        # copied; reclaim dist-newstyle before copying Hackage tarballs.
        remove_tree("$work/$profile/main/dist-newstyle");

        # Copy package tarballs fetched by Cabal so the source bundle can be
        # replayed without contacting Hackage.
        make_path("$source/hackage/$profile");
        my $packages = "$ENV{CABAL_DIR}/packages";
        my @hackage;
        if ( -d $packages ) {
            find(
                {
                    no_chdir => 1,
                    wanted   => sub {
                        return if -l $_ || !-f _;
                        my $file = basename($_);
                        return
                          unless $file =~ /\.tar\.gz\z/
                          && $file !~ /\A(?:0[0-9]-)?index\.tar\.gz\z/;
                        my $dest = "$source/hackage/$profile/$file";
                        copy( $_, $dest ) or die "copy $_: $!\n";
                        my $digest =
                          Digest::SHA->new(256)
                          ->addfile( open_read($dest) )
                          ->hexdigest;
                        push @hackage, "$digest  $file\n";
                    }
                },
                $packages
            );
        }
        write_file( "$source/hackage/$profile/SHA256SUMS",
            join '', sort @hackage );
        $hackage_manifests{$profile} =
          file_digest("$source/hackage/$profile/SHA256SUMS");
        chdir $cwd or die "chdir $cwd: $!\n";

        # Drop per-profile work and store trees before preparing the next
        # profile so both profiles never share the guest disk.
        remove_tree("$work/$profile");
        remove_tree("$work/cabal-$profile-$backend");
    }

    if ( $ENV{DIST_RUN} ) {
        local $ENV{SIMPLEX_BIN_DIR}   = "$runtime/bin";
        local $ENV{TOOLCHAIN_WORKDIR} = "$work/smoke";
        local $ENV{TOOLCHAIN_CACHE}   = "$work/validation-cache";
        run( "sh", "$project/scripts/run-native-tests.sh" );
    }

    # Copy the three main project license files under the names expected by
    # the runtime allowlist in publish.pl.
    for my $license (
        [ 'chat/main',          'simplex-chat' ],
        [ 'chat/simplexmq',     'simplexmq-chat' ],
        [ 'mq/main',            'simplexmq' ],
        [ 'mq/haskell-openbsd', 'haskell-openbsd' ]
      )
    {
        copy(
            "$source/$license->[0]/LICENSE",
            "$metadata/LICENSE.$license->[1]"
        ) or die "copy $license->[0]/LICENSE: $!\n";
    }

    # The source bundle contains the build inputs needed for an independent
    # replay: manifests, patches, scripts, manuals, services, and docs.
    run(
        'cp', '-R',
        (
            map { "$project/$_" }
              qw(sources patches scripts tests man rc.d docs agents README.md AGENTS.md SKILLS.md LICENSE)
        ),
        $source
    );

    # Runtime archives carry executable rc.d scripts; source archives keep the
    # non-executable repository copies as inputs.
    for my $service (qw(smp_server xftp_server)) {
        run( 'install', '-m', '755', "$project/rc.d/$service",
            "$runtime/rc.d/$service" );
    }

  # Keep the original, digest-addressed archives and Cabal revisions for replay.
    rename "$work/downloads", "$source/downloads"
      or die "move download cache: $!\n";

    # Duplicate manifests, README, and docs into runtime metadata. publish.pl
    # checks that these copies match the source bundle.
    run( 'cp', "$project/sources/chat.tsv", "$project/sources/mq.tsv",
        "$project/sources/postgresql.tsv",
        "$project/README.md", $metadata );
    run( 'install', '-m', '644', "$project/LICENSE",
        "$metadata/LICENSE.simplex-chat-openbsd" );
    run( 'cp', '-R', "$project/docs", $metadata );
    my @licenses = (
        license_inventory( "$source/chat", 'chat' ),
        license_inventory( "$source/mq",   'mq' )
    );
    die "Missing license files in prepared trees\n" unless @licenses;
    write_file( "$metadata/licenses.txt", join( "\n", @licenses ) . "\n" );

    # Record only known build toolchain and library packages installed on the
    # host; filtering keeps unrelated host package metadata out of artifacts.
    my $chat_commit            = source_pin( 'chat', 'main' );
    my $chat_mq_commit         = source_pin( 'chat', 'simplexmq' );
    my $mq_commit              = source_pin( 'mq',   'main' );
    my $haskell_openbsd_commit = source_pin( 'mq',   'haskell-openbsd' );
    my $haskell_openbsd_chat_commit = source_pin( 'chat', 'haskell-openbsd' );
    die "Chat and MQ haskell-openbsd pins differ\n"
      unless $haskell_openbsd_commit eq $haskell_openbsd_chat_commit;
    my $haskell_openbsd_digest = source_digest( 'mq', 'haskell-openbsd' );
    my $haskell_openbsd_chat_digest = source_digest( 'chat', 'haskell-openbsd' );
    die "Chat and MQ haskell-openbsd digests differ\n"
      unless $haskell_openbsd_digest eq $haskell_openbsd_chat_digest;
    for my $profile (qw(chat mq)) {
        my $cabal =
          read_all( open_read("$source/$profile/haskell-openbsd/openbsd.cabal") );
        my ($actual_openbsd_version) = $cabal =~ /^version:\s*(\S+)/mi;
        die "Unexpected haskell-openbsd version in $profile tree\n"
          unless defined $actual_openbsd_version
          && $actual_openbsd_version eq $versions{'haskell-openbsd'};
    }
    my $common_project =
      read_all( open_read("$project/sources/common.project") );
    my ($cabal_index_state) = $common_project =~ /^index-state:\s*(\S+)\s*$/m;
    die "sources/common.project does not pin index-state\n"
      unless defined $cabal_index_state
      && $cabal_index_state =~ /\A[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\z/;
    my $ghc_digest   = source_digest( 'ghc', 'ghc' );
    my $cabal_commit = source_pin( 'cabal-install', 'cabal-install' );
    my $cabal_digest = source_digest( 'cabal-install', 'cabal-install' );
    my @packages     = map {
/\A((?:gmp|libffi|libiconv|sqlcipher|postgresql-client|zstd|dos2unix|curl)-[0-9]\S*)/
      }
      split /\n/, capture( 'pkg_info', '-a' );
    write_file(
        "$metadata/build-info.txt",
        join( "\n",
            "Package: $version",
            "Chat version: $versions{chat}",
            "MQ version: $versions{mq}",
            "Distribution commit: " . ( $ENV{DIST_COMMIT} // 'unrecorded' ),
            "Workflow: " .            ( $ENV{DIST_RUN}    // 'manual' ),
            "Build jobs: $jobs",
            "Storage backend: $backend",
            "Chat commit: $chat_commit",
            "Chat SimpleXMQ commit: $chat_mq_commit",
            "MQ commit: $mq_commit",
            "Haskell OpenBSD version: $versions{'haskell-openbsd'}",
            "Haskell OpenBSD commit: $haskell_openbsd_commit",
            "Haskell OpenBSD source SHA256: $haskell_openbsd_digest",
            "Cabal index state: $cabal_index_state",
            "OpenBSD: $release $channel",
            "Architecture: $arch",
            "Kernel: $kernel_line",
            "GHC: $toolchain_ghc_version",
            "Cabal: $toolchain_cabal_version",
            "Toolchain GHC source SHA256: $ghc_digest",
            "Toolchain cabal-install commit: $cabal_commit",
            "Toolchain cabal-install source SHA256: $cabal_digest",
            "Source date epoch: $source_date_epoch",
            "SBOM: share/simplex/sbom.cdx.json",
            "Hackage chat package manifest SHA256: $hackage_manifests{chat}",
            "Hackage mq package manifest SHA256: $hackage_manifests{mq}",
            @packages )
          . "\n"
    );
    run( $^X, "$project/scripts/build-sbom.pl",
        "$metadata/sbom.cdx.json", $backend, $name,
        "$source/plans/chat.json", "$source/plans/mq.json" );
    run( 'cp', '-R', $metadata,       "$source/build-info" );
    run( 'cp', '-R', "$source/plans", $metadata );

    # Stage tarballs under the lock, normalize permissions and archive
    # timestamps, hash exactly those files, then rename the complete staging
    # directory into place as one publication step. GNU tar format handles the
    # long upstream paths and lacks pax PID-bearing extended header names that
    # the release validator cannot parse reliably.
    normalize_modes($runtime);
    normalize_modes($source);
    normalize_mtimes( $runtime, $source_date_epoch );
    normalize_mtimes( $source,  $source_date_epoch );
    my $assets = "$lock/assets";
    make_path($assets);
    run( 'gtar', '--format=gnu', '-czf', "$assets/$name.tar.gz", '-C',
        $runtime, '.' );
    run( 'gtar', '--format=gnu', '-czf', "$assets/$name-source.tar.gz", '-C',
        $source, '.' );
    chdir $assets or die "chdir $assets: $!\n";
    write_file( "$name.sha256",
        capture( 'sha256', "$name.tar.gz", "$name-source.tar.gz" ) . "\n" );
    chdir $cwd or die "chdir $cwd: $!\n";

    # Publish the complete set with one rename on the output filesystem.
    rename $assets, $destination or die "publish $destination: $!\n";

    # The variant is visible now; release its build tree and output lock.
    remove_tree($work);
    @cleanup_work = grep { $_ ne $work } @cleanup_work;
    remove_tree($lock);
    @cleanup_locks = grep { $_ ne $lock } @cleanup_locks;
}
