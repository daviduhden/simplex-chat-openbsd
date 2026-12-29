#!/usr/bin/perl
use strict;
use warnings;
use Digest::SHA;
use File::Basename qw(dirname);
use File::Copy     qw(copy);
use File::Path     qw(make_path remove_tree);
use File::Spec;
use File::Temp qw(tempfile);
use FindBin    qw($RealBin);
use lib $RealBin;
use PatchResult ();

# Prepare one deterministic source tree from pinned manifests and patches.
#
# The script accepts a profile (chat or mq), a new destination directory, a
# SHA-256-addressed download cache, and an optional storage backend. Base
# records come from sources/<profile>.tsv; PostgreSQL builds also overlay
# sources/postgresql.tsv. Every archive is hash-checked before extraction, member
# paths and symlinks are validated before moving files into the destination,
# patches must apply with zero fuzz/offset, and the final cabal.project.local is
# generated from the selected package and project files. Existing destination
# directories are rejected and a failed run removes the partial tree.

umask 077;
$ENV{LC_ALL} = 'C';
my ( $profile, $tree, $cache, $backend ) = @ARGV;
$backend //= 'sqlite';
die "Usage: $0 chat|mq NEW_TREE CACHE [sqlite|postgresql]\n"
  unless @ARGV >= 3
  && @ARGV <= 4
  && $profile =~ /\A(?:chat|mq)\z/
  && $backend =~ /\A(?:sqlite|postgresql)\z/
  && length $tree
  && length $cache;
$_ = File::Spec->rel2abs($_) for ( $tree, $cache );
my $offline = $ENV{SOURCE_OFFLINE} // 0;
die "SOURCE_OFFLINE must be 0 or 1\n" unless $offline =~ /\A[01]\z/;

# Open a file in binary mode; manifests, archives, and patches must be byte-exact.
sub open_read {
    my ($path) = @_;
    open my $file, '<:raw', $path or die "open $path: $!\n";
    return $file;
}

# Read an entire file handle without altering line endings.
sub read_all {
    my ($file) = @_;
    local $/;
    return <$file> // '';
}

# Run a command and return its complete stdout; fail if it cannot start or exits
# non-zero. Used for trusted base-system tools (tar, mktemp).
sub capture {
    my (@command) = @_;
    open my $pipe, '-|', @command or die "start $command[0]: $!\n";
    my $value = read_all($pipe);
    close $pipe or die "$command[0] failed (status $?)\n";
    return $value;
}

# List directory entries in sorted order without . and ..; sorting keeps patch
# application and manifest traversal deterministic.
sub entries {
    my ($path) = @_;
    opendir my $dir, $path or die "opendir $path: $!\n";
    my @entries = sort grep { $_ ne '.' && $_ ne '..' } readdir $dir;
    closedir $dir or die "closedir $path: $!\n";
    return @entries;
}

# Run a command directly without a shell and abort on a non-zero status.
sub run {
    my (@command) = @_;
    system { $command[0] } @command;
    die "$command[0] failed (status $?)\n" if $?;
}

# Verify a private copy against its manifest SHA-256 before use.
sub verify_hash {
    my ( $file, $digest ) = @_;
    my $actual = Digest::SHA->new(256)->addfile( open_read($file) )->hexdigest;
    die "Checksum mismatch: $file\n" unless $actual eq $digest;
}

# Manifests are tab-separated destination, digest, URL records. There is no
# comment or blank-line syntax: every line is validated strictly, destinations
# are relative paths under the fresh tree, and a nested record (such as a Cabal
# revision) must follow the archive destination that created its parent.
my $project   = dirname($RealBin);
my @manifests = ("$project/sources/$profile.tsv");
push @manifests, "$project/sources/postgresql.tsv"
  if $backend eq 'postgresql';
