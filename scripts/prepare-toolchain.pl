#!/usr/bin/perl
use strict;
use warnings;
use Digest::SHA;
use JSON::PP;
use File::Basename qw(dirname);
use File::Copy     qw(copy);
use File::Path     qw(make_path remove_tree);
use File::Spec;
use File::Temp qw(tempfile);
use FindBin    qw($RealBin);
use lib $RealBin;
use PatchResult ();

# Prepare the private GHC and cabal-install source trees from pinned
# manifests, verify every archive and Cabal revision, apply the OpenBSD
# patches with zero fuzz and offsets, and stage the Hadrian and cabal-install
# bootstrap tarballs for offline use.

umask 077;
$ENV{LC_ALL} = 'C';
my ( $tree, $cache, $channel, $arch ) = @ARGV;
die "Usage: $0 NEW_TREE CACHE stable|current amd64|arm64\n"
  unless @ARGV == 4
  && $channel =~ /\A(?:stable|current)\z/
  && $arch    =~ /\A(?:amd64|arm64)\z/
  && length $tree
  && length $cache;
$_ = File::Spec->rel2abs($_) for ( $tree, $cache );
my $offline = $ENV{SOURCE_OFFLINE} // 0;
die "SOURCE_OFFLINE must be 0 or 1\n" unless $offline =~ /\A[01]\z/;
my $project = dirname($RealBin);
my %versions;
{
    open my $vf, '<:raw', "$project/sources/versions.tsv"
      or die "open sources/versions.tsv: $!\n";
    while (<$vf>) {
        chomp;
        my ( $key, $value, @extra ) = split /\t/, $_, -1;
        die "Invalid versions.tsv record\n"
          unless !@extra
          && defined $value
          && $key   =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/
          && $value =~ /\A[0-9][A-Za-z0-9._-]*\z/;
        die "Duplicate version key: $key\n" if exists $versions{$key};
        $versions{$key} = $value;
    }
    close $vf or die "close sources/versions.tsv: $!\n";
}
for my $key (
    qw(chat mq package ghc ghc-bootstrap cabal-install openbsd-stable source-date-epoch)
  )
{
    die "Missing $key in sources/versions.tsv\n"
      unless defined $versions{$key};
}

sub open_read {
    my ($path) = @_;
    open my $file, '<:raw', $path or die "open $path: $!\n";
    return $file;
}

sub read_all {
    my ($file) = @_;
    local $/;
    return <$file> // '';
}

sub capture {
    my (@command) = @_;
    open my $pipe, '-|', @command or die "start $command[0]: $!\n";
    my $value = read_all($pipe);
    close $pipe or die "$command[0] failed (status $?)\n";
    return $value;
}

sub entries {
    my ($path) = @_;
    opendir my $dir, $path or die "opendir $path: $!\n";
    my @entries = sort grep { $_ ne '.' && $_ ne '..' } readdir $dir;
    closedir $dir or die "closedir $path: $!\n";
    return @entries;
}

sub run {
    my (@command) = @_;
    system { $command[0] } @command;
    die "$command[0] failed (status $?)\n" if $?;
}

sub verify_hash {
    my ( $file, $digest ) = @_;
    my $actual = Digest::SHA->new(256)->addfile( open_read($file) )->hexdigest;
    die "Checksum mismatch: $file\n" unless $actual eq $digest;
}

