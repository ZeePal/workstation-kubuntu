"""Focused unit tests for health-watch and health-check evaluation logic."""

from __future__ import annotations

import importlib.machinery
import importlib.util
import sys
import tempfile
import unittest
from pathlib import Path

LIBEXEC = Path(__file__).resolve().parents[2] / "files" / "usr" / "local" / "libexec"


def _load_script(name: str):
    path = LIBEXEC / name
    loader = importlib.machinery.SourceFileLoader(name.replace("-", "_"), str(path))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    mod = importlib.util.module_from_spec(spec)
    sys.modules[loader.name] = mod
    loader.exec_module(mod)
    return mod


health_watch = _load_script("health-watch")
health_check = _load_script("health-check")


class TestHealthWatch(unittest.TestCase):
    def test_generic_kernel_log_flood_sanitized_and_cooldown(self) -> None:
        ev = health_watch.EventEvaluator(cooldown_sec=1800, flood_window_sec=60, flood_threshold=10)
        fired = []
        for i in range(25):
            entry = {
                "_TRANSPORT": "kernel",
                "PRIORITY": "4",
                "MESSAGE": f"some_driver 0000:01:00.0: RIP: 0xffffffff81234567 secret_token #{i}",
            }
            fired.extend(ev.process_journal_entry(entry, now=100.0 + i * 0.5))

        self.assertEqual(len(fired), 1)
        self.assertEqual(fired[0].key, "kernel_flood:some_driver")
        self.assertEqual(fired[0].urgency, "critical")
        self.assertEqual(fired[0].title, "Kernel Log Flood")
        self.assertNotIn("0xffffffff81234567", fired[0].body)
        self.assertNotIn("secret_token", fired[0].body)
        self.assertIn("sudo journalctl", fired[0].body)

    def test_firewall_drop_flood_alerts_without_leaking_packet_headers(self) -> None:
        ev = health_watch.EventEvaluator(flood_threshold=5)
        fired = []
        for i in range(10):
            fired.extend(
                ev.process_journal_entry(
                    {
                        "_TRANSPORT": "kernel",
                        "PRIORITY": "4",
                        "MESSAGE": f"agentwrap-drop: IN=awhost0 OUT=eth0 SRC=10.0.0.2 DST=1.1.1.1 #{i}",
                    },
                    now=100.0 + i,
                )
            )
        self.assertEqual(len(fired), 1)
        self.assertEqual(fired[0].key, "kernel_flood:agentwrap-drop")
        self.assertEqual(fired[0].title, "Kernel Log Flood")
        self.assertNotIn("10.0.0.2", fired[0].body)
        self.assertNotIn("1.1.1.1", fired[0].body)

    def test_info_priority_messages_do_not_trigger_flood_or_rules(self) -> None:
        ev = health_watch.EventEvaluator(flood_threshold=5)
        fired = []
        for i in range(20):
            entry = {"_TRANSPORT": "kernel", "PRIORITY": "6", "MESSAGE": f"usb 1-1: info GPU HANG #{i}"}
            fired.extend(ev.process_journal_entry(entry, now=100.0 + i))
        self.assertEqual(fired, [])

    def test_pcie_correctable_debounced_vs_uncorrectable_immediate(self) -> None:
        ev = health_watch.EventEvaluator(cooldown_sec=1800)

        # Single stray correctable AER error should not alert.
        single = ev.process_journal_entry(
            {"_TRANSPORT": "kernel", "PRIORITY": "4", "MESSAGE": "pcieport 0000:00:1c.0: PCIe Bus Error: severity=Corrected"},
            now=10.0,
        )
        self.assertEqual(single, [])

        # Repeated correctable AER errors (>=5 in 60s) should alert once without raw log text.
        repeated = []
        for i in range(6):
            repeated.extend(
                ev.process_journal_entry(
                    {"_TRANSPORT": "kernel", "PRIORITY": "4", "MESSAGE": "pcieport 0000:00:1c.0: PCIe Bus Error: severity=Corrected"},
                    now=20.0 + i,
                )
            )
        self.assertEqual([a.key for a in repeated], ["pcie_aer_correctable"])
        self.assertNotIn("0000:00:1c.0", repeated[0].body)

        # Uncorrectable/Fatal AER alerts immediately on first hit.
        fatal = ev.process_journal_entry(
            {"_TRANSPORT": "kernel", "PRIORITY": "3", "MESSAGE": "pcieport 0000:00:1c.0: PCIe Bus Error: severity=Uncorrectable (Fatal)"},
            now=50.0,
        )
        self.assertEqual([a.key for a in fatal], ["pcie_aer_uncorrectable"])
        self.assertEqual(fatal[0].urgency, "critical")
        self.assertNotIn("0000:00:1c.0", fatal[0].body)

    def test_storage_fs_oom_thermal_and_rasdaemon_structured_without_leaks(self) -> None:
        ev = health_watch.EventEvaluator(cooldown_sec=1800)
        cases = [
            (
                {"_TRANSPORT": "kernel", "PRIORITY": "3", "MESSAGE": "EXT4-fs error (device nvme0n1p2): ext4_lookup secret_inode"},
                "fs_error",
                "critical",
                ("EXT4", "nvme0n1p2"),
                ("secret_inode",),
            ),
            (
                {"_TRANSPORT": "kernel", "PRIORITY": "3", "MESSAGE": "nvme0: I/O tag 12 timed out, aborting raw_ctx=0xdeadbeef"},
                "storage_io",
                "critical",
                ("nvme0",),
                ("0xdeadbeef",),
            ),
            (
                {"_TRANSPORT": "kernel", "PRIORITY": "4", "MESSAGE": "cpu0: Package temperature above threshold, cpu clock throttled"},
                "thermal_throttle",
                "critical",
                ("throttled",),
                ("cpu0:",),
            ),
            (
                {"_TRANSPORT": "kernel", "PRIORITY": "3", "MESSAGE": "i915 0000:00:02.0: [drm] GPU HANG: ecode 9:1:0 secret-proc"},
                "gpu_hang",
                "high",
                ("GPU hang",),
                ("secret-proc",),
            ),
            (
                {
                    "_SYSTEMD_UNIT": "systemd-oomd.service",
                    "PRIORITY": "5",
                    "MESSAGE": "Killed /user.slice/app.slice/app-secret-root-job.scope due to memory pressure",
                },
                "oom_kill",
                "high",
                ("memory pressure",),
                ("app-secret-root-job",),
            ),
            (
                {
                    "_SYSTEMD_UNIT": "rasdaemon.service",
                    "PRIORITY": "3",
                    "MESSAGE": "aer_event: Uncorrected error on 0000:02:00.0 addr=0x7fff1234",
                },
                "rasdaemon",
                "critical",
                ("aer_event", "sudo ras-mc-ctl"),
                ("0x7fff1234", "0000:02:00.0"),
            ),
        ]
        for idx, (entry, expected_key, expected_urgency, must_contain, must_exclude) in enumerate(cases):
            alerts = ev.process_journal_entry(entry, now=100.0 + idx)
            self.assertEqual([(a.key, a.urgency) for a in alerts], [(expected_key, expected_urgency)])
            for token in must_contain:
                self.assertIn(token, alerts[0].body)
            for secret in must_exclude:
                self.assertNotIn(secret, alerts[0].body)
                self.assertNotIn(secret, alerts[0].title)

    def test_psi_debounce_requires_sustained_stalls(self) -> None:
        ev = health_watch.EventEvaluator(cooldown_sec=1800, psi_sustain_window_sec=60, psi_sustain_hits=3)
        self.assertEqual(ev.process_psi_trigger("psi_io", "Sustained IO stall", "full avg60=30%", now=10.0), [])
        self.assertEqual(ev.process_psi_trigger("psi_io", "Sustained IO stall", "full avg60=35%", now=20.0), [])
        alerts = ev.process_psi_trigger("psi_io", "Sustained IO stall", "full avg60=42%", now=30.0)
        self.assertEqual(len(alerts), 1)
        self.assertEqual(alerts[0].key, "psi_io")
        # Suppressed during cooldown.
        self.assertEqual(ev.process_psi_trigger("psi_io", "Sustained IO stall", "full avg60=45%", now=40.0), [])

    def test_psi_io_can_be_disabled(self) -> None:
        all_keys = [w[0] for w in health_watch.active_psi_watches(enable_psi_io=True)]
        no_io_keys = [w[0] for w in health_watch.active_psi_watches(enable_psi_io=False)]
        self.assertEqual(all_keys, ["psi_io", "psi_memory"])
        self.assertEqual(no_io_keys, ["psi_memory"])
        urgencies = {w[0]: w[4] for w in health_watch.PSI_WATCHES}
        self.assertEqual(urgencies, {"psi_io": "normal", "psi_memory": "high"})
        self.assertTrue(health_watch.parse_args(["--no-psi-io"]).no_psi_io)
        self.assertFalse(health_watch.parse_args([]).no_psi_io)

    def test_sysfs_thermal_throttle_delta_and_cooldown(self) -> None:
        ev = health_watch.EventEvaluator(
            cooldown_sec=1800,
            thermal_delta_count_threshold=10,
            thermal_delta_time_ms_threshold=500,
        )
        # First sample only establishes baseline (no alert on pre-existing boot counters).
        self.assertEqual(ev.process_thermal_sample(64338, 896007, now=100.0), [])
        # Small isolated spike stays silent.
        self.assertEqual(ev.process_thermal_sample(64341, 896050, now=160.0), [])
        # Sustained throttling crosses threshold and alerts once.
        alerts = ev.process_thermal_sample(64431, 897050, now=220.0)
        self.assertEqual(len(alerts), 1)
        self.assertEqual(alerts[0].key, "thermal_throttle")
        self.assertEqual(alerts[0].urgency, "critical")
        self.assertIn("90x", alerts[0].body)
        self.assertIn("1.0s", alerts[0].body)
        # Suppressed during cooldown.
        self.assertEqual(ev.process_thermal_sample(64600, 899000, now=280.0), [])
        # Counter reset after suspend/hotplug does not alert.
        self.assertEqual(ev.process_thermal_sample(0, 0, now=2100.0), [])

    def test_find_thermal_counter_paths_prefers_package_then_core(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.assertIsNone(health_watch.find_thermal_counter_paths(root))

            (root / "core_throttle_count").write_text("12\n", encoding="utf-8")
            found = health_watch.find_thermal_counter_paths(root)
            self.assertIsNotNone(found)
            assert found is not None
            self.assertEqual(found[0], "core")
            self.assertIsNone(found[2])

            (root / "package_throttle_count").write_text("50\n", encoding="utf-8")
            (root / "package_throttle_total_time_ms").write_text("1200\n", encoding="utf-8")
            found_pkg = health_watch.find_thermal_counter_paths(root)
            self.assertIsNotNone(found_pkg)
            assert found_pkg is not None
            self.assertEqual(found_pkg[0], "package")
            self.assertEqual(found_pkg[2], root / "package_throttle_total_time_ms")


class TestHealthCheck(unittest.TestCase):
    def test_nvme_smart_log_evaluation(self) -> None:
        healthy = {"critical_warning": 0, "media_errors": 0, "avail_spare": 100, "spare_thresh": 10, "percent_used": 12}
        self.assertEqual(health_check.evaluate_nvme_smart_log("/dev/nvme0", healthy), [])

        worn = {"critical_warning": 0, "media_errors": 0, "avail_spare": 90, "spare_thresh": 10, "percent_used": 85}
        findings = health_check.evaluate_nvme_smart_log("/dev/nvme0", worn)
        self.assertEqual(len(findings), 1)
        self.assertEqual(findings[0].urgency, "normal")

        failing = {"critical_warning": 1, "media_errors": 3, "avail_spare": 5, "spare_thresh": 10, "percent_used": 40}
        findings = health_check.evaluate_nvme_smart_log("/dev/nvme0", failing)
        self.assertEqual(len(findings), 1)
        self.assertEqual(findings[0].urgency, "critical")
        self.assertIn("media_errors=3", findings[0].body)

    def test_failed_units_isolation_and_validation(self) -> None:
        raw = "wg-quick@corp-secret.service loaded failed\n<a href=evil>bad</a> loaded failed\nfoo.service loaded failed\n"
        parsed = health_check.parse_failed_units_output(raw)
        self.assertEqual(parsed, ["wg-quick@corp-secret.service", "foo.service"])

        # System finding is count-only and never leaks unit names.
        sys_finding = health_check.evaluate_system_failed_units(parsed)
        self.assertIsNotNone(sys_finding)
        assert sys_finding is not None
        self.assertIsNone(sys_finding.target_user)
        self.assertIn("2 system units failed", sys_finding.body)
        self.assertNotIn("wg-quick@corp-secret.service", sys_finding.body)

        # User finding is scoped strictly to target_user.
        usr_finding = health_check.evaluate_user_failed_units("alice", ["foo.service"])
        self.assertIsNotNone(usr_finding)
        assert usr_finding is not None
        self.assertEqual(usr_finding.target_user, "alice")
        self.assertIn("foo.service", usr_finding.body)

    def test_battery_passive_sysfs_check(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            bat = root / "BAT0"
            bat.mkdir()
            (bat / "energy_full_design").write_text("52000000\n", encoding="utf-8")
            (bat / "energy_full").write_text("45000000\n", encoding="utf-8")
            self.assertEqual(health_check.check_battery(root), [])

            (bat / "energy_full").write_text("36000000\n", encoding="utf-8")
            warn = health_check.check_battery(root)
            self.assertEqual(len(warn), 1)
            self.assertEqual(warn[0].urgency, "normal")

            (bat / "energy_full").write_text("25000000\n", encoding="utf-8")
            crit = health_check.check_battery(root)
            self.assertEqual(len(crit), 1)
            self.assertEqual(crit[0].urgency, "high")

    def test_fwupd_updates_parsing(self) -> None:
        self.assertEqual(health_check.evaluate_fwupd_updates({"Devices": [{"Name": "NVMe", "Releases": []}]}), [])
        updates = health_check.evaluate_fwupd_updates(
            {"Devices": [{"Name": "System Firmware", "Releases": [{"Version": "1.2.3"}]}]}
        )
        self.assertEqual(len(updates), 1)
        self.assertEqual(updates[0].urgency, "low")
        self.assertIn("System Firmware", updates[0].body)


if __name__ == "__main__":
    unittest.main()
