use Mojo::Base 'basetest';
use testapi;
use installed;

sub run {
    installed::desktop_login();

    installed::console_login();
    installed::command('bash /mnt/bazaar.sh prepare', 120);
    send_key 'ctrl-alt-f2';
    assert_screen 'empty-desktop', 30;
    installed::launch('bazaar');
    assert_and_click 'bazaar', timeout => 120;
    mouse_hide;
    assert_and_click 'bazaar-search', timeout => 60;
    type_string 'Apostrophe';
    assert_and_click 'bazaar-get', timeout => 180;
    mouse_hide;

    # Get starts installation directly. An authorization dialog would
    # block the transition to Open. Never type credentials here.
    assert_screen 'bazaar-open', 480;
    send_key 'ctrl-alt-f3';
    wait_still_screen 3;
    installed::command('bash /mnt/bazaar.sh verify');
    enter_cmd 'systemctl poweroff';
    assert_shutdown 120;
}

1;
