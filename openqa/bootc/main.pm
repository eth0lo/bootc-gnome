use strict;
use warnings;
use autotest;

use testapi;

my $test = get_required_var('TEST');
die "Unknown scenario $test" unless $test =~ /^(offline_install|installed_health|installed_desktop|installed_remotes|installed_provisioning|installed_runtime|installed_bazaar)$/;
autotest::loadtest "tests/$test.pm";

1;
