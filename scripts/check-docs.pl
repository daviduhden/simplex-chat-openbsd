#!/usr/bin/perl
# Offline checks for this repository's Markdown documentation, agent
# instructions and mdoc manuals. It does not fetch external links.
use strict;
use warnings;
use utf8;
use Cwd            qw(abs_path);
use File::Basename qw(dirname basename);
use File::Find     qw(find);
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
sub find_files {
    my ( $dir, $pattern ) = @_;
    my @found;
    return @found unless -d $dir;
    find(
        {
            no_chdir => 1,
            wanted   => sub {
                push @found, $_
                  if -f $_ && !-l $_ && m{$pattern};
            }
        },
        $dir
    );
    return sort @found;
}

my @root_md   = sort grep { -f $_ } glob '*.md';
my @skills    = sort glob '.agents/skills/*/SKILL.md';
my @agents_md = find_files( 'agents', qr{\.md\z} );
my @docs_md   = find_files( 'docs',   qr{\.md\z} );
my @docs_all  = find_files( 'docs',   qr{./.} );
my @local_agents;
find(
    {
        no_chdir  => 1,
        preprocess => sub {
            return grep { $_ ne '.git' && $_ ne 'out' } @_;
        },
        wanted => sub {
            my $path = $File::Find::name;
            $path =~ s{\A\./}{};
            push @local_agents, $path
              if -f $_ && !-l $_ && basename($_) eq 'AGENTS.md';
        }
    },
    '.'
);
@local_agents = sort @local_agents;
my @pages = sort do {
    my %seen;
    grep { !$seen{$_}++ }
      @root_md, '.github/SECURITY.md', @agents_md, @docs_md, @skills,
      @local_agents;
};
my @guides = grep { $_ ne 'docs/README.md' } @docs_md;

my ( %body, %anchors, %links, %redirect, %versions );
my $count = 0;

sub internal {
    return $_[0] =~
      m{^(?:AGENTS\.md$|SKILLS\.md$|\.agents/|agents/|(?:.*/)?AGENTS\.md$)};
}
sub human_text {
    my ($path) = @_;
    return !internal($path)
      && ( $path =~ m{\.(?:md|example)\z} || $path =~ m{\Aman/} );
}

sub anchor {
    my $name = lc shift;
    $name =~ s/\[([^\]]+)\]\([^)]+\)/$1/g;
    $name =~ s/[^\pL\pN _-]//g;
    $name =~ tr/ /-/;
    return $name;
}
sub url_decode {
    my $value = shift // '';
    $value =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/ge;
    return $value;
}

