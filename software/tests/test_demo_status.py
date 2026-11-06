"""Compare status presentation across the C, Python and shell entry points."""
import importlib.util
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
DEMO = ROOT / "software/demo"
spec = importlib.util.spec_from_file_location("demo_status_test", DEMO / "demo_status.py")
status = importlib.util.module_from_spec(spec)
spec.loader.exec_module(status)


class StatusPresentationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.directory = tempfile.TemporaryDirectory()
        cls.binary = Path(cls.directory.name) / "status"
        cls.api_binary = Path(cls.directory.name) / "api-status"
        source = Path(cls.directory.name) / "status.c"
        source.write_text('''#include <stdio.h>
#include <string.h>
#include "terminal.h"
int main(int argc, char **argv) {
    FILE *out = argc > 1 && !strcmp(argv[1], "stderr") ? stderr : stdout;
#define DEMO_TAG(tag, color) demo_terminal_printf(out, "[" tag "] example\\n");
#include "status_palette.def"
#undef DEMO_TAG
    return 0;
}
''')
        subprocess.run(shlex.split(os.environ.get("CC", "cc")) +
                       ["-std=c99", "-Wall", "-Wextra", "-Werror", "-I" + str(DEMO),
                        str(source), str(DEMO / "terminal.c"), "-o", str(cls.binary)], check=True)
        api = Path(cls.directory.name) / "api.c"
        api.write_text('''#include "aead_uio_api.h"
int main(void) {
    struct aead_uio_device device;
    return aead_uio_open(&device, "/dev/not-uio") == 0;
}
''')
        subprocess.run(shlex.split(os.environ.get("CC", "cc")) +
                       ["-std=c99", "-Wall", "-Wextra", "-Werror", "-DDEMO_TERMINAL",
                        "-I" + str(DEMO), "-I" + str(ROOT / "software"), str(api),
                        str(ROOT / "software/aead_uio_api.c"), str(DEMO / "terminal.c"),
                        "-o", str(cls.api_binary)], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.directory.cleanup()

    def commands(self, stream):
        labels = list(status.COLORS)
        shell = ('source "$DEMO_TEST_DIR/demo.sh"; '
                 'for tag do if [ "$DEMO_TEST_STREAM" = stderr ]; then '
                 'demo_status "$tag" example >&2; else demo_status "$tag" example; fi; done')
        python = ('import sys; sys.path.insert(0, sys.argv[1]); from demo_status import status_print; '
                  'out = sys.stderr if sys.argv[2] == "stderr" else sys.stdout; '
                  '[status_print("[" + tag + "] example", file=out) for tag in sys.argv[3:]]')
        return ([str(self.binary), stream],
                ["bash", "-c", shell, "status"] + labels,
                [sys.executable, "-c", python, str(DEMO), stream] + labels)

    def output(self, command, stream, mode):
        env = dict(os.environ, TERM="xterm-256color", DEMO_TEST_DIR=str(DEMO), DEMO_TEST_STREAM=stream)
        env.pop("NO_COLOR", None)
        if mode == "no_color":
            env["NO_COLOR"] = ""
        if mode == "dumb":
            env["TERM"] = "dumb"
        if mode == "redirected":
            result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env, timeout=5)
            self.assertEqual(result.returncode, 0, result.stderr)
            return result.stdout if stream == "stdout" else result.stderr
        master, slave = os.openpty()
        try:
            process = subprocess.Popen(command, stdout=slave if stream == "stdout" else subprocess.DEVNULL,
                                       stderr=slave if stream == "stderr" else subprocess.DEVNULL, env=env)
            os.close(slave)
            slave = -1
            data = bytearray()
            while True:
                try:
                    part = os.read(master, 65536)
                except OSError:
                    break
                if not part:
                    break
                data.extend(part)
            self.assertEqual(process.wait(timeout=5), 0)
            return bytes(data)
        finally:
            os.close(master)
            if slave >= 0:
                os.close(slave)

    def test_all_labels_match_the_same_palette_and_timestamp(self):
        time = rb"\(\d{2}:\d{2}:\d{2}\)"
        for stream in ("stdout", "stderr"):
            for mode in ("color", "no_color", "dumb", "redirected"):
                for command in self.commands(stream):
                    with self.subTest(stream=stream, mode=mode, command=command[0]):
                        output = self.output(command, stream, mode)
                        if mode != "color":
                            self.assertNotIn(b"\x1b[", output)
                        for tag, color in status.COLORS.items():
                            if mode == "color":
                                pattern = (rb"\x1b\[1;34m" + time + rb"\x1b\[0m\x1b\[" +
                                           re.escape(color.encode()) + rb"m\[" + tag.encode() + rb"\]\x1b\[0m example")
                            else:
                                pattern = time + rb"\[" + tag.encode() + rb"\] example"
                            self.assertRegex(output, pattern)

    def test_demo_uio_api_errors_use_the_same_status_format(self):
        for mode in ("color", "no_color", "dumb", "redirected"):
            with self.subTest(mode=mode):
                output = self.output([str(self.api_binary)], "stderr", mode)
                if mode == "color":
                    self.assertRegex(output, rb"\x1b\[1;34m\(\d\d:\d\d:\d\d\)\x1b\[0m\x1b\[1;31m\[ERROR\]\x1b\[0m")
                else:
                    self.assertNotIn(b"\x1b[", output)
                    self.assertRegex(output, rb"\(\d\d:\d\d:\d\d\)\[ERROR\]")


if __name__ == "__main__":
    unittest.main()