# Read a three-column manifest (destination, SHA-256, URL) with the same
# strict record rules as sources/<profile>.tsv.
sub read_manifest {
    my ($relative) = @_;
    my @records;
    my %seen;
    my $records = open_read("$project/$relative");
    while (<$records>) {
        chomp;
        my ( $target, $digest, $url, @extra ) = split /\t/, $_, -1;
        die "Invalid source record at $relative line $.\n"
          unless !@extra
          && defined $url
          && defined $target
          && $target =~ m{\A[A-Za-z0-9][A-Za-z0-9._+/\-]*\z}
          && $target !~ m{(?:^|/)\.{1,2}(?:/|$)|//|/$}
          && defined $digest
          && $digest =~ /\A[0-9a-f]{64}\z/;
        die "Duplicate destination in $relative: $target\n" if $seen{$target}++;
        my $valid_url =
          $url =~
m{\Ahttps://codeload\.github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/tar\.gz/[0-9a-f]{40}\z}
          || $url =~
m{\Ahttps://downloads\.haskell\.org/ghc/[0-9]+\.[0-9]+\.[0-9]+/ghc-[0-9.]+-(?:src|testsuite)\.tar\.xz\z}
          || $url =~
m{\Ahttps://hackage\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*/(?:[A-Za-z0-9.-]+-[0-9][0-9.]*\.tar\.gz|revision/[0-9]+\.cabal)\z}
          || $url =~
m{\Ahttps://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*\.tar\.gz\z};
        die "Invalid source URL in $relative: $url\n" unless $valid_url;
        push @records, [ $target, $digest, $url ];
    }
    return @records;
}

my @manifests = (
    read_manifest('sources/ghc.tsv'),
    read_manifest('sources/cabal-install.tsv'),
    read_manifest('sources/bootstrap.tsv')
);
my %dest;
for my $record (@manifests) {
    my ($target) = @$record;
    die "Duplicate destination across toolchain manifests: $target\n"
      if exists $dest{$target};
    $dest{$target} = $record;
}
die "Missing ghc source in sources/ghc.tsv\n" unless $dest{ghc};
die "Missing cabal-install source in sources/cabal-install.tsv\n"
  unless $dest{'cabal-install'};
for my $target ( grep { /^hadrian\// || /^cabal-install\// } keys %dest ) {
    die "Invalid bootstrap destination: $target\n"
      unless $target =~
      m{\A(?:hadrian|cabal-install)/[A-Za-z0-9][A-Za-z0-9._+-]*\z}
      && $target !~ m{/\.\.?/};
}
die "Missing OpenBSD cabal-install bootstrap plan\n"
  unless -f "$project/sources/cabal-install.openbsd.json";
my %toolchain_metadata;
open my $toolchain, '<:raw', "$project/sources/toolchain.tsv"
  or die "open sources/toolchain.tsv: $!\n";
while (<$toolchain>) {
    chomp;
    my @fields = split /\t/, $_, -1;
    die "Invalid toolchain metadata record\n"
      unless @fields == 7
      && $fields[0] =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/
      && $fields[1] =~ /\A[0-9][A-Za-z0-9._-]*\z/
      && $fields[2] =~
      /\A(?:[0-9a-f]{40}|[0-9a-f]{64}|openbsd-ports:[0-9a-f]{40}\/lang\/ghc)\z/
      && $fields[3] =~ /\A[A-Za-z0-9.+-]+\z/
      && length $fields[4]
      && $fields[5] =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/
      && $fields[6] =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/;
    die "Duplicate toolchain metadata record: $fields[0]\n"
      if exists $toolchain_metadata{ $fields[0] };
    $toolchain_metadata{ $fields[0] } = \@fields;
}
close $toolchain or die "close sources/toolchain.tsv: $!\n";
for my $key (
    qw(ghc cabal-install bootstrap-ghc openbsd-ports-stable openbsd-ports-current)
  )
{
    die "Missing $key in sources/toolchain.tsv\n"
      unless exists $toolchain_metadata{$key};
}
die "toolchain.tsv GHC version disagrees with versions.tsv\n"
  unless $toolchain_metadata{ghc}[1] eq $versions{ghc};
die "toolchain.tsv GHC digest disagrees with sources/ghc.tsv\n"
  unless $toolchain_metadata{ghc}[2] eq $dest{ghc}[1];
die "toolchain.tsv cabal-install version disagrees with versions.tsv\n"
  unless $toolchain_metadata{'cabal-install'}[1] eq $versions{'cabal-install'};
my ($cabal_commit) = $dest{'cabal-install'}[2] =~ m{/([0-9a-f]{40})\z};
die "cabal-install source URL is not pinned to a commit\n"
  unless defined $cabal_commit
  && $toolchain_metadata{'cabal-install'}[2] eq $cabal_commit;
die "toolchain.tsv bootstrap GHC version disagrees with versions.tsv\n"
  unless $toolchain_metadata{'bootstrap-ghc'}[1] eq $versions{'ghc-bootstrap'};
die "toolchain.tsv OpenBSD release disagrees with versions.tsv\n"
  unless $toolchain_metadata{'openbsd-ports-stable'}[1] eq
  $versions{'openbsd-stable'};

my ( $unpack, $pending, $created, $complete );
my $owner = $$;

END {
    if ( defined $owner && $$ == $owner ) {
        local $?;
        unlink $pending if defined $pending;
        remove_tree( $unpack, { safe => 1 } ) if defined $unpack;
        remove_tree( $tree,   { safe => 1 } ) if $created && !$complete;
    }
}
$SIG{$_} = sub { die "Interrupted\n" }
  for qw(HUP INT TERM);
my $unpack_parent = dirname($tree);
make_path($unpack_parent) unless -d $unpack_parent;
die "Cannot create unpack parent directory: $unpack_parent\n"
  unless -d $unpack_parent;
open my $temp, '-|', 'mktemp', '-d',
  "$unpack_parent/.prepare-toolchain.XXXXXXXX"
  or die "mktemp: $!\n";
my $directory = <$temp> // '';
close $temp or die "mktemp -d failed\n";
chomp $directory;
die "mktemp did not return a directory\n" unless -d $directory;
$unpack = $directory;

make_path($cache);
mkdir $tree or die "Source tree must be a new directory ($tree): $!\n";
$created = 1;

# Decompress a pinned gzip or xz tar archive into a private raw tar file so
# OpenBSD base tar never depends on external compression support.
sub decompress_archive {
    my ( $archive, $output, $url ) = @_;
    my ( $tool, @arguments );
    my $magic = open_read($archive);
    read $magic, my $header, 6;
    close $magic or die "close $archive: $!\n";
    if ( defined $header && $header eq "\xfd7zXZ\0" ) {
        ( $tool, @arguments ) = ( 'xz', '-dc', $archive );
    }
    elsif ( defined $header && substr( $header, 0, 2 ) eq "\x1f\x8b" ) {
        ( $tool, @arguments ) = ( 'gzip', '-dc', $archive );
    }
    else {
        die "Unsupported archive compression: $url\n";
    }
    open my $pipe, '-|', $tool, @arguments
      or die "start $tool for $url: $!\n";
    open my $out, '>:raw', $output or die "open $output: $!\n";
    my $buffer;
    while (1) {
        my $count = read $pipe, $buffer, 65536;
        die "read from $tool for $url: $!\n" unless defined $count;
        last                                 unless $count;
        print {$out} $buffer or die "write $output: $!\n";
    }
    close $pipe or die "$tool failed for $url (status $?)\n";
    close $out  or die "close $output: $!\n";
}

sub validate_archive_paths {
    my ( $archive, $url ) = @_;
    my $listing = capture( 'tar', '-tf', $archive );
    my @members = split /\n/, $listing;
    die "Empty archive: $url\n" unless @members;
    my ( %roots, %seen_members );
    for my $member (@members) {
        die "Invalid archive member name in $url\n"
          if $member =~ /[\0\r]/;
        die "Absolute archive member: $url ($member)\n"
          if $member =~ m{\A/};
        my $clean = $member;
        $clean =~ s{\A(?:\./)+}{};
        next if $clean eq '' || $clean eq '.';
        die "Unsafe archive member: $url ($member)\n"
          if $clean =~ m{(?:\A|/)\.{1,2}(?:/|$)} || $clean =~ m{//};
        $clean =~ s{/\z}{};
        die "Duplicate archive member: $url ($member)\n"
          if $seen_members{$clean}++;
        my ($root) = split m{/}, $clean, 2;
        die "Unsafe archive root: $url ($member)\n"
          unless defined $root && length $root;
        $roots{$root} = 1;
    }
    die "Unexpected archive layout: $url\n" unless keys %roots == 1;
    my %symlink_target;

    my $verbose  = capture( 'tar', '-tvf', $archive );
    my @metadata = split /\n/, $verbose;
    die "Cannot parse archive metadata: $url\n" unless @metadata == @members;
    for my $index ( 0 .. $#members ) {
        my $line = $metadata[$index];
        my ($mode) = $line =~ /\A(\S+)/;
        die "Invalid archive member metadata in $url\n" unless defined $mode;
        my $type = substr( $mode, 0, 1 );
        die "Unsupported archive member type in $url: $members[$index]\n"
          unless $type =~ /\A[-dlh]\z/;
        if ( $type eq 'l' ) {
            my $arrow = rindex( $line, ' -> ' );
            die "Cannot parse symlink target in $url: $members[$index]\n"
              if $arrow < 0;
            my $target = substr( $line, $arrow + 4 );
            die "Invalid symlink target in $url: $members[$index] -> $target\n"
              if $target eq ''
              || $target =~ m{\A/}
              || $target =~ /[\0\r]/;
            my $name = $members[$index];
            $name =~ s{\A(?:\./)+}{};
            $name =~ s{/\z}{};
            die "Invalid symlink path in $url: $members[$index]\n"
              if $name eq ''
              || $name eq '.'
              || $name =~ m{(?:\A|/)\.{1,2}(?:/|\z)}
              || $name =~ m{//};
            $symlink_target{$name} = $target;
            next;
        }
        if ( $type eq 'h' ) {
            my $marker =
                $line =~ / link to / ? ' link to '
              : $line =~ / -> /      ? ' -> '
              :                        '';
            die "Cannot parse hardlink target in $url: $members[$index]\n"
              unless length $marker;
            my $arrow = rindex( $line, $marker );
            die "Cannot parse hardlink target in $url: $members[$index]\n"
              if $arrow < 0;
            my $target = substr( $line, $arrow + length $marker );
            die "Invalid hardlink target in $url: $members[$index] -> $target\n"
              if $target eq ''
              || $target =~ m{\A/}
              || $target =~ /[\0\r]/;
            $target =~ s{\A(?:\./)+}{};
            die "Invalid hardlink target in $url: $members[$index] -> $target\n"
              if $target eq ''
              || $target =~ m{(?:\A|/)\.{1,2}(?:/|\z)}
              || $target =~ m{//};
            $target =~ s{/\z}{};
            die "Unknown hardlink target in $url: $members[$index] -> $target\n"
              unless exists $seen_members{$target};
            next;
        }
        die "Unsafe archive member mode in $url: $members[$index]\n"
          if $mode =~ /[sStT]/;
    }

    for my $link ( sort keys %symlink_target ) {
        my $target = $symlink_target{$link};
        my @stack;
        my $expansions = 0;
        my $resolve = sub {
            my (@queue) = @_;
            while (@queue) {
                my $part = shift @queue;
                next if $part eq '' || $part eq '.';
                return 1 if $part eq '..' && !@stack;
                if ( $part eq '..' ) {
                    pop @stack;
                    next;
                }
                my $candidate = join '/', @stack, $part;
                if ( exists $symlink_target{$candidate} ) {
                    die "Symlink loop in $url: $link -> $target\n"
                      if ++$expansions > 40;
                    unshift @queue, grep { length } split m{/}, $symlink_target{$candidate};
                }
                else {
                    push @stack, $part;
                }
            }
            return 0;
        };
        my @parent = split m{/}, $link;
        pop @parent;
        die "Escaping symlink in $url: $link -> $target\n"
          if $resolve->(@parent) || $resolve->( split m{/}, $target );
    }
}

# Remove group-write and world-write permissions from a verified extracted
# entry. Some upstream archives carry 0666 modes; clearing these bits keeps
# private build trees non-writable by other users.
sub strip_write_permissions {
    my ( $path, $mode, $url ) = @_;
    my $perms = $mode & oct('07777');
    return unless $perms & oct('0022');
    my $safe = $perms & ~oct('0022');
    chmod $safe, $path or die "chmod $path from $url: $!\n";
}

sub validate_tree {
    my ( $root, $url ) = @_;
    my $check_symlink = sub {
        my ( $path, $target ) = @_;
        die "Cannot read symlink $path: $!\n" unless defined $target;
        die "Invalid symlink in $url: $path -> $target\n"
          if $target eq '' || $target =~ /[\0\r]/;
        die "Absolute symlink in $url: $path -> $target\n"
          if File::Spec->file_name_is_absolute($target);
        my $relative = File::Spec->abs2rel( $path, $root );
        $relative =~ s{\A\./}{};
        my @stack = split m{/}, $relative;
        pop @stack;
        my @queue = split m{/}, $target;
        my $expansions = 0;
        while (@queue) {
            my $part = shift @queue;
            next if $part eq '' || $part eq '.';
            die "Escaping symlink in $url: $path -> $target\n"
              if $part eq '..' && !@stack;
            if ( $part eq '..' ) {
                pop @stack;
                next;
            }
            my $candidate = join '/', @stack, $part;
            my $full = "$root/$candidate";
            if ( -l $full ) {
                die "Symlink loop in $url: $path -> $target\n"
                  if ++$expansions > 40;
                my $next = readlink $full;
                die "Cannot read symlink $full: $!\n" unless defined $next;
                die "Absolute symlink in $url: $full -> $next\n"
                  if File::Spec->file_name_is_absolute($next);
                unshift @queue, grep { length } split m{/}, $next;
            }
            else {
                push @stack, $part;
            }
        }
    };
    my @dirs = ($root);
    while ( defined( my $dir = pop @dirs ) ) {
        opendir my $handle, $dir or die "opendir $dir: $!\n";
        my @names = sort grep { $_ ne '.' && $_ ne '..' } readdir $handle;
        closedir $handle or die "closedir $dir: $!\n";
        for my $name (@names) {
            my $path = "$dir/$name";
            my @stat = lstat $path;
            die "Cannot lstat $path: $!\n" unless @stat;
            my $mode = $stat[2];
            if ( -l _ ) {
                $check_symlink->( $path, readlink $path );
            }
            elsif ( -d _ ) {
                die "Unsafe directory mode in $url: $path\n"
                  if $mode & oct('07000');
                strip_write_permissions( $path, $mode, $url );
                push @dirs, $path;
            }
            elsif ( -f _ ) {
                die "Unsafe file mode in $url: $path\n"
                  if $mode & oct('07000');
                strip_write_permissions( $path, $mode, $url );
            }
            else {
                die "Unsupported file type in $url: $path\n";
            }
        }
    }
}

# Fetch or reuse each pinned input, verify it in a private copy on the cache
# path, then extract or stage it for the toolchain build.
for my $record (@manifests) {
    my ( $target, $digest, $url ) = @$record;
    my $archive = "$cache/$digest";
    die "Cache entry is a symbolic link: $archive\n" if -l $archive;
    if ( !-e $archive ) {
        die "Missing cached archive: $digest ($url)\n" if $offline;
        my $downloaded = 0;
        for my $attempt ( 1 .. 3 ) {
            my $status = system( 'ftp', '-o', "$unpack/download", $url );
            if ( $status == 0 ) {
                $downloaded = 1;
                last;
            }
            sleep 5 if $attempt < 3;
        }
        die "ftp failed for $url\n" unless $downloaded;
        verify_hash( "$unpack/download", $digest );
        my $file;
        ( $file, $pending ) = tempfile( '.download.XXXXXXXXXX', DIR => $cache );
        copy( "$unpack/download", $file ) or die "copy $url: $!\n";
        close $file                       or die "close $pending: $!\n";
        rename $pending, $archive or die "rename $pending to $archive: $!\n";
        undef $pending;
        unlink "$unpack/download" or die "unlink download: $!\n";
    }
    die "Cache entry is not a regular file: $archive\n" unless -f $archive;
    my $private = "$unpack/archive";
    copy( $archive, $private ) or die "copy $archive: $!\n";
    verify_hash( $private, $digest );

    if (   $target eq 'ghc'
        || $target eq 'ghc-testsuite'
        || $target eq 'cabal-install' )
    {
        my $raw = "$unpack/archive.tar";
        decompress_archive( $private, $raw, $url );
        validate_archive_paths( $raw, $url );
        my $extract = "$unpack/extract";
        remove_tree($extract) if -e $extract;
        mkdir $extract or die "mkdir $extract: $!\n";
        run( 'tar', '-xf', $raw, '-C', $extract );
        unlink $raw or die "unlink $raw: $!\n";
        my @roots = entries($extract);
        die "Unexpected archive layout: $url\n" unless @roots == 1;
        my $root = "$extract/$roots[0]";
        die "Unexpected archive root: $url\n" unless -d $root && !-l $root;
        validate_tree( $root, $url );

        if ( $target eq 'ghc' ) {
            run( 'mv', $root, "$tree/ghc" );
        }
        elsif ( $target eq 'cabal-install' ) {
            run( 'mv', $root, "$tree/cabal-install" );
        }
        else {
            die "Missing ghc source before testsuite\n" unless -d "$tree/ghc";
            die "Testsuite directory already exists\n"
              if -e "$tree/ghc/testsuite";
            die "Unexpected testsuite archive layout: $url\n"
              unless -d "$root/testsuite" && !-l "$root/testsuite";
            run( 'mv', "$root/testsuite", "$tree/ghc/testsuite" );
        }
        remove_tree( $extract, { safe => 1 } );
    }
    elsif ( $target =~ m{\A(hadrian|cabal-install)/([^/]+)\z} ) {
        my ( $consumer, $filename ) = ( $1, $2 );
        my $base =
            $consumer eq 'hadrian'       ? "$tree/ghc"
          : $consumer eq 'cabal-install' ? "$tree/cabal-install"
          :   die "Unexpected bootstrap consumer: $consumer\n";
        make_path("$base/_build/tarballs");
        if ( $filename =~ /\.tar\.gz\z/ ) {
            my $raw = "$unpack/archive.tar";
            decompress_archive( $private, $raw, $url );
            validate_archive_paths( $raw, $url );
            unlink $raw or die "unlink $raw: $!\n";
        }
        elsif ( $filename !~ /\.cabal\z/ ) {
            die "Unexpected bootstrap file: $filename\n";
        }
        copy( $private, "$base/_build/tarballs/$filename" )
          or die "copy $filename: $!\n";
    }
    else {
        die "Unexpected manifest destination: $target\n";
    }
    unlink $private or die "unlink $private: $!\n";
}

# Normalize line endings before applying patches, as in prepare-sources.pl.
# Never rewrite the staged bootstrap archives or Cabal revisions: their exact
# bytes are checked against the bootstrap plans.
run(
    'find',    $tree,      '-path', '*/_build/tarballs',
    '-prune',  '-o',       '-type', 'f',
    '(',       '-name',    '*.hs',  '-o',
    '-name',   '*.hsc',    '-o',    '-name',
    '*.cabal', '-o',       '-name', '*.project',
    '-o',      '-name',    '*.sql', '-o',
    '-name',   '*.h',      '-o',    '-name',
    '*.c',     '-o',       '-name', '*.py',
    '-o',      '-name',    '*.T',   ')',
    '-exec',   'dos2unix', '-q',    '{}',
    '+'
);

# Apply component patches in deterministic order: common, architecture,
# channel. Every patch must apply with zero fuzz and zero offset.
for my $component (qw(ghc cabal-install)) {
    my $dest = "$tree/$component";
    for my $group ( 'common', $arch, $channel ) {
        my $group_path = "$project/patches/$component/$group";
        next unless -d $group_path;
        die "Unexpected patch entries directory: $component/$group\n"
          if -l $group_path;
        for my $name ( entries($group_path) ) {
            die "Unexpected file in patch group: $component/$group/$name\n"
              unless $name =~ /\Apatch-/;
            my $patch_path = "$group_path/$name";
            die "Unsafe patch file: $component/$group/$name\n"
              unless -f $patch_path && !-l $patch_path;
            print "Applying $component/$group/$name\n";
            my $patch = open_read($patch_path);
            my $pid   = open my $output, '-|';
            die "fork patch: $!\n" unless defined $pid;
            if ( $pid == 0 ) {
                open STDIN, '<&', $patch or die "redirect patch input: $!\n";
                open STDERR, '>&', \*STDOUT
                  or die "redirect patch diagnostics: $!\n";
                exec 'patch', '-f', '-F', '0', '-p0', '-V', 'none', '-d', $dest;
                die "exec patch: $!\n";
            }
            my $log     = read_all($output);
            my $applied = close $output;
            print $log;
            die
"Patch failed or applied with an offset: $component/$group/$name\n"
              unless PatchResult::is_exact( $applied, $log );
        }
    }
}

# Install the adapted OpenBSD cabal-install bootstrap plan; it is a static
# configuration input derived from the OpenBSD devel/cabal-install port.
copy(
    "$project/sources/cabal-install.openbsd.json",
    "$tree/cabal-install/bootstrap/openbsd.json"
) or die "copy cabal-install bootstrap plan: $!\n";

# Verify that the bootstrap manifest contains exactly the Hackage tarballs
# and Cabal revisions required by the two pinned bootstrap plans, with matching
# SHA-256 digests. This prevents a plan change from silently introducing a
# download that is absent from sources/bootstrap.tsv.
my %bootstrap_record;
for my $record (@manifests) {
    my ( $target, $digest ) = @$record;
    $bootstrap_record{$target} = $digest
      if $target =~ m{\A(?:hadrian|cabal-install)/};
}
my $json = JSON::PP->new;
( my $bootstrap_plan = $versions{'ghc-bootstrap'} ) =~ s/\./_/g;
$bootstrap_plan = "plan-bootstrap-$bootstrap_plan.json";
die "Invalid GHC bootstrap plan name: $bootstrap_plan\n"
  unless $bootstrap_plan =~ /\Aplan-bootstrap-[0-9_]+\.json\z/;
for my $plan (
    [ 'ghc', 'hadrian', "$tree/ghc/hadrian/bootstrap/$bootstrap_plan" ],
    [
        'cabal-install', 'cabal-install',
        "$tree/cabal-install/bootstrap/openbsd.json"
    ]
  )
{
    my ( $label, $prefix, $path ) = @$plan;
    open my $file, '<:raw', $path or die "open $path: $!\n";
    my $data = $json->decode( read_all($file) );
    close $file or die "close $path: $!\n";
    my %expected;
    my %local_cabal = (
        ghc => {
            hadrian         => 'hadrian/hadrian.cabal',
            'ghc-platform'  => 'libraries/ghc-platform/ghc-platform.cabal',
            'ghc-toolchain' => 'utils/ghc-toolchain/ghc-toolchain.cabal',
        },
        'cabal-install' => {
            map { $_ => "$_/$_.cabal" }
              qw(Cabal-syntax Cabal Cabal-hooks cabal-install-solver cabal-install)
        },
    );
    for my $dependency ( @{ $data->{dependencies} || [] } ) {
        die "Invalid bootstrap dependency in $path\n"
          unless ref $dependency eq 'HASH';
        my $source   = $dependency->{source} // '';
        my $package  = $dependency->{package};
        my $version  = $dependency->{version};
        my $revision = $dependency->{revision};
        die "Invalid bootstrap dependency in $path\n"
          unless defined $package
          && $package =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/
          && defined $version
          && $version =~ /\A[0-9][A-Za-z0-9._-]*\z/;
        if ( $source eq 'hackage' ) {
            die "Invalid Hackage bootstrap dependency in $path\n"
              unless defined $revision
              && $revision =~ /\A[0-9]+\z/
              && defined $dependency->{src_sha256}
              && $dependency->{src_sha256} =~ /\A[0-9a-f]{64}\z/
              && defined $dependency->{cabal_sha256}
              && $dependency->{cabal_sha256} =~ /\A[0-9a-f]{64}\z/;
            my $tarball = "$prefix/$package-$version.tar.gz";
            my $cabal   = "$prefix/$package.cabal";
            $expected{$tarball} = $dependency->{src_sha256};
            $expected{$cabal}   = $dependency->{cabal_sha256};
        }
        elsif ( $source eq 'local' ) {
            my $component = $dependency->{component} // '';
            die "Unknown local bootstrap package in $path: $package\n"
              unless exists $local_cabal{$label}{$package};
            die "Invalid local bootstrap component in $path\n"
              unless $component =~ /\A(?:lib|exe):[A-Za-z0-9_.-]+\z/;
            die "Invalid local bootstrap flags in $path\n"
              unless ref( $dependency->{flags} // [] ) eq 'ARRAY'
              && !
              grep { !defined $_ || ref $_ || $_ !~ /\A[+-]?[A-Za-z0-9_.-]+\z/ }
              @{ $dependency->{flags} || [] };
            my $cabal_path = "$tree/$label/" . $local_cabal{$label}{$package};
            open my $cabal_file, '<:raw', $cabal_path
              or die "Missing local package cabal file: $cabal_path\n";
            my ($cabal_version) = map { /^version:\s*(\S+)/i } <$cabal_file>;
            close $cabal_file or die "close $cabal_path: $!\n";
            die "Local package version mismatch for $package in $path\n"
              unless defined $cabal_version && $cabal_version eq $version;
        }
        else {
            die
              "Unsupported bootstrap source '$source' for $package in $path\n";
        }
    }
    for my $target ( sort keys %expected ) {
        die "Missing $target in sources/bootstrap.tsv for $path\n"
          unless exists $bootstrap_record{$target};
        die "Digest mismatch for $target in sources/bootstrap.tsv\n"
          unless $bootstrap_record{$target} eq $expected{$target};
    }
    for my $target ( sort keys %bootstrap_record ) {
        next unless index( $target, "$prefix/" ) == 0;
        die "Unexpected record $target in sources/bootstrap.tsv for $path\n"
          unless exists $expected{$target};
    }
}

# Reject residual reject or backup files after replay.
my @residual = grep { /\A(?:.*\.rej|.*\.orig)\z/ }
  split /\n/, capture( 'find', $tree, '-type', 'f' );
die "Residual patch reject or backup files:\n" . join( "\n", @residual ) . "\n"
  if @residual;

$complete = 1;
