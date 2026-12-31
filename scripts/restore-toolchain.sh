#!/bin/sh
set -eu

# Verify and restore exactly one packaged toolchain archive into a new private
# prefix. The archive and its OpenBSD sha256(1) manifest must be the only two
# files in the artifact directory. Member names, types, modes, and symlink
# targets are checked before extraction, and the extracted tree is validated
# before it is moved into place.

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=scripts/toolchain-common.sh
. "$script_dir/toolchain-common.sh"

umask 077
LC_ALL=C
export LC_ALL
if [ "$#" -ne 2 ]; then
    die "Usage: $0 ARTIFACT_DIR NEW_PREFIX"
fi
require_tool sha256
require_tool tar
require_tool perl
require_tool mktemp
artifact_dir=$(canonical_path ARTIFACT_DIR "$1") || exit 1
prefix=$(canonical_path TOOLCHAIN_PREFIX "$2") || exit 1
[ -d "$artifact_dir" ] || die "Missing toolchain artifact directory: $artifact_dir"
[ ! -e "$prefix" ] && [ ! -L "$prefix" ] ||
    die "Toolchain prefix already exists: $prefix"

set -- "$artifact_dir"/toolchain-openbsd-*.tar.gz
[ "$#" -eq 1 ] && [ -f "$1" ] && [ ! -L "$1" ] ||
    die "Expected exactly one toolchain archive in $artifact_dir"
archive=$1
manifest="$archive.sha256"
[ -f "$manifest" ] && [ ! -L "$manifest" ] ||
    die "Missing toolchain checksum manifest: $manifest"

