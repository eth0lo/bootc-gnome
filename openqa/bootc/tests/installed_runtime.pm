use Mojo::Base 'basetest';
use testapi;
use installed;

sub run {
    installed::login();
    installed::command("nm-online -q -t 60 && timeout 1680 bash /mnt/check-update.sh", 1800);
    enter_cmd 'systemctl poweroff';
    assert_shutdown 120;
}

1;
