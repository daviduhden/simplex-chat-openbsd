package GuestExport;

use strict;
use warnings;
use Fcntl qw(:DEFAULT :mode O_NOFOLLOW O_NONBLOCK);
use POSIX ();

# Derive every destination from the checkout and the requested target. Do
# not consult anything in the build account's home while running as root.
sub plan {
    my ( $stage, $release, $arch, $channel, $backend ) = @_;
    die "Invalid guest target\n"
      unless $release =~ /\A[0-9]+\.[0-9]+\z/
      && $arch =~ /\A(?:amd64|arm64)\z/;
    open my $fh, '<', 'sources/versions.tsv' or die "open versions: $!\n";
    my %versions;
    while (<$fh>) {
        chomp;
        my ( $key, $value ) = /\A([A-Za-z0-9._-]+)\t([0-9][A-Za-z0-9._-]*)\z/
          or die "Invalid version entry\n";
        die "Duplicate version key\n" if exists $versions{$key};
        $versions{$key} = $value;
    }
    close $fh or die "close versions: $!\n";
    my ( $version, $ghc, $cabal ) = @versions{qw(package ghc cabal-install)};
    die "Incomplete version inventory\n"
      unless $version && $version =~ /\A[0-9]{8}(?:p[1-9][0-9]*)?\z/ && $ghc && $cabal;
    if ( $stage eq 'package' ) {
        my ($track, $db) = $channel =~
          /\Asimplex-\Q$version\E-openbsd-\Q$release\E-(stable|current)-$arch-(sqlite|postgresql)\z/
          or die "Unexpected package variant\n";
        $release =~ s/\.//g;
        my $file = "simplex-openbsd-$version-obsd$release-$track-$arch-$db.tgz";
        return map { [ "packages/$_", $_ ] } ( $file, "$file.sha256" );
    }
    die "Invalid channel\n" unless $channel =~ /\A(?:stable|current)\z/;
    if ( $stage eq 'toolchain' ) {
        my $file = "toolchain-openbsd-$release-$channel-$arch-ghc-$ghc-cabal-install-$cabal.tar.gz";
        return map { [ "out/$_", $_ ] } ( $file, "$file.sha256" );
    }
    die "Invalid build variant\n"
      unless $stage eq 'build' && $backend =~ /\A(?:sqlite|postgresql|all)\z/;
    my @files;
    for my $db ( $backend eq 'all' ? qw(sqlite postgresql) : ($backend) ) {
        my $name = "simplex-$version-openbsd-$release-$channel-$arch-$db";
        my $prefix = $backend eq 'all' ? "$name/" : '';
        for my $file ( "$name.tar.gz", "$name-source.tar.gz", "$name.sha256" ) {
            push @files, [ "out/$name/$file", "$prefix$file" ];
        }
    }
    return @files;
}

sub drop_privileges {
    my ( $uid, $gid ) = @_;
    # setgid(2) leaves supplementary groups unchanged.
    $! = 0;
    $) = "$gid $gid";
    die "setgroups: $!\n" if $!;
    my $groups = POSIX::setgid($gid);
    die "setgid: $!\n" unless defined $groups && $groups == 0;
    my $user = POSIX::setuid($uid);
    die "setuid: $!\n" unless defined $user && $user == 0;
    my @effective = split ' ', $);
    die "Invalid export identity\n"
      unless $< == $uid && $> == $uid && POSIX::getgid() == $gid
      && @effective && !grep { $_ != $gid } @effective;
}

sub check_inventory {
    my ( $home, @files ) = @_;
    my %dirs;
    for my $asset (@files) {
        my ( $dir, @parts ) = split '/', $asset->[0];
        for my $part (@parts) {
            $dirs{$dir}{$part} = 1;
            $dir .= "/$part";
        }
    }
    for my $dir ( sort keys %dirs ) {
        my @st = lstat "$home/$dir";
        die "Invalid build inventory directory\n"
          unless @st && S_ISDIR( $st[2] ) && $st[4] == $>;
        opendir my $dh, "$home/$dir" or die "open inventory: $!\n";
        while ( defined( my $name = readdir $dh ) ) {
            next if $name eq '.' || $name eq '..';
            die "Unexpected build output\n" unless delete $dirs{$dir}{$name};
        }
        closedir $dh or die "close inventory: $!\n";
        die "Missing build output\n" if keys %{ $dirs{$dir} };
    }
}

sub copy_asset {
    my ( $home, $relative, $out ) = @_;
    my @parts = split '/', $relative;
    my $file = pop @parts;
    my $dir = $home;
    for my $part ( '', @parts ) {
        $dir .= "/$part" if length $part;
        my @st = lstat $dir;
        die "Invalid build directory\n"
          unless @st && S_ISDIR( $st[2] ) && $st[4] == $>;
    }
    my $path = "$dir/$file";
    my @st = lstat $path;
    die "Invalid build asset\n"
      unless @st && S_ISREG( $st[2] ) && $st[3] == 1 && $st[4] == $> && $st[7] > 0;
    sysopen my $in, $path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK
      or die "open asset: $!\n";
    my @actual = stat $in;
    die "Build asset changed before export\n"
      unless @actual && S_ISREG( $actual[2] ) && $actual[3] == 1
      && $actual[4] == $> && $actual[0] == $st[0] && $actual[1] == $st[1]
      && $actual[7] == $st[7];
    my $remaining = $st[7];
    while (1) {
        my $count = sysread $in, my $block, 65536;
        die "read asset: $!\n" unless defined $count;
        last unless $count;
        $remaining -= $count;
        die "Build asset grew during export\n" if $remaining < 0;
        print {$out} $block or die "write asset: $!\n";
    }
    close $in or die "close asset: $!\n";
    die "Short build asset\n" if $remaining;
    close $out or die "close export: $!\n";
}

sub run {
    die "Run inside the OpenBSD build guest\n" unless $^O eq 'openbsd' && $> == 0;
    my ( $uid, $gid, $home ) = ( getpwnam 'simplexbuild' )[ 2, 3, 7 ];
    die "Invalid build account\n"
      unless $uid && $gid && $home eq '/home/simplexbuild';
    my @st = lstat 'out';
    die "Expected protected output directory\n"
      unless @st && S_ISDIR( $st[2] ) && !$st[4] && !( $st[2] & 0022 );
    my @files = plan(@_);
    my %dirs;
    for my $entry (@files) {
        my $target = "out/$entry->[1]";
        if ( $entry->[1] =~ m{\A([^/]+)/} && !$dirs{$1}++ ) {
            mkdir "out/$1", 0755 or die "mkdir variant: $!\n";
        }
        sysopen my $fh, $target, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0644
          or die "create export: $!\n";
        push @$entry, $fh;
    }
    drop_privileges( $uid, $gid );
    check_inventory( $home, @files );
    copy_asset( $home, $_->[0], $_->[2] ) for @files;
}

1;
