"""Host-side VM regression checks; no KVM, downloads, or real signals required.

Run with: python3 -m unittest discover -s tests -p 'test_vm_workflows.py' -v
The actual entry points and helpers run in a temporary repository. Only external
process state, SSH/network commands, sleep, and KVM access are substituted.
"""

import hashlib
import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest


REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]

# These shell functions model a QEMU process without ever signaling a real PID.
# A file holds state across Bash command substitutions (which run in subshells).
PROCESS_STUBS = r'''
vm_require_kvm() { return 0; }
kill() {
    if [[ "$1" == -0 ]]; then
        [[ "$2" == 4242 && "$(<"$VM_TEST_STATE")" == alive ]]
    else
        printf 'SIGTERM\n' >> "$VM_TEST_SIGNALS"
        if [[ "${VM_TEST_IGNORE_TERM:-false}" != true ]]; then
            printf 'exited\n' > "$VM_TEST_STATE"
        fi
    fi
}
ps() { printf '%s\n' "$VM_TEST_PROCESS_ARGS"; }
sleep() { :; }
'''


class VmWorkflows(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="vm-workflows-")
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        shutil.copytree(REPO_ROOT / "scripts", self.root / "scripts")
        shutil.copytree(REPO_ROOT / "builder", self.root / "builder")
        shutil.copytree(REPO_ROOT / "openqa", self.root / "openqa")
        vm_library = self.root / "scripts/lib/vm.sh"
        vm_library.write_text(vm_library.read_text() + PROCESS_STUBS)
        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir()
        self.state = self.root / "process-state"
        self.state.write_text("alive\n")
        self.signals = self.root / "signals"
        self.signals.touch()
        self.env = dict(os.environ)
        # Exercise documented defaults independently of the developer's shell.
        for name in ("BUILDER_SSH_PORT", "OPENQA_SSH_PORT", "OPENQA_WEB_PORT"):
            self.env.pop(name, None)
        self.env.update(
            PATH=f"{self.bin_dir}:{os.environ['PATH']}",
            VM_TEST_STATE=str(self.state),
            VM_TEST_SIGNALS=str(self.signals),
        )
        # Start must not launch a second VM in the repeated-start scenario.
        self.command("qemu-system-x86_64", "exit 99")
        self.command("ssh", 'printf "ssh called\\n" >> "$VM_TEST_SSH_LOG"')
        self.command("curl", "exit 0")
        self.command("timeout", 'shift; exec "$@"')
        self.env["VM_TEST_SSH_LOG"] = str(self.root / "ssh-log")

    def command(self, name, body):
        path = self.bin_dir / name
        path.write_text(f"#!/usr/bin/env bash\n{body}\n")
        path.chmod(0o755)

    def run_bash(self, source, expected_status=0, working_dir=None):
        result = subprocess.run(
            ["bash", "-euo", "pipefail", "-c", source],
            cwd=working_dir or self.root,
            env=self.env,
            text=True,
            capture_output=True,
            timeout=10,
        )
        self.assertEqual(
            result.returncode, expected_status, result.stdout + result.stderr
        )
        return result

    def prepare_running_vm(self, kind):
        runtime_dir = self.root / "output" / kind / "runtime"
        runtime_dir.mkdir(parents=True, exist_ok=True)
        pid_file = runtime_dir / "qemu.pid"
        pid_file.write_text("4242\n")
        (runtime_dir / "id_ed25519").touch()
        (runtime_dir.parent / "disk.qcow2").touch()
        (runtime_dir.parent / "cloud-init.iso").touch()
        ssh_port = 2222 if kind == "builder" else 2244
        self.env["VM_TEST_PROCESS_ARGS"] = (
            f"qemu-system-x86_64 -name bootc-{kind} "
            f"-netdev user,hostfwd=tcp:127.0.0.1:{ssh_port}-:22,"
            "hostfwd=tcp:127.0.0.1:1080-:1080"
        )
        return pid_file

    def test_repeated_start_preserves_pid_and_stop_uses_it(self):
        for kind in ("builder", "openqa"):
            with self.subTest(kind=kind):
                self.state.write_text("alive\n")
                pid_file = self.prepare_running_vm(kind)
                for working_dir in (self.root, self.bin_dir):
                    self.run_bash(
                        f'"{self.root}/{kind}/start.sh"', working_dir=working_dir
                    )
                    self.assertEqual(pid_file.read_text(), "4242\n")
                self.run_bash(f"./{kind}/stop.sh")
                self.assertFalse(pid_file.exists())
                self.assertEqual(self.state.read_text(), "exited\n")

    def test_changed_ports_fail_without_losing_running_pid(self):
        for kind in ("builder", "openqa"):
            with self.subTest(kind=kind):
                pid_file = self.prepare_running_vm(kind)
                self.env[f"{kind.upper()}_SSH_PORT"] = "2299"
                result = self.run_bash(f"./{kind}/start.sh", 1)
                self.assertIn("Stop it before changing", result.stderr)
                self.assertTrue(pid_file.exists())

    def test_changed_web_port_fails_without_losing_running_pid(self):
        pid_file = self.prepare_running_vm("openqa")
        self.env["OPENQA_WEB_PORT"] = "1081"
        self.run_bash("./openqa/start.sh", 1)
        self.assertTrue(pid_file.exists())

    def test_stale_and_unrelated_pids_are_never_signaled(self):
        for saved_pid, process_args in (
            ("not-a-pid", ""),
            ("9999", "qemu-system-x86_64 -name bootc-openqa"),
            ("4242", "unrelated-process"),
            ("4242", "qemu-system-x86_64 -name bootc-openqa-old"),
        ):
            with self.subTest(pid=saved_pid, args=process_args):
                pid_file = self.prepare_running_vm("openqa")
                pid_file.write_text(saved_pid + "\n")
                self.env["VM_TEST_PROCESS_ARGS"] = process_args
                self.run_bash("./openqa/stop.sh")
                self.assertFalse(pid_file.exists())
                self.assertEqual(self.signals.read_text(), "")

    def test_graceful_exit_needs_no_signal(self):
        pid_file = self.prepare_running_vm("builder")
        self.state.write_text("exited\n")
        self.run_bash(
            f'source scripts/lib/vm.sh; vm_finish_shutdown "{pid_file}" bootc-builder 0 0'
        )
        self.assertFalse(pid_file.exists())
        self.assertEqual(self.signals.read_text(), "")

    def test_failed_shutdown_retains_pid_and_reports_failure(self):
        for kind in ("builder", "openqa"):
            with self.subTest(kind=kind):
                pid_file = self.prepare_running_vm(kind)
                self.env["VM_TEST_IGNORE_TERM"] = "true"
                result = self.run_bash(f"./{kind}/stop.sh", 1)
                self.assertTrue(pid_file.exists())
                self.assertIn("still running", result.stderr)
        self.assertEqual(self.signals.read_text(), "SIGTERM\nSIGTERM\n")

    def test_firmware_layouts_and_missing_pair(self):
        for directory, suffix in (
            ("edk2/ovmf", ""),
            ("edk2/ovmf", "_4M"),
            ("OVMF", ""),
            ("OVMF", "_4M"),
        ):
            with self.subTest(directory=directory, suffix=suffix):
                search_root = self.root / "firmware"
                firmware_dir = search_root / "usr/share" / directory
                firmware_dir.mkdir(parents=True)
                code = firmware_dir / f"OVMF_CODE{suffix}.fd"
                variables = firmware_dir / f"OVMF_VARS{suffix}.fd"
                code.touch()
                self.run_bash(
                    f'source scripts/lib/vm.sh; vm_find_firmware "{search_root}"', 1
                )
                variables.touch()
                result = self.run_bash(
                    f'source scripts/lib/vm.sh; vm_find_firmware "{search_root}"'
                )
                self.assertEqual(result.stdout.strip(), f"{code}|{variables}")
                shutil.rmtree(search_root)

    def test_prepare_refuses_a_running_vm_before_downloading(self):
        for kind in ("builder", "openqa"):
            with self.subTest(kind=kind):
                self.prepare_running_vm(kind)
                for tool in ("qemu-img", "xorriso", "ssh-keygen", "curl"):
                    self.command(tool, "exit 99")
                result = self.run_bash(f"./{kind}/prepare.sh", 1)
                self.assertIn("VM is running", result.stderr)

    def test_missing_vm_stop_is_successful(self):
        for kind in ("builder", "openqa"):
            with self.subTest(kind=kind):
                self.run_bash(f"./{kind}/stop.sh")
        self.assertEqual(self.signals.read_text(), "")

    def prepare_build(self):
        # Run the actual guest build sequence in a disposable HOME.
        guest = self.root / "bootc-gnome"
        (guest / "scripts").mkdir(parents=True)
        self.env["HOME"] = str(self.root)
        for name, body in {
            "builder/start.sh": "exit 0",
            "openqa/start.sh": "exit 0",
            "builder/sync.sh": "exit 0",
            "builder/exec.sh": 'exec "$@"',
            "builder/fetch.sh": 'cp "$1" "$2/"',
            "bootc-gnome/scripts/build-image.sh": "echo image >>calls",
            "bootc-gnome/scripts/build-iso.sh": """
                echo iso >>calls
                mkdir -p output/bootiso
                echo installer >output/bootiso/install.iso
                touch -d '1 second ago' output/iso-start
            """,
        }.items():
            script = self.root / name
            script.write_text(f"#!/bin/bash\n{body}\n")
            script.chmod(0o755)
        self.command("sudo", "echo sha256:" + "a" * 64)
        return guest

    def test_install_builds_once_and_propagates_job_failure(self):
        guest = self.prepare_build()
        self.command("ssh", """
            cat >/dev/null
            if [[ "$*" == *"bash -s --"* ]]; then
                echo ' - http://localhost/tests/42'
                exit 2
            fi
        """)
        result = self.run_bash("./openqa/install.sh", expected_status=1)
        self.assertIn("/tests/42", result.stdout)
        self.assertIn("Installation failed", result.stderr)
        self.assertEqual((guest / "calls").read_text().splitlines(), ["image", "iso"])
        run, = (self.root / "output/openqa/runs").iterdir()
        self.assertIn(run.name, result.stdout)
        self.assertIn("/tests/42", (run / "job.log").read_text())

    def test_suite_runs_every_scenario_on_one_build_and_collects_failures(self):
        guest = self.prepare_build()
        self.command("ssh", """
            cat >/dev/null
            if [[ "$*" == *"bash -s --"* ]]; then
                echo install >>bootc-gnome/calls
            fi
        """)
        (self.root / "openqa/installed.sh").write_text("""#!/bin/bash
echo "$1 $2" >>bootc-gnome/calls
[[ "$1" != "$FAIL_SCENARIO" ]]
""")
        scenarios = "health desktop remotes provisioning runtime bazaar".split()
        for failure in ("desktop", ""):
            with self.subTest(failure=failure):
                self.env["FAIL_SCENARIO"] = failure
                calls = guest / "calls"
                calls.write_text("")
                result = self.run_bash("./scripts/test.sh", expected_status=int(bool(failure)))
                build = result.stdout.split()[1].rstrip(".")
                self.assertEqual(calls.read_text().splitlines(), [
                    "image", "iso", "install", *(f"{name} {build}" for name in scenarios)
                ])
                summary = self.root / "output/openqa/runs" / build / "suite.log"
                self.assertEqual(summary.read_text().splitlines(), [
                    name + (" failed" if name == failure else " passed") for name in scenarios
                ])

    def test_install_requires_one_offline_job_and_a_published_disk(self):
        # Substitute the container's filesystem root for the temporary fixture.
        schedule = self.root / "openqa/container/schedule-install.sh"
        schedule.write_text(schedule.read_text().replace("/var/lib/openqa/share", "share"))
        for directory in ("factory/iso", "factory/hdd", "tests/build"):
            (self.root / "share" / directory).mkdir(parents=True)
        iso = b"production ISO"
        (self.root / "share/factory/iso/build.iso").write_bytes(iso)
        self.command("openqa-cli", """
            printf '%s\\n' "$@" >settings
            echo " - http://localhost/tests/42"
            exit "$MONITOR_STATUS"
        """)
        self.command("curl", """
            if [[ "$*" == *"/tests/42/file/autoinst-log.txt"* ]]; then
                echo "starting: /usr/bin/qemu-system-x86_64 -enable-kvm $NETWORK -m 4096" > "${!#}"
                exit 0
            fi
            [[ "${!#}" == http://localhost/api/v1/jobs/42 ]] || exit 1
            printf '{"job":{"result":"%s"}}' "$RESULT"
        """)
        command = f"{schedule} build {hashlib.sha256(iso).hexdigest()} sha256:abc"
        self.env.update(MONITOR_STATUS="0", RESULT="passed", NETWORK="-net none")
        self.run_bash(command, expected_status=1)
        (self.root / "share/factory/hdd/build.qcow2").write_bytes(b"baseline")
        result = self.run_bash(command)
        self.assertIn("HDD_1=build.qcow2", result.stdout)
        settings = (self.root / "settings").read_text().splitlines()
        for setting in ("OFFLINE_SUT=1", "ISO=build.iso", "BUILD=build",
                        "PUBLISH_HDD_1=build.qcow2", "HDDSIZEGB=40", "IMAGE_DIGEST=sha256:abc"):
            self.assertIn(setting, settings)
        self.env["NETWORK"] = "-net none -netdev user"
        self.run_bash(command, expected_status=1)
        self.env.update(NETWORK="-net none", RESULT="softfailed")
        self.run_bash(command, expected_status=1)
        self.env.update(RESULT="passed", MONITOR_STATUS="7")
        self.run_bash(command, expected_status=7)
        (self.root / "settings").unlink()
        (self.root / "share/factory/iso/build.iso").write_bytes(b"truncated")
        self.run_bash(command, expected_status=1)
        self.assertFalse((self.root / "settings").exists())

    def test_health_checks_booted_digest_and_both_image_references(self):
        checker = self.root / "openqa/bootc/data/check-deployment.py"
        reference = {"image": "localhost/bootc-gnome:local", "transport": "registry"}
        booted = {"imageDigest": "sha256:iso", "image": reference.copy()}
        status = {"spec": {"image": reference.copy()}, "status": {"booted": {"image": booted}}}

        def check(digest):
            return subprocess.run(
                ["python3", checker, digest], text=True, capture_output=True,
                input="mount: (hint) your fstab has been modified\n" + json.dumps(status),
            )

        result = check("sha256:iso")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotEqual(check("sha256:builder").returncode, 0)
        for source in (status["spec"]["image"], booted["image"]):
            for field in reference:
                source[field] = "unexpected"
                self.assertNotEqual(check("sha256:iso").returncode, 0)
                source[field] = reference[field]

    def test_health_requires_matching_install_passing_job_and_unchanged_disk(self):
        schedule = self.root / "openqa/container/schedule-installed.sh"
        schedule.write_text(schedule.read_text().replace("/var/lib/openqa/share", "share"))
        for directory in ("factory/hdd", "tests/attempt"):
            (self.root / "share" / directory).mkdir(parents=True)
        disk = self.root / "share/factory/hdd/build.qcow2"
        disk.write_bytes(b"baseline")
        self.command("curl", r"""
            case "${!#}" in
                */jobs/40)
                    echo '{"job":{"result":"passed","settings":{"BUILD":"build","TEST":"offline_install","PUBLISH_HDD_1":"build.qcow2","ISO_SHA256":"iso"}}}' ;;
                */jobs/42) printf '{"job":{"result":"%s"}}' "$RESULT" ;;
                *) exit 2 ;;
            esac
        """)
        self.command("openqa-cli", r"""
            printf '%s\n' "$@" >settings
            echo " - http://localhost/tests/42"
            if [[ "$MODIFY" == yes ]]; then
                echo changed >>share/factory/hdd/build.qcow2
            fi
            exit "$MONITOR_STATUS"
        """)
        command = f"bash {schedule} build attempt 40 iso sha256:abc health"
        self.env.update(RESULT="passed", MODIFY="no", MONITOR_STATUS="0")
        self.run_bash(command.replace("40 iso", "40 wrong"), expected_status=1)
        self.assertFalse((self.root / "settings").exists())
        self.run_bash(command)
        settings = (self.root / "settings").read_text().splitlines()
        for setting in ("HDD_1=build.qcow2", "ISO=attempt.iso", "TEST=installed_health",
                        "ISO_IMAGE_DIGEST=sha256:abc", "OFFLINE_SUT=1"):
            self.assertIn(setting, settings)
        self.assertFalse(any(s.startswith("PUBLISH_HDD") for s in settings))
        for scenario in ("provisioning", "runtime", "bazaar"):
            self.run_bash(command.removesuffix("health") + scenario)
            settings = (self.root / "settings").read_text().splitlines()
            self.assertIn(f"TEST=installed_{scenario}", settings)
            self.assertIn("NICTYPE=user", settings)
            self.assertNotIn("OFFLINE_SUT=1", settings)
        self.env.update(RESULT="softfailed")
        self.run_bash(command, expected_status=1)
        self.env.update(RESULT="passed", MONITOR_STATUS="7")
        self.run_bash(command, expected_status=7)
        self.env.update(MONITOR_STATUS="0", MODIFY="yes")
        self.run_bash(command, expected_status=1)

    def test_smoke_requires_kvm_in_the_scheduled_jobs_log(self):
        self.command("openqa-cli", 'echo " - http://localhost/tests/42"')
        self.command("curl", r"""
            case "$*" in
                *scenario-definitions.yaml*) touch "${@: -2:1}" ;;
                */tests/42/file/autoinst-log.txt*)
                    echo "starting: /usr/bin/qemu-system-x86_64 -m 1024 $VM_TEST_ACCEL -vnc :91" > "${!#}" ;;
                *) exit 2 ;;
            esac
        """)
        for flag, status in (("-enable-kvm", 0), ("-accel tcg", 1), ("", 1)):
            with self.subTest(flag=flag):
                self.env["VM_TEST_ACCEL"] = flag
                self.run_bash("bash openqa/container/schedule-smoke.sh", status)

    def test_smoke_finds_container_script_and_preserves_remote_status(self):
        self.prepare_running_vm("openqa")
        received_script = self.root / "received-script"
        self.env["VM_TEST_INPUT"] = str(received_script)
        self.command(
            "ssh",
            'cat > "$VM_TEST_INPUT"\n'
            'printf "remote diagnostic\\n" >&2\n'
            'exit "$VM_TEST_SSH_STATUS"',
        )
        for status in (0, 1):
            with self.subTest(remote_status=status):
                self.env["VM_TEST_SSH_STATUS"] = str(status)
                self.run_bash(
                    f'"{self.root}/openqa/smoke.sh"',
                    status,
                    working_dir=self.bin_dir,
                )
                self.assertEqual(
                    received_script.read_bytes(),
                    (self.root / "openqa/container/schedule-smoke.sh").read_bytes(),
                )
                log = self.root / "output/openqa/runtime/smoke-job.txt"
                self.assertIn("remote diagnostic", log.read_text())

    def test_download_and_cached_base_are_both_verified(self):
        payload = self.root / "download-payload"
        payload.write_bytes(b"a small stand-in for the Fedora image\n")
        checksum = hashlib.sha256(payload.read_bytes()).hexdigest()
        self.env["VM_TEST_PAYLOAD"] = str(payload)
        self.command(
            "curl",
            'while (( $# )); do\n'
            '    if [[ "$1" == --output ]]; then\n'
            '        cp "$VM_TEST_PAYLOAD" "$2"\n'
            '        exit\n'
            '    fi\n'
            '    shift\n'
            'done\n'
            'exit 99',
        )
        fetch = (
            "source scripts/lib/fedora-cloud.sh; "
            f"FEDORA_CLOUD_SHA256={checksum}; "
            'fedora_cloud_fetch "$PWD/base.qcow2"'
        )
        self.run_bash(fetch)
        image = self.root / "base.qcow2"
        self.assertEqual(image.read_bytes(), payload.read_bytes())
        self.assertFalse((self.root / "base.qcow2.part").exists())
        # A valid cached image needs no network access, but still needs hashing.
        self.command("curl", "exit 99")
        self.run_bash(fetch)
        image.write_bytes(b"damaged cache")
        result = self.run_bash(fetch, 1)
        self.assertIn("Cached Fedora Cloud checksum mismatch", result.stderr)

    def test_bad_download_is_not_promoted_to_a_cached_base(self):
        self.command(
            "curl",
            'while [[ "$1" != --output ]]; do shift; done\n'
            'printf "corrupt image" > "$2"',
        )
        result = self.run_bash(
            'source scripts/lib/fedora-cloud.sh; fedora_cloud_fetch "$PWD/base.qcow2"',
            1,
        )
        self.assertIn("Downloaded Fedora Cloud checksum mismatch", result.stderr)
        self.assertFalse((self.root / "base.qcow2").exists())
        self.assertFalse((self.root / "base.qcow2.part").exists())


if __name__ == "__main__":
    unittest.main()
