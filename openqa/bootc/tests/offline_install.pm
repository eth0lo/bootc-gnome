use Mojo::Base 'basetest';
use testapi;

sub run {
    my $password = 'Offline9347';
    assert_screen 'install-fedora', 120;
    send_key 'ret';

    # The production ISO already selects the only blank disk.
    assert_and_click 'destination', timeout => 300;
    assert_screen 'selected-disk';
    send_key 'alt-d';

    # Anaconda requires a local administrator to leave root locked.
    # Wait until storage validation finishes and the summary stops moving.
    assert_screen 'create-user', 120;
    wait_still_screen 2;
    assert_and_click 'create-user';
    assert_screen 'full-name';
    type_string 'openqa';
    send_key 'tab' for 1 .. 4;
    type_password $password;
    send_key 'tab';
    type_password $password;
    assert_screen 'strong-password';
    send_key 'alt-d';
    assert_and_click 'begin-install';
    assert_screen 'reboot-system', 1800;
    # Anaconda still reads the ISO during shutdown. UEFI boots the new disk first.
    send_key 'alt-r';

    assert_and_click 'login-user', timeout => 300;
    assert_screen 'login-password';
    type_password $password;
    send_key 'ret';
    assert_and_click 'welcome-tour', timeout => 180;
    assert_screen 'desktop';
    send_key 'esc';
    wait_still_screen 2;
    send_key 'alt-f2';
    assert_screen 'run-command';
    enter_cmd 'systemctl poweroff';
    assert_shutdown 120;
}

1;
