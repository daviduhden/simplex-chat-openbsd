#!/usr/bin/perl
# Run only under test-packages.sh on a fresh workflow guest.
use strict;
use warnings;
use Cwd           qw(getcwd);
use Digest::SHA   qw(sha1);
use File::Compare qw(compare);
use IO::Socket::INET;
use JSON::PP     qw(encode_json decode_json);
use MIME::Base64 qw(encode_base64);
use POSIX        qw(WNOHANG);

my ( $backend, $phase ) = @ARGV;
my $home = '/home/simplextest';
die "Expected a disposable OpenBSD test account\n"
  unless $^O eq 'openbsd'
  && getcwd() eq $home
  && getpwuid($>) eq 'simplextest'
  && @ARGV == 2
  && $backend =~ /\A(sqlite|postgresql)\z/
  && $phase   =~ /\A(send|receive)\z/;
umask 077;
$| = 1;
my %children;
my $owner = $$;
my $step  = 'starting clients';
$SIG{ALRM} = sub { die "Timed out $step\n" };
$SIG{INT}  = $SIG{TERM} = sub { die "Interrupted $step\n" };
$SIG{PIPE} = 'IGNORE';
alarm 180;

END {
    my $status = $?;
    if ( defined $owner && $$ == $owner ) {
        alarm 0;
        local $SIG{INT} = local $SIG{TERM} = 'IGNORE';

        # Reap both clients together. Never block the guest's SSH session
        # waiting for a stuck process, even after escalating to SIGKILL.
        for my $signal (qw(TERM KILL)) {
            my @live = grep { waitpid( $_, WNOHANG ) == 0 } keys %children;
            last unless @live;
            if ( $signal eq 'KILL' ) {
                warn "Chat process did not stop after SIGTERM\n";
                $status = 1;
            }
            kill $signal, @live;
            for ( 1 .. ( $signal eq 'TERM' ? 10 : 2 ) ) {
                @live = grep { waitpid( $_, WNOHANG ) == 0 } @live;
                last unless @live;
                sleep 1;
            }
        }
    }
    $? = $status;
}

sub relay {
    my ( $proto, $port ) = @_;
    open my $fh, '<', "$proto.fp" or die "Open $proto fingerprint: $!";
    chomp( my $fp = <$fh> );
    die "Invalid $proto fingerprint\n" unless $fp =~ m{\A[A-Za-z0-9_-]{43}=?\z};
    return "$proto://$fp\@127.0.0.1:$port";
}

sub read_bytes {
    my ( $socket, $size ) = @_;
    my $data = '';
    while ( length $data < $size ) {
        sysread( $socket, $data, $size - length($data), length($data) )
          or die "Unexpected end of stream $step\n";
    }
    return $data;
}

# Use the CLI's loopback WebSocket API so each step waits for an actual
# reply or event. Only core Perl modules are needed in the guest.
sub client {
    my ( $user, $port ) = @_;

    # Chat renames the decrypted file into its destination. On OpenBSD,
    # /tmp and /home can be separate filesystems, preventing that rename.
    my $tmp = "$home/$user-xftp";
    if ( $phase eq 'send' ) {
        mkdir $tmp, 0700 or die "Create XFTP work directory: $!";
    }
    die "Unsafe XFTP work directory\n"
      unless -d $tmp
      && !-l $tmp
      && -O $tmp
      && ( stat $tmp )[0] == ( stat $home )[0];
    my @db =
      $backend eq 'sqlite'
      ? ( '-d', "$home/$user", '--key', "disposable-$user" )
      : (
        '-d',              'host=/var/simplex/pg dbname=chat user=simplextest',
        '--schema-prefix', $user, ( $phase eq 'send' ? '--create-schema' : () )
      );
    my @args = (
        @db,                   '--user-display-name',
        $user,                 '-y',
        '--mute',              '--temp-folder',
        $tmp,                  '--server',
        relay( 'smp', 5223 ),  '--xftp-server',
        relay( 'xftp', 8443 ), '--smp-proxy',
        'never',               '--chat-server-port',
        $port
    );
    my $pid = fork();
    die "fork: $!" unless defined $pid;
    unless ($pid) {

        # The CLI logs every command, including invitation links.
        open STDOUT, '>',  '/dev/null' or die "Redirect stdout: $!";
        open STDERR, '>&', \*STDOUT    or die "Redirect stderr: $!";
        exec '/usr/local/bin/simplex-chat', @args;
        die "Start simplex-chat: $!";
    }
    $children{$pid} = 1;
    my $socket;
    for ( 1 .. 90 ) {
        die "$user exited during startup (status $?)\n"
          if waitpid( $pid, WNOHANG );
        $socket = IO::Socket::INET->new(
            PeerAddr => '127.0.0.1',
            PeerPort => $port,
            Proto    => 'tcp'
        );
        last if $socket;
        sleep 1;
    }
    die "No local API for $user\n" unless $socket;
    open my $random, '<:raw', '/dev/urandom' or die "Open random source: $!";
    my $key = encode_base64( read_bytes( $random, 16 ), '' );
    my $accept =
      encode_base64( sha1( $key . '258EAFA5-E914-47DA-95CA-C5AB0DC85B11' ),
        '' );
    print $socket "GET / HTTP/1.1\r\nHost: 127.0.0.1:$port\r\n",
      "Upgrade: websocket\r\nConnection: Upgrade\r\n",
      "Sec-WebSocket-Key: $key\r\nSec-WebSocket-Version: 13\r\n\r\n"
      or die "Handshake write: $!";
    my $headers = '';
    until ( $headers =~ /\r\n\r\n\z/ ) {
        die "Oversize handshake\n" if length($headers) > 8192;
        $headers .= read_bytes( $socket, 1 );
    }
    die "Invalid handshake from $user\n"
      unless $headers =~ m{\AHTTP/1\.1 101 }
      && $headers =~ /^Sec-WebSocket-Accept: \Q$accept\E\r$/mi;
    return { user => $user, socket => $socket, random => $random, queue => [] };
}

