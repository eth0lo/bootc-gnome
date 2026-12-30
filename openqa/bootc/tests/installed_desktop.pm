use Mojo::Base 'basetest';
use testapi;
use installed;

sub launch {
    my ($command) = @_;
    send_key 'alt-f2';
    assert_screen 'run-command';
    enter_cmd $command;
}

sub run {
    assert_and_click 'login-user', timeout => 300;
    assert_screen 'login-password';
    type_password 'Offline9347';
    send_key 'ret';
    assert_screen 'desktop', 180;
    send_key 'esc';
    assert_screen 'empty-desktop';

    launch('bazaar');
    # Match the navigation bar even when the offline catalog is empty.
    assert_screen 'bazaar', 90;
    send_key 'alt-f4';
    assert_screen 'empty-desktop';

    my $editor = 'flatpak run --system org.gnome.gitlab.somas.Apostrophe';
    launch($editor);
    assert_screen 'apostrophe-new', 90;
    type_string "# Offline ISO test\n\nEdited and saved through Apostrophe without networking.\n";
    assert_screen 'markdown-source';
    send_key 'ctrl-p';
    assert_screen 'markdown-preview', 60;
    send_key 'ctrl-s';
    assert_screen 'save-markdown';
    send_key 'ctrl-a';
    type_string 'flatpak-offline.md';
    send_key 'ret';
    assert_screen 'markdown-saved';
    send_key 'alt-f4';
    assert_screen 'empty-desktop';

    launch("$editor /home/openqa/flatpak-offline.md");
    assert_screen 'markdown-saved', 90;
    assert_screen 'markdown-preview';
    installed::console_login();
    installed::command('bash /mnt/desktop.sh');
    enter_cmd 'systemctl poweroff';
    assert_shutdown 120;
}

1;
