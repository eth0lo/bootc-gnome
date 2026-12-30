use strict;
use warnings;
use autotest;

use testapi;

my $test = get_required_var('TEST');
die "Unknown scenario $test" unless $test =~ /^(offline_install|installed_health|installed_desktop)$/;
autotest::loadtest "tests/$test.pm";

1;
