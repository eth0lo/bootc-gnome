package installed;
use strict;
use warnings;
use testapi;

# The offline guest has no SSH access. Run scripts from a read-only test CD
# on a text console and keep their output in openQA's serial0.txt.
sub login {
    assert_screen 'login-user', 300;
    console_login();
}

sub console_login {
    send_key 'ctrl-alt-f3';
    wait_still_screen 3;
    enter_cmd 'openqa';
    sleep 2;
    type_password "Offline9347\n";
    sleep 3;
    enter_cmd 'sudo -k -s';
    sleep 2;
    type_password "Offline9347\n";
    sleep 2;
    enter_cmd 'exec > /dev/ttyS0 2>&1';
    command('mount -o ro /dev/sr0 /mnt');
}

sub command {
    my ($cmd, $timeout) = @_;
    my $marker = 'result' . int(rand(100000000));
    enter_cmd "( $cmd ) </dev/null; echo $marker-\$?";
    my $result = wait_serial(qr/$marker-\d+/, $timeout // 60);
    die "Guest command failed: $cmd" unless $result && $result =~ /$marker-0\b/;
}

1;