# Artifact directories may contain only the archive and its checksum manifest.
for file in "$artifact_dir"/* "$artifact_dir"/.[!.]* "$artifact_dir"/..?*; do
    [ -e "$file" ] || [ -L "$file" ] || continue
    [ "$file" = "$archive" ] || [ "$file" = "$manifest" ] ||
        die "Unexpected file in toolchain artifact directory: $file"
    [ -f "$file" ] && [ ! -L "$file" ] ||
        die "Toolchain artifact entry is not a regular file: $file"
done

(
    cd "$artifact_dir"
    sha256 -C "$(basename "$manifest")" "$(basename "$archive")"
)

prefix_parent=$(dirname "$prefix")
mkdir -p "$prefix_parent"
staging=$(mktemp -d "$prefix_parent/.simplex-toolchain.XXXXXX") ||
    die "Cannot create toolchain staging directory in $prefix_parent"
cleanup_staging() {
    rm -rf "$staging"
}
trap cleanup_staging EXIT
trap 'exit 1' HUP INT TERM

members="$staging/members.txt"
tar -tzf "$archive" >"$members" ||
    die "Cannot list toolchain archive: $archive"
[ -s "$members" ] || die "Empty toolchain archive: $archive"
while IFS= read -r member; do
    case $member in
    /* | '' | *'//'* | .. | ../* | */.. | */../*)
        die "Unsafe toolchain archive member: $member"
        ;;
    esac
done <"$members"

verbose="$staging/verbose.txt"
tar -tvzf "$archive" >"$verbose" ||
    die "Cannot inspect toolchain archive metadata: $archive"
perl -e '
    use strict;
    use warnings;
    my ( $archive, $members_file ) = @ARGV;
    open my $mf, "<:raw", $members_file or die "open $members_file: $!\n";
    my %member_path;
    my %symlink_target;
    while (<$mf>) {
        chomp;
        my $p = $_;
        $p =~ s{\A(?:\./)+}{};
        $p =~ s{/\z}{};
        1 while $p =~ s{/\./}{/}g;
        $p =~ s{/\.\z}{};
        die "Duplicate toolchain archive member in $archive: $p\n"
          if $member_path{$p}++;
    }
    close $mf or die "close $members_file: $!\n";
    my @lines = <STDIN>;
    chomp @lines;
    die "Empty toolchain archive metadata: $archive\n" unless @lines;
    die "Archive metadata line count does not match members in $archive\n"
      unless @lines == scalar keys %member_path;
    for my $line (@lines) {
        die "Unsafe archive metadata line in $archive\n" if $line =~ /[\0\r]/;
        my ($mode) = $line =~ /\A(\S+)/;
        die "Missing archive member mode in $archive: $line\n"
          unless defined $mode;
        die "Invalid archive member mode in $archive: $line\n"
          unless $mode =~ /\A[-dlh][rwxStTs-]{9}\z/;
        my $type = substr( $mode, 0, 1 );
        die "Unsupported archive member type in $archive: $line\n"
          unless $type =~ /\A[-dlh]\z/;
        die "Unsafe group/world-writable or special archive member mode in $archive: $line\n"
          if $type ne "l"
          && ( $mode =~ /[sStT]/ || substr( $mode, 5, 1 ) eq "w" || substr( $mode, 8, 1 ) eq "w" );
        if ( $type eq "l" ) {
            die "Cannot parse symlink member in $archive: $line\n"
              unless $line =~ / (\.\/.*?) -> (.*)\z/s;
            my ( $path, $target ) = ( $1, $2 );
            die "Invalid symlink target in $archive: $path -> $target\n"
              if $target eq "" || $target =~ m{\A/} || $target =~ /[\0\r]/;
            $path =~ s{\A\./}{};
            die "Invalid symlink path in $archive: $path\n"
              if $path eq ""
              || $path =~ m{(?:\A|/)\.{1,2}(?:/|\z)}
              || $path =~ m{//};
            $symlink_target{$path} = $target;
            next;
        }
        if ( $type eq "h" ) {
            my $marker =
                $line =~ / link to / ? " link to "
              : $line =~ / -> /    ? " -> "
              :                      "";
            die "Cannot parse hardlink target in $archive: $line\n"
              unless length $marker;
            my $arrow = rindex( $line, $marker );
            die "Cannot parse hardlink target in $archive: $line\n"
              if $arrow < 0;
            my $target = substr( $line, $arrow + length $marker );
            die "Invalid hardlink target in $archive: $target\n"
              if $target eq "" || $target =~ m{\A/} || $target =~ /[\0\r]/;
            $target =~ s{\A(?:\./)+}{};
            $target =~ s{/\z}{};
            die "Invalid hardlink target in $archive: $target\n"
              if $target eq ""
              || $target =~ m{(?:\A|/)\.{1,2}(?:/|\z)}
              || $target =~ m{//};
            die "Unknown hardlink target in $archive: $target\n"
              unless $member_path{$target};
            next;
        }
    }
    for my $link ( sort keys %symlink_target ) {
        my $target = $symlink_target{$link};
        my @stack;
        my $expansions = 0;
        my $resolve = sub {
            my (@queue) = @_;
            while (@queue) {
                my $part = shift @queue;
                next if $part eq "" || $part eq ".";
                return 1 if $part eq ".." && !@stack;
                if ( $part eq ".." ) {
                    pop @stack;
                    next;
                }
                my $candidate = join "/", @stack, $part;
                if ( exists $symlink_target{$candidate} ) {
                    die "Symlink loop in $archive: $link -> $target\n"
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
        die "Escaping symlink in $archive: $link -> $target\n"
          if $resolve->(@parent) || $resolve->( split m{/}, $target );
    }
' "$archive" "$members" <"$verbose"
rm -f "$members" "$verbose"

mkdir "$staging/root"
tar -xzf "$archive" -C "$staging/root"
perl -e '
    use strict;
    use warnings;
    use File::Spec;
    my ( $root, $archive ) = @ARGV;
    my $check_symlink = sub {
        my ( $path, $target ) = @_;
        die "Cannot read symlink $path: $!\n" unless defined $target;
        die "Invalid symlink in $archive: $path -> $target\n"
          if $target eq "" || $target =~ /[\0\r]/;
        die "Absolute symlink in $archive: $path -> $target\n"
          if File::Spec->file_name_is_absolute($target);
        my $relative = File::Spec->abs2rel( $path, $root );
        $relative =~ s{\A\./}{};
        my @stack = split m{/}, $relative;
        pop @stack;
        my @queue = split m{/}, $target;
        my $expansions = 0;
        while (@queue) {
            my $part = shift @queue;
            next if $part eq "" || $part eq ".";
            die "Escaping symlink in $archive: $path -> $target\n"
              if $part eq ".." && !@stack;
            if ( $part eq ".." ) {
                pop @stack;
                next;
            }
            my $candidate = join "/", @stack, $part;
            my $full = "$root/$candidate";
            if ( -l $full ) {
                die "Symlink loop in $archive: $path -> $target\n"
                  if ++$expansions > 40;
                my $next = readlink $full;
                die "Cannot read symlink $full: $!\n" unless defined $next;
                die "Absolute symlink in $archive: $full -> $next\n"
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
        my @names = sort grep { $_ ne "." && $_ ne ".." } readdir $handle;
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
                die "Unsafe directory mode in $archive: $path\n"
                  if $mode & oct("07022");
                push @dirs, $path;
            }
            elsif ( -f _ ) {
                die "Unsafe file mode in $archive: $path\n"
                  if $mode & oct("07022");
            }
            else {
                die "Unsupported file type in $archive: $path\n";
            }
        }
    }
' "$staging/root" "$archive"
rm -f "$staging/root/share/simplex-toolchain/validated.info"
[ ! -e "$prefix" ] && [ ! -L "$prefix" ] ||
    die "Toolchain prefix already exists: $prefix"
mv "$staging/root" "$prefix"
rmdir "$staging"
trap - EXIT HUP INT TERM
