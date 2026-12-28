#!/usr/bin/perl
use strict;
use warnings;
use Digest::SHA;
use JSON::PP;
use File::Temp qw(tempdir);
use POSIX      qw(strftime);
use Time::Piece;

# Resolve both refs before touching any tracked inputs. Never refresh
# sources implicitly during preparation, compilation, or publication.
my $mode = shift // '';
die "Usage: $0 --refresh|--date|--next\n"
  unless !@ARGV && $mode =~ /\A--(?:refresh|date|next)\z/;

sub read_file {
    open my $fh, '<', $_[0] or die "$_[0]: $!\n";
    local $/;
    return scalar <$fh>;
}

sub output {
    open my $fh, '-|', @_ or die "$_[0]: $!\n";
    local $/;
    my $value = <$fh> // '';
    close $fh or die "@_ failed\n";
    chomp $value;
    $value =~ s/\n\z//;
    return $value;
}
my $date     = strftime( '%Y-%m-%d', gmtime );
my $revision = 0;
for ( split /\n/,
    output( qw(git ls-remote --refs --tags origin), "refs/tags/$date*" ) )
{
    next unless m{\trefs/tags/\Q$date\E(?:\.([1-9]\d*))?\z};
    my $n = $1 // 0;
    $revision = $n + 1 if $n >= $revision;
}
( my $version = $date ) =~ tr/-//d;
$version .= "p$revision" if $revision;
print "$version\n";
exit if $mode eq '--next';
die "Use main\n" unless output(qw(git branch --show-current)) eq 'main';
my %files;
my $versions = read_file('sources/versions.tsv');
$versions =~ s/^package\t.+$/package\t$version/m or die "No package version\n";

if ( $mode eq '--refresh' ) {
    my %repos = ( chat => 'simplex-chat', mq => 'simplexmq' );
    my ( %pins, %rows );
    my $epoch = 0;
    for my $key ( sort keys %repos ) {
        my $repo = "simplex-chat/$repos{$key}";
        my ($pin) = split /\s+/,
          output(
            qw(git ls-remote --exit-code),
            "https://github.com/$repo.git",
            'refs/heads/master'
          );
        my ( $sha, $time ) = split /\t/,
          output(
            'gh',                         'api',
            "repos/$repo/commits/master", '--jq',
            '[.sha,.commit.committer.date] | @tsv'
          );
        die "Inconsistent master for $repo\n"
          unless $pin =~ /^[a-f0-9]{40}$/ && $pin eq $sha;
        $pins{$key} = $pin;
        my $t = Time::Piece->strptime( $time, '%Y-%m-%dT%H:%M:%SZ' )->epoch;
        $epoch = $t if $t > $epoch;
        print "$repo master $sha $time\n";
    }
    my $tree = decode_json(
        output(
            'gh', 'api',
            "repos/simplex-chat/simplexmq/git/trees/$pins{mq}?recursive=1"
        )
    );
    die "Incomplete MQ tree\n" if $tree->{truncated};
    my %links = map { $_->{path} => $_->{sha} }
      grep { $_->{type} eq 'commit' } @{ $tree->{tree} };
    for my $key (qw(chat mq)) {
        my $root  = $key eq 'chat' ? 'simplexmq' : 'main';
        my %local = read_file("sources/$key.tsv") =~
m{^\Q$root\E/(cbits/[^\t]+)\t[0-9a-f]{64}\thttps://[^\n]+/([0-9a-f]{40})$}mg;
        die "Review $key MQ submodules and archive hashes before refreshing\n"
          unless keys(%links) == keys(%local)
          && !grep { ( $local{$_} // '' ) ne $links{$_} } keys %links;
    }
    $versions =~ s/^source-date-epoch\t.+$/source-date-epoch\t$epoch/m or die;
    for my $key ( sort keys %repos ) {
        my $dir  = tempdir( CLEANUP => 1 );
        my $base = "$repos{$key}-$pins{$key}";
        my $url =
"https://codeload.github.com/simplex-chat/$repos{$key}/tar.gz/$pins{$key}";
        output( qw(curl -fsSL --retry 3 -o), "$dir/src", $url );
        my $digest = Digest::SHA->new(256)->addfile("$dir/src")->hexdigest;
        my $cabal =
          output( qw(tar -xOzf), "$dir/src", "$base/$repos{$key}.cabal" );
        my ($v) = $cabal =~ /^version:\s*([0-9.]+)\s*$/mi
          or die "Missing version\n";
        $versions =~ s/^$key\t.+$/$key\t$v/m or die;
        $rows{$key} = "$digest\t$url";
        print "$key $v $digest\n";

        if ( $key eq 'chat' ) {
            my $project =
              output( qw(tar -xOzf), "$dir/src", "$base/cabal.project" );
            my ($project_mq) =
              $project =~
m{^\s*location:\s*https://github.com/simplex-chat/simplexmq(?:\.git)?\s+tag:\s*([0-9a-f]{40})\s*$}m;
            die "Missing SimpleXMQ pin in Chat cabal.project\n"
              unless defined $project_mq;
            if ( $project_mq ne $pins{mq} ) {
                print
"Chat cabal.project pins SimpleXMQ $project_mq; pairing latest SimpleXMQ $pins{mq} in manifests. Review API compatibility and record the override.\n";
            }
        }
    }
    for my $key ( sort keys %repos ) {
        my $path = "sources/$key.tsv";
        my $text = read_file($path);
        $text =~ s/^main\t.+$/main\t$rows{$key}/m or die;
        if ( $key eq 'chat' ) {
            $text =~ s/^simplexmq\t.+$/simplexmq\t$rows{mq}/m or die;
        }
        $files{$path} = $text;
    }
}
$files{'sources/versions.tsv'} = $versions;
for my $path ( sort keys %files ) {
    next if read_file($path) eq $files{$path};
    open my $out, '>', $path or die "$path: $!\n";
    print {$out} $files{$path} or die "$path: $!\n";
    close $out                 or die "$path: $!\n";
}
