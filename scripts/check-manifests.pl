#!/usr/bin/perl
use strict;
use warnings;
use Digest::SHA;
use File::Basename qw(dirname);
use File::Spec;
use FindBin qw($RealBin);

# Read-only validation of repository manifests, versions, bootstrap plans,
# package lists, project settings, and patch-series invariants. This catches
# manifest drift before downloads or native builds are started.

$ENV{LC_ALL} = 'C';
my $project = dirname($RealBin);
chdir $project or die "chdir $project: $!\n";

sub read_lines {
    my ($path) = @_;
    open my $fh, '<:raw', $path or die "open $path: $!\n";
    my @lines = <$fh>;
    close $fh or die "close $path: $!\n";
    chomp @lines;
    return @lines;
}

my %versions;
my %seen_versions;
for my $line ( read_lines('sources/versions.tsv') ) {
    die "Invalid versions.tsv line: $line\n"
      unless $line =~
      /\A([A-Za-z0-9][A-Za-z0-9._-]*)\t([0-9][A-Za-z0-9._-]*)\z/;
    die "Duplicate versions.tsv key: $1\n" if $seen_versions{$1}++;
    $versions{$1} = $2;
}
for my $key (
    qw(chat mq package ghc ghc-bootstrap cabal-install openbsd-stable source-date-epoch haskell-openbsd)
  )
{
    die "Missing versions.tsv key: $key\n" unless defined $versions{$key};
}
die "Invalid source-date-epoch in versions.tsv\n"
  unless $versions{'source-date-epoch'} =~ /\A[0-9]+\z/
  && $versions{'source-date-epoch'} <= 2147483647;
die "Invalid haskell-openbsd version in versions.tsv\n"
  unless $versions{'haskell-openbsd'} =~ /\A[0-9]+\.[0-9]+\.[0-9]+\z/;

my @source_files = qw(
  sources/chat.tsv
  sources/mq.tsv
  sources/postgresql.tsv
  sources/ghc.tsv
  sources/cabal-install.tsv
  sources/bootstrap.tsv
);
my %records;

