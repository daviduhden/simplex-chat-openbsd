#!/usr/bin/perl
use strict;
use warnings;
use Digest::SHA;
use File::Basename qw(dirname);
use File::Spec;
use File::Temp qw(tempfile);
use FindBin    qw($RealBin);
use JSON::PP;
use POSIX qw(strftime);

# Generate a deterministic CycloneDX JSON inventory for one OpenBSD storage
# variant from pinned source manifests and the resolved Cabal plans. The file
# records source-level provenance, not a legal review or build attestation.

my ( $output, $backend, $label, $chat_plan, $mq_plan ) = @ARGV;
die "Usage: $0 OUTPUT BACKEND ARTIFACT_NAME CHAT_PLAN MQ_PLAN\n"
  unless @ARGV == 5
  && $backend =~ /\A(?:sqlite|postgresql)\z/
  && length $label
  && length $output
  && length $chat_plan
  && length $mq_plan;

$ENV{LC_ALL} = 'C';
$_ = File::Spec->rel2abs($_) for ( $output, $chat_plan, $mq_plan );
my $project = dirname($RealBin);
chdir $project or die "chdir $project: $!\n";

sub read_all {
    my ($path) = @_;
    open my $fh, '<:raw', $path or die "open $path: $!\n";
    local $/;
    my $content = <$fh>;
    close $fh or die "close $path: $!\n";
    return defined $content ? $content : '';
}

my %versions;
for my $line ( split /\n/, read_all('sources/versions.tsv') ) {
    next unless length $line;
    my ( $key, $value, @extra ) = split /\t/, $line, -1;
    die "Invalid sources/versions.tsv record\n"
      unless !@extra
      && defined $value
      && $key   =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/
      && $value =~ /\A[0-9][A-Za-z0-9._-]*\z/;
    die "Duplicate sources/versions.tsv key: $key\n" if exists $versions{$key};
    $versions{$key} = $value;
}
for my $key (qw(chat mq package ghc cabal-install source-date-epoch)) {
    die "Missing $key in sources/versions.tsv\n" unless defined $versions{$key};
}
my $epoch = $ENV{SOURCE_DATE_EPOCH} // $versions{'source-date-epoch'};
die "SOURCE_DATE_EPOCH must be a non-negative decimal integer\n"
  unless $epoch =~ /\A[0-9]+\z/ && $epoch <= 2147483647;
my $timestamp = strftime( '%Y-%m-%dT%H:%M:%SZ', gmtime($epoch) );

my @components;
my %bom_refs;

sub parse_version_from_target {
    my ($target) = @_;
    my $base = $target;
    $base              =~ s{.*/}{};
    $base              =~ s/\.(?:tar\.gz|tar\.xz|cabal)\z//;
    return $1 if $base =~ /-([0-9]+(?:\.[0-9]+)+[A-Za-z0-9._-]*)\z/;
    return '';
}

for my $manifest (
    'sources/chat.tsv',
    'sources/mq.tsv',
    ( $backend eq 'postgresql' ? 'sources/postgresql.tsv' : () ),
    'sources/ghc.tsv',
    'sources/cabal-install.tsv',
    'sources/bootstrap.tsv'
  )
{
    my $n = 0;
    for my $line ( split /\n/, read_all($manifest) ) {
        next unless length $line;
        my ( $target, $digest, $url, @extra ) = split /\t/, $line, -1;
        die "Invalid source record in $manifest\n"
          unless !@extra
          && defined $url
          && defined $target
          && $target =~ m{\A[A-Za-z0-9][A-Za-z0-9._+/\-]*\z}
          && $target !~ m{(?:^|/)\.{1,2}(?:/|$)|//|/$}
          && defined $digest
          && $digest =~ /\A[0-9a-f]{64}\z/;
        my $ref       = "source:$manifest:" . $n++;
        my $version   = parse_version_from_target($target);
        my %component = (
            type               => 'file',
            'bom-ref'          => $ref,
            name               => $target,
            hashes             => [ { alg  => 'SHA-256', content => $digest } ],
            externalReferences => [ { type => 'distribution', url => $url } ],
            properties         => [
                { name => 'simplex:manifest',    value => $manifest },
                { name => 'simplex:destination', value => $target },
            ],
        );
        $component{version} = $version if length $version;
        push @components, \%component;
        $bom_refs{$ref} = 1;
    }
}

my %plan_packages;
for my $spec ( [ 'chat', $chat_plan ], [ 'mq', $mq_plan ] ) {
    my ( $profile, $path ) = @$spec;
    my $plan = JSON::PP->new->decode( read_all($path) );
    die "Invalid Cabal plan JSON: $path\n" unless ref $plan eq 'HASH';
    my $walk;
    $walk = sub {
        my ($node) = @_;
        if ( ref $node eq 'HASH' ) {
            if ( defined $node->{'pkg-name'} && defined $node->{'pkg-version'} )
            {
                my $name = $node->{'pkg-name'};
                my $ver  = $node->{'pkg-version'};
                die "Invalid package entry in $path\n"
                  unless $name =~ /\A[A-Za-z0-9][A-Za-z0-9._-]*\z/
                  && $ver =~ /\A[0-9][A-Za-z0-9._-]*\z/;
                my $key = "$name\0$ver";
                $plan_packages{$key}{name}               = $name;
                $plan_packages{$key}{version}            = $ver;
                $plan_packages{$key}{profiles}{$profile} = 1;
            }
            $walk->($_) for values %$node;
        }
        elsif ( ref $node eq 'ARRAY' ) {
            $walk->($_) for @$node;
        }
    };
    $walk->($plan);
}

for my $key ( sort keys %plan_packages ) {
    my $entry = $plan_packages{$key};
    my $ref   = 'plan:' . $entry->{name} . '-' . $entry->{version};
    next if $bom_refs{$ref}++;
    my @profiles = sort keys %{ $entry->{profiles} };
    push @components,
      {
        type       => 'library',
        'bom-ref'  => $ref,
        name       => $entry->{name},
        version    => $entry->{version},
        properties =>
          [ { name => 'simplex:profiles', value => join( ',', @profiles ) }, ],
      };
}

my $json     = JSON::PP->new->canonical(1)->pretty(1)->utf8(1);
my $document = {
    bomFormat   => 'CycloneDX',
    specVersion => '1.4',
    version     => 1,
    metadata    => {
        timestamp => $timestamp,
        tools     => [
            {
                vendor  => 'simplex-chat-openbsd',
                name    => 'scripts/build-sbom.pl',
                version => '1',
            }
        ],
        component => {
            type       => 'application',
            'bom-ref'  => "variant:$label",
            name       => 'simplex-chat-openbsd',
            version    => $versions{package},
            properties => [
                { name => 'simplex:storage-backend', value => $backend },
                { name => 'simplex:artifact',        value => $label },
                { name => 'simplex:toolchain-ghc',   value => $versions{ghc} },
                {
                    name  => 'simplex:toolchain-cabal-install',
                    value => $versions{'cabal-install'}
                },
            ],
        },
    },
    components => \@components,
};

my ( $fh, $tmp ) = tempfile( '.sbom.XXXXXXXX', DIR => dirname($output) );
chmod 0644, $tmp or die "chmod $tmp: $!\n";
print {$fh} $json->encode($document) or die "write $tmp: $!\n";
close $fh                            or die "close $tmp: $!\n";
rename $tmp, $output or do {
    unlink $tmp;
    die "rename $tmp to $output: $!\n";
};
