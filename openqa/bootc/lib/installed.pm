package installed;
use strict;
use warnings;
use testapi;

# Run scripts from a read-only test CD without requiring SSH in the guest.
# Keep console output in openQA's serial0.txt.
sub launch {
    my ($command) = @_;
    send_key 'alt-f2';
    assert_screen 'run-command';
    enter_cmd $command;
}

sub desktop_login {
    assert_and_click 'login-user', timeout => 300;
    assert_screen 'login-password';
    type_password 'Offline9347';
    send_key 'ret';
    assert_screen 'desktop', 180;
    send_key 'esc';
    assert_screen 'empty-desktop';
}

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
