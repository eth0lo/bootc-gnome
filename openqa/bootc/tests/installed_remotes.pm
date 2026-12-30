use Mojo::Base 'basetest';
use testapi;
use installed;

sub run {
    installed::login();
    installed::command("bash /mnt/remotes.sh", 120);
    enter_cmd 'systemctl poweroff';
    assert_shutdown 120;
}

1;