my ( @sources, %seen );
for my $manifest (@manifests) {
    my $records = open_read($manifest);
    while (<$records>) {
        chomp;
        my ( $target, $digest, $url, @extra ) = split /\t/, $_, -1;
        die "Invalid source record at $manifest line $.\n"
          unless !@extra
          && defined $url
          && defined $target
          && $target =~ m{\A[A-Za-z0-9][A-Za-z0-9._+/\-]*\z}
          && $target !~ m{(?:^|/)\.{1,2}(?:/|$)|//|/$}
          && defined $digest
          && $digest =~ /\A[0-9a-f]{64}\z/;
        die "Duplicate destination: $target\n" if exists $seen{$target};
        if ( index( $target, '/' ) >= 0 ) {
            my $parent = dirname($target);
            $parent = dirname($parent)
              until exists $seen{$parent} || $parent eq '.';
            die "Destination must follow its parent archive: $target\n"
              unless exists $seen{$parent} && $parent !~ /\.cabal\z/;
        }

        # Archive URLs are limited to pinned GitHub commit tarballs or Hackage
        # release tarballs; .cabal destinations are Hackage metadata revisions.
        if ( $target =~ /\.cabal\z/ ) {
            die "Invalid Cabal revision URL: $url\n"
              unless $url =~
m{\Ahttps://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*/revision/[0-9]+\.cabal\z};
        }
        else {
            die "Invalid archive URL: $url\n"
              unless $url =~
m{\Ahttps://codeload\.github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/tar\.gz/[0-9a-f]{40}\z}
              || $url =~
m{\Ahttps://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*\.tar\.gz\z};
        }
        $seen{$target} = 1;
        push @sources, [ $target, $digest, $url ];
    }
}
die "Missing main archive in $profile.tsv\n" unless exists $seen{main};

# Track temporary unpack space, an in-progress cache file, and the destination
# tree so signals or errors clean up only what this process created. The PID
# guard prevents an END block inherited by a forked helper from deleting the
# parent's work.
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
open my $temp, '-|', 'mktemp', '-d' or die "mktemp: $!\n";
my $directory = <$temp> // '';
close $temp or die "mktemp -d failed\n";
chomp $directory;
die "mktemp did not return a directory\n" unless -d $directory;
$unpack = $directory;

make_path($cache);
mkdir $tree or die "Source tree must be a new directory ($tree): $!\n";
$created = 1;

# Resolve a manifest destination beneath the tree while refusing to traverse
# symlinks or missing overlay directories. Nested destinations are used by
# extracted archives (for example submodule replacement and Cabal revisions).
sub destination {
    my ($target) = @_;
    my @parts    = split '/', $target;
    my $name     = pop @parts;
    my $parent   = $tree;
    for my $part (@parts) {
        $parent .= "/$part";
        die "Unsafe or missing overlay directory: $parent\n"
          if -l $parent || !-d $parent;
    }
    return "$parent/$name";
}

# Inspect an archive listing before extraction. Reject absolute paths,
# traversal components, repeated separators, duplicate members, control
# characters in names, and multi-root layouts. Symlink and special-file checks
# are repeated on the extracted tree by validate_tree().
sub validate_archive_paths {
    my ( $archive, $url ) = @_;
    my $listing = capture( 'tar', '-tzf', $archive );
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

    my $verbose  = capture( 'tar', '-tvzf', $archive );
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
# entry. Some upstream archives (for example GHC's top-level packages file)
# carry 0666 modes; clearing these bits keeps private build trees non-writable
# by other users.
sub strip_write_permissions {
    my ( $path, $mode, $url ) = @_;
    my $perms = $mode & oct('07777');
    return unless $perms & oct('0022');
    my $safe = $perms & ~oct('0022');
    chmod $safe, $path or die "chmod $path from $url: $!\n";
}

# Walk an extracted tree and reject escaping symlinks, special files, and
# setuid/setgid bits before it is moved into the prepared tree.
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

# Normalize text files in one freshly extracted archive before any pinned
# Cabal metadata revision is overlaid. This keeps revision files byte-exact
# with their verified SHA-256 digest.
sub normalize_tree {
    my ($root) = @_;
    run(
        'find',    $root,      '-type', 'f',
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
}

# Fetch or reuse each pinned archive, verify it in a private copy, then install
# it at its manifest destination. Cache entries are addressed only by digest;
# writes go through a temporary file and rename so interrupted downloads cannot
# masquerade as complete cache entries.
for my $record (@sources) {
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
    my $dest = destination($target);
    die "Unsafe archive destination: $dest\n" if -l $dest;
    if ( $target =~ /\.cabal\z/ ) {
        die "Missing Cabal revision target: $dest\n" unless -f $dest;
        copy( $private, $dest ) or die "install revision at $dest: $!\n";
    }
    else {
        # Validate the listing and extracted tree before replacing any existing
        # submodule directory in the destination tree.
        validate_archive_paths( $private, $url );
        my $extract = "$unpack/extract";
        mkdir $extract or die "mkdir $extract: $!\n";
        run( 'tar', '-xzf', $private, '-C', $extract );
        my @roots = entries($extract);
        die "Unexpected archive layout: $url\n" unless @roots == 1;
        my $root = "$extract/$roots[0]";
        die "Unexpected archive root: $url\n" unless -d $root && !-l $root;
        validate_tree( $root, $url );

        if ( -e $dest ) {
            rmdir $dest or die "Cannot replace submodule directory $dest: $!\n";
        }
        run( 'mv', $root, $dest );
        rmdir $extract or die "rmdir $extract: $!\n";
        normalize_tree($dest);
    }
    unlink $private or die "unlink $private: $!\n";
}

# Apply each patch group with the base-system patch(1). A child process receives
# the patch on stdin and merges diagnostics into captured stdout; the parent
# rejects any non-zero status, fuzz, or offset so patch drift is visible.
my $patches = "$project/patches/$profile";
for my $group ( entries($patches) ) {
    my $group_path = "$patches/$group";
    die "Unexpected patch entries directory: $profile/$group\n"
      unless -d $group_path && !-l $group_path;

    # The simplex-wai archives used by Chat and MQ contain warp under a
    # subdirectory; patches for that package are grouped under the local name
    # "warp".
    my $target = $group eq 'warp' ? 'simplex-wai/warp' : $group;
    my $dest   = destination($target);
    die "Missing patch target directory: $profile/$target\n"
      unless -d $dest && !-l $dest;
    for my $name ( entries($group_path) ) {

        # Static configure headers are installed verbatim below instead of
        # being represented as patch diffs.
        next if $name eq 'HsNetworkConfig.h' || $name eq 'UnixTimeConfig.h';
        die "Unexpected file in patch group: $profile/$group/$name\n"
          unless $name =~ /\Apatch-/;
        my $patch_path = "$group_path/$name";
        die "Unsafe patch file: $profile/$group/$name\n"
          unless -f $patch_path && !-l $patch_path;
        print "Applying $profile/$group/$name\n";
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
        die "Patch failed or applied with an offset: $profile/$group/$name\n"
          unless PatchResult::is_exact( $applied, $log );
    }
}

# The Template Haskell splice must identify this archive, independent of
# any enclosing Git checkout. Chat may vend a different MQ revision.
{
    my $target = $profile eq 'chat' ? 'simplexmq' : 'main';
    my ($source) = grep { $_->[0] eq $target } @sources;
    die "Missing SimpleXMQ source in $profile\n" unless $source;
    my ($commit) = $source->[2] =~
m{\Ahttps://codeload\.github\.com/simplex-chat/simplexmq/tar\.gz/([0-9a-f]{40})\z};
    die "Invalid SimpleXMQ commit in $profile\n" unless defined $commit;
    my $path =
      destination("$target/src/Simplex/Messaging/Server/Main/GitCommit.hs");
    die "Unsafe GitCommit module: $path\n" if -l $path || !-f $path;
    my $code = read_all( open_read($path) );
    die "Missing or duplicate MQ commit placeholder in $path\n"
      unless ( $code =~ s/\@SIMPLEXMQ_COMMIT\@/$commit/g ) == 1;
    open my $output, '>:raw', $path or die "open $path: $!\n";
    print {$output} $code or die "write $path: $!\n";
    close $output         or die "close $path: $!\n";
}

# Install hand-written OpenBSD configure headers for network and unix-time.
for my $header (
    [ 'network/HsNetworkConfig.h',  'network/include/HsNetworkConfig.h' ],
    [ 'unix-time/UnixTimeConfig.h', 'unix-time/cbits/config.h' ]
  )
{
    my $dest = destination( $header->[1] );
    die "Unsafe header destination: $dest\n" if -l $dest;
    run( 'install', '-m', '644', "$patches/$header->[0]", $dest );
}

# The local project must completely replace upstream git/pinned project config:
# reject remote source-repository-package, repository, or import directives so
# every dependency comes from the verified local packages or the dated index.
my $upstream = open_read( destination('main/cabal.project') );
die "Unexpected remote project configuration in $profile\n"
  if read_all($upstream) =~
  /^\s*(?:source-repository-package|repository|import)(?:\s|:|$)/im;
my $local = destination('main/cabal.project.local');
die "Unexpected upstream cabal.project.local\n" if -e $local || -l $local;
open my $config, '>', $local or die "open $local: $!\n";

# Select backend-specific package lists and project flags; the base names are
# used for SQLite so existing manifests remain valid.
my $suffix        = $backend eq 'postgresql' ? '.postgresql' : '';
my $packages_path = "$project/sources/$profile$suffix.packages";
my $project_path  = "$project/sources/$profile$suffix.project";
my $packages      = open_read($packages_path);
my %seen_packages;

# Each package path is relative to the prepared tree and must exist; package
# lists do not support comments, so entries are validated strictly line by line.
while (<$packages>) {
    chomp;
    die "Invalid Cabal package path in $packages_path: $_\n"
      unless $_ =~ m{\A[A-Za-z0-9][A-Za-z0-9._+/\-]*\z}
      && $_ !~ m{(?:^|/)\.{1,2}(?:/|$)|//|/$};
    die "Duplicate Cabal package in $packages_path: $_\n"
      if $seen_packages{$_}++;
    die "Missing Cabal package: $tree/$_\n" unless -f "$tree/$_";
    print {$config} "packages: ../$_\n" or die "write $local: $!\n";
}

# Concatenate shared project settings with backend flags; project files are
# static and may contain Cabal project comments.
for my $settings ( "$project/sources/common.project", $project_path ) {
    print {$config} read_all( open_read($settings) )
      or die "write $local: $!\n";
}
close $config or die "close $local: $!\n";

# Reject residual reject or backup files after patch replay.
my @residual = grep { /\A(?:.*\.rej|.*\.orig)\z/ }
  split /\n/, capture( 'find', $tree, '-type', 'f' );
die "Residual patch reject or backup files:\n" . join( "\n", @residual ) . "\n"
  if @residual;

# Mark the tree complete only after every source, patch, and config file is in
# place so END removes partial trees on failure.
$complete = 1;
