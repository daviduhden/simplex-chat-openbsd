#!/usr/bin/perl
# Offline checks for this repository's Markdown subset and manual pages.
use strict;
use warnings;
use utf8;
use Cwd            qw(abs_path);
use File::Basename qw(dirname basename);
use FindBin        qw($RealBin);
use Digest::SHA    qw(sha256_hex);

chdir "$RealBin/.." or die "Repository root: $!\n";
my $root   = abs_path('.');
my $errors = 0;
sub problem { warn join( ': ', @_ ), "\n"; ++$errors }

sub read_file {
    my ($path) = @_;
    open my $fh, '<:encoding(UTF-8)', $path or die "$path: $!\n";
    local $/;
    return <$fh> // '';
}
my @skills = sort glob '.agents/skills/*/SKILL.md';
my @guides = sort glob 'docs/*.md';
my @pages  = ( glob('*.md'), '.github/SECURITY.md', @guides, @skills );
my ( %body, %anchors, %links, %redirect, %versions );
my $count = 0;

sub internal {
    return $_[0] =~ m{^(?:AGENTS\.md$|SKILLS\.md$|\.agents/|agents/)};
}

sub anchor {
    my $name = lc shift;
    $name =~ s/\[([^\]]+)\]\([^)]+\)/$1/g;
    $name =~ s/[^\pL\pN _-]//g;
    $name =~ tr/ /-/;
    return $name;
}
for my $file (@pages) {
    my $text = $body{$file} = read_file($file);
    my ( $fence, $level, $line, $headers, $columns ) = ( '', 0, 0, 0, 0 );
    my $need_separator = 0;
    my $prose          = '';
    for ( split /\n/, $text ) {
        ++$line;
        my $where = "$file:$line";
        if ($fence) {
            $fence = '' if /^\s*\Q$fence\E\s*$/;
            next;
        }
        if (/^\s*(`{3,}|~{3,})(.*)$/) {
            $fence = $1;
            problem( $where, 'Missing code block language' ) unless $2 =~ /\S/;
            next;
        }
        if (/^(#+)\s+(.+?)\s*$/) {
            my ( $depth, $title ) = ( length($1), $2 );
            problem( $where, 'Invalid heading level' )
              if $depth > 6 || $depth > $level + 1;
            ++$headers if $depth == 1;
            $level = $depth;
            my $slug   = anchor($title);
            my $id     = $slug;
            my $number = 0;
            $id = "$slug-" . ++$number while $anchors{$file}{$id};
            $anchors{$file}{$id} = 1;
        }
        if ($need_separator) {
            problem( $where, 'Missing table separator' )
              unless /^\|(?:\s*:?-+:?\s*\|)+\s*$/;
            $need_separator = 0;
        }
        if (/^\|/) {
            $need_separator = 1 unless $columns;
            my $row = $_;
            $row =~ s/`[^`]*`|\\\|//g;
            my $n = () = $row =~ /\|/g;
            problem( $where, 'Malformed table row' )
              if !/\|\s*$/ || ( $columns && $columns != $n );
            $columns = $n;
        }
        else { $columns = 0 }
        problem( $where, 'Unexpected internal instructions in a human guide' )
          if !internal($file)
          && /(?:\b(?:AGENTS|SKILLS?)\.md\b|\.agents\/skills\/)/;
        while (
/`((?:scripts|sources|rc\.d|man|docs|patches|\.github)\/[\w.\/-]+)`/g
          )
        {
            problem( $where, "Missing repository path $1" ) unless -e $1;
        }
        s/`[^`]*`//g;
        $prose .= "$_\n";
    }
    problem( $file, 'Missing table separator' ) if $need_separator;
    problem( $file, 'Unclosed code block' )     if $fence;
    problem( $file, 'Expected one top-level heading' ) unless $headers == 1;
    while ( $prose =~ /\[([^\]]*)\]\(([^)]*)\)/g ) {
        my $target = $2;
        next if $target =~ m{^(?:https?://|mailto:)};
        ++$count;
        my ( $path, $fragment ) = split /#/, $target, 2;
        my $from = dirname($file);
        my $dest = abs_path( length( $path // '' ) ? "$from/$path" : $file );
        unless ( length($target)
            && defined $dest
            && $dest =~ s{^\Q$root\E/}{}
            && -e $dest )
        {
            problem( $file, "Broken or unsafe link ($target)" );
            next;
        }
        problem( $file, "Human link to $dest" )
          if !internal($file) && internal($dest);
        problem( $file, 'Self-link without a section' )
          if $dest eq $file && !$fragment;
        push @{ $links{$file} }, [ $dest, $fragment ];
    }
    problem( $file, 'Unclosed Markdown link' ) if $prose =~ /\]\([^)\n]*$/m;

    # Ordinary backlinks are useful. A loop of redirect-only pages is not.
    if ( $prose =~
        /\A\s*#[^\n]+\n\s*(?:See |Moved to )?\[[^\]]+\]\([^)]+\)\.?\s*\z/
        && @{ $links{$file} // [] } == 1 )
    {
        $redirect{$file} = $links{$file}[0][0];
    }
}
for my $file (@pages) {
    for my $link ( @{ $links{$file} // [] } ) {
        my ( $dest, $fragment ) = @$link;
        next unless defined $fragment && $dest =~ /\.md$/;
        problem( $file, "Unknown section $dest#$fragment" )
          unless $anchors{$dest}{$fragment};
    }
    my ( $next, %seen ) = ($file);
    while ( exists $redirect{$next} ) {
        if ( $seen{$next}++ ) { problem( $file, 'Redirect loop' ); last }
        $next = $redirect{$next};
    }
}

sub indexed {
    my ( $index, @paths ) = @_;
    my %listed = map { $_->[0] => 1 } @{ $links{$index} // [] };
    for my $path (@paths) {
        problem( $index, "Unlisted page $path" ) unless $listed{$path};
    }
}
indexed( 'docs/README.md', grep { $_ ne 'docs/README.md' } @guides );
indexed( 'AGENTS.md',      'SKILLS.md' );
indexed( 'SKILLS.md',      'AGENTS.md', @skills );
problem( 'SKILLS.md', 'No repository skills' ) unless @skills;
for my $file (@skills) {
    my $name = basename( dirname($file) );
    problem( $file, 'Invalid skill name, description or front matter' )
      unless $name =~ /^[a-z0-9-]{1,64}$/
      && $body{$file} =~ /\A---\nname: \Q$name\E\ndescription: \S[^\n]*\n---\n/;
    problem( $file, 'Missing procedure or acceptance criteria' )
      unless $anchors{$file}{procedure}
      && $anchors{$file}{'acceptance-and-common-failures'};
}
my %policy = (
    'AGENTS.md' => [
        qr/workflow_dispatch/,
        qr/Validate amd64 first/,
        qr/non-emulated native validation/,
        qr/`exec` or `error`/,
        qr/UTC date/,
        qr/parallel subagents/,
        qr/manuals and skills/
    ],
    'SKILLS.md' =>
      [ qr/Documentation maintenance/, qr/every subagent/, qr/check-docs\.pl/ ],
    '.agents/skills/simplex-validation/SKILL.md' =>
      [ qr/Validate amd64 first/, qr/non-emulated native arm64 validation/, qr/Never compile/ ],
    '.agents/skills/simplex-distribution/SKILL.md' =>
      [ qr/workflow_dispatch/, qr/UTC YYYY-MM-DD/, qr/non-emulated validation/ ],
    '.agents/skills/simplex-confinement/SKILL.md' =>
      [qr/Reject `exec` and `error`/],
);
for my $file ( sort keys %policy ) {
    my $text = $body{$file} // '';
    $text =~ s/\s+/ /g;
    for my $rule ( @{ $policy{$file} } ) {
        problem( $file, "Missing policy marker $rule" ) unless $text =~ $rule;
    }
}
for ( split /\n/, read_file('sources/versions.tsv') ) {
    my ( $key, $value ) = split /\t/;
    $versions{$key} = $value;
}
for my $key (qw(chat mq)) {
    my ( $hash, $sha ) = read_file("sources/$key.tsv") =~
      /^main\t([0-9a-f]{64})\t.*\/([0-9a-f]{40})$/m;
    my $file = "docs/$key-update.md";
    for my $value ( $sha, $hash, $versions{$key} ) {
        problem( $file, "Stale $key snapshot reference" )
          unless defined $value && index( $body{$file}, $value ) >= 0;
    }
}
for my $key (qw(chat mq ghc cabal-install openbsd-stable)) {
    my $v = $versions{$key};
    problem( 'README.md', "Missing $key version $v" )
      unless $body{'README.md'} =~ /(?<![\d.])\Q$v\E(?!\d|\.\d)/;
}
for my $file ( 'docs/architecture.md', 'docs/toolchain.md',
    'docs/test-inventory.md' )
{
    for my $key (qw(ghc cabal-install)) {
        problem( $file, "Missing current $key" )
          if index( $body{$file}, $versions{$key} ) < 0;
    }
}
my $digest = sha256_hex( read_file('docs/simplex-openbsd-pkg.pub') );
problem( 'docs/packaging.md', 'Incorrect key fingerprint' )
  if index( $body{'docs/packaging.md'}, $digest ) < 0;
my ($publish_fingerprint) =
  read_file('scripts/publish.pl') =~ /my \$fingerprint\s*=\s*\x27([0-9a-f]{64})\x27/;
problem( 'scripts/publish.pl', 'Package key fingerprint differs from docs key' )
  unless defined $publish_fingerprint && $publish_fingerprint eq $digest;
my ($list) =
  read_file('scripts/publish.pl') =~ /my \@documentation = qw\((.*?)\);/s;
my @listed = sort grep { length } split /\s+/, $list // '';
my @files  = sort map  { basename($_) } grep { -f } glob 'docs/*';
problem( 'scripts/publish.pl', 'Documentation allowlist differs from docs/' )
  unless "@listed" eq "@files";

my ($usage)  = read_file('scripts/snapshot.pl') =~ /Usage: \$0 ([|a-z-]+)/;
my %snapshot = map { $_ => 1 } split /\|/, $usage // '';
for my $file (@pages) {
    while ( $body{$file} =~ m{scripts/snapshot\.pl\s+(--[a-z-]+)}g ) {
        problem( $file, "Unknown snapshot option $1" ) unless $snapshot{$1};
    }
}

# Public options reviewed against the pinned parsers. Recheck when refreshing.
my @shared = qw(-h -v --help --version);
my @server =
  qw(-a -l -n --ip --fqdn --sign-algorithm --accept-reports --confirm-migrations --disable-store-log --store-log --web-path --cn --database --pool-size --schema -d --log-level --skip-warnings);
my %flags = (
    'simplex-chat' => [
        qw(-d -e -k -s -t -x -y --database --execute --server --time --yes-migrate --key --files-folder --temp-folder --schema-prefix --create-schema --pool-size --xftp-server --socks-proxy --socks-mode --host-mode --required-host-mode --smp-proxy --smp-proxy-fallback --user-display-name --mute --chat-server-port)
    ],
    'smp-server' => [
        @server,
        qw(-m -s -y --yes --disable-web --daily-stats --password --no-password --control-port --own-domains --socks-proxy --source-code --operator-website --hosting-type --maintenance --compact-log --table)
    ],
    'xftp-server' => [ @server, qw(-p -q --path --quota) ]
);
for my $name ( sort keys %flags ) {
    my %ok   = map { $_ => 1 } ( @shared, @{ $flags{$name} } );
    my $path = "man/$name.1";
    my $man  = read_file($path);
    problem( $path, 'Incorrect manual title' )
      unless $man =~ /^\.Dt \U\Q$name\E 1$/m;
    for my $heading ( qw(NAME SYNOPSIS DESCRIPTION), 'SEE ALSO' ) {
        problem( $path, "Missing $heading" )
          unless $man =~ /^\.Sh \Q$heading\E$/m;
    }
    my @ends;
    while ( $man =~ /^\.(Bl|El|Bd|Ed)\b/gm ) {
        my $macro = $1;
        if ( $macro eq 'Bl' || $macro eq 'Bd' ) {
            push @ends, $macro eq 'Bl' ? 'El' : 'Ed';
        }
        elsif ( !@ends || pop(@ends) ne $macro ) {
            problem( $path, "Unmatched .$macro" );
        }
    }
    problem( $path, 'Unclosed mdoc block' ) if @ends;
    my @used = map { "-$_" } $man =~ /(?:^\.|\s)Fl ([-\w]+)/gm;
    push @used,
      ( $body{"docs/$name.md"} // '' ) =~ /(?<![\w-])(--[a-z][a-z-]+)\b/g;
    for my $flag (@used) {
        problem( $path, "Unknown documented $name option $flag" )
          unless $ok{$flag};
    }
}
die "$errors documentation issue(s)\n" if $errors;
printf "Documentation checks passed (%d pages, %d links, %d skills).\n",
  scalar(@pages), $count, scalar(@skills);
