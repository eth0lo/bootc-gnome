use Mojo::Base 'basetest';
use testapi;
use installed;

sub run {
    installed::login();
    my $digest = get_required_var('ISO_IMAGE_DIGEST');
    die 'Invalid deployment digest' unless $digest =~ /^sha256:[0-9a-f]{64}$/;
    installed::command("bash /mnt/health.sh $digest", 120);
    enter_cmd 'systemctl poweroff';
    assert_shutdown 120;
}

1;