for my $file (@source_files) {
    my %destinations;
    for my $line ( read_lines($file) ) {
        my ( $target, $digest, $url, @extra ) = split /\t/, $line, -1;
        die "Invalid manifest record in $file: $line\n"
          unless !@extra
          && defined $url
          && defined $target
          && $target =~ m{\A[A-Za-z0-9][A-Za-z0-9._+/\-]*\z}
          && $target !~ m{(?:^|/)\.{1,2}(?:/|$)|//|/$}
          && defined $digest
          && $digest =~ /\A[0-9a-f]{64}\z/;
        die "Duplicate destination $target in $file\n"
          if $destinations{$target}++;
        my $valid_url;
        if ( $file =~ m{\Asources/(?:chat|mq|postgresql)\.tsv\z} ) {
            $valid_url =
              $url =~
m{\Ahttps://codeload\.github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/tar\.gz/[0-9a-f]{40}\z}
              || $url =~
m{\Ahttps://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*\.tar\.gz\z}
              || ( $target =~ /\.cabal\z/
                && $url =~
m{\Ahttps://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*/revision/[0-9]+\.cabal\z}
              );
        }
        elsif ( $file eq 'sources/ghc.tsv' ) {
            $valid_url =
              $url =~
m{\Ahttps://downloads\.haskell\.org/ghc/[0-9]+\.[0-9]+\.[0-9]+/ghc-[0-9.]+-(?:src|testsuite)\.tar\.xz\z};
        }
        elsif ( $file eq 'sources/cabal-install.tsv' ) {
            $valid_url =
              $url =~
m{\Ahttps://codeload\.github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/tar\.gz/[0-9a-f]{40}\z};
        }
        else {
            $valid_url =
              $url =~
m{\Ahttps://hackage\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*/(?:[A-Za-z0-9.-]+-[0-9][0-9.]*\.tar\.gz|revision/[0-9]+\.cabal)\z}
              || $url =~
m{\Ahttps://hackage-content\.haskell\.org/package/[A-Za-z0-9.-]+-[0-9][0-9.]*\.tar\.gz\z};
        }
        die "Invalid source URL in $file: $url\n" unless $valid_url;
        $records{$file}{$target} = [ $digest, $url ];
    }
}

die "Missing haskell-openbsd pin in sources/chat.tsv\n"
  unless exists $records{'sources/chat.tsv'}{'haskell-openbsd'};
die "Missing haskell-openbsd pin in sources/mq.tsv\n"
  unless exists $records{'sources/mq.tsv'}{'haskell-openbsd'};
for my $file (qw(sources/chat.tsv sources/mq.tsv)) {
    die "Missing main record in $file\n"
      unless exists $records{$file}{'main'};
}

# Destinations shared by Chat and standalone MQ must pin identical bytes and
# URLs; the PostgreSQL overlay must not collide with base profile records.
for my $pair ( [ 'sources/chat.tsv', 'sources/mq.tsv' ] ) {
    my ( $left, $right ) = @$pair;
    for my $target ( sort keys %{ $records{$left} } ) {
        next if $target eq 'main';    # each profile has its own main archive
        next unless exists $records{$right}{$target};
        die "Conflicting shared destination $target between $left and $right\n"
          unless $records{$left}{$target}[0] eq $records{$right}{$target}[0]
          && $records{$left}{$target}[1] eq $records{$right}{$target}[1];
    }
}
for my $overlay_target ( sort keys %{ $records{'sources/postgresql.tsv'} } ) {
    for my $base ( 'sources/chat.tsv', 'sources/mq.tsv' ) {
        die "PostgreSQL overlay conflicts with $base at $overlay_target\n"
          if exists $records{$base}{$overlay_target};
    }
}

# Toolchain metadata is cross-checked against versions.tsv and source pins.
my %toolchain_metadata;
for my $line ( read_lines('sources/toolchain.tsv') ) {
    my @fields = split /\t/, $line, -1;
    die "Invalid toolchain metadata record: $line\n"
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
for my $key (
    qw(ghc cabal-install bootstrap-ghc openbsd-ports-stable openbsd-ports-current)
  )
{
    die "Missing toolchain.tsv record: $key\n"
      unless exists $toolchain_metadata{$key};
}
die "toolchain.tsv GHC version disagrees with versions.tsv\n"
  unless $toolchain_metadata{ghc}[1] eq $versions{ghc};
die "toolchain.tsv GHC digest disagrees with sources/ghc.tsv\n"
  unless $toolchain_metadata{ghc}[2] eq $records{'sources/ghc.tsv'}{ghc}[0];
die "toolchain.tsv cabal-install version disagrees with versions.tsv\n"
  unless $toolchain_metadata{'cabal-install'}[1] eq $versions{'cabal-install'};
my ($cabal_commit) =
  $records{'sources/cabal-install.tsv'}{'cabal-install'}[1] =~
  m{/([0-9a-f]{40})\z};
die "cabal-install source URL is not pinned to a commit\n"
  unless defined $cabal_commit
  && $toolchain_metadata{'cabal-install'}[2] eq $cabal_commit;
die "toolchain.tsv bootstrap GHC version disagrees with versions.tsv\n"
  unless $toolchain_metadata{'bootstrap-ghc'}[1] eq $versions{'ghc-bootstrap'};
die "toolchain.tsv bootstrap GHC commit disagrees with stable ports pin\n"
  unless $toolchain_metadata{'bootstrap-ghc'}[2] eq
  'openbsd-ports:' . $toolchain_metadata{'openbsd-ports-stable'}[2] . '/lang/ghc';
die "toolchain.tsv OpenBSD release disagrees with versions.tsv\n"
  unless $toolchain_metadata{'openbsd-ports-stable'}[1] eq
  $versions{'openbsd-stable'};

require JSON::PP;
my $json = JSON::PP->new;
open my $plan_fh, '<:raw', 'sources/cabal-install.openbsd.json'
  or die "open sources/cabal-install.openbsd.json: $!\n";
my $cabal_plan = $json->decode( do { local $/; <$plan_fh> // '' } );
close $plan_fh or die "close sources/cabal-install.openbsd.json: $!\n";
die "Invalid sources/cabal-install.openbsd.json dependencies\n"
  unless ref $cabal_plan eq 'HASH'
  && ref $cabal_plan->{dependencies} eq 'ARRAY';

open my $xftp_lock_fh, '<:raw', 'sources/xftp-web.lock.json'
  or die "open sources/xftp-web.lock.json: $!\n";
my $xftp_lock = $json->decode( do { local $/; <$xftp_lock_fh> // '' } );
close $xftp_lock_fh or die "close sources/xftp-web.lock.json: $!\n";
die "Invalid sources/xftp-web.lock.json\n"
  unless ref $xftp_lock eq 'HASH'
  && ( $xftp_lock->{name} // '' ) eq '@simplex-chat/xftp-web'
  && ( $xftp_lock->{lockfileVersion} // 0 ) == 3
  && ref $xftp_lock->{packages} eq 'HASH'
  && ref $xftp_lock->{packages}{''} eq 'HASH'
  && ref $xftp_lock->{packages}{''}{dependencies} eq 'HASH'
  && ref $xftp_lock->{packages}{''}{devDependencies} eq 'HASH';
my %plan_bootstrap;
my %local_components = (
    'Cabal-syntax'         => 'lib:Cabal-syntax',
    'Cabal'                => 'lib:Cabal',
    'Cabal-hooks'          => 'lib:Cabal-hooks',
    'cabal-install-solver' => 'lib:cabal-install-solver',
    'cabal-install'        => 'lib:cabal-install',
);

for my $dep ( @{ $cabal_plan->{dependencies} } ) {
    die "Invalid bootstrap dependency source in cabal-install.openbsd.json\n"
      unless ref $dep eq 'HASH'
      && ( $dep->{source} // '' ) =~ /\A(?:hackage|local)\z/;
    die "Invalid bootstrap dependency package in cabal-install.openbsd.json\n"
      unless ( $dep->{package} // '' ) =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/;
    die "Invalid bootstrap dependency version in cabal-install.openbsd.json\n"
      unless ( $dep->{version} // '' ) =~ /\A[0-9][A-Za-z0-9._-]*\z/;
    if ( $dep->{source} eq 'hackage' ) {
        die "Invalid Hackage digest in cabal-install.openbsd.json\n"
          unless ( $dep->{src_sha256} // '' ) =~ /\A[0-9a-f]{64}\z/
          && ( $dep->{cabal_sha256} // '' )   =~ /\A[0-9a-f]{64}\z/;
        my $tar   = "cabal-install/$dep->{package}-$dep->{version}.tar.gz";
        my $cabal = "cabal-install/$dep->{package}.cabal";
        die "Missing $tar in sources/bootstrap.tsv\n"
          unless exists $records{'sources/bootstrap.tsv'}{$tar};
        die "Digest mismatch for $tar in sources/bootstrap.tsv\n"
          unless $records{'sources/bootstrap.tsv'}{$tar}[0] eq
          $dep->{src_sha256};
        die "Missing $cabal in sources/bootstrap.tsv\n"
          unless exists $records{'sources/bootstrap.tsv'}{$cabal};
        die "Digest mismatch for $cabal in sources/bootstrap.tsv\n"
          unless $records{'sources/bootstrap.tsv'}{$cabal}[0] eq
          $dep->{cabal_sha256};
        die "Invalid Hackage revision in cabal-install.openbsd.json\n"
          unless ( $dep->{revision} // '' ) =~ /\A[0-9]+\z/;
        my ( undef, $tar_url ) = @{ $records{'sources/bootstrap.tsv'}{$tar} };
        die "Bootstrap tarball URL disagrees with plan for $dep->{package}\n"
          unless $tar_url =~
m{\Ahttps://hackage\.haskell\.org/package/\Q$dep->{package}-$dep->{version}\E/\Q$dep->{package}-$dep->{version}\E\.tar\.gz\z};
        my ( undef, $cabal_url ) =
          @{ $records{'sources/bootstrap.tsv'}{$cabal} };
        die "Bootstrap revision URL disagrees with plan for $dep->{package}\n"
          unless $cabal_url =~
m{\Ahttps://hackage\.haskell\.org/package/\Q$dep->{package}-$dep->{version}\E/revision/\Q$dep->{revision}\E\.cabal\z};
        $plan_bootstrap{$tar}   = 1;
        $plan_bootstrap{$cabal} = 1;
    }
    else {
        die "Unexpected local bootstrap component for $dep->{package}\n"
          unless exists $local_components{ $dep->{package} }
          && ( $dep->{component} // '' ) =~ /\A(?:lib|exe):[A-Za-z0-9_.-]+\z/;
    }
}
for my $target ( keys %{ $records{'sources/bootstrap.tsv'} } ) {
    next unless index( $target, 'cabal-install/' ) == 0;
    die "Unexpected record $target in sources/bootstrap.tsv\n"
      unless $plan_bootstrap{$target};
}

# Hadrian and cabal-install bootstrap records must form complete tarball and
# Cabal-revision pairs; the full plan comparison happens during source
# preparation, but an accidental manifest edit should fail static validation.
for my $prefix (qw(hadrian cabal-install)) {
    my ( %tarballs, %cabals );
    for my $target ( sort keys %{ $records{'sources/bootstrap.tsv'} } ) {
        next unless $target =~ m{\A\Q$prefix\E/(.+)\z};
        my $name = $1;
        if ( $name =~ /\A(.+)-([0-9]+(?:\.[0-9]+)*)\.tar\.gz\z/ ) {
            die "Duplicate $prefix bootstrap tarball for $1\n"
              if $tarballs{$1}++;
        }
        elsif ( $name =~ /\A([A-Za-z0-9][A-Za-z0-9._-]*)\.cabal\z/ ) {
            die "Duplicate $prefix bootstrap Cabal file for $1\n"
              if $cabals{$1}++;
        }
        else {
            die
"Invalid $prefix bootstrap destination in sources/bootstrap.tsv: $name\n";
        }
    }
    for my $pkg ( sort keys %tarballs ) {
        die "Missing $prefix/$pkg.cabal companion in sources/bootstrap.tsv\n"
          unless $cabals{$pkg};
    }
    for my $pkg ( sort keys %cabals ) {
        die
"Missing $prefix tarball companion for $pkg in sources/bootstrap.tsv\n"
          unless $tarballs{$pkg};
    }
}

# Package selection and project flags must keep SQLite and PostgreSQL variants
# strictly separated; PostgreSQL package paths must never enter a SQLite list.
my @pg_packages = qw(
  postgresql-libpq/postgresql-libpq.cabal
  postgresql-libpq-pkgconfig/postgresql-libpq-pkgconfig.cabal
  postgresql-simple/postgresql-simple.cabal
  raw-strings-qq/raw-strings-qq.cabal
);
for my $profile (qw(chat mq)) {
    my %lists;
    for my $suffix ( '', '.postgresql' ) {
        my $path = "sources/$profile$suffix.packages";
        my @packages;
        my %seen;
        for my $line ( read_lines($path) ) {
            die "Invalid Cabal package path in $path: $line\n"
              unless $line =~ m{\A[A-Za-z0-9][A-Za-z0-9._+/\-]*\z}
              && $line     =~ /\.cabal\z/
              && $line     !~ m{(?:^|/)\.{1,2}(?:/|$)|//|/$};
            die "Duplicate Cabal package in $path: $line\n" if $seen{$line}++;
            push @packages, $line;
        }
        die "Empty Cabal package list: $path\n" unless @packages;
        $lists{$suffix} = \@packages;
    }
    my %base = map { $_ => 1 } @{ $lists{''} };
    my %pg   = map { $_ => 1 } @{ $lists{'.postgresql'} };
    for my $pkg (@pg_packages) {
        die
"PostgreSQL package $pkg is missing from sources/$profile.postgresql.packages\n"
          unless $pg{$pkg};
        die
"PostgreSQL package $pkg must not appear in sources/$profile.packages\n"
          if $base{$pkg};
    }
    for my $pkg ('haskell-openbsd/openbsd.cabal') {
        die
"OpenBSD binding package $pkg is missing from sources/$profile.packages\n"
          unless $base{$pkg};
        die
"OpenBSD binding package $pkg is missing from sources/$profile.postgresql.packages\n"
          unless $pg{$pkg};
    }
    my @sqlcipher = qw(
      direct-sqlcipher/direct-sqlcipher.cabal
      sqlcipher-simple/sqlcipher-simple.cabal
    );
    if ( $profile eq 'mq' || $profile eq 'chat' ) {
        for my $pkg (@sqlcipher) {
            die
"SQLCipher package $pkg is missing from sources/$profile.packages\n"
              unless $base{$pkg};
        }
    }
    if ( $profile eq 'mq' ) {
        for my $pkg (@sqlcipher) {
            die "Server PostgreSQL package list must retain $pkg\n"
              unless $pg{$pkg};
        }
    }
    else {
        for my $pkg (@sqlcipher) {
            die "Chat PostgreSQL package list must exclude $pkg\n"
              if $pg{$pkg};
        }
    }
    for my $path ( "sources/$profile.project",
        "sources/$profile.postgresql.project" )
    {
        my $text = join "\n", read_lines($path);
        for my $line ( split /\n/, $text ) {
            next if $line =~ /^\s*--/;
            die "Remote project directive in $path: $line\n"
              if $line =~
              /^\s*(?:source-repository-package|repository|import)\b/i;
            die "allow-newer must remain disabled in $path\n"
              if $line =~ /^\s*allow-newer\b/i;
        }
        if ( $path =~ /postgresql\.project\z/ ) {
            die "PostgreSQL project $path does not enable libpq pkg-config\n"
              unless $text =~ /^\s*flags:\s*\+use-pkg-config\s*$/m;
        }
    }
    my $chat_project = join "\n",
      grep { !/^\s*--/ } read_lines("sources/$profile.project");
    my $pg_project = join "\n",
      grep { !/^\s*--/ } read_lines("sources/$profile.postgresql.project");
    if ( $profile eq 'chat' ) {
        die "SQLite Chat project must disable client_postgres\n"
          unless $chat_project =~ /\s-client_postgres\b/;
        die "PostgreSQL Chat project must enable client_postgres\n"
          unless $pg_project =~ /\s\+client_postgres\b/;
    }
    else {
        die "SQLite server project must disable server_postgres\n"
          unless $chat_project =~ /\s-server_postgres\b/;
        die "Server PostgreSQL project must enable server_postgres\n"
          unless $pg_project =~ /\s\+server_postgres\b/;
    }
}
my $common_project = join "\n", read_lines('sources/common.project');
die "sources/common.project must enable +openbsd80 for package openbsd\n"
  unless $common_project =~ /^package openbsd\s*\n\s+flags:\s*\+openbsd80\s*$/m;
die "sources/common.project must pin a dated Hackage index-state\n"
  unless $common_project =~
  /^index-state:\s*[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\s*$/m;
my ($haskell_openbsd_series) = $versions{'haskell-openbsd'} =~ /\A([0-9]+\.[0-9]+)\.[0-9]+\z/;
for my $profile (qw(chat mq)) {
    my $group = $profile eq 'chat' ? 'simplexmq' : 'main';
    my $cabal = join "\n", read_lines("patches/$profile/$group/patch-simplexmq_cabal");
    die "simplexmq Cabal patch must constrain openbsd $haskell_openbsd_series.*\n"
      unless $cabal =~ /openbsd ==\Q$haskell_openbsd_series\E\.\*/;
}
for my $line ( split /\n/, $common_project ) {
    next if $line =~ /^\s*--/;
    die "Remote project directive in sources/common.project: $line\n"
      if $line =~ /^\s*(?:source-repository-package|repository|import)\b/i;
    die "allow-newer must remain disabled in sources/common.project\n"
      if $line =~ /^\s*allow-newer\b/i;
}

# Verify the two vendored/standalone MQ patch series differ only by the
# documented hunk line offsets; an accidental content change must fail.
sub normalize_hunks {
    my ($content) = @_;
    $content =~ s/^@@[^\n]*$/@@/mg;
    return $content;
}
my $diff_output = '';
{
    open my $pipe, '-|', 'diff', '-rq', 'patches/chat/simplexmq',
      'patches/mq/main'
      or die "start diff: $!\n";
    local $/;
    $diff_output = <$pipe> // '';
    close $pipe;
    my $status = $? >> 8;
    die "diff failed internally (status $status)\n" if $status > 1;
}
my @diff = split /\n/, $diff_output;
for my $line (@diff) {
    next unless length $line;
    if ( $line =~
m{^Files \Qpatches/chat/simplexmq/\E([^ ]+) and \Qpatches/mq/main/\E\1 differ\z}
      )
    {
        my $name = $1;
        die
"Unexpected divergence between vendored and standalone patch series: $line\n"
          unless $name eq 'patch-simplexmq_cabal';
        my $left =
          join( "\n", read_lines("patches/chat/simplexmq/$name") ) . "\n";
        my $right = join( "\n", read_lines("patches/mq/main/$name") ) . "\n";
        die "Vendored and standalone $name differ beyond hunk line offsets\n"
          unless normalize_hunks($left) eq normalize_hunks($right);
    }
    elsif ( $line =~ m{^Only in patches/chat/simplexmq: (.+)$} ) {
        die "Unexpected file only in vendored patch series: $1\n";
    }
    elsif ( $line =~ m{^Only in patches/mq/main: (.+)$} ) {
        die "Unexpected file only in standalone patch series: $1\n"
          unless $1 eq 'patch-cabal_project';
    }
    else {
        die "Unexpected diff output: $line\n";
    }
}

# The shared haskell-openbsd patch group must remain identical in both profiles.
{
    my @chat_files = sort grep { -f } glob 'patches/chat/haskell-openbsd/*';
    my @mq_files   = sort grep { -f } glob 'patches/mq/haskell-openbsd/*';
    die "haskell-openbsd patch groups differ in file count\n"
      unless @chat_files == @mq_files;
    for my $i ( 0 .. $#chat_files ) {
        my ($chat_name) = $chat_files[$i] =~ m{([^/]+)\z};
        my ($mq_name)   = $mq_files[$i]   =~ m{([^/]+)\z};
        die "haskell-openbsd patch file names differ: $chat_name / $mq_name\n"
          unless $chat_name eq $mq_name;
        open my $cf, '<:raw', $chat_files[$i]
          or die "open $chat_files[$i]: $!\n";
        open my $mf, '<:raw', $mq_files[$i] or die "open $mq_files[$i]: $!\n";
        local $/;
        my $cc = <$cf> // '';
        my $mc = <$mf> // '';
        close $cf or die "close $chat_files[$i]: $!\n";
        close $mf or die "close $mq_files[$i]: $!\n";
        die "haskell-openbsd patch differs between profiles: $chat_name\n"
          unless $cc eq $mc;
    }
}

# Shared dependency patch groups and configure headers must remain byte-identical
# in both profiles so generated builds cannot drift.
my %shared_group_files = (
    'direct-sqlcipher' => [qw(patch-direct-sqlcipher_cabal)],
    entropy            => [qw(patch-entropy_cabal)],
    network            => [qw(HsNetworkConfig.h patch-network_cabal)],
    'unix-time'        => [qw(UnixTimeConfig.h patch-cbits_conv_c patch-unix-time_cabal)],
    warp               => [qw(patch-warp_cabal)],
);
for my $group ( sort keys %shared_group_files ) {
    my @expected = sort @{ $shared_group_files{$group} };
    my @chat_files = sort grep { -f } glob "patches/chat/$group/*";
    my @mq_files   = sort grep { -f } glob "patches/mq/$group/*";
    my @chat_names = map { s{.*/}{}r } @chat_files;
    my @mq_names   = map { s{.*/}{}r } @mq_files;
    die "Unexpected chat/$group patch files: @chat_names\n"
      unless "@chat_names" eq "@expected";
    die "Unexpected mq/$group patch files: @mq_names\n"
      unless "@mq_names" eq "@expected";
    for my $i ( 0 .. $#chat_files ) {
        open my $cf, '<:raw', $chat_files[$i]
          or die "open $chat_files[$i]: $!\n";
        open my $mf, '<:raw', $mq_files[$i] or die "open $mq_files[$i]: $!\n";
        local $/;
        my $cc = <$cf> // '';
        my $mc = <$mf> // '';
        close $cf or die "close $chat_files[$i]: $!\n";
        close $mf or die "close $mq_files[$i]: $!\n";
        die "Shared $group patch differs between profiles: $chat_names[$i]\n"
          unless $cc eq $mc;
    }
}

# Every patch must have a description preamble and Index header, no CRLF, and
# no trailing whitespace on added lines. Hunk replay verifies exact context.
my @patch_groups = grep { -d } glob 'patches/*/*';
for my $file (
    sort grep { -f }
    map       { glob "$_/*" }
    @patch_groups
  )
{
    next unless $file =~ m{/patch-[^/]+\z} || $file =~ m{/[A-Za-z]+Config\.h\z};
    open my $fh, '<:raw', $file or die "open $file: $!\n";
    local $/;
    my $content = <$fh> // '';
    close $fh or die "close $file: $!\n";
    die "CRLF line ending in $file\n" if $content =~ /\r/;
    die "Trailing whitespace on added line in $file\n"
      if $content =~ /^\+[^\n]*[ \t]+\n/m;

    if ( $file =~ m{/patch-} ) {
        die "Missing Index header in $file\n"
          unless $content =~ /^Index: .+\n/m;
        my $before = index( $content, 'Index: ' );
        die "Missing patch preamble in $file\n" unless $before > 0;
    }
}

# Keep version references in user-facing security documentation synchronized.
open my $security_fh, '<:raw', '.github/SECURITY.md'
  or die "open .github/SECURITY.md: $!\n";
my $security = do { local $/; <$security_fh> // '' };
close $security_fh or die "close .github/SECURITY.md: $!\n";
for my $profile (qw(chat mq)) {
    die "Missing $profile version in security policy\n"
      unless $security =~ /\b\Q$versions{$profile}\E\b/;
}
die "Invalid package version\n"
  unless $versions{package} =~ /\A[0-9]{8}(?:p[1-9][0-9]*)?\z/;

print "Manifest and repository consistency checks passed.\n";
