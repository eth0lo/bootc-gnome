use Mojo::Base 'basetest';
use testapi;
use installed;

sub run {
    installed::desktop_login();

    installed::launch('bazaar');
    # Match the navigation bar even when the offline catalog is empty.
    assert_screen 'bazaar', 90;
    send_key 'alt-f4';
    assert_screen 'empty-desktop';

    my $editor = 'flatpak run --system org.gnome.gitlab.somas.Apostrophe';
    installed::launch($editor);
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

    installed::launch("$editor /home/openqa/flatpak-offline.md");
    assert_screen 'markdown-saved', 90;
    assert_screen 'markdown-preview';
    installed::console_login();
    installed::command('bash /mnt/desktop.sh');
    enter_cmd 'systemctl poweroff';
    assert_shutdown 120;
}

1;