my $sequence = 0;

sub request {
    my ( $client, $cmd, $expected ) = @_;
    my $id   = '' . ++$sequence;
    my $body = encode_json( { corrId => $id, cmd => $cmd } );
    my $len  = length $body;
    die "Oversize command\n" if $len > 65535;
    my $header =
      $len < 126
      ? pack( 'CC', 129, 128 + $len )
      : pack( 'CCn', 129, 254, $len );
    my $mask   = read_bytes( $client->{random}, 4 );
    my $socket = $client->{socket};
    print $socket $header, $mask,
      ( $body ^ substr( $mask x ( 1 + int( $len / 4 ) ), 0, $len ) )
      or die "Send command: $!";
    return await_event( $client, $expected, $id );
}

# Print only API variant names, never addresses, links, messages or keys.
sub event_tags {
    my ($obj) = @_;
    return () unless ref $obj eq 'HASH';
    my $tag  = $obj->{type} // '';
    my @tags = $tag =~ /\A[A-Za-z][A-Za-z0-9_]{0,47}\z/ ? ($tag) : ();
    for my $field (
        qw(chatError errorType storeError agentError brokerErr
        fileErr xftpErr networkError rcvFileError sndFileError)
      )
    {
        push @tags, event_tags( $obj->{$field} ) if exists $obj->{$field};
    }
    push @tags, 'EXDEV' if ( $obj->{message} // '' ) =~ /cross-device|EXDEV/i;
    return @tags;
}

sub await_event {
    my ( $client, $expected, $id ) = @_;
    $step = "waiting for $client->{user} $expected";
    print "$step\n";
    my $socket = $client->{socket};
    my $queue  = $client->{queue};
    while (1) {
        for my $i ( 0 .. $#$queue ) {
            my $msg  = $queue->[$i];
            my $type = $msg->{resp}{type} // die "Missing event type\n";
            if ( defined $id ) {
                next unless ( $msg->{corrId} // '' ) eq $id;
                die "Received $type while $step\n" unless $type eq $expected;
            }
            else {
                next if defined $msg->{corrId} || $type ne $expected;
            }
            splice @$queue, $i, 1;
            return $msg->{resp};
        }
        my ( $opcode, $len ) = unpack( 'CC', read_bytes( $socket, 2 ) );
        die "Unexpected WebSocket frame $opcode while $step\n"
          if $opcode != 129 || $len > 127;
        if ( $len == 126 ) {
            $len = unpack( 'n', read_bytes( $socket, 2 ) );
        }
        elsif ( $len == 127 ) {
            $len = unpack( 'Q>', read_bytes( $socket, 8 ) );
        }
        die "Oversize API event\n" if $len > 4194304;
        my $payload = read_bytes( $socket, $len );
        my $msg     = eval { decode_json($payload) };
        die "Malformed API reply while $step\n" unless ref $msg eq 'HASH';
        my $resp = $msg->{resp};
        my $type = $resp->{type} // '';
        die "Invalid API event type\n"
          unless $type =~ /\A[A-Za-z][A-Za-z0-9_]{0,47}\z/;

        if ( $type =~
            /^(?:chatCmdError|chatErrors?|messageError|rcvFile|sndFile)/ )
        {
            my @tags = event_tags($resp);
            push @tags, event_tags($_) for @{ $resp->{chatErrors} // [] };
            print "$client->{user} event ", join( ' ', @tags ), "\n";
            die "Transfer failed while $step\n"
              if $type =~
/^(?:chatCmdError|(?:rcvFile|sndFile)(?:Error|SndCancelled|RcvCancelled))$/
              || grep { /^(?:exception|errorStore|internalError|EXDEV)$/ }
              @tags;
        }
        elsif ( $type eq 'chatItemUpdated' ) {
            my $file = $resp->{chatItemUpdate}{chatItem}{file};
            if ($file) {
                my @tags = event_tags( $file->{fileStatus} );
                print "$client->{user} file status ", join( ' ', @tags ), "\n";
                die "File status failed while $step\n"
                  if grep { /^(?:rcv|snd)(?:Aborted|Cancelled|Error)$/ } @tags;
            }
        }
        die "Too many queued API events while $step\n" if @$queue >= 512;
        push @$queue, $msg;
    }
}

sub has_text {
    my ( $reply, $text ) = @_;
    return
      grep { ( $_->{chatItem}{meta}{itemText} // '' ) eq $text }
      @{ $reply->{chatItems} };
}

sub exchange {
    my ( $sender, $recipient, $text ) = @_;
    request( $sender, "\@$recipient->{user} $text", 'newChatItems' );
    until ( has_text( await_event( $recipient, 'newChatItems' ), $text ) ) { }
}

my $alice = client( 'alice', 15225 );
my $bob   = client( 'bob',   15226 );
if ( $phase eq 'send' ) {
    my $link =
      request( $alice, '/c', 'invitation' )->{connLinkInvitation}{connFullLink};
    die "Missing local invitation\n"
      unless defined $link && $link =~ /127\.0\.0\.1/;
    request( $bob, "/c $link", 'sentConfirmation' );
    await_event( $_, 'contactConnected' ) for ( $alice, $bob );
    exchange( $alice, $bob, 'before-restart' );
    open my $file, '>:raw', 'sent.bin' or die "Create sent.bin: $!";
    print $file pack( 'C*', 0 .. 255 ) x 1024 or die "Write sent.bin: $!";
    close $file                               or die "Close sent.bin: $!";
    request( $alice, "/f \@bob $home/sent.bin", 'newChatItems' );
    await_event( $alice, 'sndFileCompleteXFTP' );
    await_event( $bob,   'rcvFileDescrReady' );
}
else {
    my $history = request( $bob, '/tail @alice 50', 'chatItems' );
    die "Message did not persist\n"
      unless has_text( $history, 'before-restart' );
    my ($file) = grep {
        defined && $_->{fileName} eq 'sent.bin' && $_->{fileProtocol} eq 'xftp'
      }
      map { $_->{chatItem}{file} } @{ $history->{chatItems} };
    die "Missing persisted XFTP invitation\n"
      unless $file && $file->{fileId} =~ /^\d+$/;
    request( $bob, "/fr $file->{fileId} encrypt=off $home/received.bin",
        'rcvFileAccepted' );
    await_event( $bob, 'rcvFileComplete' );
    die "File contents differ\n"
      unless compare( 'sent.bin', 'received.bin' ) == 0;
    exchange( $bob, $alice, 'after-restart' );
    # Exercise the split XFTP worker's write, digest and read paths while it
    # owns the file store for this phase.
    open my $split_out, '>:raw', 'split-sent.bin'
      or die "Create split-sent.bin: $!";
    print $split_out pack( 'C*', reverse( 0 .. 255 ) ) x 1024
      or die "Write split-sent.bin: $!";
    close $split_out or die "Close split-sent.bin: $!";
    request( $alice, "/f \@bob $home/split-sent.bin", 'newChatItems' );
    await_event( $alice, 'sndFileCompleteXFTP' );
    my $split_file;
    for ( 1 .. 60 ) {
        my $split_history = request( $bob, '/tail @alice 50', 'chatItems' );
        ($split_file) = grep {
            defined
              && $_->{fileName} eq 'split-sent.bin'
              && $_->{fileProtocol} eq 'xftp'
          }
          map { $_->{chatItem}{file} } @{ $split_history->{chatItems} };
        last if $split_file;
        sleep 1;
    }
    die "Missing split XFTP invitation\n"
      unless $split_file && $split_file->{fileId} =~ /^\d+$/;
    request( $bob, "/fr $split_file->{fileId} encrypt=off $home/split-received.bin",
        'rcvFileAccepted' );
    await_event( $bob, 'rcvFileComplete' );
    die "Split file contents differ\n"
      unless compare( 'split-sent.bin', 'split-received.bin' ) == 0;
}
request( $_, '/_stop', 'chatStopped' ) for ( $alice, $bob );
if ( $backend eq 'sqlite' ) {
    for my $prefix (qw(alice bob)) {
        for my $db (qw(chat agent)) {
            open my $store, '<:raw', "${prefix}_$db.db" or die "Open store: $!";
            die "Plaintext SQLite header\n"
              if read_bytes( $store, 16 ) eq "SQLite format 3\0";
        }
    }
}
print "Loopback $backend $phase checks passed\n";
