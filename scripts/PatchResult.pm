package PatchResult;

use strict;
use warnings;

# Both preparation scripts use LC_ALL=C and patch -F 0. A successful
# process can still report an offset. Only inspect diagnostic lines:
# patch also echoes comments from the patch header.
sub is_exact {
    my ( $applied, $log ) = @_;
    return
         $applied
      && $log !~ /^Hunk #\d+ (?:failed|ignored) at /mi
      && $log !~ /^\d+ out of \d+ hunks (?:failed|ignored)/mi
      && $log !~ /^Hunk #\d+ succeeded at \d+ (?:with fuzz \d+|\(offset )/mi
      && $log !~ /^Reversed \(or previously applied\) patch detected/mi;
}

1;
