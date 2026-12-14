"""Run against a built executable. All CSVs and logs live in temporary directories."""

import csv
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[1]
EXE = ROOT / "target" / "release" / "bin" / ("main.exe" if os.name == "nt" else "main")
DEVICES = """id,name,type,building,status,installed_date
30,北门,门禁,教学楼,正常,2024-02-29
10,监控,摄像头,实验楼,故障,2024-01-01
20,广播,广播设备,图书馆,离线,2024-01-01
"""
ORDERS = """id,device_id,description,reporter,status
A,10,黑屏,甲,待处理
B,30,读卡,乙,已完结
C,20,断网,丙,已作废
D,30,离线,甲,已作废
E,10,图像,乙,处理中
"""


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


class ConsoleTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.cwd = Path(tmp.name)
        self.data = self.cwd / "data"
        self.data.mkdir()
        self.devices = self.data / "device.csv"
        self.orders = self.data / "workorder.csv"
        self.devices.write_bytes(DEVICES.encode())
        self.orders.write_bytes(ORDERS.encode())

    def execute(self, text="", *args, code=0):
        result = subprocess.run([EXE, *args], input=text, cwd=self.cwd, timeout=15,
                                capture_output=True, encoding="utf-8")
        self.assertEqual(result.returncode, code, result.stdout + result.stderr)
        self.assertFalse((self.data / ".session.lock").exists())
        return result.stdout

    def start_session(self):
        # Alert output marks completion of the initial import even if stdout is buffered.
        proc = subprocess.Popen([EXE], cwd=self.cwd, stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8")
        self.addCleanup(self.close_session, proc)
        proc.stdin.write("12\n")
        proc.stdin.flush()
        log = self.data / "alert.log"
        deadline = time.monotonic() + 10
        while not log.exists() or log.stat().st_size == 0:
            if proc.poll() is not None or time.monotonic() > deadline:
                self.fail("Waiting for the initial import failed")
            time.sleep(0.01)
        return proc

    @staticmethod
    def close_session(proc):
        if proc.poll() is None:
            proc.kill()
            proc.communicate()

    def finish_session(self, proc, text):
        output, _ = proc.communicate(text, timeout=10)
        self.assertEqual(proc.returncode, 0, output)
        self.assertFalse((self.data / ".session.lock").exists())
        return output

    def test_report_aggregates_and_unassigned_devices(self):
        output = self.execute("", "--report")
        self.assertIn("设备 3 台（正常 1，故障 1，离线 1）", output)
        self.assertIn("工单 5 张（未完结 2）", output)
        self.assertIn("以下 1 台异常设备", output)
        self.assertIn("广播", output.split("按楼栋统计")[0])
        self.assertNotIn("监控", output.split("按楼栋统计")[0])
        self.assertRegex(output, r"实验楼\s*\| 1\s*\| 1")
        self.assertRegex(output, r"已作废\s*\| 2")
        devices = output.split("按设备统计工单")[-1]
        self.assertLess(devices.index("监控"), devices.index("广播"))
        self.assertLess(devices.index("广播"), devices.index("北门"))
        self.assertRegex(devices, r"北门\s*\| 2")
        self.assertNotIn("请输入功能编号", output)

    def test_indexes_after_deletions_and_id_reuse(self):
        output = self.execute("2\n10\n9\nA\n2\n30\n7\nB\n8\nE\n已检修\n\n"
                              "5\nA\n20\n二次故障\n丁\n6\nE\n3\n11\n13\n0\n")
        self.assertIn("禁止删除", output)
        self.assertIn("同时移除 2 张已结束工单", output)
        self.assertIn("工单 B 不存在", output)
        self.assertNotIn("台异常设备没有", output)
        self.assertEqual([r["id"] for r in rows(self.orders)], ["C", "E", "A"])
        self.assertEqual(rows(self.orders)[1]["description"], "已检修")
        self.assertEqual(rows(self.orders)[1]["status"], "已完结")
        self.assertEqual([r["status"] for r in rows(self.devices)], ["正常", "离线"])
        self.assertIn("删除设备 30", (self.data / "operation.log").read_text(encoding="utf-8"))

    def test_sorted_cache_invalidation_and_csv_round_trip(self):
        output = self.execute('13\n1\n5\n"东",门\n1\n1\n3\n2023-02-29\n2024-02-29\n'
                              '3\n10\n3\n1\n4\n\n3\n1\n8\nA\n黑屏,"重启"\n\n11\n7\nA\n0\n')
        self.assertIn("安装日期无效", output)
        self.assertIn("查到 2 台设备", output)
        self.assertIn('黑屏,"重启"', output)
        self.assertEqual([r["id"] for r in rows(self.devices)], ["5", "10", "20", "30"])
        self.assertEqual(rows(self.devices)[0]["name"], '"东",门')
        self.assertEqual(rows(self.orders)[0]["description"], '黑屏,"重启"')

    def test_skip_unchanged_edits_without_cleaning(self):
        self.devices.write_bytes((DEVICES + "bad\n").encode())
        original = self.devices.read_bytes(), self.orders.read_bytes()
        output = self.execute("3\n30\n\n\n6\nA\n1\n8\nC\n断网\n\n0\n")
        self.assertEqual(output.count("无需保存"), 3)
        self.assertEqual(original, (self.devices.read_bytes(), self.orders.read_bytes()))
        self.assertFalse((self.data / "backups").exists())

    def test_cleaning_preserves_originals_once(self):
        self.devices.write_bytes(("\ufeff" + DEVICES + "0,A,门禁,教学楼,正常,2024-04-01\n").encode())
        self.orders.write_bytes((ORDERS + "A,10,重复,甲,待处理\nZ,99,异常,甲,处理中\n").encode())
        original = self.devices.read_bytes(), self.orders.read_bytes()
        output = self.execute("10\n10\n11\n0\n")
        self.assertIn("device.csv 第 5 行", output)
        self.assertIn("跳过 2 条无效记录", output)
        self.assertEqual(output.count("原始 CSV 已备份"), 1)
        backup, = (self.data / "backups").iterdir()
        self.assertEqual(original, ((backup / "device.csv.bak").read_bytes(),
                                    (backup / "workorder.csv.bak").read_bytes()))
        self.assertEqual((len(rows(self.devices)), len(rows(self.orders))), (3, 5))

    def test_external_order_change_rolls_back_then_reload(self):
        proc = self.start_session()
        self.orders.write_bytes(ORDERS.replace("黑屏", "花屏").encode())
        # Force a distinct timestamp even on low-resolution filesystems.
        stamp = self.orders.stat().st_mtime + 5
        os.utime(self.orders, (stamp, stamp))
        output = self.finish_session(proc, "6\nA\n3\n7\nA\n11\n6\nA\n3\n0\n")
        self.assertIn("工单 CSV 在导入后已发生变化", output)
        self.assertRegex(output, r"黑屏.*待处理")
        self.assertEqual(output.count("已恢复为正常"), 1)
        self.assertEqual(rows(self.orders)[0]["description"], "花屏")
        self.assertEqual(rows(self.orders)[0]["status"], "已完结")

    def test_failed_reload_and_save_keep_old_state(self):
        proc = self.start_session()
        self.orders.write_bytes(b"wrong header\n")
        output = self.finish_session(proc, "11\n6\nA\n3\n13\n0\n")
        self.assertIn("表头不匹配", output)
        self.assertIn("工单 CSV 在导入后已发生变化", output)
        self.assertIn("故障 1，离线 1", output)
        self.assertEqual(self.devices.read_bytes(), DEVICES.encode())
        self.assertEqual(self.orders.read_bytes(), b"wrong header\n")

    def test_removed_file_is_not_recreated_by_stale_session(self):
        proc = self.start_session()
        self.devices.unlink()
        output = self.finish_session(proc, "10\n0\n")
        self.assertIn("设备 CSV 在导入后已发生变化", output)
        self.assertFalse(self.devices.exists())
        self.assertEqual(self.orders.read_bytes(), ORDERS.encode())

    @unittest.skipUnless(os.name == "nt", "Windows denies renaming an open file")
    def test_locked_second_csv_keeps_both_files(self):
        proc = self.start_session()
        with self.orders.open("rb"):
            output = self.finish_session(proc, "6\nA\n3\n13\n0\n")
        self.assertIn("工单 CSV 正被其他程序占用", output)
        self.assertIn("故障 1，离线 1", output)
        self.assertEqual(self.devices.read_bytes(), DEVICES.encode())
        self.assertEqual(self.orders.read_bytes(), ORDERS.encode())
        self.assertEqual(len(list(self.data.iterdir())), 3)

    def test_empty_first_run_and_alert_append(self):
        self.orders.unlink()
        self.devices.unlink()
        output = self.execute("13\n5\n1\n1\n摄像头\n2\n1\n2\n2026-10-10\n12\n12\n0\n")
        self.assertIn("暂无可关联的设备", output)
        self.assertIn("设备 0 台", output)
        self.assertEqual(len(rows(self.devices)), 1)
        self.assertEqual(rows(self.orders), [])
        self.assertEqual(len((self.data / "alert.log").read_text(encoding="utf-8").splitlines()), 2)

    def test_session_lock_and_usage(self):
        self.assertIn("用法", self.execute("", "--bad", code=2))
        proc = self.start_session()
        result = subprocess.run([EXE, "--report"], cwd=self.cwd, capture_output=True,
                                encoding="utf-8", timeout=10)
        self.assertEqual(result.returncode, 1)
        self.assertIn("数据目录已被使用", result.stdout)
        self.assertTrue((self.data / ".session.lock").is_dir())
        self.finish_session(proc, "0\n")


if __name__ == "__main__":
    unittest.main(verbosity=2)