# Check non-Markdown human files for agent-only instructions and installed
# documentation paths.
for my $file ( @docs_all, glob 'man/*.1' ) {
    next if $file =~ m{\.md\z} || $file !~ m{\.(?:example|pub)\z|^man/};
    next unless human_text($file);
    my $text = read_file($file);
    for my $line ( split /\n/, $text ) {
        problem( $file,
            'Unexpected internal instructions in a human document' )
          if $line =~
m{(?:\b(?:AGENTS|SKILLS?)\.md\b|\.agents/|(?<![\w.-])agents/|\bsubagents?\b)};
    }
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
        problem( $where,
            'Unexpected internal instructions in a human guide' )
          if !internal($file)
          && m{(?:\b(?:AGENTS|SKILLS?)\.md\b|\.agents/|(?<![\w.-])agents/|\bsubagents?\b)};
        while (
/`((?:scripts|sources|rc\.d|man|docs|patches|\.github|agents|\.agents)\/[\w.\/-]+)`/g
          )
        {
            my $path = $1;
            $path =~ s{/$}{};
            problem( $where, "Missing repository path $path" )
              unless -e $path;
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
        $fragment = url_decode($fragment) if defined $fragment;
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
        if ( ( $file eq 'README.md' || $file =~ m{\Adocs/} )
            && !internal($file)
            && $dest !~ m{\Adocs/}
            && $dest ne $file )
        {
            problem( $file,
                "Installed documentation link escapes docs/: $target" );
        }
        push @{ $links{$file} }, [ $dest, $fragment ];
    }
    while ( $text =~
m{https://github\.com/daviduhden/simplex-chat-openbsd/(?:blob|tree)/main/([^)#?\s"'>]+)}g
      )
    {
        my $path = $1;
        $path =~ s{%([0-9A-Fa-f]{2})}{chr(hex($1))}ge;
        problem( $file, "Missing repository target $path" )
          unless -e $path;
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
        if ( !exists $anchors{$dest} ) {
            problem( $file, "Link to unchecked Markdown page $dest" );
        }
        elsif ( !$anchors{$dest}{$fragment} ) {
            problem( $file, "Unknown section $dest#$fragment" );
        }
    }
    my ( $next, %seen ) = ($file);
    while ( exists $redirect{$next} ) {
        if ( $seen{$next}++ ) { problem( $file, 'Redirect loop' ); last }
        $next = $redirect{$next};
    }
}

# Agent entrypoints and skill contract.
my %required_skill_sections = map { $_ => 1 } qw(
  objective when-to-use prerequisites relevant-files procedure
  restrictions checks acceptance-criteria common-failures expected-result
);
for my $file (@skills) {
    my $name = basename( dirname($file) );
    problem( $file, 'Invalid skill name, description or front matter' )
      unless $name =~ /^[a-z0-9-]{1,64}$/
      && $body{$file} =~ /\A---\nname: \Q$name\E\ndescription: \S[^\n]*\n---\n/;
    for my $section ( sort keys %required_skill_sections ) {
        problem( $file, "Missing required section $section" )
          unless $anchors{$file}{$section};
    }
}
for my $file (@agents_md) {
    problem( $file, 'Missing level-one heading' )
      unless $body{$file} =~ /^# /m;
}

sub check_index {
    my ( $index, @paths ) = @_;
    my %listed = map { $_->[0] => 1 } @{ $links{$index} // [] };
    for my $path (@paths) {
        problem( $index, "Unlisted page $path" ) unless $listed{$path};
    }
}
check_index( 'docs/README.md', grep { $_ ne 'docs/README.md' } @docs_all );
check_index( 'agents/README.md', grep { $_ ne 'agents/README.md' } @agents_md );
check_index( 'SKILLS.md', sort( 'AGENTS.md', 'agents/README.md', @skills ) );
check_index( 'AGENTS.md', 'SKILLS.md', 'agents/README.md' );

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
    'agents/security-invariants.md' => [
        qr/`exec` or `error`/,
        qr/SIMPLEX_PRIVSEP/,
        qr/reap/i,
        qr/signing key/i,
    ],
    'agents/release-policy.md' => [
        qr/Validate amd64 first/,
        qr/non-emulated validation/i,
        qr/UTC/,
        qr/immutable/,
    ],
    'agents/github-actions.md' => [
        qr/workflow_dispatch/,
        qr/SIGNIFY_PACKAGE_KEY/,
        qr/diagnostic_toolchain/,
    ],
    'agents/subagent-coordination.md' => [
        qr/parallel subagents/,
        qr/disjoint/,
        qr/every subagent/,
    ],
    'agents/maintenance.md' => [ qr/check-docs\.pl/, qr/manuals and skills/ ],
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
my %manifest;
for my $key (qw(chat mq)) {
    my ($hash, $sha) = read_file("sources/$key.tsv") =~
      /^main\t([0-9a-f]{64})\t.*\/([0-9a-f]{40})$/m;
    $manifest{$key} = [ $hash, $sha ];
    my $file = 'docs/building/source-manifests.md';
    for my $value ( $sha, $hash, $versions{$key} ) {
        problem( $file, "Stale $key snapshot reference" )
          unless defined $value && index( $body{$file} // '', $value ) >= 0;
    }
}
for my $key (qw(chat mq ghc cabal-install openbsd-stable)) {
    my $v = $versions{$key};
    problem( 'README.md', "Missing $key version $v" )
      unless $body{'README.md'} =~ /(?<![\d.])\Q$v\E(?!\d|\.\d)/;
}
for my $file (
    'docs/building/toolchain.md',
    'docs/development/testing.md'
  )
{
    for my $key (qw(ghc cabal-install)) {
        problem( $file, "Missing current $key" )
          if index( $body{$file} // '', $versions{$key} ) < 0;
    }
}
my $toolchain_archive =
  "ghc-$versions{ghc}-cabal-install-$versions{'cabal-install'}";
problem( 'docs/building/toolchain.md', 'Missing current toolchain archive name' )
  unless index( $body{'docs/building/toolchain.md'} // '',
    $toolchain_archive ) >= 0;
my ($index_state) =
  read_file('sources/common.project') =~ /^index-state:\s*(\S+)\s*$/m;
problem( 'docs/development/testing.md',
    'Missing current Hackage index-state' )
  unless defined $index_state
  && index( $body{'docs/development/testing.md'} // '', $index_state ) >= 0;
my ($ho_hash, $ho_commit) = read_file('sources/mq.tsv') =~
  /^haskell-openbsd\t([0-9a-f]{64})\t\S+\/([0-9a-f]{40})$/m;
for my $file (
    'docs/architecture/openbsd-integration.md',
    'docs/security/privilege-matrix.md'
  )
{
    for my $value ( $ho_hash, $ho_commit, $versions{'haskell-openbsd'} ) {
        problem( $file, 'Stale haskell-openbsd reference' )
          unless defined $value
          && index( $body{$file} // '', $value ) >= 0;
    }
}
problem( 'docs/reference/supported-platforms.md',
    'Missing OpenBSD stable release' )
  unless index( $body{'docs/reference/supported-platforms.md'} // '',
    $versions{'openbsd-stable'} ) >= 0;
my $digest = sha256_hex( read_file('docs/simplex-openbsd-pkg.pub') );
problem( 'docs/getting-started/installation.md', 'Incorrect key fingerprint' )
  if index( $body{'docs/getting-started/installation.md'} // '', $digest ) < 0;
my ($publish_fingerprint) =
  read_file('scripts/publish.pl') =~ /my \$fingerprint\s*=\s*\x27([0-9a-f]{64})\x27/;
problem( 'scripts/publish.pl', 'Package key fingerprint differs from docs key' )
  unless defined $publish_fingerprint && $publish_fingerprint eq $digest;
my ($list) =
  read_file('scripts/publish.pl') =~ /my \@documentation = qw\((.*?)\);/s;
my @listed = sort grep { length } split /\s+/, $list // '';
my @files  =
  sort map { s{\Adocs/}{}r } grep { -f } @docs_all;
problem( 'scripts/publish.pl', 'Documentation allowlist differs from docs/' )
  unless "@listed" eq "@files";
my $publish_source = read_file('scripts/publish.pl');
while ( $publish_source =~ m{docs/([A-Za-z0-9_./-]+\.md)}g ) {
    problem( 'scripts/publish.pl', "Missing linked documentation docs/$1" )
      unless -f "docs/$1";
}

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
  qw(-a -l -m -n -d -s -y --ip --fqdn --sign-algorithm --accept-reports --confirm-migrations --disable-store-log --store-log --web-path --cn --database --pool-size --schema -d --log-level --skip-warnings --daily-stats --control-port --password --no-password --socks-proxy --own-domains --source-code --operator-website --hosting-type --maintenance --compact-log --table --yes --disable-web --host --hosting-country --operator-country --operator-name --hosting-name --server-country --server-name --usage-conditions --admin-contact --complaints-contact);
my %flags = (
    'simplex-chat' => [
        qw(-d -e -k -s -t -x -y --database --execute --server --time --yes-migrate --key --files-folder --temp-folder --schema-prefix --create-schema --pool-size --xftp-server --socks-proxy --socks-mode --host-mode --required-host-mode --smp-proxy --smp-proxy-fallback --smp-web-port --smp-web-port-servers --tcp-timeout --user-display-name --mute --chat-server-port --backup-directory --disable-backup --disable-vacuum --allow-instant-files --auto-accept-files --connections --create-bot-allow-files --create-bot-client-service --create-bot-display-name --device-name --execute-log --ha --headless --log-agent --log-file --log-hosts --log-level --log-tls-errors --maintenance --mark-read --max-chats --own-server-domains --queue-size --reactions --relay --relay-address-server --relay-checks-concurrency --relay-web-cors-file --relay-web-dir --relay-web-domain --relay-web-interval --relay-web-item-count --show-full-links --user-image-file)
    ],
    'smp-server' => [ @server ],
    'xftp-server' => [ @server, qw(-p -q --path --quota) ]
);
for my $name ( sort keys %flags ) {
    my %ok   = map { $_ => 1 } ( @shared, @{ $flags{$name} } );
    my $path = "man/$name.1";
    my $man  = read_file($path);
    problem( $path, 'Incorrect manual title' )
      unless $man =~ /^\.Dt \U\Q$name\E 1$/m;
    for my $heading (
        'NAME', 'SYNOPSIS', 'DESCRIPTION', 'OPTIONS', 'ENVIRONMENT',
        'FILES', 'EXIT STATUS', 'EXAMPLES', 'DIAGNOSTICS',
        'SECURITY CONSIDERATIONS', 'SEE ALSO', 'AUTHORS', 'CAVEATS'
      )
    {
        problem( $path, "Missing $heading" )
          unless $man =~ /^\.Sh \Q$heading\E$/m;
    }
    while ( $man =~ m{/usr/local/share/simplex/docs/([A-Za-z0-9_./-]+)}g ) {
        problem( $path, "Missing installed documentation docs/$1" )
          unless -f "docs/$1";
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
    my $admin_doc = $body{"docs/administration/$name.md"} // '';
    push @used, ( $admin_doc =~ /(?<![\w-])(--[a-z][a-z-]+)\b/g );
    for my $flag (@used) {
        problem( $path, "Unknown documented $name option $flag" )
          unless $ok{$flag};
    }
}
die "$errors documentation issue(s)\n" if $errors;
printf "Documentation checks passed (%d pages, %d links, %d skills).\n",
  scalar(@pages), $count, scalar(@skills);
